# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence

"""
    TiMBA

A Julia port of TiMBA, the Timber market Model for policy-Based Analysis of the
Thünen Institute (<https://github.com/TI-Forest-Sector-Modelling/TiMBA>): a
recursive partial equilibrium model of the global forest sector, in the
lineage of the Global Forest Products Model (GFPM).

Each period, the market equilibrium of 180 countries and 16 wood products is
found by [Markets.jl](https://github.com/forestmod/Markets.jl), which
maximises the social surplus; between periods, this package moves the forest
resource, the economy and the technology forward, as TiMBA does.

The port departs from the Python model by design in two respects, set out in
the documentation: the demand, supply and manufacturing-cost curves keep their
constant elasticity rather than being linearised (`form = :linear` restores
TiMBA's straight lines), and they are *level* functions of the price, shifted
by the exogenous drivers from their base-year calibration, rather than
re-centred each period on the solution of the period before.

```julia
using TiMBA
input = default_input()          # the default scenario, downloaded on first use
res = run_timba(input)           # base year and ten periods to 2050
res.world_prices
```
"""
module TiMBA

using Markets
using DataFrames
using XLSX
using Downloads
using SHA
using Scratch
using CSV
using Printf
using DocStringExtensions: TYPEDEF, TYPEDFIELDS, TYPEDSIGNATURES

export TimbaInput, TimbaOptions, TimbaState, TimbaResults,
       read_input, default_input, product_groups,
       initial_state, period_economy, advance!, run_timba,
       read_timba_results, read_timba_world_prices, comparison, world_totals

"""
The region that stands for the world market, through which every region
trades: `"zz"`, TiMBA's own code for it in the Transportation sheet. Each
region exports to it and imports from it, and its price is the world price.
"""
const WORLD = "zz"

"""
The rest of the world, `"zy"`: what the modelled countries do not cover. Its
exports to and imports from the world market are held at the base year, as in
TiMBA.
"""
const REST = "zy"

include("input.jl")
include("data.jl")
include("groups.jl")
include("options.jl")
include("state.jl")
include("economy.jl")
include("run.jl")
include("compare.jl")

end # module
