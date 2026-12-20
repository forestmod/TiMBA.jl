# The model

TiMBA is a recursive model: each period, it finds the market equilibrium of
the world forest sector as the maximum of the social surplus; between periods,
it moves the forests, the economy and the technology forward. This port keeps
that structure and splits it the way [Markets.jl](https://github.com/forestmod/Markets.jl)
is meant to be used: Markets.jl solves one period, and the time loop is this
package's.

This page sets out how a period of TiMBA becomes a Markets.jl economy, how the
state moves between periods, and where the port departs from the Python model;
[Porting notes](@ref) gives the reasons for each departure, and what it
changes.
The equations of TiMBA itself are documented in [TI-FSM (2025a)](@ref timba-doc).

## One period as a Markets.jl economy

| TiMBA | TiMBA.jl / Markets.jl |
|:------|:----------------------|
| Demand domain: inverse demand, linearised | a `DemandCurve` per region and product |
| Supply domain | a `SupplyCurve` per region and product |
| ManufactureCost domain and the input-output matrix | a `Process` per manufactured product, with each region's input coefficients and a `CostCurve` for its manufacturing cost |
| TransportationImport and TransportationExport | routes from and to the world market, the region `"zz"` |
| the world price | the price of the world market, the dual of its balance |
| the rest of the world `"zy"`, its trade fixed | vertical curves (elasticity 0) of the rest of the world |
| five material balances, by product group | one balance per region and product |
| trade bounds, harvest constraint, demand bounds | `Limit`s |
| shadow prices of the material balances | `Results.prices` |

Regions are TiMBA's region codes (`"a0"` is Algeria, `"zy"` the rest of the
world), products are the commodity names of the input (`"IndRound"`,
`"Sawnwood"`, …), and quantities and prices are in TiMBA's units: thousand m³
or thousand tonnes a year, USD per unit.

### Demand and supply

Each region's final demand for a product is a curve through the base-year price
and quantity of the data, ``(p_0, q_0)``, with the price elasticity of the data,
moved by a shifter ``s_t`` that the drivers of the period set (next section):

```math
D_t(p) = s_t\, q_0 \left(\frac{p}{p_0}\right)^{-\eta}
\qquad\text{or, with \texttt{form = :linear},}\qquad
D_t(p) = s_t \left(q_0 - \eta\,\frac{q_0}{p_0}\,(p - p_0)\right),
```

and supply likewise, with the elasticity ``\varepsilon``. TiMBA linearises the
curves: its objective is the integral of the tangent line at the calibration
point, which is `form = :linear` here. The default, `form = :isoelastic`, keeps
the elasticity of the data at every price, which a linearised curve does only
at its calibration point. With the data's inelastic demands — half of the
price elasticities are below 0.2 — the two differ as soon as a price moves far
from where the curve was calibrated.

A product consumed in a region gets a demand curve where the data give it a
positive price and quantity; the same holds for supply. Consumption may not
exceed 1.25 times the reference quantity of its curve, TiMBA's own ceiling
(`demand_cap`).

The products play different parts, which TiMBA finds from the data and
[`product_groups`](@ref) finds the same way: roundwood, fuelwood and other
industrial roundwood come out of the forest; other fibre pulp and waste paper
are supplied with the economy; pulp is an intermediate; sawnwood, panels and
paper are final products. TiMBA writes a material balance for each group, with
the terms that group has. Markets.jl writes one balance per region and
product, summing everything the region supplies, makes and imports against
everything it consumes, uses and exports; where a term does not exist it is
simply absent, so the balance of each product is the one TiMBA writes for its
group.

### Manufacturing

TiMBA makes each product with one process and one input mix per region. Here
each manufactured product is one [`Process`](https://forestmod.github.io/Markets.jl/dev/api/)
of Markets.jl, operating in the regions where the data give it an output and a
cost (TiMBA bounds the output of the others at zero), with
[input coefficients that differ by region](https://forestmod.github.io/Markets.jl/dev/usage/):
a cubic metre of sawnwood takes 1.05 m³ of roundwood in one country and 2.97
in another.

Its manufacturing cost rises with the output, at the output elasticity of the
manufacturing cost of the data, ``\lambda = 0.1``, along TiMBA's straight line
or, with `cost_form = :isoelastic`, at a constant elasticity:

```math
c_t(z) = c_{0,t}\,\bigl(1 + \lambda\,(z/K_t - 1)\bigr)
\qquad\text{or}\qquad
c_t(z) = c_{0,t} \left(\frac{z}{K_t}\right)^{\lambda},
```

where ``c_{0,t}`` is the net manufacturing cost of the data, moved by its
exogenous growth, and ``K_t`` the capacity of the mill: its base-year output
to start with, then the output of the period before, as TiMBA centres the
curve (see the next section). This is a Markets.jl `CostCurve`.
At the equilibrium the price of the product covers its inputs and the cost of
its last unit:

```math
p_{r,o} = \sum_i a_{r,i,o}\, p_{r,i} + c_t(z_{r,o}).
```

The straight line is the default here too. Where mills operate the two hardly
differ with ``\lambda = 0.1``, but the isoelastic cost makes the first unit
free, so a region that made a product in the base year keeps making some of it
however uncompetitive it becomes, and the slope of its marginal cost grows
without bound as the output falls: the solver then crawls towards every mill
that should stop. The line has a positive cost at zero output,
``c_0(1-\lambda)``, and lets it stop.

### Trade through the world market

TiMBA's trade is not bilateral: each region exports to the world market and
imports from it. Here the world market is a region, `"zz"` (TiMBA's code for
it in the Transportation sheet), with no curves of its own; each region has a
route to it for each product it exported in the base year, and a route from it
for each product it imported. The balance of `"zz"` is the world market
clearing, and its price is the world price.

An importer pays the freight and the ad valorem import tax of the data, on the
freight and the world price, as TiMBA levies it:

```math
p_{r} = (p^W + f_r)(1 + \tau_r)
```

where it imports, up to the rent of the band below. As in TiMBA, the tax is a
fixed amount per unit, computed from the world price of the period before (in
the base year, from the prices of the data). With `tariffs = :ad_valorem` it is
a Markets.jl ad valorem tariff on the world price of the period itself, which
Markets.jl finds by solving the period again until the tariff and the price
agree: more exact, slower, and less sure to converge in extreme markets.

The rest of the world, `"zy"`, buys and sells what it did in the base year,
whatever the price, as TiMBA holds it. That is a vertical demand and a
vertical supply curve (elasticity 0) behind free routes to the world market.

TiMBA's trade moves slowly: each flow may change by its *trade inertia* per
year, plus 0.005, around the flow of the period before,

```math
q_{t-1}\,(1 - \iota - 0.005)^{L} \le q_t \le q_{t-1}\,(1 + \iota + 0.005)^{L},
```

``L`` years after it. In the base year the band is hard, and holds trade at
the data within ±0.6%. Afterwards it is a soft [`Limit`](https://forestmod.github.io/Markets.jl/dev/usage/#Soft-limits):
a flow may leave it at a penalty per unit of twice the world price of the period
before, which is what TiMBA's objective charges (the deviation from both bounds
counts, and it grows by 2 per unit beyond either). Regions whose forest stock
falls to 1 million m³ or less may stop exporting altogether.

In TiMBA a flow absent from the base year never opens, and one that falls to
zero is closed for good. This port keeps the second rule and relaxes the first
(`new_imports = true`): after the base year a region may import a traded
product it consumes or uses even without a base-year flow, at the same penalty
as any flow outside its band — a soft band of width zero. Without it, a region
whose own supply collapses, as some forests do in the 2030s, has no way out but
a price rising without bound along its constant-elasticity demand.

Where a region cannot import a product at all — other industrial roundwood,
which is never traded — its consumers can turn to a substitute from outside
the model, available without limit at the price where TiMBA's linear demand
would reach zero, ``p_0(1 + 1/\eta)`` (`substitutes = true`). It stands in for
the choke price a straight line has and a constant-elasticity curve lacks, and
is reported apart from wood consumption, as the domain `"substitute"`.

### What the forest and recycling allow

The harvest of a region — its supply of industrial and other industrial
roundwood, and of the share of its fuelwood that comes out of the forest —
times the inventory drain may not exceed its growing stock. TiMBA caps the
harvest of one year so; but the stock is counted again only at the next
period, having lost the harvest of every year until then, and in a five-year
period a heavily cut forest can lose more than it holds. This port caps the
annual harvest times the years to the next period (`harvest_horizon =
:period`), which keeps the stock from falling below zero within a period.
Waste paper may not be recovered beyond 80% of the paper consumed in the region
in the same period.

### What cannot take part

The exogenous change of the input-output coefficients can, after the base
year, give a mill an input its region can neither supply, make nor import, or
take away the only use of a product. The equilibrium holds such quantities at
zero; written as balances whose every term is held at zero, it leaves the
solver no price to find there, and it stalls. Each period, therefore, a mill
runs only where its inputs have a source and its output a use, a supply curve
or an import route stays only where its product has a use, and a demand curve
or an export route only where its product has a source, until all of them are
consistent (`TiMBA.network`). What is left out is listed in
[`TimbaResults`](@ref)`.left_out`. TiMBA keeps them, and returns small
violations of its balances in their place.

## From one period to the next

Markets.jl knows nothing of time. Between two solves, [`advance!`](@ref) moves
a [`TimbaState`](@ref) forward with the next period's block of the ExogChange
sheet, and [`period_economy`](@ref) turns it into the next economy. Two kinds
of things move.

**Physical state.** The forests grow and are harvested; the capacity of the
mills follows their output; the trade of the period just solved sets the band
of the next. The forest follows TiMBA's equations: the
area grows at a rate that depends on GDP per capita,

```math
g^A_t = (\alpha + \beta\, y_t)\, e^{\gamma y_t},
\qquad A_t = A_{t-1}(1 + g^A_t)^{L},
```

with ``y`` GDP per capita in thousand USD and ``\alpha`` calibrated on the
base-year growth rate; the stock grows with the area and at a rate that falls
with the stock per hectare, and loses the harvest,

```math
I_t = I_{t-1} + \bigl[(1+g^A_t)^L - 1 + (1 + \gamma_I (I_{t-1}/A_{t-1})^{\kappa})^L - 1\bigr] I_{t-1}
      - d\, H_{t-1}\, L / 1000,
```

with its density growing by at most half in a period. The capacity of each
mill, on which its cost curve is centred, moves towards the output just
solved,

```math
K_t = K_{t-1} + \kappa\,(z_{t-1} - K_{t-1}),
```

with ``\kappa = 1`` by default (`capacity_adjustment`): TiMBA's rule, under
which an industry that grows builds the capacity for it within a period, so
that its unit cost rises with output in the short run but not in the long run.
``\kappa = 0`` keeps every curve on the base-year output.

**Exogenous drivers**, accumulated since the base year. Here the port departs
from TiMBA by design. TiMBA re-centres every curve each period on the solution
of the period before: the reference point of the demand of period ``t`` is the
price ``P^*_{t-1}`` and the quantity ``D^*_{t-1}`` just solved, grown by the
drivers,

```math
D^{\text{ref}}_t = D^*_{t-1}\,\bigl(1 + e_Y\,[(1+g_Y)^{L} - 1]\bigr)
\quad\text{at the price}\quad P^*_{t-1}.
```

The curve of a period then depends on the path the model took to reach it: a
price that rose once keeps its demand lower for good, whatever happens to the
price afterwards, and errors of one period are carried into all the others.
In this port every curve keeps its base-year calibration and the drivers shift
it as a whole — a *level* function of the price:

```math
D_t(p) = s_t\, q_0 \left(\frac{p}{p_0}\right)^{-\eta},
\qquad s_t = s_{t-1}\,\bigl((1 + g_Y)^{L}\bigr)^{e_Y},
```

with ``g_Y`` the GDP growth of the data and ``e_Y`` the GDP elasticity of
demand. The supply of roundwood and fuelwood moves with the forest,
``s_t = (I_t/I_0)^{e_I}\,(A_t/A_0)^{e_A}`` at the stock and area elasticities
of the data; that of waste paper and other fibre pulp with GDP, as demand does.
The manufacturing costs grow at the rates of the data, and the input
coefficients change by the amounts it gives.

## Where the port departs from TiMBA

| | TiMBA 1.4 | TiMBA.jl |
|:--|:--|:--|
| curves | linearised at the calibration point | constant elasticity (`form = :linear` for TiMBA's lines) |
| dynamics of the curves | re-centred each period on the previous solution | base-year calibration, shifted by the drivers |
| manufacturing cost curve | a line through the previous output | the same, as a capacity that follows output (`capacity_adjustment` between 0 and 1 for a slower one) |
| import tax | a fixed amount, on the world price of the period before | the same (`tariffs = :ad_valorem` for one on the current price) |
| import and export taxes after the base year | dropped, by a product where a sum was meant | kept, and changed by the data's change |
| harvest cap | the harvest of one year | the harvest of the years to the next period (`harvest_horizon = :year` for TiMBA's) |
| flows absent from the base year | closed for good | open at the penalty of a flow outside its band (`new_imports = false` for TiMBA's) |
| demand at very high prices | linear, falls to zero at ``p_0(1+1/\eta)`` | constant elasticity, a substitute at that price where the product cannot be imported |
| mills without inputs, products without uses | kept, balances violated | left out of the period |
| waste paper recovery | 80% of the paper consumed in the period before | 80% of the paper consumed in the period |
| prices | shadow prices, replaced by prices computed from the curves where they move by more than half | the shadow prices, the duals of the balances |
| solver | OSQP, relative accuracy 2.5·10⁻⁴ | Ipopt, to the precision of the data |

[Porting notes](@ref) explains each of these, whether TiMBA's way has an
economic reason or comes from its linear formulation, and what it changes; it
also lists what is kept as TiMBA has it, what is not ported, and what
Markets.jl gained for the port.

[Comparison with TiMBA](@ref) runs both and sets them side by side.
