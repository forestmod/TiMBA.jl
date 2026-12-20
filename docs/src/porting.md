# Porting notes

TiMBA.jl is not a line-by-line translation of TiMBA. This page records each
point where it differs from the Python model:
- what TiMBA does, and what the port does instead;
- whether TiMBA's way has an economic reason, or comes from its modelling
  approach;
- what difference it makes to the results.

The table under [Where the port departs from TiMBA](@ref) lists the same
points at a glance, with the option that restores TiMBA's behaviour where
there is one.

TiMBA follows GFPM (the Global Forest Products Model). Much of what sets it
apart from this port goes back to one choice: the curves are straight lines,
so that each period is a quadratic programme. Several of TiMBA's rules
correct for that choice. Once the curves keep their elasticity, those rules
have nothing left to correct.

The differences fall into four kinds:
1. changes to the formulation, which keep TiMBA's economics but compute it
   differently;
2. corrections of TiMBA's behaviour;
3. additions that constant-elasticity curves need;
4. numerical differences.

## Changes to the formulation

### Constant-elasticity curves instead of tangent lines

**TiMBA** writes each demand and supply curve as the tangent line at its
calibration point. **The port** keeps the elasticity of the data at every
price (`form = :isoelastic`); `form = :linear` gives TiMBA's lines.

**Why.** A straight line has the elasticity of the data only at the point
where it is drawn. Away from it, the elasticity drifts, and the more inelastic
the curve the faster it drifts. Half the demand elasticities in the data are
below 0.2. The straight lines were TiMBA's way to get a quadratic programme;
they carry no economic assumption of their own.

**What changes.** Nothing in the base year, where the two curves share their
tangent. Over the projection, everything that follows below.

### Curves anchored at the base year, not re-drawn each period

**TiMBA** re-draws every demand and supply curve each period, through the
price and quantity it has just solved, grown by the drivers:

```math
D^{\text{ref}}_t = D^*_{t-1}\,\bigl(1 + e_Y\,[(1+g_Y)^{L} - 1]\bigr)
\quad\text{at the price}\quad P^*_{t-1}.
```

**The port** keeps each curve's base-year calibration ``(p_0, q_0)`` and
multiplies it by a shifter accumulated from the drivers,
``s_t = s_{t-1}\,((1+g_Y)^{L})^{e_Y}``. There is no option for TiMBA's rule.

**Why TiMBA does it.** To keep a straight line close to the curve it stands
for. A tangent re-drawn at each period's solution has the right elasticity
where the market currently is; one drawn once, in 2020, does not by 2050.
It is a correction for the straight line, not a statement about how markets
behave.

**Why the port does not need it.** With a constant-elasticity curve the
re-drawing changes nothing. Last period's equilibrium ``(P^*, D^*)`` lies on
last period's curve ``D = A P^{-\eta}``, and the curve re-drawn through it,

```math
D = D^*(1+g)\left(\frac{P}{P^*}\right)^{-\eta} = A(1+g)\,P^{-\eta},
```

is the previous curve times its growth: the port's curve. Two differences
remain, and neither is economics:

- **The growth formula.** TiMBA's ``1 + e_Y g`` is the first-order
  approximation of ``(1+g)^{e_Y}``.
- **Bounds.** Where a bound held last period's quantity off its curve (the
  demand cap, the harvest limit), TiMBA re-draws the curve through that
  quantity. The shortfall is then built into every later curve: a form of
  path dependence that nothing in the model intends.

**What changes.** With constant-elasticity curves, little. The port's world
consumption of every final product in 2050 is within 1.7% of TiMBA's.

The option `form = :linear` gives TiMBA's straight lines, but drawn once, at
the base year, and moved by the shifters. It is not TiMBA's linear model: by
2050 its world consumption of printing and writing paper is 22% below
TiMBA's, because the line no longer has the data's elasticity where the
price has moved.

### Manufacturing cost centred on capacity, which follows output

**TiMBA** draws the manufacturing cost curve each period through the output
just solved:

```math
c_t(z) = c_{0,t}\,\bigl(1 + \lambda\,(z/z_{t-1} - 1)\bigr),
```

with ``c_{0,t}`` the cost of the data, grown at its exogenous rate.

**The port** carries a *capacity* ``K`` for each mill as a state, centres the
cost curve on it, and moves it towards output between periods:

```math
K_t = K_{t-1} + \kappa\,(z_{t-1} - K_{t-1}),
\qquad
c_t(z) = c_{0,t}\,\bigl(1 + \lambda\,(z/K_t - 1)\bigr).
```

The default ``\kappa = 1`` (`capacity_adjustment`) reproduces TiMBA.

**Why.** Unlike the demand and supply curves, this re-centring has an
economic reading. Read with ``\kappa = 1``, the industry builds within one
period the capacity its last output needed:
- in the short run, cost rises as output goes beyond installed capacity;
- in the long run, an industry can grow without its unit cost rising, which
  is constant returns.
That is the usual assumption for manufacturing.

Centring the curve on base-year output instead (``\kappa = 0``) would charge
an industry that doubles by 2050 about 10% more per unit forever (with the
data's ``\lambda = 0.1``): decreasing returns at the industry level over 30
years, which is hard to defend. Values in between let capacity follow output
with a lag.

**What changes.** With ``\kappa = 0`` the port's world consumption of panels
falls 3% below TiMBA's by 2050. With ``\kappa = 1`` it is within 1.7%.
Capacity is a physical state, like the forest, so it fits Markets.jl's design:
the engine solves one period, and this package moves the state between
periods. A mill that stops keeps a capacity of a thousandth of its base-year
output, where the cost curve is still defined.

### Prices reported as solved

**TiMBA** replaces any shadow price that moves by more than half from the
previous period with a price read off the curve at the solved quantity. In the
base year of the default scenario that happens to 143 demand prices. **The
port** reports the equilibrium prices, the duals of the balances.

**Why.** The replacement makes up for unstable dual prices in TiMBA's
quadratic programme. It is a numerical patch, not economics.

**What changes.** About 3% of base-year regional prices differ by more than
1%. In TiMBA the replaced prices also feed the next period's curves. In the
port, where curves are not re-drawn, they would play no part.

### Waste-paper recovery capped by the same period's paper consumption

**TiMBA** caps waste-paper supply at 80% of the previous period's paper
consumption. **The port** uses the same period's, as a linear constraint.

**Why.** In TiMBA the lag makes the cap a number known before the solve. The
port can solve with the cap as a constraint, so it uses the consumption the
paper is actually recovered from.

**What changes.** Nothing in the base year, whose data satisfy both caps.

## Corrections of TiMBA's behaviour

### Trade taxes kept after the base year

**TiMBA** (`dynamize_transportation` in `TiMBA/logic/model_helpers.py`)
computes the change of each ad valorem tax rate as the annual change times the
period length, as `change_dynamization` documents ("periodic change in
amount"). It then applies that change differently for freight and for taxes:
- freight cost gets it added, `freight_cost + delta_freight_cost`;
- the import and export tax rates get it multiplied,
  `import_ad_valorem_tax_rate * delta_import_ad_valorem_tax_rate`.

The data change no rate, so the change is 0, and every trade tax vanishes
from 2021 on. **The port** adds the change, as for freight, and keeps the
rates.

**Why.** It is a bug. A scenario that removes trade taxes would say so in its
data.

**What changes.** After 2020 the port's trade carries the taxes that TiMBA's
drops, which explains part of the difference in trade.

### Harvest capped over the coming period

**TiMBA** caps one year's harvest by the stock, but then subtracts five years
of that harvest in a five-year period. A heavily cut forest can lose more than
it holds, and TiMBA clips the stock to 0.001. **The port** caps the annual
harvest times the years until the stock is counted again
(`harvest_horizon = :period`); `:year` gives TiMBA's cap.

**Why.** The cap and the stock update should count the same years. Nothing
economic is gained by letting a forest overshoot.

**What changes.** Depleted regions are held back already in 2025, the last
one-year period. This is the main reason the port's world fuelwood price rises
earlier than TiMBA's, and ends 4.4 times TiMBA's in 2050. That market is
thin, and its price is set by the countries whose forests run out.

## What constant-elasticity curves need

A straight-line demand reaches zero at a *choke* price,
``p_0(1 + 1/\eta)``. A constant-elasticity demand never does. A region that
loses its own supply and cannot import therefore faces a price with no upper
limit. Two options supply the limit that the straight line had.

### New import flows at a penalty

**TiMBA** never opens a trade flow that was absent in the base year, and
closes for good any flow that falls to zero. **The port** keeps the second
rule. After the base year, however, it lets a region import a traded product
it consumes or uses even without a base-year flow, at the penalty any flow
pays outside its band: twice the previous world price. `new_imports = false`
gives TiMBA's rule.

**Why.** There is an economic case for TiMBA's rule: trade follows
established routes, contracts and infrastructure. The port keeps it as a
penalty, which makes opening a route costly, rather than as a ban. A ban
leaves a region whose supply collapses with nothing to stop its price.

**What changes.** The trade pattern only in crises, when a region's own
supply collapses.

### Substitutes at the choke price

Where a region cannot import a product at all, its consumers can turn to a
substitute from outside the model. It is available without limit at TiMBA's
choke price, ``p_0(1 + 1/\eta)`` (`substitutes = true`). In practice this
concerns other industrial roundwood, which is never traded.

**What changes.** Substitutes are reported apart, as the domain
`"substitute"`: about 6.8 million m³ by 2050, across 20 regions. With
`form = :linear` they are never used, since demand is already zero at that
price.

## Numerical differences

### What cannot take part is left out of the period

**TiMBA** keeps every mill and supply curve, even where the data's change of
the input-output coefficients has left a mill an input it cannot obtain, or a
product with no use. Its solver then returns violated balances; its own log
reports them in 2021. **The port** leaves them out of the period
(`TiMBA.network`) and lists them in [`TimbaResults`](@ref)`.left_out`.

**What changes.** One to eight mills or routes per period drop out, whose
output the equilibrium would hold at zero anyway.

### Solver

**TiMBA** uses OSQP at a relative accuracy of 2.5·10⁻⁴. **The port** uses
Ipopt, to the precision of the data, starting each period from the solution
of the one before. In the base year the two agree on the objective to seven
digits, and on world prices to within 10⁻⁴.

## Kept as TiMBA has it

- The forest equations, including the cap on density growth.
- The trade inertia bands: hard in the base year, soft afterwards at a penalty
  of twice the world price. TiMBA's ``|lb-q| + |q-ub|`` is constant inside the
  band and grows by 2 per unit outside it, so the marginal cost is the same.
- The rest of the world's trade, held at the base year.
- The world market as a hub that every region trades through.
- The 1.25 cap on demand, and the demand lower bounds.
- Exports allowed to fall to zero once a forest is below 1 million m³.
- Production only where the base year produces.
- A zero price elasticity read as a flat curve.
- Import taxes charged as a fixed amount per unit, computed from the previous
  world price. `tariffs = :ad_valorem` charges them on the current world
  price instead, which needs several solves per period.

## Not ported

- **The carbon module, the dashboards, the command-line interface, the
  pickled outputs.**
- **Aggregation by continent.** It needs TiMBA's additional-information
  workbook.
- **TiMBA's alternative formulations of the material balances.** They give
  the same equilibrium.
- **The validation options TiMBA marks for removal:** capped prices, cleaned
  quantities, and constant prices, slopes or intercepts.
- **World prices held constant, averaged or given from outside.** A flat world
  price would add them.

## What Markets.jl gained

The port needed six things Markets.jl did not have. Each is useful to any
sector model, and each is now part of Markets.jl rather than a workaround in
this package:

- **A value-added cost that rises with activity**, `CostCurve`. This is
  GFPM's and TiMBA's manufacturing cost. Its `elasticity` is the cost
  elasticity ``d\ln c / d\ln z``. The objective and the welfare measure use
  the integral of the marginal cost.
- **Input coefficients that differ by region**, `leontief(coeff = Dict(...))`
  and `ces(composite = Dict(...))`. This is TiMBA's input-output matrix,
  which would otherwise need one process per region and product. A
  coefficient of 0 means the region does without that input.
- **Vertical curves**, `elasticity = 0`: a quantity given from outside, at
  whatever price the market sets. This is TiMBA's rest of the world. Such a
  curve adds nothing to the objective or to welfare.
- **Solver tolerances bounded by the precision of the largest quantity.**
  TiMBA's quantities span seven orders of magnitude, from 0.009 to 301,151
  thousand m³. Before, the tolerance was derived from the smallest of them,
  which is finer than double precision allows on the largest.
- **A floor on constant-elasticity supplies** that have somewhere to go, as
  demands already had. A supply the market drives towards nothing otherwise
  left the solver stuck at a corner where neither the quantity nor its price
  can move.
- **Warm starts**, `solve_market(d; start = previous)`. Each period starts
  from the solution of the one before. This changes how fast it is solved,
  not the result.
