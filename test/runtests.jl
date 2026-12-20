using Test
using TiMBA
using Markets
using DataFrames
using CSV

include("synthetic.jl")

const DIR = mktempdir()
const BOOK = synthetic_workbook(joinpath(DIR, "small.xlsx"))

solved(res) = res.status in (Markets.MOI.LOCALLY_SOLVED, Markets.MOI.OPTIMAL)
price(res, r, p) = only(res.prices[(res.prices.region .== r) .& (res.prices.product .== p), :price])
pick(df, r, p) = (rows = df[(df.region .== r) .& (df.product .== p), :quantity];
                  isempty(rows) ? 0.0 : only(rows))
flow(res, p, from, to) = (rows = res.trade[(res.trade.product .== p) .& (res.trade.from .== from) .&
                                           (res.trade.to .== to), :quantity];
                          isempty(rows) ? 0.0 : only(rows))

@testset "TiMBA.jl" begin

d = read_input(BOOK)

@testset "Reading a workbook" begin
    @test d.base_year == 2020
    @test d.regions.code == ["a0", "a1", "zy"]
    @test d.commodities.name == last.(COMMODITIES) && d.commodities.code == first.(COMMODITIES)
    @test nrow(d.demand) == 8 && nrow(d.supply) == 8 && nrow(d.forest) == 2
    @test d.demand.elasticity[1] == -0.2 && d.supply.stock_elasticity[1] == 1.1
    @test d.manufacture.cost == [60.0, 200.0, 250.0, 64.0, 265.0]
    @test d.coefficients[(d.coefficients.region .== "a1") .& (d.coefficients.output .== 83),
                         :coefficient] == [2.1]
    # trade with the world market "zz": imports are the rows from it, exports to it
    @test nrow(d.imports) == 7 && nrow(d.exports) == 7
    @test "zy" in d.imports.region && !("zz" in d.imports.region)
    @test d.imports.freight[1] == 15 && d.imports.import_tax[1] == 0.05
    @test d.recycling.upper == [0.8, 0.8]
    # periods, and the exogenous change of each
    @test d.periods == DataFrame(period = [1, 2], length = [1, 5], year = [2021, 2026])
    @test nrow(d.exog_demand) == 16 && Set(d.exog_demand.period) == Set([1, 2])
    @test nrow(d.exog_forest) == 4 && all(d.exog_forest.stock_change .== -1)
    @test nrow(d.exog_imports) == 14 && nrow(d.exog_exports) == 14
    @test d.exog_manufacture.cost_growth[1] == 0.01
    @test repr(d) == "TimbaInput(3 regions, 7 commodities, base year 2020, 2 periods to 2026)"
    @test_throws ArgumentError read_input(joinpath(DIR, "missing.xlsx"))
end

groups = product_groups(d)

@testset "Product groups, found as TiMBA finds them" begin
    @test groups.fuelwood == 80 && groups.other_industrial == 82
    @test groups.raw == [81, 90]
    @test groups.final == [83, 91]
    @test groups.intermediate == [88]
    @test groups.harvested == [80, 81, 82]
    @test groups.fibre == [90]
end

@testset "The base year as a Markets.jl economy" begin
    s = initial_state(d)
    @test s.period == 0 && s.year == 2020 && repr(s) == "TimbaState(period 0, 2020, base year)"
    md = period_economy(d, s; options = TimbaOptions(tariffs = :ad_valorem))
    @test md.regions == ["a0", "a1", "zy", "zz"]
    @test md.products == last.(COMMODITIES)
    @test validate(md) === nothing
    # one process per manufactured product, with each region's coefficients
    # and a cost that rises from the base-year output
    @test sort([p.name for p in md.processes if !TiMBA.is_substitute(p.name)]) ==
          ["ChemPlp", "Newsprint", "Sawnwood"]
    # where a region cannot import what it consumes, a substitute from outside
    # the model stands at the price where TiMBA's linear demand reaches zero
    sub = only(filter(p -> p.name == "substitute for OthIndRound", md.processes))
    @test sub.regions == ["a0", "a1"] && isempty(sub.inputs)
    @test sub.vacost["a0"] ≈ 120 * (1 + 1 / 0.3)
    @test !any(p -> p.name == "substitute for IndRound", md.processes)   # a0 imports it
    @test sort(only(filter(p -> p.name == "substitute for Sawnwood", md.processes)).regions) == ["a0"]
    saw = only(filter(p -> p.name == "Sawnwood", md.processes))
    @test Markets.composite_of(only(saw.inputs), "a0") == 2.0
    @test Markets.composite_of(only(saw.inputs), "a1") == 2.1
    @test saw.vacost["a1"] == CostCurve(cost = 64, activity = 30, elasticity = 0.1, form = :linear)
    pulp = only(filter(p -> p.name == "ChemPlp", md.processes))
    @test pulp.regions == ["a0"]                       # where the data make it
    # the rest of the world buys a fixed quantity, through a free route
    zy = only(filter(c -> c.region == "zy", md.demand))
    @test Markets.vertical(zy) && zy.q0 == 10 && zy.product == "Sawnwood"
    @test md.transport_costs[("Sawnwood", "zz", "zy")] == 0
    # importers pay the freight, and the tax on it and on the world price
    @test md.transport_costs[("IndRound", "zz", "a0")] ≈ 15 * 1.05
    tax = only(filter(t -> t.product == "IndRound", md.taxes))
    @test tax.relative && tax.rate == 0.05 && tax.from == "zz" && tax.to == ["a0"]
    # a route for every flow of the data, and no other: six imports, seven
    # exports, and the rest of the world's
    @test length(md.transport_costs) == 14
    # each flow within its band: hard in the base year
    band = only(filter(l -> l.name == "trade[IndRound,zz,a0]", md.limits))
    @test band.lower ≈ 30 * (1 - 0.006) && band.upper ≈ 30 * (1 + 0.006) && isinf(band.penalty)

    res = solve_market(md)
    @test solved(res)
    # the world market clears, at the world price
    for p in ("IndRound", "Sawnwood")
        exported = sum(flow(res, p, r, "zz") for r in ("a0", "a1"))
        imported = sum(flow(res, p, "zz", r) for r in ("a0", "a1", "zy"))
        @test exported ≈ imported rtol = 1e-6
    end
    @test pick(res.consumption, "zy", "Sawnwood") ≈ 10
    # an importer pays the world price, the freight and the tax on both, and
    # the rent of the band that holds the flow near the data
    wp = price(res, "zz", "IndRound")
    imported = only(res.trade[(res.trade.product .== "IndRound") .& (res.trade.to .== "a0"), :])
    @test price(res, "a0", "IndRound") ≈ (wp + 15) * 1.05 + imported.rent rtol = 1e-4
    # a mill covers its inputs and the cost of its last unit
    for r in ("a0", "a1")
        row = only(res.activity[(res.activity.region .== r) .& (res.activity.process .== "Sawnwood"), :])
        a = r == "a0" ? 2.0 : 2.1
        @test price(res, r, "Sawnwood") ≈ a * price(res, r, "IndRound") + row.vacost rtol = 1e-5
        @test row.vacost ≈ (r == "a0" ? 60 : 64) * (1 + 0.1 * (row.level / (r == "a0" ? 50 : 30) - 1)) rtol = 1e-8
    end
    # trade stays in its band
    @test 30 * 0.994 - 1e-6 <= flow(res, "IndRound", "zz", "a0") <= 30 * 1.006 + 1e-6
    # waste paper cannot be recovered beyond 80% of the newsprint consumed
    for r in ("a0", "a1")
        @test pick(res.supply, r, "WastePaper") <= 0.8 * pick(res.consumption, r, "Newsprint") + 1e-6
    end
    # the forest caps the harvest
    harvest = only(filter(l -> l.name == "harvest[a1]", md.limits))
    @test harvest.upper ≈ 1000 * 900 / 1.2
    @test Dict(q.selection.product => w for (q, w) in harvest.expression.terms)["Fuelwood"] == 0.5
end

@testset "Linear curves, the tangents TiMBA uses" begin
    md = period_economy(d, initial_state(d); options = TimbaOptions(form = :linear))
    @test all(c -> c.form === :linear || Markets.vertical(c), md.demand)
    @test all(p -> all(c -> c.form === :linear, values(p.vacost)), md.processes)
    lin = solve_market(md)
    iso = solve_market(period_economy(d, initial_state(d)))
    @test solved(lin)
    # the trade is held near the data, so the two stay close to the calibration point
    @test price(lin, "zz", "Sawnwood") ≈ price(iso, "zz", "Sawnwood") rtol = 0.05
    # TiMBA's own specific tax, the default: on the freight and on the price
    # the data give
    spec = period_economy(d, initial_state(d))
    @test isempty(spec.taxes)
    @test spec.transport_costs[("IndRound", "zz", "a0")] ≈ 15 + 0.05 * (15 + 100)
end

@testset "The forest grows by TiMBA's equations" begin
    s = initial_state(d)
    f = s.forest["a0"]
    @test f.alpha ≈ 0.001 / exp(-0.0898 * 30) - 0.0014 * 30
    @test f.gamma ≈ 0.02 / ((2000 + 1e-10) / (10000 + 1e-10))^-0.45
    f.harvest = 230.0
    change = only(eachrow(d.exog_forest[(d.exog_forest.period .== 2) .& (d.exog_forest.region .== "a0"), :]))
    stock, area, gdp = f.stock, f.area, f.gdp_per_capita
    TiMBA.grow_forest!(f, change, 5, 1.5)
    g = gdp * 1.02^5 / 1000
    area_growth = (1 + (f.alpha + 0.0014 * g) * exp(-0.0898 * g))^5 - 1
    stock_growth = (1 + f.gamma * (stock / area)^-0.45)^5 - 1
    @test f.gdp_per_capita ≈ gdp * 1.02^5
    @test f.area ≈ area * (1 + area_growth)
    @test f.stock ≈ stock + (area_growth + stock_growth) * stock - 1.2 * 230 * 5 / 1000
    # the density may grow by half at most in a period
    dense = TiMBA.ForestState(stock = 100, area = 10, gdp_per_capita = 1000, stock0 = 100,
                              area0 = 10, stock_elasticity_area = 0, area_gdp_linear = 0,
                              area_gdp_exponential = 0, fuelwood_from_forest = 1,
                              inventory_drain = 1, alpha = 0, gamma = 0.5)
    TiMBA.grow_forest!(dense, change, 5, 1.5)
    @test dense.stock / dense.area ≈ 1.5 * 10
end

@testset "A projection" begin
    r = run_timba(d; keep = true)
    @test repr(r) == "TimbaResults(3 periods, 2020–2026, isoelastic curves)"
    @test r.solves.period == [0, 1, 2] && r.solves.year == [2020, 2021, 2026]
    @test all(solved, r.solutions)
    @test Set(r.quantities.domain) == Set(["demand", "supply", "manufacture", "import", "export"])
    @test !("zz" in r.quantities.region)
    @test nrow(r.world_prices) == 3 * 6          # every traded product, every period
    # the rest of the world trades what it did in the base year, every period
    zy = r.quantities[(r.quantities.region .== "zy"), :]
    @test all(zy.domain .== "import") && all(zy.quantity .≈ 10)

    # demand curves keep their calibration and move by the drivers alone: in
    # period 2, the curve of the base year times (GDP_2 / GDP_0)^e
    s = initial_state(d)
    m1 = period_economy(d, s)
    advance!(s, d, r.solutions[1])
    advance!(s, d, r.solutions[2])
    @test s.period == 2 && s.year == 2026 && s.length == 5
    m2 = period_economy(d, s)
    curve(m, r, p) = only(filter(c -> c.region == r && c.product == p, m.demand))
    @test curve(m2, "a1", "Newsprint").shift ≈ (1.05 * 1.05^5)^0.8
    @test curve(m2, "a1", "Newsprint").p0 == curve(m1, "a1", "Newsprint").p0 == 620
    @test curve(m2, "a1", "Newsprint").q0 == 9
    # the supply of roundwood follows the stock, that of waste paper the economy
    supply(m, r, p) = only(filter(c -> c.region == r && c.product == p, m.supply))
    f = s.forest["a1"]
    @test supply(m2, "a1", "IndRound").shift ≈ (f.stock / f.stock0)^1.1
    @test supply(m2, "a1", "WastePaper").shift ≈ (1.03 * 1.03^5)^0.2
    # the manufacturing cost grows, the sawmill coefficients fall, at the rates given
    saw = only(filter(p -> p.name == "Sawnwood", m2.processes))
    @test saw.vacost["a0"].cost ≈ 60 * 1.01^6
    # the cost curve is centred on the capacity, which with the default
    # capacity_adjustment = 1 is the output of the period just solved
    level(res, r, p) = only(res.activity[(res.activity.region .== r) .&
                                         (res.activity.process .== p), :level])
    @test saw.vacost["a0"].activity ≈ level(r.solutions[2], "a0", "Sawnwood")
    @test m1.processes[findfirst(p -> p.name == "Sawnwood", m1.processes)].vacost["a0"].activity == 50
    # with capacity_adjustment = 0 it stays at the base-year output, and in
    # between it moves part of the way
    for κ in (0.0, 0.5)
        sκ = initial_state(d)
        advance!(sκ, d, r.solutions[1]; options = TimbaOptions(capacity_adjustment = κ))
        @test sκ.capacity[("a0", 83)] ≈ 50 + κ * (level(r.solutions[1], "a0", "Sawnwood") - 50)
    end
    @test Markets.composite_of(only(saw.inputs), "a0") ≈ 2.0 - 0.01 * 6
    # the flows of the period before set the bands, now soft at twice the world price
    q1 = flow(r.solutions[2], "IndRound", "zz", "a0")
    band = only(filter(l -> l.name == "trade[IndRound,zz,a0]", m2.limits))
    @test band.upper ≈ q1 * (1 + 0.05 + 0.005)^5
    @test band.lower ≈ q1 * (1 - 0.05 - 0.005)^5
    @test band.penalty ≈ 2 * price(r.solutions[2], "zz", "IndRound")
    # the forest table holds each period's stock and harvest
    @test nrow(r.forest) == 6
    h = r.forest[(r.forest.period .== 0) .& (r.forest.region .== "a1"), :harvest]
    res0 = r.solutions[1]
    @test only(h) ≈ 0.5 * pick(res0.supply, "a1", "Fuelwood") + pick(res0.supply, "a1", "IndRound") +
                    pick(res0.supply, "a1", "OthIndRound")
    # the projection is the same with the options given as a struct, and
    # whether each period starts from the one before or not
    again = run_timba(d; periods = 1, options = TimbaOptions(warm_start = false))
    @test again.world_prices.price ≈ r.world_prices[r.world_prices.period .<= 1, :price] rtol = 1e-6
    # an isoelastic manufacturing cost, as an option
    iso = period_economy(d, initial_state(d); options = TimbaOptions(cost_form = :isoelastic))
    @test only(filter(p -> p.name == "Sawnwood", iso.processes)).vacost["a0"].form === :isoelastic
end

@testset "Options and what they refuse" begin
    @test TimbaOptions().form === :isoelastic && TimbaOptions().cost_form === :linear
    @test TimbaOptions().tariffs === :specific && TimbaOptions().substitutes
    @test TimbaOptions().harvest_horizon === :period && TimbaOptions().new_imports
    @test_throws ArgumentError TimbaOptions(harvest_horizon = :decade)
    @test TimbaOptions().demand_cap == 1.25 && TimbaOptions().warm_start
    @test_throws ArgumentError TimbaOptions(form = :cubic)
    @test_throws ArgumentError TimbaOptions(cost_form = :cubic)
    @test TimbaOptions().capacity_adjustment == 1
    @test_throws ArgumentError TimbaOptions(capacity_adjustment = 1.5)
    @test_throws ArgumentError TimbaOptions(tariffs = :none)
    @test_throws ArgumentError TimbaOptions(demand_cap = 0)
    @test_throws ArgumentError TimbaOptions(trade_penalty = -1)
    @test_throws ArgumentError run_timba(d; periods = 3)
    @test_throws ArgumentError run_timba(d; options = TimbaOptions(), form = :linear)
    # no ceiling on demand, hard trade bands
    md = period_economy(d, initial_state(d); options = TimbaOptions(demand_cap = Inf))
    @test !any(l -> startswith(l.name, "demand cap"), md.limits)
    @test !any(l -> startswith(l.name, "harvest"),
               period_economy(d, initial_state(d); options = TimbaOptions(max_harvest = false)).limits)
    @test !any(l -> startswith(l.name, "recovery"),
               period_economy(d, initial_state(d); options = TimbaOptions(recovery = false)).limits)
end

@testset "Comparing with the output of the Python model" begin
    path = joinpath(DIR, "results_D_test.csv")
    CSV.write(path, DataFrame(RegionCode = ["a0", "a0", "a1", "zy"], CommodityCode = [83.0, 83.0, 83.0, 83.0],
                              domain = ["Demand", "TransportationExport", "Demand", "TransportationImport"],
                              price = [250.0, 252.0, 262.0, 0.0], quantity = [40.0, 10.0, 1e-10, 10.0],
                              Period = [0, 0, 0, 0], year = [2020, 2020, 2020, 2020]))
    t = read_timba_results(path)
    @test t.domain == ["demand", "export", "demand", "import"]
    @test t.quantity == [40.0, 10.0, 0.0, 10.0]       # TiMBA's zeros are 1e-10
    wp = joinpath(DIR, "world_prices_D_test.csv")
    CSV.write(wp, DataFrame(CommodityCode = [83.0], Period = [0], WorldPrice = [251.5]))
    @test read_timba_world_prices(wp) == DataFrame(period = [0], code = [83], price = [251.5])
    ours = DataFrame(period = [0, 0, 0], region = ["a0", "a1", "a0"], code = [83, 83, 83],
                     domain = ["demand", "demand", "export"], quantity = [44.0, 2.0, 10.0])
    c = comparison(ours, t)
    @test nrow(c) == 4
    row(r, dom) = only(c[(c.region .== r) .& (c.domain .== dom), :])
    @test row("a0", "demand").difference ≈ 0.1
    @test ismissing(row("a1", "demand").difference)     # TiMBA has none
    @test row("zy", "import").ours == 0
    w = world_totals(t)
    @test w[w.domain .== "demand", :quantity] == [40.0]
end

# The default scenario is downloaded from the data repository of TiMBA; set
# TIMBA_TEST_DEFAULT=false to skip it where there is no network.
if get(ENV, "TIMBA_TEST_DEFAULT", "true") == "true"
    @testset "The default scenario: the base year of TiMBA" begin
        input = default_input()
        @test nrow(input.regions) == 181 && nrow(input.commodities) == 16
        @test nrow(input.periods) == 10 && last(input.periods.year) == 2050
        @test product_groups(input).harvested == [78, 80, 81, 82]
        r = run_timba(input; periods = 0)
        @test only(r.solves.status) in ("LOCALLY_SOLVED", "OPTIMAL")
        # trade is held at the data in the base year, and the world prices the
        # model finds are those of the data, as in TiMBA
        data = initial_state(input).world_price
        for row in eachrow(r.world_prices)
            @test row.price ≈ data[row.code] rtol = 1e-3
        end
    end
end

end
