# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence
#
# What carries a projection from one period to the next. Markets.jl solves one
# period; the time loop is this package's. What moves between periods is of
# two kinds:
#
# * physical state: the growing stock and area of the forests, drawn down by
#   the harvest just solved; the capacity of the mills, which follows their
#   output; the trade flows just solved, around which the next period's trade
#   may move (TiMBA's trade inertia);
# * exogenous drivers, accumulated since the base year: the growth of income,
#   of the manufacturing costs, the change of the technology.
#
# The curves themselves never move with the solution. Each keeps its base-year
# calibration — the price and quantity of the data — and the drivers shift it
# as a whole: D_t(p) = q0 · shift_t · (p / p0)^(-η). TiMBA instead re-centres
# each curve every period on the price and quantity it has just solved,
# D_t = D_{t-1} · (1 + growth) at the price P_{t-1}, which makes the curve of
# a period depend on the path that led to it.

"""
$(TYPEDEF)

The forest of one region at the start of a period.

# Fields
$(TYPEDFIELDS)
"""
Base.@kwdef mutable struct ForestState
    "Growing stock, million m³"
    stock::Float64
    "Forest area, thousand ha"
    area::Float64
    "GDP per capita, USD"
    gdp_per_capita::Float64
    "Growing stock in the base year, against which the supply is shifted"
    stock0::Float64
    "Forest area in the base year"
    area0::Float64
    "Elasticity of the growth rate of the stock with respect to the stock per hectare"
    stock_elasticity_area::Float64
    "Linear effect of GDP per capita (thousand USD) on the growth rate of the area"
    area_gdp_linear::Float64
    "Exponential effect of GDP per capita (thousand USD) on the growth rate of the area"
    area_gdp_exponential::Float64
    "Share of the fuelwood supply that comes out of the forest"
    fuelwood_from_forest::Float64
    "Growing stock removed per unit of harvest"
    inventory_drain::Float64
    "Area growth parameter, calibrated on the base year"
    alpha::Float64
    "Stock growth parameter, calibrated on the base year"
    gamma::Float64
    "Harvest of the period just solved, thousand m³ a year (0 before the first solve)"
    harvest::Float64 = 0.0
end

"""
$(TYPEDEF)

Everything that changes between the periods of a projection, as it stands at
the start of period `period`. [`initial_state`](@ref) gives the base year;
[`advance!`](@ref) moves it to the next period once a period is solved, and
[`period_economy`](@ref) turns it into the `MarketData` of the period.

Keys are `(region, code)` for what belongs to a region and a commodity,
`(region, input, output)` for coefficients and `(code, from, to)` for flows.

# Fields
$(TYPEDFIELDS)
"""
Base.@kwdef mutable struct TimbaState
    "Period, 0 for the base year"
    period::Int = 0
    "Year at the end of the period"
    year::Int
    "Years in the period, 0 for the base year"
    length::Int = 0
    "Shifter of each demand curve, accumulated from the base year"
    demand_shift::Dict{Tuple{String,Int},Float64}
    "Price elasticity of demand (negative, as in TiMBA)"
    demand_elasticity::Dict{Tuple{String,Int},Float64}
    "Elasticity of demand with respect to GDP"
    demand_gdp_elasticity::Dict{Tuple{String,Int},Float64}
    "Lower bound on consumption"
    demand_lower::Dict{Tuple{String,Int},Float64}
    "Exogenous trend of supply, accumulated"
    supply_trend::Dict{Tuple{String,Int},Float64}
    "Shift of the supply of fibre products by GDP, accumulated"
    supply_gdp_shift::Dict{Tuple{String,Int},Float64}
    "Price elasticity of supply"
    supply_elasticity::Dict{Tuple{String,Int},Float64}
    "Upper bound on supply, 0 for none"
    supply_upper::Dict{Tuple{String,Int},Float64}
    "Forest of each region"
    forest::Dict{String,ForestState}
    "Net manufacturing cost at capacity, grown by its exogenous rate"
    cost::Dict{Tuple{String,Int},Float64}
    """
    Capacity of each mill: the output at which its unit cost is `cost`, and
    above which it rises. The base-year output to start with, then moved
    towards each period's output by `capacity_adjustment`
    """
    capacity::Dict{Tuple{String,Int},Float64}
    "Output of each mill in the base year, below a small share of which its capacity never falls"
    capacity0::Dict{Tuple{String,Int},Float64}
    "Input-output coefficients"
    coefficient::Dict{Tuple{String,Int,Int},Float64}
    "Freight cost of imports"
    freight::Dict{Tuple{String,Int},Float64}
    "Ad valorem import tax"
    import_tax::Dict{Tuple{String,Int},Float64}
    "Ad valorem export tax"
    export_tax::Dict{Tuple{String,Int},Float64}
    "Trade inertia of imports: the share by which they may move in a year"
    import_inertia::Dict{Tuple{String,Int},Float64}
    "Trade inertia of exports"
    export_inertia::Dict{Tuple{String,Int},Float64}
    "Trade flows of the period before (in the base year, of the data)"
    flows::Dict{Tuple{Int,String,String},Float64}
    "World prices of the period before (in the base year, of the data)"
    world_price::Dict{Int,Float64}
end

function Base.show(io::IO, s::TimbaState)
    print(io, "TimbaState(period ", s.period, ", ", s.year,
          s.period == 0 ? ", base year" : ", $(s.length) years", ")")
end

const TINY = 1e-10        # TiMBA's NON_ZERO_PARAMETER

"""
    initial_state(input::TimbaInput) -> TimbaState

The state of the base year: the curves at their calibration, the forests and
the trade of the data. The area and stock growth parameters `alpha` and
`gamma` are calibrated on the base-year growth rates, as TiMBA does.
"""
function initial_state(d::TimbaInput)
    key(row) = (row.region, row.code)
    modelled(t) = eachrow(t[t.region .!= REST, :])
    forest = Dict{String,ForestState}()
    for row in eachrow(d.forest)
        gdp = row.gdp_per_capita / 1000
        alpha = row.area_growth / exp(row.area_gdp_exponential * gdp) - row.area_gdp_linear * gdp
        gamma = row.stock_growth / (((row.stock + TINY) / (row.area + TINY))^row.stock_elasticity_area)
        forest[row.region] = ForestState(
            stock = row.stock, area = row.area, gdp_per_capita = row.gdp_per_capita,
            stock0 = row.stock, area0 = row.area,
            stock_elasticity_area = row.stock_elasticity_area,
            area_gdp_linear = row.area_gdp_linear, area_gdp_exponential = row.area_gdp_exponential,
            fuelwood_from_forest = row.fuelwood_from_forest,
            inventory_drain = row.inventory_drain, alpha = alpha, gamma = gamma)
    end
    flows = Dict{Tuple{Int,String,String},Float64}()
    for row in eachrow(d.imports)
        row.quantity > 0 && (flows[(row.code, WORLD, row.region)] = row.quantity)
    end
    for row in eachrow(d.exports)
        row.quantity > 0 && (flows[(row.code, row.region, WORLD)] = row.quantity)
    end
    # the world price of each commodity in the data, which TiMBA reads off the
    # import prices of the first region: the same in every row that has one
    world_price = Dict{Int,Float64}(c => 0.0 for c in d.commodities.code)
    for row in Iterators.flatten((eachrow(d.imports), eachrow(d.exports)))
        world_price[row.code] = max(world_price[row.code], row.price)
    end
    return TimbaState(
        year = d.base_year,
        demand_shift = Dict(key(r) => 1.0 for r in modelled(d.demand)),
        demand_elasticity = Dict(key(r) => r.elasticity for r in modelled(d.demand)),
        demand_gdp_elasticity = Dict(key(r) => r.gdp_elasticity for r in modelled(d.demand)),
        demand_lower = Dict(key(r) => r.lower for r in modelled(d.demand)),
        supply_trend = Dict(key(r) => 1.0 for r in modelled(d.supply)),
        supply_gdp_shift = Dict(key(r) => 1.0 for r in modelled(d.supply)),
        supply_elasticity = Dict(key(r) => r.elasticity for r in modelled(d.supply)),
        supply_upper = Dict(key(r) => r.upper for r in modelled(d.supply)),
        forest = forest,
        cost = Dict(key(r) => r.cost for r in eachrow(d.manufacture)),
        capacity = Dict(key(r) => r.quantity for r in eachrow(d.manufacture)),
        capacity0 = Dict(key(r) => r.quantity for r in eachrow(d.manufacture)),
        coefficient = Dict((r.region, r.input, r.output) => r.coefficient
                           for r in eachrow(d.coefficients)),
        freight = Dict(key(r) => r.freight for r in eachrow(d.imports)),
        import_tax = Dict(key(r) => r.import_tax for r in eachrow(d.imports)),
        export_tax = Dict(key(r) => r.export_tax for r in eachrow(d.exports)),
        import_inertia = Dict(key(r) => r.inertia for r in eachrow(d.imports)),
        export_inertia = Dict(key(r) => r.inertia for r in eachrow(d.exports)),
        flows = flows, world_price = world_price)
end

"""
    supply_shift(state, row, groups) -> Float64

The shifter of the supply curve of the `supply` row `row` of the input: for
what comes out of the forest, the growing stock and the area against the base
year, at the elasticities of the data; for the fibre products, the GDP of the
region; for both, the exogenous trend.
"""
function supply_shift(state::TimbaState, row, groups)
    k = (row.region, row.code)
    shift = state.supply_trend[k]
    if row.code in groups.harvested
        f = get(state.forest, row.region, nothing)
        if f !== nothing && f.stock0 > 0.001 && f.area0 > 0
            shift *= (f.stock / f.stock0)^row.stock_elasticity * (f.area / f.area0)^row.area_elasticity
        end
    elseif row.code in groups.fibre
        shift *= state.supply_gdp_shift[k]
    end
    return shift
end

# TiMBA's exceptions in the ExogChange sheet: a value of 0 (for an elasticity
# or a bound) or of -1 (for a growth rate the model computes itself) means
# "keep what you have".
keep_unless(new, old, exception) = new == exception ? old : new

# the growth over `years` years at the annual rate `rate`, as a factor
compound(rate, years) = (1 + rate)^years

"""
    advance!(state, input, solution; options, groups) -> state

Move `state` from the period just solved, whose `Markets.Results` is
`solution`, to the start of the next one: the forests grow and lose the
harvest just solved, the capacity of the mills moves towards their output
(see [`TimbaOptions`](@ref)'s `capacity_adjustment`), the exogenous drivers
of the next period's block of the ExogChange sheet are applied, and the trade
flows and world prices just solved become those the next period's trade is
held near.

The forest follows TiMBA's equations: the area grows at a rate that depends on
GDP per capita, the stock grows with the area and at a rate that falls with
the stock per hectare, and loses `inventory_drain` times the harvest over the
years of the period, its density growing by at most `max_density_growth`.
"""
function advance!(state::TimbaState, d::TimbaInput, solution::Markets.Results;
                  options::TimbaOptions = TimbaOptions(), groups = product_groups(d))
    t = state.period + 1
    t <= nrow(d.periods) || throw(ArgumentError(
        "the input has $(nrow(d.periods)) periods, and period $(state.period) was the last"))
    L = d.periods.length[t]
    name = Dict(zip(d.commodities.code, d.commodities.name))
    code = Dict(zip(d.commodities.name, d.commodities.code))
    at(df) = df[df.period .== t, :]

    # --- the harvest just solved, and the forest it leaves ------------------
    supplied = Dict((r.region, code[r.product]) => r.quantity for r in eachrow(solution.supply))
    for (r, f) in state.forest
        f.harvest = sum((c == groups.fuelwood ? f.fuelwood_from_forest : 1.0) *
                        get(supplied, (r, c), 0.0) for c in groups.harvested; init = 0.0)
    end
    for row in eachrow(at(d.exog_forest))
        f = get(state.forest, row.region, nothing)
        f === nothing && continue
        grow_forest!(f, row, L, options.max_density_growth)
    end

    # --- demand -------------------------------------------------------------
    for row in eachrow(at(d.exog_demand))
        k = (row.region, row.code)
        haskey(state.demand_shift, k) || continue
        state.demand_elasticity[k] = keep_unless(row.elasticity, state.demand_elasticity[k], 0)
        e = state.demand_gdp_elasticity[k] = keep_unless(row.gdp_elasticity,
                                                         state.demand_gdp_elasticity[k], 0)
        expect = only_or(d.demand, row.region, row.code, :expectations_elasticity)
        state.demand_shift[k] *= compound(row.growth, L) * compound(row.gdp_growth, L)^e *
                                 compound(row.expected_growth, L)^expect
        state.demand_lower[k] *= compound(row.lower_growth, L)
    end

    # --- supply ---------------------------------------------------------------
    before = Dict(k => supply_shift(state, r, groups) for r in eachrow(d.supply)
                  for k in ((r.region, r.code),) if haskey(state.supply_trend, k))
    for row in eachrow(at(d.exog_supply))
        k = (row.region, row.code)
        haskey(state.supply_trend, k) || continue
        state.supply_elasticity[k] = keep_unless(row.elasticity, state.supply_elasticity[k], 0)
        state.supply_trend[k] *= compound(row.growth, L)
        if row.code in groups.fibre
            e = only_or(d.supply, row.region, row.code, :gdp_elasticity)
            state.supply_gdp_shift[k] *= compound(row.gdp_growth, L)^e
        end
    end
    # a ceiling on supply grows at its own rate, or with the supply (-1)
    for row in eachrow(at(d.exog_supply))
        k = (row.region, row.code)
        get(state.supply_upper, k, 0.0) > 0 || continue
        state.supply_upper[k] *= row.upper_growth == -1 ?
            supply_shift(state, supply_row(d, k), groups) / before[k] : compound(row.upper_growth, L)
    end

    # --- manufacturing ------------------------------------------------------
    # Capacity follows output: K_t = K_{t-1} + κ (z_{t-1} - K_{t-1}). With
    # κ = 1, TiMBA's rule, the cost curve of the next period is centred on the
    # output just solved; with κ = 0 on the base-year output for good. A mill
    # that stops keeps a capacity of at least a thousandth of its base-year
    # output, where the cost curve is still defined.
    made = Dict((r.region, code[r.process]) => r.level for r in eachrow(solution.activity)
                if haskey(code, r.process))
    κ = options.capacity_adjustment
    for (k, K) in state.capacity
        z = get(made, k, 0.0)
        state.capacity[k] = max(K + κ * (z - K), 1e-3 * state.capacity0[k])
    end
    for row in eachrow(at(d.exog_manufacture))
        k = (row.region, row.code)
        haskey(state.cost, k) && (state.cost[k] *= compound(row.cost_growth, L))
    end
    for row in eachrow(at(d.exog_coefficients))
        k = (row.region, row.input, row.output)
        haskey(state.coefficient, k) &&
            (state.coefficient[k] = max(0.0, state.coefficient[k] + row.change * L))
    end

    # --- trade --------------------------------------------------------------
    for row in eachrow(at(d.exog_imports))
        k = (row.region, row.code)
        haskey(state.freight, k) || continue
        state.import_inertia[k] = keep_unless(row.inertia, state.import_inertia[k], 0)
        state.freight[k] = max(0.0, state.freight[k] + row.freight_change * L)
        state.import_tax[k] = max(0.0, state.import_tax[k] + row.import_tax_change * L)
    end
    for row in eachrow(at(d.exog_exports))
        k = (row.region, row.code)
        haskey(state.export_tax, k) || continue
        state.export_inertia[k] = keep_unless(row.inertia, state.export_inertia[k], 0)
        state.export_tax[k] = max(0.0, state.export_tax[k] + row.export_tax_change * L)
    end
    empty!(state.flows)
    for row in eachrow(solution.trade)
        state.flows[(code[row.product], row.from, row.to)] = row.quantity
    end
    for row in eachrow(solution.prices)
        row.region == WORLD && !ismissing(row.price) &&
            (state.world_price[code[row.product]] = row.price)
    end

    state.period = t
    state.year = d.periods.year[t]
    state.length = L
    return state
end

# the value of `column` in the row of `table` for region `r` and commodity `c`
function only_or(table, r, c, column; default = 0.0)
    i = findfirst(j -> table.region[j] == r && table.code[j] == c, 1:nrow(table))
    return i === nothing ? default : table[i, column]
end
supply_row(d, (r, c)) = d.supply[findfirst(j -> d.supply.region[j] == r && d.supply.code[j] == c,
                                           1:nrow(d.supply)), :]

"""
    grow_forest!(forest, change, years, max_density_growth)

TiMBA's forest equations (`dynamize_forest`) over a period of `years` years,
with the row `change` of the ExogChange sheet: the GDP per capita grows; the
area grows at the rate `(alpha + linear·gdp)·exp(exponential·gdp)`, gdp in
thousand USD, unless the sheet gives a rate; the stock grows with the area and
at the rate `gamma·(stock/area)^elasticity` without harvest, and loses the
harvest times the inventory drain; the stock per hectare grows by at most
`max_density_growth`.
"""
function grow_forest!(f::ForestState, change, years::Integer, max_density_growth::Real)
    f.stock_elasticity_area = keep_unless(change.stock_elasticity_area, f.stock_elasticity_area, 0)
    f.area_gdp_linear = keep_unless(change.area_gdp_linear, f.area_gdp_linear, 0)
    f.area_gdp_exponential = keep_unless(change.area_gdp_exponential, f.area_gdp_exponential, 0)
    f.fuelwood_from_forest = keep_unless(change.fuelwood_from_forest, f.fuelwood_from_forest, -1)
    f.inventory_drain = keep_unless(change.inventory_drain, f.inventory_drain, -1)

    stock, area = max(f.stock, 0.001), max(f.area, 0.0)
    f.gdp_per_capita *= compound(change.gdp_growth, years)
    gdp = f.gdp_per_capita / 1000
    area_rate = keep_unless(change.area_change,
                            (f.alpha + f.area_gdp_linear * gdp) * exp(f.area_gdp_exponential * gdp), -1)
    area_growth = compound(area_rate, years) - 1
    new_area = area * (1 + area_growth)
    stock_rate = keep_unless(change.stock_change,
                             f.gamma * (stock / area)^f.stock_elasticity_area, -1)
    stock_growth = compound(stock_rate, years) - 1
    adjustment = compound(change.stock_adjustment, years) - 1
    new_stock = stock + (area_growth + stock_growth + adjustment) * stock -
                f.inventory_drain * f.harvest * years / 1000
    limit = stock / area * max_density_growth
    new_stock / new_area > limit && (new_stock = limit * new_area)
    f.stock = max(new_stock, 0.001)
    f.area = max(new_area, 0.001)
    return f
end
