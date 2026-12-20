# TiMBA.jl

A Julia port of [TiMBA](https://github.com/TI-Forest-Sector-Modelling/TiMBA),
the *Timber market Model for policy-Based Analysis* of the Thünen Institute: a
recursive partial equilibrium model of the global forest sector that projects
the production, consumption, trade and prices of 16 wood products in 180
countries.

[![](https://img.shields.io/badge/docs-dev-blue.svg)](https://forestmod.github.io/TiMBA.jl/dev/)
[![Build status (Github Actions)](https://github.com/forestmod/TiMBA.jl/workflows/CI/badge.svg)](https://github.com/forestmod/TiMBA.jl/actions)
[![codecov.io](http://codecov.io/github/forestmod/TiMBA.jl/coverage.svg?branch=main)](http://codecov.io/github/forestmod/TiMBA.jl?branch=main)

> [!WARNING]
> **Pre-release: under active development and validation**
>
> This project is at a _proof-of-concept_ stage and has not been released. A substantial
> part of it was generated with the assistance of an AI model and is still being reviewed.
> Both the model formulation and its software implementation are currently undergoing
> verification and validation.
>
> - Results have not yet been validated and should not be used for publications, policy advice, or operational decisions.
> - The API may change without notice and without backward compatibility.
>
> Feedback and bug reports are welcome via [Issues](../../issues).

Each period, the market equilibrium is found by
[Markets.jl](https://github.com/forestmod/Markets.jl) as the maximum of the
social surplus; between periods, this package moves the forest resource, the
economy and the technology forward, as TiMBA does. It reads TiMBA's own input
workbook, so the scenarios built for the Python model run here unchanged.

## Quick start

```julia
using Pkg; Pkg.add(url = "https://github.com/forestmod/TiMBA.jl")
using TiMBA

input = default_input()   # TiMBA's default scenario, downloaded on first use
res = run_timba(input)    # the base year 2020 and ten periods to 2050

res.world_prices          # period, year, code, commodity, price
res.quantities            # period, year, region, code, commodity, domain, quantity
res.forest                # growing stock, area and harvest by region
```

Julia 1.11 or later is needed, since Markets.jl is not yet registered and comes
in through the `[sources]` section of the project.

## Same base year, a different projection

In its base year the port solves TiMBA's problem: with TiMBA's straight-line
curves it reaches the same optimum, and its quantities and world prices agree
with those of the Python model to its solver's precision. From then on it
departs from TiMBA by design. Its demand and supply curves keep their constant
elasticity and their base-year calibration, shifted by the drivers of each
period, where TiMBA linearises them and re-centres them each period on the
solution of the period before — which makes a period's curve depend on the
path that led to it. Over the projection to 2050 the port stays within 2% of
TiMBA's world consumption of every final product.

The [documentation](https://forestmod.github.io/TiMBA.jl/dev/) sets out the
formulation, every departure from TiMBA with its reasons and the options that
undo it, and a comparison with a run of the Python model, recomputed at each
build.

## Licence and data

TiMBA is published under the GNU Affero General Public License, version 3 or
later, and this port, which translates its model, is under the same licence.
The input data come from TiMBA's data repository
([TiMBA_Additional_Information](https://github.com/TI-Forest-Sector-Modelling/TiMBA_Additional_Information),
CC0), built from FAO data (FAOSTAT and FRA 2025, CC BY 4.0) and the World
Development Indicators of the World Bank. When you use this package, cite TiMBA
(TI-FSM 2025, [doi:10.21105/joss.08034](https://doi.org/10.21105/joss.08034)) as
well as this port.

## Authorship and implementation

**Authorship**

| Role | Contributor |
|------|-------------|
| Conception, design, and supervision | Antonello Lobianco |
| Original model (TiMBA) | TI-FSM: T. Honkomp, C. Morland, F. Schier, J. Tandetzki (Thünen Institute) |

**Implementation (AI-assisted)**

Claude Opus 5.5 (Anthropic)

Antonello Lobianco is responsible for the scientific content of this project and accountable for any errors, including those in AI-generated code.
