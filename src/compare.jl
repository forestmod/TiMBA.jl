# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence
#
# Reading what the Python model writes, to set it beside a projection of this
# package.

const DOMAINS = Dict("Demand" => "demand", "Supply" => "supply",
                     "ManufactureCost" => "manufacture",
                     "TransportationImport" => "import", "TransportationExport" => "export")

"""
    read_timba_results(path) -> DataFrame

Read the results file of the Python TiMBA (`results_D<time>_<scenario>.csv`
in its `output/data` folder) into the long format of
[`TimbaResults`](@ref)`.quantities`, with the price TiMBA reports beside each
quantity: `period`, `year`, `region`, `code`, `domain`, `quantity`, `price`.

TiMBA writes the quantities it holds at zero as 1e-10; they are read as 0.
"""
function read_timba_results(path::AbstractString)
    t = CSV.read(path, DataFrame; types = Dict(:RegionCode => String))
    q = Float64.(t.quantity)
    q[q .< 1e-6] .= 0.0
    return DataFrame(period = Int.(t.Period), year = Int.(t.year), region = String.(t.RegionCode),
                     code = Int.(t.CommodityCode), domain = [DOMAINS[x] for x in t.domain],
                     quantity = q, price = Float64.(t.price))
end

"""
    read_timba_world_prices(path) -> DataFrame

Read the world prices file of the Python TiMBA
(`world_prices_D<time>_<scenario>.csv`): `period`, `code`, `price`.
"""
function read_timba_world_prices(path::AbstractString)
    t = CSV.read(path, DataFrame)
    return DataFrame(period = Int.(t.Period), code = Int.(t.CommodityCode),
                     price = Float64.(t.WorldPrice))
end

"""
    world_totals(quantities::DataFrame) -> DataFrame

The world total of each domain, commodity and period of a long table of
quantities, such as [`TimbaResults`](@ref)`.quantities` or what
[`read_timba_results`](@ref) returns: `period`, `code`, `domain`, `quantity`.
"""
world_totals(q::AbstractDataFrame) =
    sort!(combine(groupby(q, [:period, :code, :domain]), :quantity => sum => :quantity),
          [:period, :domain, :code])

"""
    comparison(ours, theirs; on = [:period, :region, :code, :domain], value = :quantity) -> DataFrame

The two long tables `ours` and `theirs` side by side, joined `on` the given
columns: `ours` and `theirs` hold their `value` column, 0 where one has no
row, and `difference` is their relative difference, `ours / theirs - 1`,
`missing` where `theirs` is 0. Rows where both are 0 are left out.

```julia
timba = read_timba_results("results_D20261103T12-01-33_scenario_input.csv")
comparison(world_totals(res.quantities), world_totals(timba); on = [:period, :code, :domain])
```
"""
function comparison(ours::AbstractDataFrame, theirs::AbstractDataFrame;
                    on = [:period, :region, :code, :domain], value::Symbol = :quantity)
    a = rename(select(ours, on..., value), value => :ours)
    b = rename(select(theirs, on..., value), value => :theirs)
    j = outerjoin(a, b; on = on)
    j.ours = coalesce.(j.ours, 0.0)
    j.theirs = coalesce.(j.theirs, 0.0)
    j = j[(j.ours .!= 0) .| (j.theirs .!= 0), :]
    j.difference = [iszero(t) ? missing : o / t - 1 for (o, t) in zip(j.ours, j.theirs)]
    return sort!(j, on)
end
