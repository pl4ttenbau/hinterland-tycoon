## How long an industry has waited, for each good: for something it needs and doesn't have, or for someone to fetch what
## it makes. Who waits pays more or wants less (GoodsPrice). One per industry (IndustryData.waiting); not saved.
##
## Only remembers since when, in minutes of the game clock (GameClock.elapsed_minutes). The industry's production looks
## at the stock with every batch (update()), so it is right to about a game hour.
@icon("res://assets/icons/inventory/goods_waiting.svg")
class_name GoodsWaiting extends RefCounted

const MINUTES_PER_DAY: float = GameClock.MINUTES_PER_DAY
## Less than this in stock is nothing: a rest from rounding.
const NOTHING: float = 0.00001

## Good → minute it began to wait. Goods it isn't waiting for are not in here.
var _since: Dictionary[StringName, float] = {}


## Look at the stock at minute `now`: begin to wait for what is missing, and stop for what has come.
func update(type: IndustryType, stock: GoodsInventory, now: float) -> void:
	for row: RecipeItem in type.requires:
		# A shop sells down to the last bit. Everyone else needs enough for a whole batch.
		var enough: float = NOTHING if type.is_shop() else row.amount
		_set_waiting(StringName(row.good), stock.stack_amount(row.good) < enough, now)
	for row: RecipeItem in type.produces:
		# With nothing in stock there is nothing to fetch.
		_set_waiting(StringName(row.good), stock.stack_amount(row.good) >= NOTHING, now)


## Someone fetched some of `good`, which the industry makes: the waiting begins anew.
func fetched(good: StringName, now: float) -> void:
	if _since.has(good):
		_since[good] = now


## Game days it has waited for `good` at minute `now`; 0 when it doesn't.
func days(good: StringName, now: float) -> float:
	return maxf(0.0, now - _since.get(good, now)) / MINUTES_PER_DAY


## The minute it is now on the session's clock; 0 without one (before a map runs, in tests).
static func now_minutes() -> float:
	return Managers.clock.elapsed_minutes if is_instance_valid(Managers.clock) else 0.0


func _set_waiting(good: StringName, waits: bool, now: float) -> void:
	if not waits:
		_since.erase(good)
	elif not _since.has(good):
		_since[good] = now
