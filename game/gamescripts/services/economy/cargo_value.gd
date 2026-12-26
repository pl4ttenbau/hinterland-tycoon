## What delivered cargo is worth to the industry that made it, in DM. The one place that works this out, so a later
## price by supply, demand and distance (user, 2026-12-25) only has to replace the rule in here.
##
## For now every unit of every good is worth the same. The callers already say which good went from where to where,
## because the later price will need it.
##
## The player's own pay for cargo is still separate (CompanyData.CARGO_UNIT_REWARD) and could move here then.
class_name CargoValue extends RefCounted

## A full truck of 12 units earns its sender 1,200: enough to rent the next one.
const UNIT_VALUE: float = 100.0


## The worth of `amount` of `good` brought from `from` to `to`, both world positions; Vector3.INF when unknown.
## The good and the positions don't change the price yet.
static func of(_good: StringName, amount: float, _from: Vector3, _to: Vector3) -> float:
	return maxf(0.0, amount) * UNIT_VALUE
