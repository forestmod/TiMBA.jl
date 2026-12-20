# A small TiMBA input workbook, in the layout of the real one: two countries,
# the rest of the world and seven products, one of each kind TiMBA tells apart.
#
#   80 Fuelwood     burnt, traded, made by nobody
#   81 IndRound     industrial roundwood, the raw material of the mills
#   82 OthIndRound  consumed where it is cut, never traded
#   83 Sawnwood     final, made from roundwood
#   88 ChemPlp      intermediate, made from roundwood, used for newsprint
#   90 WastePaper   recovered from the newsprint consumed
#   91 Newsprint    final, made from pulp and waste paper
#
# The base-year data balance: each region's supply, output and imports cover
# its consumption, use and exports, and world exports equal world imports.

using XLSX

# A sheet is a matrix of cells, `missing` where empty: a first row of column
# headers, as pandas writes them, a description closed by a row of "=", then
# the data.
function sheet_cells(title, width, rows; description = ["A:", "B:"])
    cells = Any[missing for _ in 1:(length(rows) + length(description) + 3), _ in 1:width]
    cells[1, 1] = title
    for j in 2:width
        cells[1, j] = "Unnamed: $(j - 1)"
    end
    i = 2
    cells[i, :] .= "="
    for d in description
        i += 1
        cells[i, 1] = d
    end
    i += 1
    cells[i, :] .= "="
    for r in rows
        i += 1
        for (j, v) in pairs(r)
            cells[i, j] = v
        end
    end
    return cells[1:i, :]
end

function write_sheet!(xf, name, cells; first = false)
    s = first ? xf[1] : XLSX.addsheet!(xf, name)
    first && XLSX.rename!(s, name)
    for i in axes(cells, 1), j in axes(cells, 2)
        ismissing(cells[i, j]) || (s[i, j] = cells[i, j])
    end
end

const REGIONS = [("a0", "Alpha"), ("a1", "Beta")]
const COMMODITIES = [(80, "Fuelwood"), (81, "IndRound"), (82, "OthIndRound"), (83, "Sawnwood"),
                     (88, "ChemPlp"), (90, "WastePaper"), (91, "Newsprint")]

# row(region, code, values...) with `missing` filling the columns in between
padded(n, pairs...) = (r = Any[missing for _ in 1:n]; for (j, v) in pairs; r[j] = v; end; r)

"""
    synthetic_workbook(path; periods = [(1, 1), (2, 5)])

Write the small world to `path`, with the given `(number, years)` periods.
"""
function synthetic_workbook(path; periods = [(1, 1), (2, 5)])
    # --- the base year ---------------------------------------------------------
    # demand: region, code, price, quantity, elasticity, gdp elasticity
    demand = [("a0", 80, 70.0, 105.0, -0.2, 0.3), ("a0", 82, 120.0, 20.0, -0.3, 0.2),
              ("a0", 83, 250.0, 40.0, -0.4, 0.6), ("a0", 91, 600.0, 10.0, -0.5, 0.8),
              ("a1", 80, 75.0, 50.0, -0.2, 0.3), ("a1", 82, 125.0, 12.0, -0.3, 0.2),
              ("a1", 83, 262.0, 30.0, -0.4, 0.6), ("a1", 91, 620.0, 9.0, -0.5, 0.8)]
    # supply: region, code, price, quantity, elasticity, gdp elasticity, stock elasticity
    supply = [("a0", 80, 70.0, 110.0, 1.0, 0.0, 1.1), ("a0", 81, 100.0, 100.0, 1.2, 0.0, 1.1),
              ("a0", 82, 120.0, 20.0, 1.0, 0.0, 1.1), ("a0", 90, 160.0, 6.0, 1.0, 0.2, 0.0),
              ("a1", 80, 75.0, 45.0, 1.0, 0.0, 1.1), ("a1", 81, 104.0, 88.8, 1.1, 0.0, 1.1),
              ("a1", 82, 125.0, 12.0, 1.0, 0.0, 1.1), ("a1", 90, 165.0, 4.1, 1.0, 0.2, 0.0)]
    # forest: region, gdp per capita, stock, stock growth, stock elasticity
    # (area), area, area growth, area-gdp linear, area-gdp exponential,
    # fuelwood from forest, inventory drain
    forest = [("a0", 30000.0, 2000.0, 0.02, -0.45, 10000.0, 0.001, 0.0014, -0.0898, 1.0, 1.2),
              ("a1", 8000.0, 900.0, 0.03, -0.45, 6000.0, -0.002, 0.0014, -0.0898, 0.5, 1.2)]
    # manufacture: region, code, cost, quantity, cost elasticity
    manufacture = [("a0", 83, 60.0, 50.0, 0.1), ("a0", 88, 200.0, 12.0, 0.1),
                   ("a0", 91, 250.0, 13.0, 0.1), ("a1", 83, 64.0, 30.0, 0.1),
                   ("a1", 91, 265.0, 6.0, 0.1)]
    # coefficients: region, input, output, coefficient
    coefficients = [("a0", 81, 83, 2.0), ("a0", 81, 88, 2.5), ("a0", 88, 91, 0.6),
                    ("a0", 90, 91, 0.5), ("a1", 81, 83, 2.1), ("a1", 88, 91, 0.7),
                    ("a1", 90, 91, 0.6)]
    # e.g. roundwood in a0: 100 supplied + 30 imported = 2·50 to the sawmills +
    # 2.5·12 to the pulp mills; sawnwood in a1: 30 made + 2 imported = 30
    # consumed + 2 exported
    # imports: region, code, freight, import tax, quantity, inertia, price
    imports = [("a0", 81, 15.0, 0.05, 30.0, 0.001, 100.0), ("a0", 90, 12.0, 0.0, 0.5, 0.001, 160.0),
               ("a1", 83, 20.0, 0.10, 2.0, 0.001, 250.0), ("a1", 88, 18.0, 0.0, 4.2, 0.001, 520.0),
               ("a1", 91, 25.0, 0.0, 3.0, 0.001, 600.0), ("a1", 80, 5.0, 0.0, 5.0, 0.001, 70.0),
               ("zy", 83, 0.0, 0.0, 10.0, 1.0, 0.0)]
    # exports: region, code, quantity, inertia, price
    exports = [("a0", 83, 10.0, 0.001, 250.0), ("a0", 88, 4.2, 0.001, 520.0),
               ("a0", 91, 3.0, 0.001, 600.0), ("a0", 80, 5.0, 0.001, 70.0),
               ("a1", 81, 30.0, 0.001, 100.0), ("a1", 90, 0.5, 0.001, 160.0),
               ("a1", 83, 2.0, 0.001, 250.0)]

    XLSX.openxlsx(path, mode = "w") do xf
        spec = Any[missing for _ in 1:(length(COMMODITIES) + 1), _ in 1:6]
        spec[1, :] = ["Region Code", "Region Name", "Commodity Code", "Commodity Name",
                      "Property Name", "Property Value"]
        for (i, (c, n)) in enumerate(REGIONS)
            spec[i + 1, 1:2] = [c, n]
        end
        for (i, (c, n)) in enumerate(COMMODITIES)
            spec[i + 1, 3:4] = [c, n]
        end
        spec[2, 5:6] = ["Base Year", 2020]
        write_sheet!(xf, "Specification", spec; first = true)

        write_sheet!(xf, "Demand", sheet_cells("****** DEMAND ******", 15,
            [padded(15, 1 => r, 2 => c, 3 => p, 4 => q, 5 => e, 6 => g, 7 => 0, 13 => 0, 14 => q)
             for (r, c, p, q, e, g) in demand]))
        write_sheet!(xf, "Supply", sheet_cells("****** SUPPLY ******", 15,
            [padded(15, 1 => r, 2 => c, 3 => p, 4 => q, 5 => e, 6 => g, 7 => s, 8 => 0, 13 => 0,
                    14 => 0, 15 => q) for (r, c, p, q, e, g, s) in supply]))
        write_sheet!(xf, "Forest", sheet_cells("****** FOREST RESOURCE ******", 14,
            [padded(14, (j => v for (j, v) in enumerate(row))..., 12 => -1)
             for row in forest]))
        write_sheet!(xf, "Manufacture", sheet_cells("****** MANUFACTURE ******", 17,
            [[padded(17, 1 => "M", 2 => r, 4 => c, 6 => 10, 7 => 1, 8 => k, 9 => q, 10 => e)
              for (r, c, k, q, e) in manufacture];
             [padded(17, 1 => "P", 2 => r, 4 => i, 5 => o, 6 => 10, 7 => 1, 8 => a)
              for (r, i, o, a) in coefficients]]))
        write_sheet!(xf, "RecyclingS", sheet_cells("****** RECYCLING (SUPPLY) ******", 8,
            [padded(8, 1 => r, 3 => 90, 5 => 91, 6 => 1, 7 => 0, 8 => 0.8) for (r, _) in REGIONS]))
        write_sheet!(xf, "Transportation", sheet_cells("****** TRANSPORTATION COST AND TAX ******", 14,
            [[padded(14, 1 => "zz", 3 => r, 5 => c, 6 => f, 7 => t, 8 => 0, 9 => q, 10 => 0,
                     11 => 0, 12 => i, 13 => p, 14 => 0) for (r, c, f, t, q, i, p) in imports];
             [padded(14, 1 => r, 3 => "zz", 5 => c, 6 => 0, 7 => 0, 8 => 0, 9 => q, 10 => 0,
                     11 => 0, 12 => i, 13 => p, 14 => 0) for (r, c, q, i, p) in exports]]))

        # --- the exogenous change, period by period ------------------------------
        rows = Vector{Any}[]
        for (n, years) in periods
            push!(rows, padded(18, 1 => "PERIOD$(n)x$(years)"))
            for (r, c, _...) in demand
                push!(rows, padded(18, 1 => "D", 2 => r, 4 => c, 8 => 0, 9 => 0,
                                   10 => (r == "a0" ? 0.02 : 0.05), 11 => 0, 16 => 0, 18 => 0))
            end
            for (r, c, _...) in supply
                push!(rows, padded(18, 1 => "S", 2 => r, 4 => c, 8 => 0, 9 => 0,
                                   10 => (c == 90 ? 0.03 : -1), 14 => (c == 90 ? 0 : -1)))
            end
            for (r, _...) in forest
                push!(rows, padded(18, 1 => "F", 2 => r, 8 => -1, 9 => -1, 10 => 0.02, 11 => 0,
                                   12 => 0, 13 => 0, 14 => 0, 15 => -1, 16 => -1, 17 => -1))
            end
            for (r, i, o, _) in coefficients
                push!(rows, padded(18, 1 => "P", 2 => r, 4 => i, 5 => o, 6 => 10, 7 => 1,
                                   8 => (o == 83 ? -0.01 : 0)))
            end
            for (r, c, _...) in manufacture
                push!(rows, padded(18, 1 => "M", 2 => r, 4 => c, 6 => 10, 7 => 1, 8 => 0.01))
            end
            for (r, c, _...) in imports
                push!(rows, padded(18, 1 => "T", 2 => "zz", 4 => r, 6 => c, 8 => 0, 9 => 0,
                                   10 => 0, 15 => 0.05))
            end
            for (r, c, _...) in exports
                push!(rows, padded(18, 1 => "T", 2 => r, 4 => "zz", 6 => c, 8 => 0, 9 => 0,
                                   10 => 0, 15 => 0.05))
            end
        end
        write_sheet!(xf, "ExogChange", sheet_cells("****** EXOGENOUS CHANGE ******", 18, rows;
                                                   description = ["A:", "A:", "B:"]))
    end
    return path
end
