# # Comparison with TiMBA
#
# This page runs this package on TiMBA's default scenario and sets its results
# beside those of the Python model on the same input, first in the base year,
# where the two solve the same problem, then over the projection to 2050,
# where they differ by design.
#
# The reference is a run of TiMBA 1.4.2 (pytimba, with its default settings:
# shadow prices, commodity-specific material balances, dynamics on) on the
# workbook `scenario_input.xlsx` of its data repository at commit `e8bf019`,
# the one [`default_input`](@ref) downloads. Its output is too large to ship;
# `docs/reference/extract.jl` reduced it to the files read here: world totals
# and world prices by period, the world forest, and every region's quantities
# and prices in 2020 and 2050.

using TiMBA, DataFrames, CSV, Printf, Statistics

reference = joinpath(pkgdir(TiMBA), "docs", "reference", "timba")
timba_totals = CSV.read(joinpath(reference, "world_totals.csv"), DataFrame)
timba_prices = CSV.read(joinpath(reference, "world_prices.csv"), DataFrame)
timba_forest = CSV.read(joinpath(reference, "forest.csv"), DataFrame)
timba_regions = CSV.read(joinpath(reference, "regions.csv"), DataFrame)
input = default_input()

# ## The base year
#
# In the base year the trade of every region is held within 0.6% of the data,
# and nothing has moved yet. With TiMBA's straight-line curves the two models
# then maximise the same objective under the same constraints, and should find
# the same equilibrium; TiMBA's solver, OSQP, works to a relative accuracy of
# 2.5·10⁻⁴, Ipopt to that of the data.

base = run_timba(input; periods = 0, form = :linear, cost_form = :linear)
@printf("objective: TiMBA.jl %.6e, TiMBA %.6e (from its log)\n", only(base.solves.objective), 2.359562804878132e9)

# The quantities, region by region and world-wide:

function agreement(ours, theirs)
    c = comparison(ours, theirs)
    combine(groupby(c, :domain),
            [:ours, :theirs] => ((o, t) -> sum(o) / sum(t)) => :world_ratio,
            :difference => (x -> mean(abs.(skipmissing(x)) .< 0.01)) => :rows_within_1pc,
            [:ours, :theirs] => ((o, t) -> sum(abs.(o .- t)) / sum(t)) => :mean_abs_gap)
end
agreement(base.quantities, timba_regions[timba_regions.period .== 0, :])

# Every quantity reported by one model and not the other is a remnant of
# OSQP's tolerance — flows of a few cubic metres where the equilibrium has
# none — and the gaps elsewhere stay within the ±0.6% band of trade. The world
# prices, the duals of the world market, agree to the same precision:

wp = comparison(base.world_prices, timba_prices[timba_prices.period .== 0, :];
                on = [:period, :code], value = :price)
select(wp, :code, :ours, :theirs, :difference)

# TiMBA reports, for 143 demand curves, not the shadow price but a price
# computed from the curve, where the shadow price differed by more than half
# from the price of the data; this package reports the shadow prices. Hence the
# few regional prices that differ:

ours_p = rename(base.prices[base.prices.period .== 0, [:region, :code, :price]], :price => :ours)
theirs_p = rename(timba_regions[(timba_regions.period .== 0) .& (timba_regions.domain .== "demand"),
                                [:region, :code, :price]], :price => :theirs)
gap = abs.(innerjoin(ours_p, theirs_p; on = [:region, :code]) |> d -> d.ours ./ d.theirs .- 1)
@printf("%d demand prices: %.1f%% within 1%%, %.1f%% within 10%%\n", length(gap),
        100mean(gap .< 0.01), 100mean(gap .< 0.1))

# ## The projection to 2050
#
# From the first period on, the two formulations part. Two projections of
# this package run here:
#
# * its own, `TimbaOptions()`: constant-elasticity demand and supply curves,
#   held at their base-year calibration and shifted by the drivers;
# * a linear variant with TiMBA's straight-line curves, its year-by-year
#   harvest cap, and no flows that TiMBA keeps closed. Its lines are drawn
#   once, at the base year, rather than re-drawn each period as TiMBA does, so
#   it is not TiMBA's model; it shows what the constant elasticity adds.
#
# Both centre the manufacturing cost on a capacity that follows output, as
# TiMBA does. Each takes a minute or two.

port = run_timba(input)
port.solves[:, [:year, :status, :iterations, :solve_time]]

#-
linear = run_timba(input; form = :linear, harvest_horizon = :year, new_imports = false)
linear.solves[:, [:year, :status, :iterations, :solve_time]]

# The extreme markets of the last periods — forests cut out in some countries,
# growing far beyond any demand in others — keep the constant-elasticity
# projection from its full tolerance in 2045 and 2050, which are solved to
# Ipopt's acceptable one (see `TiMBA.solve_period`).
#
# World consumption of each final product, and the supply of each raw
# material, against TiMBA's, in 2030 and in 2050:

names = Dict(zip(input.commodities.code, input.commodities.name))
function by_product(res, period)
    c = comparison(world_totals(res.quantities), timba_totals; on = [:period, :code, :domain])
    c = c[(c.period .== period) .& in.(c.domain, Ref(("demand", "supply"))), :]
    DataFrame(commodity = [names[x] for x in c.code], domain = c.domain,
              ratio = round.(c.ours ./ c.theirs, digits = 3))
end
side = outerjoin(rename(by_product(port, 6), :ratio => :port_2030),
                 rename(by_product(port, 10), :ratio => :port_2050),
                 rename(by_product(linear, 10), :ratio => :linear_2050);
                 on = [:commodity, :domain])

# The port stays within 2% of TiMBA's world consumption of every final
# product; the straight lines held at their calibration do not, and fall furthest behind where
# prices move most, as printing and writing paper does (its world price nearly
# doubles by 2050 in both models). The reason is the one that sets the two
# formulations apart. TiMBA draws each period a new tangent line through the
# price and quantity just solved, with the slope the elasticity gives there: a
# string of tangents that, step by step, follows the constant-elasticity curve
# through the base-year data. A single tangent held at the base year does not —
# far from its calibration point it is a different curve. The port computes in
# one step what TiMBA approaches by steps, without the path dependence.
#
# The world prices, ours over TiMBA's, in 2030, 2040 and 2050:

function price_ratios(res)
    c = comparison(res.world_prices, timba_prices; on = [:period, :code], value = :price)
    c = c[in.(c.period, Ref((6, 8, 10))), :]
    unstack(transform(c, :code => ByRow(x -> names[x]) => :commodity,
                      :difference => ByRow(x -> round(1 + x, digits = 2)) => :ratio),
            :commodity, :period, :ratio)
end
price_ratios(port)

# Most stay close. Fuelwood does not, in either formulation: its world market
# is thin — a few thousand of the two million thousand m³ burnt — and its
# price is set by the countries whose forests run out. TiMBA's own fuelwood
# price rises elevenfold by 2050; this port's rises earlier, and ends about
# four times higher,
# because it caps the harvest by what the stock can bear until it is counted
# again (`harvest_horizon = :period`) rather than year by year, which in 2025,
# before the first five-year period, holds the harvest of the most depleted
# forests back. The pulp and fibre markets that move most are as thin.
#
# The forest itself follows TiMBA's equations, and the world growing stock
# stays with TiMBA's to within a fraction of a per cent:

stock = combine(groupby(port.forest, :period), :stock => sum => :stock)
round.(stock.stock ./ timba_forest.stock, digits = 4)

# ## What the port leaves out, and what it adds
#
# Where the exogenous change of the coefficients leaves a mill without a
# source for one of its inputs, or a product without a use, the port leaves
# them out of the period rather than hold them at zero by a balance the solver
# cannot price (`TiMBA.network`); TiMBA keeps them, and returns small
# violations of its balances in their place:

combine(groupby(port.left_out, [:year, :what]), nrow => :count)

# And where a region's own supply of a product it cannot import collapses,
# consumers turn to a substitute from outside the model, at the price where
# TiMBA's linear demand would fall to zero. It is reported apart from wood:

subs = port.quantities[port.quantities.domain .== "substitute", :]
combine(groupby(subs, [:year, :commodity]), nrow => :regions, :quantity => sum => :quantity)
