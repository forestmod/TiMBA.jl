# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence
#
# One period of TiMBA as a Markets.jl economy. The correspondence:
#
#   TiMBA                                Markets.jl
#   Demand domain (inverse curve)        DemandCurve per region and product
#   Supply domain                        SupplyCurve
#   ManufactureCost domain + IO matrix   one Process per product, with the
#                                        coefficients of each region and a
#                                        CostCurve for the manufacturing cost
#   TransportationImport / Export        routes from and to the world market
#                                        "zz", whose price is the world price
#   the rest of the world "zy"           vertical curves: its trade, fixed
#   five material balances by group      one balance per region and product
#   trade bounds, harvest, demand bounds Limits
#
# A region exports to the world market and imports from it. Freight is a cost
# of importing, and so is the ad valorem import tax, on the freight and the
# world price, as TiMBA levies it.

const FLOW_FLOOR = 1e-9    # a flow below this is closed for good, as TiMBA closes it

"The name of the process that stands for the substitutes of product `p` from outside the model."
substitute_name(p) = "substitute for $p"
is_substitute(process) = startswith(process, "substitute for ")

"""
    network(input, state) -> NamedTuple

What takes part in the period `state` stands at, and what is left out: the
`(region, code)` pairs with a demand curve (`demand`), a supply curve
(`supply`), a mill (`manufacture`), an open route from the world market
(`import`) and one to it (`export`), the rest of the world apart; and
`left_out`, the pairs dropped from each, as `(what, region, code)`.

A product can only be used where it has a source, and only supplied where it
has a use. The data give each of them both in the base year, but the
exogenous change of the input-output coefficients can, later on, give a mill
an input its region can neither supply, make nor import, or take away the
only use of a product: the mills of a region stop using other fibre pulp, the
pulp it supplies and imports has nowhere to go. The equilibrium holds such
quantities at zero; written as balances whose every term is held at zero, it
has no price to find there, and an interior-point solver stalls on them. So
they are left out instead, until what remains is consistent:

* a mill runs where each of its inputs has a source and its output a use;
* a supply curve and an import route stay where the product has a use;
* a demand curve and an export route stay where the product has a source.

Leaving one out can leave another without a source or a use, hence the loop.
TiMBA keeps them, and its solver, whose tolerance is loose, returns small
violations of the balances in their place.
"""
function network(d::TimbaInput, state::TimbaState; new_imports::Bool = false)
    open(c, from, to) = get(state.flows, (c, from, to), 0.0) > FLOW_FLOOR
    demand = Set((r.region, r.code) for r in eachrow(d.demand)
                 if r.region != REST && r.price > 0 && r.quantity > 0)
    supply = Set((r.region, r.code) for r in eachrow(d.supply)
                 if r.region != REST && r.price > 0 && r.quantity > 0)
    manufacture = Set((r.region, r.code) for r in eachrow(d.manufacture)
                      if r.region != REST && r.quantity > 0 && get(state.cost, (r.region, r.code), 0.0) > 0)
    imports = Set((r.region, r.code) for r in eachrow(d.imports)
                  if r.region != REST && open(r.code, WORLD, r.region))
    exports = Set((r.region, r.code) for r in eachrow(d.exports)
                  if r.region != REST && open(r.code, r.region, WORLD))
    inputs_of = Dict{Int,Vector{Int}}()     # output => inputs
    users_of = Dict{Int,Vector{Int}}()      # input => outputs
    for row in eachrow(d.coefficients)
        row.input in get!(inputs_of, row.output, Int[]) || push!(inputs_of[row.output], row.input)
        row.output in get!(users_of, row.input, Int[]) || push!(users_of[row.input], row.output)
    end
    coeff(r, i, o) = get(state.coefficient, (r, i, o), 0.0)
    # after the base year, a region may import what it consumes or uses of a
    # product the world market still carries, flow or no flow before
    if new_imports && state.period > 0
        carried = Set(c for (c, from, to) in keys(state.flows)
                      if to == WORLD && state.flows[(c, from, to)] > FLOW_FLOOR)
        priced = Set((r.region, r.code) for r in eachrow(d.imports) if r.region != REST)
        wanted = union(demand, Set((r, i) for (r, o) in manufacture
                                   for i in get(inputs_of, o, Int[]) if coeff(r, i, o) > 0))
        for (r, c) in wanted
            c in carried && (r, c) in priced && push!(imports, (r, c))
        end
    end
    left_out = Tuple{String,String,Int}[]
    while true
        source(r, c) = (r, c) in supply || (r, c) in imports || (r, c) in manufacture
        use(r, c) = (r, c) in demand || (r, c) in exports ||
                    any(o -> (r, o) in manufacture && coeff(r, c, o) > 0, get(users_of, c, Int[]))
        drop = Tuple{String,Set,Tuple}[]       # what, the set it is in, the pair
        for (r, c) in manufacture
            starved = any(i -> coeff(r, i, c) > 0 && !source(r, i), get(inputs_of, c, Int[]))
            (starved || !use(r, c)) && push!(drop, ("manufacture", manufacture, (r, c)))
        end
        for (what, set) in (("supply", supply), ("import", imports))
            for k in set
                use(k...) || push!(drop, (what, set, k))
            end
        end
        for (what, set) in (("demand", demand), ("export", exports))
            for k in set
                source(k...) || push!(drop, (what, set, k))
            end
        end
        isempty(drop) && break
        for (what, set, k) in drop
            delete!(set, k)
            push!(left_out, (what, k...))
        end
    end
    sort!(left_out)
    isempty(left_out) || @debug "left out of period $(state.period)" left_out
    return (; demand, supply, manufacture, imports, exports, left_out, inputs_of)
end

"""
    period_economy(input, state; options = TimbaOptions(), groups) -> MarketData

The economy of the period `state` stands at, as a `Markets.MarketData` ready
for `Markets.solve_market`: the curves of the input at their base-year
calibration, shifted by the drivers `state` has accumulated, the processes
with this period's costs and coefficients, the trade routes still open, and
the limits TiMBA puts on them. What cannot take part, for want of a source or
a use, is left out (see `TiMBA.network`).

Regions are TiMBA's region codes, plus [`WORLD`](@ref) (`"zz"`), the world
market, and [`REST`](@ref) (`"zy"`); products are the commodity names of the
input.
"""
function period_economy(d::TimbaInput, state::TimbaState;
                        options::TimbaOptions = TimbaOptions(), groups = product_groups(d),
                        net = network(d, state; new_imports = options.new_imports &&
                                                              isfinite(options.trade_penalty)))
    o = options
    name = Dict(zip(d.commodities.code, d.commodities.name))
    code_of = Dict(zip(d.commodities.name, d.commodities.code))
    countries = [r for r in d.regions.code if r != REST]
    demand, supply, limits, taxes = DemandCurve[], SupplyCurve[], Limit[], Tax[]
    costs = Dict{Tuple{String,String,String},Float64}()
    # a price elasticity of 0 makes TiMBA's slope infinite, which it then
    # reads as 0: a flat curve
    elasticity(e) = iszero(e) ? Inf : abs(e)

    # --- demand ---------------------------------------------------------------
    for row in eachrow(d.demand)
        k = (row.region, row.code)
        k in net.demand || continue
        p = name[row.code]
        η = elasticity(state.demand_elasticity[k])
        shift = isinf(η) ? 1.0 : state.demand_shift[k]
        push!(demand, DemandCurve(product = p, region = row.region, p0 = row.price,
                                  q0 = row.quantity, elasticity = η, form = o.form, shift = shift))
        ceiling = o.demand_cap * row.quantity * state.demand_shift[k]
        isfinite(ceiling) && push!(limits, Limit(name = "demand cap[$(row.region),$p]",
            upper = ceiling, expression = Markets.consumption(region = row.region, product = p)))
        state.demand_lower[k] > 0 && push!(limits, Limit(name = "demand floor[$(row.region),$p]",
            lower = state.demand_lower[k],
            expression = Markets.consumption(region = row.region, product = p)))
    end

    # --- supply ---------------------------------------------------------------
    for row in eachrow(d.supply)
        k = (row.region, row.code)
        k in net.supply || continue
        p = name[row.code]
        ε = elasticity(state.supply_elasticity[k])
        push!(supply, SupplyCurve(product = p, region = row.region, p0 = row.price,
                                  q0 = row.quantity, elasticity = ε, form = o.form,
                                  shift = isinf(ε) ? 1.0 : supply_shift(state, row, groups)))
        state.supply_upper[k] > 0 && push!(limits, Limit(name = "supply ceiling[$(row.region),$p]",
            upper = state.supply_upper[k], expression = Markets.supply(region = row.region, product = p)))
    end

    # --- manufacturing: one process per product -------------------------------
    # A region makes a product where the data give it both a cost and an
    # output (TiMBA bounds the others' output at zero), and where the network
    # gives its mill inputs and a use. Its cost rises with its output at the
    # elasticity of the data, from its capacity (the base-year output, then
    # moved towards the output of each period: see `advance!`).
    producing = Dict{Int,Vector{String}}()
    reference = Dict{Tuple{String,Int},Any}()
    for row in eachrow(d.manufacture)
        (row.region, row.code) in net.manufacture || continue
        push!(get!(producing, row.code, String[]), row.region)
        reference[(row.region, row.code)] = row
    end
    processes = Process[]
    for (c, rs) in sort(collect(producing))
        nests = Nest[]
        for i in sort(get(net.inputs_of, c, Int[]))
            coeff = Dict(r => get(state.coefficient, (r, i, c), 0.0) for r in rs)
            any(>(0), values(coeff)) && push!(nests, leontief(product = name[i], coeff = coeff))
        end
        vacost = Dict(r => CostCurve(cost = state.cost[(r, c)],
                                     activity = state.capacity[(r, c)],
                                     elasticity = reference[(r, c)].elasticity, form = o.cost_form)
                      for r in rs)
        push!(processes, Process(name = name[c], inputs = nests, outputs = [name[c] => 1.0],
                                 regions = rs, vacost = vacost))
    end

    # --- substitutes from outside the model -----------------------------------
    # Where a region cannot import a product, a constant-elasticity demand has
    # nothing to stop its price if the region's own supply collapses. A
    # substitute available at the price where TiMBA's linear demand reaches
    # zero, p0·(1 + 1/η), does: one process per product, with no inputs and
    # that price as its cost.
    if o.substitutes && o.form === :isoelastic
        choke = Dict{String,Dict{String,Float64}}()
        for c in demand
            isfinite(c.elasticity) && c.elasticity > 0 || continue
            (c.region, code_of[c.product]) in net.imports && continue
            get!(choke, c.product, Dict{String,Float64}())[c.region] = c.p0 * (1 + 1 / c.elasticity)
        end
        for (p, cost) in sort(collect(choke); by = first)
            push!(processes, Process(name = substitute_name(p), inputs = Nest[],
                                     outputs = [p => 1.0], regions = sort(collect(keys(cost))),
                                     vacost = cost))
        end
    end

    # --- trade through the world market --------------------------------------
    # The rest of the world buys and sells what it did in the base year,
    # whatever the price: vertical curves behind free routes.
    for row in eachrow(d.imports)
        row.region == REST && row.quantity > 0 || continue
        p = name[row.code]
        push!(demand, DemandCurve(product = p, region = REST, q0 = row.quantity,
                                  p0 = max(get(state.world_price, row.code, 0.0), 1.0), elasticity = 0))
        costs[(p, WORLD, REST)] = 0.0
    end
    for row in eachrow(d.exports)
        row.region == REST && row.quantity > 0 || continue
        p = name[row.code]
        push!(supply, SupplyCurve(product = p, region = REST, q0 = row.quantity,
                                  p0 = max(get(state.world_price, row.code, 0.0), 1.0), elasticity = 0))
        costs[(p, REST, WORLD)] = 0.0
    end
    # Each other flow moves within a band around the flow of the period before,
    # by its inertia per year: hard in the base year, soft afterwards.
    years = state.period == 0 ? 1 : state.length
    no_stock = Set(r for (r, f) in state.forest if f.stock <= 1)
    function band!(c, from, to, inertia, region)
        q = get(state.flows, (c, from, to), 0.0)
        p = name[c]
        x = inertia + o.trade_deviation
        lower = from == region && state.period > 0 && region in no_stock ? 0.0 :
                q * max(0.0, 1 - x)^years
        penalty = state.period == 0 ? Inf : o.trade_penalty * get(state.world_price, c, 0.0)
        isfinite(penalty) && penalty > 0 || (penalty = Inf)
        push!(limits, Limit(name = "trade[$p,$from,$to]", lower = lower, upper = q * (1 + x)^years,
                            penalty = penalty, expression = Markets.flow(product = p, from = from, to = to)))
    end
    tariff = Dict{Tuple{String,Float64},Vector{String}}()    # (product, rate) => importers
    duty = Dict{Tuple{String,Float64},Vector{String}}()      # (product, rate) => exporters
    for row in eachrow(d.imports)
        k = (row.region, row.code)
        k in net.imports || continue
        p, f, τ = name[row.code], state.freight[k], state.import_tax[k]
        if o.tariffs === :ad_valorem
            # on the freight here, on the world price by Markets.jl's iteration
            costs[(p, WORLD, row.region)] = f * (1 + τ)
            τ > 0 && push!(get!(tariff, (p, τ), String[]), row.region)
        else
            # on the freight and on the price of the period before: in the base
            # year, the price the data give for the flow
            price = state.period == 0 ? row.price : get(state.world_price, row.code, 0.0)
            costs[(p, WORLD, row.region)] = f + τ * (f + price)
        end
        band!(row.code, WORLD, row.region, state.import_inertia[k], row.region)
    end
    for row in eachrow(d.exports)
        k = (row.region, row.code)
        k in net.exports || continue
        p, τ = name[row.code], state.export_tax[k]
        if o.tariffs === :ad_valorem
            costs[(p, row.region, WORLD)] = 0.0
            τ > 0 && push!(get!(duty, (p, τ), String[]), row.region)
        else
            costs[(p, row.region, WORLD)] = τ * get(state.world_price, row.code, 0.0)
        end
        band!(row.code, row.region, WORLD, state.export_inertia[k], row.region)
    end
    for ((p, τ), rs) in sort(collect(tariff))
        push!(taxes, Tax(name = "import tax $p $τ", on = "trade", product = p, from = WORLD,
                         to = sort(rs), rate = τ, relative = true))
    end
    for ((p, τ), rs) in sort(collect(duty))
        push!(taxes, Tax(name = "export tax $p $τ", on = "trade", product = p, from = sort(rs),
                         to = WORLD, rate = τ, relative = true))
    end

    # --- the forest caps the harvest -----------------------------------------
    # The stock is counted again at the next period, having lost the harvest
    # of every year until then: with `harvest_horizon = :period` the annual
    # harvest may not drain, over those years, more than the stock holds.
    horizon = o.harvest_horizon === :year ? 1 :
              state.period < nrow(d.periods) ? d.periods.length[state.period + 1] :
              max(state.length, 1)
    supplied = Set((s.region, s.product) for s in supply)
    if o.max_harvest
        for r in countries
            f = get(state.forest, r, nothing)
            (f === nothing || f.inventory_drain <= 0) && continue
            terms = [(c == groups.fuelwood ? f.fuelwood_from_forest : 1.0, name[c])
                     for c in groups.harvested if (r, name[c]) in supplied]
            filter!(t -> first(t) > 0, terms)
            isempty(terms) && continue
            e = sum(w * Markets.supply(region = r, product = p) for (w, p) in terms)
            push!(limits, Limit(name = "harvest[$r]",
                                upper = 1000 * f.stock / (f.inventory_drain * horizon),
                                expression = e))
        end
    end

    # --- recovered products are capped by what is consumed -------------------
    if o.recovery
        consumed = Set((s.region, s.product) for s in demand)
        for g in groupby(d.recycling, [:region, :recovered])
            r, p = first(g.region), name[first(g.recovered)]
            (r, p) in supplied || continue
            terms = [(row.upper * row.fraction, name[row.used]) for row in eachrow(g)
                     if row.upper * row.fraction > 0 && (r, name[row.used]) in consumed]
            # where nothing is consumed, TiMBA leaves the supply unbounded
            isempty(terms) && continue
            e = Markets.supply(region = r, product = p) -
                sum(w * Markets.consumption(region = r, product = u) for (w, u) in terms)
            push!(limits, Limit(name = "recovery[$r,$p]", upper = 0.0, expression = e))
        end
    end

    return MarketData(regions = [countries; REST; WORLD], products = d.commodities.name,
                      demand = demand, supply = supply, processes = processes,
                      limits = limits, taxes = taxes, transport_costs = costs)
end
