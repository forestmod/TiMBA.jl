# API reference

```@docs
TiMBA
```

## Reading the input

```@docs
read_input
default_input
TimbaInput
product_groups
```

## Running a projection

```@docs
run_timba
TimbaOptions
TimbaResults
```

## Period by period

```@docs
initial_state
TimbaState
TiMBA.ForestState
period_economy
advance!
TiMBA.WORLD
TiMBA.REST
```

## Comparing with the Python model

```@docs
read_timba_results
read_timba_world_prices
world_totals
comparison
```

## Internals

```@docs
TiMBA.network
TiMBA.solve_period
TiMBA.supply_shift
TiMBA.grow_forest!
TiMBA.input_path
TiMBA.record!
TiMBA.substitute_name
TiMBA.SCENARIOS
TiMBA.body
TiMBA.table
TiMBA.col
TiMBA.num
TiMBA.code
TiMBA.cnum
```
