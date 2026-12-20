# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence
#
# Reading the input workbook of TiMBA. The layout follows the Python model's
# own reader (TiMBA.data_management.DataManager): each sheet opens with a
# description block closed by a row of "=", the data rows follow, and sheets
# that hold several tables (Manufacture, Transportation, ExogChange) tell
# them apart by a mask in one column. Columns are numbered here as in the
# spreadsheet, from 1; the Python reader's "Unnamed: k" is column k + 1.

"""
$(TYPEDEF)

The content of a TiMBA input workbook, as read by [`read_input`](@ref): one
`DataFrame` per table, with the zero-filled, typed columns the model uses.
Quantities are in thousand m³ (or thousand tonnes), prices and costs in USD
per unit, forest stocks in million m³ and forest areas in thousand ha, as in
TiMBA.

The region `"zy"` (the rest of the world) appears in the tables as it does in
the workbook. Its rows in `demand` and `supply` are placeholders, and what
matters of it is its trade, which is held at the base year.

# Fields
$(TYPEDFIELDS)
"""
Base.@kwdef struct TimbaInput
    "Where the workbook was read from"
    source::String = ""
    "Base year of the projection"
    base_year::Int
    "Regions: `code`, `name`. The last is the rest of the world, `\"zy\"`"
    regions::DataFrame
    "Commodities: `code` (TiMBA's number), `name` (the product name used in the model)"
    commodities::DataFrame
    """
    Final demand: `region`, `code`, `price`, `quantity`, `elasticity` (negative,
    as in TiMBA), `gdp_elasticity`, `expectations_elasticity`, `lower`
    """
    demand::DataFrame
    """
    Primary supply: `region`, `code`, `price`, `quantity`, `elasticity`,
    `gdp_elasticity`, `stock_elasticity`, `area_elasticity`, `lower`, `upper`
    """
    supply::DataFrame
    """
    Forest resource by region: `region`, `gdp_per_capita` (USD), `stock`
    (million m³), `stock_growth` (annual rate without harvest),
    `stock_elasticity_area`, `area` (thousand ha), `area_growth`,
    `area_gdp_linear`, `area_gdp_exponential`, `fuelwood_from_forest`,
    `inventory_drain`, `max_inventory_drain`
    """
    forest::DataFrame
    """
    Manufacturing, one row per region and output: `region`, `code`, `cost`
    (net manufacturing cost), `quantity`, `elasticity` (of the cost with
    respect to the output)
    """
    manufacture::DataFrame
    "Input-output coefficients: `region`, `input`, `output` (codes), `coefficient`"
    coefficients::DataFrame
    """
    Recovery of used products, e.g. waste paper: `region`, `recovered`,
    `used` (codes), `fraction`, `lower`, `upper` (the largest share of the
    consumption of `used` that can be recovered)
    """
    recycling::DataFrame
    """
    Imports from the world market: `region`, `code`, `freight`, `import_tax`
    (ad valorem), `export_tax`, `quantity`, `inertia`, `price`
    """
    imports::DataFrame
    "Exports to the world market, with the columns of `imports`"
    exports::DataFrame
    "Projection periods: `period`, `length` (years), `year` (at the end of the period)"
    periods::DataFrame
    """
    Exogenous change of demand, by `period`: `region`, `code`, `elasticity`,
    `growth` (trend), `gdp_growth`, `expected_growth`, `lower_growth`,
    `gdp_elasticity`
    """
    exog_demand::DataFrame
    """
    Exogenous change of supply, by `period`: `region`, `code`, `elasticity`,
    `growth`, `gdp_growth`, `upper_growth`
    """
    exog_supply::DataFrame
    """
    Exogenous change of the forest, by `period`: `region`, `stock_change`,
    `area_change`, `gdp_growth`, `stock_adjustment`, `stock_elasticity_area`,
    `area_gdp_linear`, `area_gdp_exponential`, `fuelwood_from_forest`,
    `inventory_drain`, `max_inventory_drain`
    """
    exog_forest::DataFrame
    "Exogenous change of manufacturing costs, by `period`: `region`, `code`, `cost_growth`"
    exog_manufacture::DataFrame
    """
    Exogenous change of the input-output coefficients, by `period`: `region`,
    `input`, `output`, `change` (per year, added to the coefficient)
    """
    exog_coefficients::DataFrame
    """
    Exogenous change of imports, by `period`: `region`, `code`,
    `freight_change`, `import_tax_change`, `inertia`
    """
    exog_imports::DataFrame
    "Exogenous change of exports, by `period`: `region`, `code`, `export_tax_change`, `inertia`"
    exog_exports::DataFrame
end

function Base.show(io::IO, d::TimbaInput)
    print(io, "TimbaInput(", nrow(d.regions), " regions, ", nrow(d.commodities),
          " commodities, base year ", d.base_year, ", ", nrow(d.periods), " periods to ",
          isempty(d.periods) ? d.base_year : last(d.periods.year), ")")
end

# --- cells ---------------------------------------------------------------------

blank(x) = ismissing(x) || (x isa AbstractString && isempty(strip(x)))
"A number, with an empty cell read as 0, as TiMBA fills its missing values."
num(x) = blank(x) ? 0.0 : x isa Real ? Float64(x) : parse(Float64, strip(string(x)))
"A code: a region code such as `\"a0\"`, or the text of a commodity number."
code(x) = x isa Real && isinteger(x) ? string(Int(x)) : String(strip(string(x)))
"A commodity number."
cnum(x) = Int(num(x))

"""
The data rows of a sheet: those after its last row whose first cell is `"="`,
with the rows that are entirely empty left out.
"""
function body(m::AbstractMatrix)
    marks = findall(i -> isequal(m[i, 1], "="), axes(m, 1))
    first_row = isempty(marks) ? 2 : last(marks) + 1
    rows = [i for i in first_row:size(m, 1) if !all(blank, @view m[i, :])]
    return m[rows, :]
end

"Column `j` of `m`, or empty cells where the sheet is narrower than that."
col(m, j) = j <= size(m, 2) ? m[:, j] : fill(missing, size(m, 1))

"""
A table from the matrix `m`: `columns` maps each name to a spreadsheet column
and a reader (`num`, `code` or `cnum`).
"""
table(m, columns) = DataFrame([name => reader.(col(m, j)) for (name, (j, reader)) in columns])

# --- the workbook ----------------------------------------------------------------

const PERIOD_PATTERN = r"PERIOD(\d+)x(\d+)"

"""
    read_input(path) -> TimbaInput

Read a TiMBA input workbook (`scenario_input.xlsx` and the like), the same
file the Python model reads. [`default_input`](@ref) returns the default
scenario, downloaded on first use.

Only what the model uses is read. The sheets CrossPrice, Capacity1,
Capacity2, RecyclingD, ExchRate and ExogChange2 are ignored, as TiMBA ignores
them.
"""
function read_input(path::AbstractString)
    isfile(path) || throw(ArgumentError("no TiMBA input workbook at $path"))
    xf = XLSX.readxlsx(path)
    sheet(name) = XLSX.getdata(xf[name])

    # --- regions, commodities and the base year -----------------------------
    spec = sheet("Specification")
    rows = 2:size(spec, 1)
    regions = DataFrame(code = String[], name = String[])
    commodities = DataFrame(code = Int[], name = String[])
    base_year = nothing
    for i in rows
        blank(spec[i, 1]) || push!(regions, (code(spec[i, 1]), String(strip(string(spec[i, 2])))))
        blank(spec[i, 3]) || push!(commodities, (cnum(spec[i, 3]), String(strip(string(spec[i, 4])))))
        isequal(spec[i, 5], "Base Year") && (base_year = Int(num(spec[i, 6])))
    end
    base_year === nothing && throw(ArgumentError(
        "the Specification sheet of $path names no Base Year"))
    # TiMBA adds the rest of the world to the regions it reads
    "zy" in regions.code || push!(regions, ("zy", "Rest of World"))
    allunique(commodities.name) || throw(ArgumentError(
        "the commodity names of $path are not unique, and they name the products"))

    # --- demand, supply, forest ---------------------------------------------
    demand = table(body(sheet("Demand")), [
        :region => (1, code), :code => (2, cnum), :price => (3, num), :quantity => (4, num),
        :elasticity => (5, num), :gdp_elasticity => (6, num),
        :expectations_elasticity => (7, num), :lower => (13, num)])
    supply = table(body(sheet("Supply")), [
        :region => (1, code), :code => (2, cnum), :price => (3, num), :quantity => (4, num),
        :elasticity => (5, num), :gdp_elasticity => (6, num), :stock_elasticity => (7, num),
        :area_elasticity => (8, num), :lower => (13, num), :upper => (14, num)])
    forest = table(body(sheet("Forest")), [
        :region => (1, code), :gdp_per_capita => (2, num), :stock => (3, num),
        :stock_growth => (4, num), :stock_elasticity_area => (5, num), :area => (6, num),
        :area_growth => (7, num), :area_gdp_linear => (8, num),
        :area_gdp_exponential => (9, num), :fuelwood_from_forest => (10, num),
        :inventory_drain => (11, num), :max_inventory_drain => (12, num)])

    # --- manufacturing: costs ("M" rows) and coefficients ("P" rows) --------
    man = body(sheet("Manufacture"))
    mask(m, j, value) = m[[isequal(code(m[i, j]), value) for i in axes(m, 1)], :]
    manufacture = table(mask(man, 1, "M"), [
        :region => (2, code), :code => (4, cnum), :cost => (8, num),
        :quantity => (9, num), :elasticity => (10, num)])
    coefficients = table(mask(man, 1, "P"), [
        :region => (2, code), :input => (4, cnum), :output => (5, cnum),
        :coefficient => (8, num)])
    for (what, t, keys) in (("manufacturing costs", manufacture, [:region, :code]),
                            ("input-output coefficients", coefficients, [:region, :input, :output]))
        nrow(unique(t[:, keys])) == nrow(t) || throw(ArgumentError(
            "the $what of $path have more than one row for the same $(join(keys, ", ")): " *
            "TiMBA uses one process and one input mix per product"))
    end

    recycling = table(body(sheet("RecyclingS")), [
        :region => (1, code), :recovered => (3, cnum), :used => (5, cnum),
        :fraction => (6, num), :lower => (7, num), :upper => (8, num)])

    # --- trade with the world market "zz" -----------------------------------
    tr = body(sheet("Transportation"))
    trade_columns(region) = [
        :region => (region, code), :code => (5, cnum), :freight => (6, num),
        :import_tax => (7, num), :export_tax => (8, num), :quantity => (9, num),
        :inertia => (12, num), :price => (13, num)]
    imports = table(mask(tr, 1, "zz"), trade_columns(3))
    exports = table(mask(tr, 3, "zz"), trade_columns(1))

    # --- exogenous change, period by period ---------------------------------
    ex = body(sheet("ExogChange"))
    period_of = zeros(Int, size(ex, 1))
    periods = DataFrame(period = Int[], length = Int[], year = Int[])
    year = base_year
    current = 0
    for i in axes(ex, 1)
        found = ex[i, 1] isa AbstractString ? match(PERIOD_PATTERN, ex[i, 1]) : nothing
        if found !== nothing
            current = parse(Int, found[1])
            len = parse(Int, found[2])
            year += len
            push!(periods, (current, len, year))
        end
        period_of[i] = current
    end
    issorted(periods.period) && periods.period == 1:nrow(periods) || throw(ArgumentError(
        "the periods of the ExogChange sheet of $path are not numbered 1, 2, 3, …"))
    function exog(letter, columns; where = nothing)
        keep = [i for i in axes(ex, 1) if isequal(ex[i, 1], letter) &&
                (where === nothing || where(ex[i, :]))]
        t = table(ex[keep, :], columns)
        insertcols!(t, 1, :period => period_of[keep])
        return t
    end
    exog_demand = exog("D", [:region => (2, code), :code => (4, cnum), :elasticity => (8, num),
                             :growth => (9, num), :gdp_growth => (10, num),
                             :expected_growth => (11, num), :lower_growth => (16, num),
                             :gdp_elasticity => (18, num)])
    exog_supply = exog("S", [:region => (2, code), :code => (4, cnum), :elasticity => (8, num),
                             :growth => (9, num), :gdp_growth => (10, num),
                             :upper_growth => (14, num)])
    exog_forest = exog("F", [:region => (2, code), :stock_change => (8, num),
                             :area_change => (9, num), :gdp_growth => (10, num),
                             :stock_adjustment => (11, num), :stock_elasticity_area => (12, num),
                             :area_gdp_linear => (13, num), :area_gdp_exponential => (14, num),
                             :fuelwood_from_forest => (15, num), :inventory_drain => (16, num),
                             :max_inventory_drain => (17, num)])
    exog_manufacture = exog("M", [:region => (2, code), :code => (4, cnum), :cost_growth => (8, num)])
    exog_coefficients = exog("P", [:region => (2, code), :input => (4, cnum),
                                   :output => (5, cnum), :change => (8, num)])
    exog_imports = exog("T", [:region => (4, code), :code => (6, cnum), :freight_change => (8, num),
                              :import_tax_change => (9, num), :inertia => (15, num)];
                        where = r -> isequal(code(r[2]), "zz"))
    exog_exports = exog("T", [:region => (2, code), :code => (6, cnum),
                              :export_tax_change => (10, num), :inertia => (15, num)];
                        where = r -> isequal(code(r[4]), "zz"))

    return TimbaInput(; source = abspath(path), base_year, regions, commodities, demand, supply,
                      forest, manufacture, coefficients, recycling, imports, exports, periods,
                      exog_demand, exog_supply, exog_forest, exog_manufacture,
                      exog_coefficients, exog_imports, exog_exports)
end
