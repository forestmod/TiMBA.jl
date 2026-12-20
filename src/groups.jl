# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence

"""
    product_groups(input::TimbaInput) -> NamedTuple

The role of each commodity, as TiMBA finds it from the data
(`extract_product_groups` in its `model_helpers.py`), by commodity code:

* `fuelwood`: the first commodity that no process uses, that is traded and
  that no process makes;
* `other_industrial`: the first commodity that no process uses and that is not
  traded (other industrial roundwood, consumed where it is cut);
* `raw`: the other commodities with a supply, the raw materials of the
  processes (industrial roundwood, other fibre pulp, waste paper);
* `final`: the other commodities with a demand;
* `intermediate`: what processes make and nobody demands (pulp);
* `harvested`: the supplied commodities that come out of the forest, whose
  harvest draws down the growing stock and whose supply follows it: those
  with a code up to that of `other_industrial`, as TiMBA takes them;
* `fibre`: the other supplied commodities (other fibre pulp, waste paper),
  whose supply follows the economy instead.

The rest of the world plays no part in it but its trade.

In Markets.jl the groups need no material balance of their own: one balance
per region and product, summing whatever the region supplies, makes, imports,
consumes, uses and exports of it, is each of TiMBA's five balances where only
its terms exist. The groups serve the dynamics.
"""
function product_groups(d::TimbaInput)
    codes = d.commodities.code
    processed = Set(d.coefficients.input)
    produced = Set(d.manufacture.code)
    traded = Set(d.exports.code)
    function pick(what, f)
        i = findfirst(f, codes)
        i === nothing && throw(ArgumentError("the data have no commodity that is $what"))
        return i
    end
    fuelwood = codes[pick("used by no process, traded and made by no process",
                          c -> !(c in processed) && c in traded && !(c in produced))]
    other = codes[pick("used by no process and not traded",
                       c -> !(c in processed) && !(c in traded))]
    modelled(t) = t[t.region .!= REST, :]
    supplied = sort(unique(modelled(d.supply).code))
    demanded = sort(unique(modelled(d.demand).code))
    special = (fuelwood, other)
    raw = [c for c in supplied if !(c in special)]
    final = [c for c in demanded if !(c in special)]
    intermediate = [c for c in sort(collect(produced)) if !(c in final)]
    harvested = [c for c in supplied if c <= other]
    fibre = [c for c in supplied if c > other]
    return (; raw, intermediate, final, fuelwood, other_industrial = other, harvested, fibre)
end
