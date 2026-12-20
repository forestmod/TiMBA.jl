# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence
#
# Extract, from the output of a run of the Python TiMBA, the compact reference
# that the comparison page of the documentation sets this package against.
#
#     julia --project=docs docs/reference/extract.jl <TiMBA output/data folder> <timestamp_scenario>
#
# e.g. `.../output/data 20261103T12-01-33_scenario_input`. It writes into
# docs/reference/timba:
#
# * world_totals.csv  the world total of each domain, commodity and period;
# * world_prices.csv  the world price of each commodity and period;
# * forest.csv        the world growing stock and area at the start of each period
#                     (million m³, thousand ha), and the harvest of the years
#                     that led to it (million m³: TiMBA's supply_from_forest);
# * regions.csv       every region's quantities and prices in the base year
#                     and in the last period.

using TiMBA, DataFrames, CSV

folder, run = ARGS
out = joinpath(@__DIR__, "timba"); mkpath(out)
q = read_timba_results(joinpath(folder, "results_D$run.csv"))
CSV.write(joinpath(out, "world_totals.csv"), world_totals(q))
CSV.write(joinpath(out, "world_prices.csv"),
          read_timba_world_prices(joinpath(folder, "world_prices_D$run.csv")))
# the forest file repeats each region once per commodity
f = unique(CSV.read(joinpath(folder, "forest_D$run.csv"), DataFrame), [:RegionCode, :Period])
CSV.write(joinpath(out, "forest.csv"),
          sort!(combine(groupby(f, :Period), :ForStock => sum => :stock, :ForArea => sum => :area,
                        :supply_from_forest => (x -> sum(skipmissing(x); init = 0.0)) => :harvest),
                :Period))
last_period = maximum(q.period)
keep = q[((q.period .== 0) .| (q.period .== last_period)) .& (q.quantity .> 0), :]
CSV.write(joinpath(out, "regions.csv"), select(keep, :period, :region, :code, :domain, :quantity, :price))
println("reference written to $out")
