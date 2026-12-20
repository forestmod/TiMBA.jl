# TiMBA.jl

A Julia port of [TiMBA](https://github.com/TI-Forest-Sector-Modelling/TiMBA),
the *Timber market Model for policy-Based Analysis* of the Thünen Institute: a
recursive partial equilibrium model of the global forest sector, which
projects the production, consumption, trade and prices of 16 wood products in
180 countries.

Each period, the market equilibrium is found by
[Markets.jl](https://github.com/forestmod/Markets.jl) as the maximum of the
social surplus; between periods, this package moves the forest resource, the
economy and the technology forward, as TiMBA does. It reads TiMBA's own input
workbook, so the scenarios built for the Python model run here unchanged.

!!! warning "Pre-release: under active development and validation"
    This project is at a *proof-of-concept* stage and has not been released. A
    substantial part of it was generated with the assistance of an AI model and
    is still being reviewed. Its results have not been validated and should not
    be used for publications, policy advice or operational decisions. The API
    may change without notice.

## Quick start

```julia
using Pkg
Pkg.add(url = "https://github.com/forestmod/TiMBA.jl")

using TiMBA
input = default_input()        # TiMBA's default scenario, downloaded on first use
res = run_timba(input)         # the base year 2020 and ten periods to 2050

res.world_prices               # period, year, code, commodity, price
res.quantities                 # period, year, region, code, commodity, domain, quantity
res.forest                     # growing stock, area and harvest by region
```

A projection takes a few minutes. Each period can also be built and
solved on its own, to look at it or to change it before solving:

```julia
using Markets
state   = initial_state(input)
economy = period_economy(input, state)   # a Markets.MarketData
print(economy)                           # what it holds
period  = solve_market(economy)          # a Markets.Results
advance!(state, input, period)           # to 2021
```

Options choose between this port's formulation and TiMBA's
([`TimbaOptions`](@ref)):

```julia
run_timba(input; form = :linear, harvest_horizon = :year, new_imports = false)  # TiMBA's lines and rules
run_timba(input; demand_cap = Inf, trade_penalty = Inf)  # no ceiling on demand, hard trade bands
```

## What is different from TiMBA

The port solves the same problem as TiMBA in its base year — with TiMBA's
linear curves, to the same optimum — and projects it differently on purpose:
its demand and supply curves keep their constant elasticity and their
base-year calibration, shifted by the drivers of each period, rather than
being linearised and re-centred each period on the solution of the period
before. [The model](@ref) sets out the formulation and every departure,
[Porting notes](@ref) the reasons for each and what it changes, and
[Comparison with TiMBA](@ref) runs both formulations against a run of the
Python model.

## Licence and data

TiMBA is published under the GNU Affero General Public License, version 3 or
later, and this port, which translates its model, is under the same licence.
The input data are those of TiMBA's data repository
([TiMBA_Additional_Information](https://github.com/TI-Forest-Sector-Modelling/TiMBA_Additional_Information),
CC0), built from FAO data (FAOSTAT and FRA 2025, CC BY 4.0) and the World
Development Indicators of the World Bank.

When you use this package, cite TiMBA ([TI-FSM 2025a](@ref timba-doc),
[2025b](@ref timba-joss)) as well as this port.

The works cited are listed under [References](@ref).
