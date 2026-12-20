# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence

"""
$(TYPEDEF)

A projection, as [`run_timba`](@ref) returns it: long tables with one row per
period, region, commodity and what is reported. `domain` is one of
`"demand"`, `"supply"`, `"manufacture"`, `"import"` and `"export"`, as TiMBA's
Demand, Supply, ManufactureCost, TransportationImport and
TransportationExport, or `"substitute"`: what consumers bought of the
substitute from outside the model (see [`TimbaOptions`](@ref)), which
`"demand"` does not count. Trade is with the world market, so the imports and
exports of a region are its own; those of the rest of the world `"zy"`, held at
the base year, are among them.

# Fields
$(TYPEDFIELDS)
"""
Base.@kwdef struct TimbaResults
    "The options of the run"
    options::TimbaOptions
    "Where the input was read from"
    source::String
    "`period`, `year`, `region`, `code`, `commodity`, `domain`, `quantity` (thousand m³ or t a year)"
    quantities::DataFrame
    """
    `period`, `year`, `region`, `code`, `commodity`, `price`: the price of the
    product in the region, the dual of its balance (USD per unit)
    """
    prices::DataFrame
    "`period`, `year`, `code`, `commodity`, `price`: the price on the world market"
    world_prices::DataFrame
    """
    `period`, `year`, `region`, `code`, `commodity`, `quantity`, `cost`: what
    each region makes and the manufacturing cost of its last unit, which rises
    with the output
    """
    manufacturing::DataFrame
    """
    `period`, `year`, `region`, `stock` (million m³) and `area` (thousand ha)
    at the start of the period, `gdp_per_capita` (USD), `harvest` (thousand m³
    a year, fuelwood counted for the share that comes out of the forest)
    """
    forest::DataFrame
    """
    One row per period: `period`, `year`, `status`, `objective`, `welfare`,
    `solve_time` (s), `iterations`, `solves` (more than one where an ad
    valorem tariff is found by iteration)
    """
    solves::DataFrame
    """
    `period`, `year`, `region`, `code`, `commodity`, `what`: the demand and
    supply curves, mills and trade routes left out of a period for want of a
    source or a use (see `TiMBA.network`)
    """
    left_out::DataFrame
    "The `Markets.Results` of each period, kept only when asked for"
    solutions::Vector{Markets.Results} = Markets.Results[]
end

function Base.show(io::IO, r::TimbaResults)
    print(io, "TimbaResults(", nrow(r.solves), " periods, ",
          isempty(r.solves) ? "" : "$(first(r.solves.year))–$(last(r.solves.year)), ",
          r.options.form, " curves)")
end

empty_results(options, source) = TimbaResults(
    options = options, source = source,
    quantities = DataFrame(period = Int[], year = Int[], region = String[], code = Int[],
                           commodity = String[], domain = String[], quantity = Float64[]),
    prices = DataFrame(period = Int[], year = Int[], region = String[], code = Int[],
                       commodity = String[], price = Float64[]),
    world_prices = DataFrame(period = Int[], year = Int[], code = Int[], commodity = String[],
                             price = Float64[]),
    manufacturing = DataFrame(period = Int[], year = Int[], region = String[], code = Int[],
                              commodity = String[], quantity = Float64[], cost = Float64[]),
    forest = DataFrame(period = Int[], year = Int[], region = String[], stock = Float64[],
                       area = Float64[], gdp_per_capita = Float64[], harvest = Float64[]),
    solves = DataFrame(period = Int[], year = Int[], status = String[], objective = Float64[],
                       welfare = Float64[], solve_time = Float64[],
                       iterations = Union{Int,Missing}[], solves = Int[]),
    left_out = DataFrame(period = Int[], year = Int[], region = String[], code = Int[],
                         commodity = String[], what = String[]))

"""
    record!(results, input, state, solution, groups, net)

Add the period `state` stands at, solved as `solution`, to the tables of
`results`; `net` is its [`TiMBA.network`](@ref).
"""
function record!(out::TimbaResults, d::TimbaInput, state::TimbaState, res::Markets.Results, groups,
                 net)
    t, y = state.period, state.year
    name = Dict(zip(d.commodities.code, d.commodities.name))
    for (what, r, c) in net.left_out
        push!(out.left_out, (t, y, r, c, name[c], what))
    end
    code = Dict(zip(d.commodities.name, d.commodities.code))
    q = out.quantities
    # what substitutes from outside the model supply is consumed too, but it
    # is not wood: it is reported apart, and consumption without it
    substituted = Dict((r.region, r.process[length("substitute for ") + 1:end]) => r.level
                       for r in eachrow(res.activity) if is_substitute(r.process))
    for row in eachrow(res.consumption)
        row.region == REST && continue        # its imports are reported as imports
        sub = get(substituted, (row.region, row.product), 0.0)
        push!(q, (t, y, row.region, code[row.product], row.product, "demand",
                  max(row.quantity - sub, 0.0)))
        sub > 0 && push!(q, (t, y, row.region, code[row.product], row.product, "substitute", sub))
    end
    for row in eachrow(res.supply)
        row.region == REST && continue        # its exports are reported as exports
        push!(q, (t, y, row.region, code[row.product], row.product, "supply", row.quantity))
    end
    for row in eachrow(res.activity)
        is_substitute(row.process) && continue
        push!(q, (t, y, row.region, code[row.process], row.process, "manufacture", row.level))
        push!(out.manufacturing, (t, y, row.region, code[row.process], row.process, row.level,
                                  row.vacost))
    end
    for row in eachrow(res.trade)
        row.to == WORLD &&
            push!(q, (t, y, row.from, code[row.product], row.product, "export", row.quantity))
        row.from == WORLD &&
            push!(q, (t, y, row.to, code[row.product], row.product, "import", row.quantity))
    end
    for row in eachrow(res.prices)
        ismissing(row.price) && continue
        if row.region == WORLD
            push!(out.world_prices, (t, y, code[row.product], row.product, row.price))
        else
            push!(out.prices, (t, y, row.region, code[row.product], row.product, row.price))
        end
    end
    supplied = Dict((r.region, r.product) => r.quantity for r in eachrow(res.supply))
    for (r, f) in sort(collect(state.forest); by = first)
        harvest = sum((c == groups.fuelwood ? f.fuelwood_from_forest : 1.0) *
                      get(supplied, (r, name[c]), 0.0) for c in groups.harvested; init = 0.0)
        push!(out.forest, (t, y, r, f.stock, f.area, f.gdp_per_capita, harvest))
    end
    push!(out.solves, (t, y, string(res.status), res.objective, res.welfare, res.solve_time,
                       res.iterations, res.solves))
    return out
end

const SOLVED = (Markets.MOI.OPTIMAL, Markets.MOI.LOCALLY_SOLVED)

"""
    solve_period(economy, options, previous) -> Markets.Results

Solve one period, from the solution of the period before where
`options.warm_start` says so. Where the extreme markets of a late period keep
the solver from its tolerance, it tries again from scratch, and then to
tolerances relaxed a hundredfold (`tol = 1e-6`, acceptable `1e-4`), which
`Markets.solve_market` reports as `ALMOST_LOCALLY_SOLVED` with a warning; the
status of each period is in [`TimbaResults`](@ref)`.solves`. A period that
fails all three is handled as `options.on_failure` says. Each attempt stops
after 1000 iterations unless `options.solver_options` sets `max_iter`.
"""
function solve_period(economy, o::TimbaOptions, previous)
    own = o.solver_options isa NamedTuple ? o.solver_options : (; (Symbol(k) => v for (k, v) in o.solver_options)...)
    base = haskey(own, :max_iter) ? own : merge((max_iter = 1000,), own)
    attempts = Any[(base, o.warm_start ? previous : nothing)]
    o.warm_start && previous !== nothing && push!(attempts, (base, nothing))
    push!(attempts, (merge(base, (tol = 1e-6, acceptable_tol = 1e-4)), nothing))
    res = nothing
    for (k, (options, start)) in enumerate(attempts)
        last = k == length(attempts)
        res = solve_market(economy; silent = o.silent, solver_options = options, start = start,
                           on_failure = last ? o.on_failure : "ignore")
        res.status in SOLVED && return res
        last || @info "TiMBA: $(res.status) — solving the period again" * (k == 1 && start !== nothing ?
                      " from scratch" : " to relaxed tolerances")
    end
    return res
end

"""
    run_timba(input::TimbaInput; periods, keep = false, options...) -> TimbaResults

Project the forest sector of `input` from its base year over `periods`
periods (all those of the input by default): solve the base year, then, period
after period, move the state forward with [`advance!`](@ref) and solve again.

The keywords other than `periods` and `keep` are the fields of
[`TimbaOptions`](@ref), or `options = TimbaOptions(...)` itself. With `keep =
true` the `Markets.Results` of every period are kept in `solutions`, with
their JuMP models; they are large.

```julia
res = run_timba(default_input())                                  # this port
res = run_timba(default_input(); form = :linear, tariffs = :specific)  # closest to TiMBA
```
"""
function run_timba(d::TimbaInput; periods::Integer = nrow(d.periods), keep::Bool = false,
                   options::Union{TimbaOptions,Nothing} = nothing, kwargs...)
    o = options === nothing ? TimbaOptions(; kwargs...) :
        isempty(kwargs) ? options : throw(ArgumentError(
            "give the options either as `options` or as keywords, not both"))
    0 <= periods <= nrow(d.periods) || throw(ArgumentError(
        "the input has $(nrow(d.periods)) periods, so periods is between 0 and that, got $periods"))
    groups = product_groups(d)
    state = initial_state(d)
    out = empty_results(o, d.source)
    previous = nothing
    for t in 0:periods
        net = network(d, state; new_imports = o.new_imports && isfinite(o.trade_penalty))
        economy = period_economy(d, state; options = o, groups, net)
        res = solve_period(economy, o, previous)
        previous = res
        record!(out, d, state, res, groups, net)
        keep && push!(out.solutions, res)
        @info @sprintf("TiMBA period %d (%d): %s in %.1f s, %s iterations", t, state.year,
                       res.status, res.solve_time, coalesce(res.iterations, "?"))
        flush(stderr)          # a long run logged to a file says where it is
        t < periods && advance!(state, d, res; options = o, groups)
    end
    return out
end
