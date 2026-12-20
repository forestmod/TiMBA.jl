# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence

"""
$(TYPEDEF)

How a projection is run: the choices TiMBA leaves open, and those where this
port departs from it. The defaults are this port's; [`TimbaOptions`](@ref)`(form
= :linear, harvest_horizon = :year, new_imports = false)` is the closest to the
Python model.

# Fields
$(TYPEDFIELDS)
"""
Base.@kwdef struct TimbaOptions
    """
    Shape of the demand and supply curves: `:isoelastic` (the default), with
    the elasticity of the data at every price, or `:linear`, the tangent line
    at the calibration point, as TiMBA linearises them
    """
    form::Symbol = :isoelastic
    """
    Shape of the manufacturing-cost curves: `:linear` (the default), TiMBA's
    straight line, whose positive cost at zero output lets a mill stop, or
    `:isoelastic`, which makes the first unit free and keeps every mill
    running at some level (and is hard on the solver where one should stop)
    """
    cost_form::Symbol = :linear
    """
    How far the capacity of a mill — the output from which its unit cost
    rises — moves towards the output of the period just solved, between 0 and
    1: ``K_t = K_{t-1} + κ (z_{t-1} - K_{t-1})``. 1 (the default) is TiMBA's
    rule, which centres each period's cost curve on the previous output: costs
    rise with output in the short run, but an industry that grows builds the
    capacity for it within a period (constant returns in the long run). 0
    keeps every curve on the base-year output, so that an industry that grows
    pays a rising unit cost for good; values in between let capacity follow
    output with a lag
    """
    capacity_adjustment::Float64 = 1.0
    """
    How the ad valorem import taxes are charged: `:specific` (the default), as
    a fixed amount per unit computed from the world price of the period before
    (in the base year, from the prices of the data), as TiMBA does; or
    `:ad_valorem`, on the world price of the period being solved, which
    Markets.jl finds by solving each period several times — slower, and less
    sure to converge where markets are extreme
    """
    tariffs::Symbol = :specific
    """
    Consumption may not exceed this multiple of the reference quantity of its
    demand curve (TiMBA's 1.25); `Inf` for no ceiling
    """
    demand_cap::Float64 = 1.25
    """
    Added to the trade inertia of each flow to give the band it may move in
    per year (TiMBA's `TRADE_INERTIA_DEVIATION`, 0.005)
    """
    trade_deviation::Float64 = 0.005
    """
    After the base year the trade bands are soft: a flow may leave its band at
    a cost per unit of this multiple of the world price of the period before
    (TiMBA charges the deviation twice over, hence 2). `Inf` keeps them hard
    """
    trade_penalty::Float64 = 2.0
    """
    Whether the forest stock caps the harvest (TiMBA's maximum harvest
    constraint)
    """
    max_harvest::Bool = true
    """
    Over what the stock caps the harvest: `:period` (the default), the annual
    harvest times the years until the next period, which is what the stock
    will lose before it is counted again; or `:year`, the annual harvest
    alone, as TiMBA caps it, which lets a five-year period cut more than the
    whole stock
    """
    harvest_horizon::Symbol = :period
    """
    After the base year, whether a region may import a traded product it
    consumes or uses even where it did not import it in the base year, at the
    penalty a flow pays outside its band (twice the world price per unit): a
    soft band of width zero. TiMBA keeps such flows closed for good, so that a
    region whose own supply collapses has no way out but a price rising
    without bound along a constant-elasticity demand curve
    """
    new_imports::Bool = true
    """
    Whether a constant-elasticity demand has a substitute from outside the
    model, available without limit at the price where TiMBA's linear demand
    would fall to zero, ``p_0 (1 + 1/\\eta)``, in each region that cannot
    import the product. Without one, a region whose own supply of a product it
    cannot import collapses — other industrial roundwood where the forest is
    cut out — faces a price rising without bound. Ignored with `form = :linear`,
    whose demand reaches zero at that price by itself
    """
    substitutes::Bool = true
    """
    Whether the supply of a recovered product (waste paper) is capped by the
    largest share of the consumption of the products it is recovered from
    that the data allow, in the same period
    """
    recovery::Bool = true
    """
    The forest density (stock per area) may grow by at most this factor in one
    period (TiMBA's `max_density_growth`)
    """
    max_density_growth::Float64 = 1.5
    "Options for the solver, passed to `Markets.solve_market` as `solver_options`"
    solver_options::Any = (;)
    "Whether to silence the solver"
    silent::Bool = true
    """
    Whether each period's solve starts from the solution of the period before,
    which changes how fast it is found, not what is found
    """
    warm_start::Bool = true
    """
    What to do when a period fails to solve: `"error"` (the default) throws,
    `"warn"` warns and goes on, as `Markets.solve_market` takes it
    """
    on_failure::String = "error"

    function TimbaOptions(form, cost_form, capacity_adjustment, tariffs, demand_cap,
                          trade_deviation, trade_penalty,
                          max_harvest, harvest_horizon, new_imports, substitutes, recovery,
                          max_density_growth, solver_options, silent, warm_start, on_failure)
        form = Symbol(form); cost_form = Symbol(cost_form); tariffs = Symbol(tariffs)
        form in (:isoelastic, :linear) || throw(ArgumentError(
            "form is :isoelastic or :linear, got $(repr(form))"))
        cost_form in (:isoelastic, :linear) || throw(ArgumentError(
            "cost_form is :isoelastic or :linear, got $(repr(cost_form))"))
        tariffs in (:ad_valorem, :specific) || throw(ArgumentError(
            "tariffs is :ad_valorem or :specific, got $(repr(tariffs))"))
        0 <= capacity_adjustment <= 1 || throw(ArgumentError(
            "capacity_adjustment must be between 0 and 1, got $capacity_adjustment"))
        demand_cap > 0 || throw(ArgumentError("demand_cap must be positive, got $demand_cap"))
        trade_deviation >= 0 || throw(ArgumentError(
            "trade_deviation must not be negative, got $trade_deviation"))
        trade_penalty > 0 || throw(ArgumentError(
            "trade_penalty must be positive (Inf for hard bands), got $trade_penalty"))
        harvest_horizon = Symbol(harvest_horizon)
        harvest_horizon in (:period, :year) || throw(ArgumentError(
            "harvest_horizon is :period or :year, got $(repr(harvest_horizon))"))
        max_density_growth > 0 || throw(ArgumentError(
            "max_density_growth must be positive, got $max_density_growth"))
        new(form, cost_form, capacity_adjustment, tariffs, demand_cap, trade_deviation,
            trade_penalty, max_harvest,
            harvest_horizon, new_imports, substitutes, recovery, max_density_growth,
            solver_options, silent, warm_start, string(on_failure))
    end
end
