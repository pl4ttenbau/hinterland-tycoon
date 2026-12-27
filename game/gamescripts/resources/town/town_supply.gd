@tool
## How well a town's residents are supplied: what they wanted of each good and what the shops sold them, in units, over
## the last game day or so (TownData.supply). PopulationConsumptionManager fills it in. Not saved, like the passenger
## numbers of the town. A tool script because TownData, which makes one, is one too.
class_name TownSupply extends RefCounted

## How fast the past fades, in game days: what happened a day ago still counts a good third, two days ago an eighth.
## So one late truck doesn't ruin the figure, and one good delivery doesn't shine forever.
const MEMORY_DAYS: float = 1.0

var _wanted: Dictionary[StringName, float] = {}
var _received: Dictionary[StringName, float] = {}
## Sold since the last end_period(). Counted together with what was wanted in the same time; otherwise even a perfectly
## supplied town would be short of the last hour most of the time.
var _just_sold: Dictionary[StringName, float] = {}


## A shop sold `units` of `good` to residents of this town.
func note_sold(good: StringName, units: float) -> void:
	_just_sold[good] = _just_sold.get(good, 0.0) + units


## `days` game days have passed, in which the residents wanted `wanted` (good → units).
func end_period(wanted: Dictionary[StringName, float], days: float) -> void:
	var kept: float = exp(-days / MEMORY_DAYS)
	for sums: Dictionary[StringName, float] in [_wanted, _received]:
		for good: StringName in sums:
			sums[good] *= kept
	_add(wanted, _wanted)
	_add(_just_sold, _received)
	_just_sold.clear()


## The goods the residents want, sorted by name.
func goods() -> Array[StringName]:
	var found: Array[StringName] = []
	found.assign(_wanted.keys())
	found.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return found


## How much of the wanted `good` they got, 0 to 1; -1 when nobody wants it.
func share_of(good: StringName) -> float:
	var wanted: float = _wanted.get(good, 0.0)
	return minf(1.0, _received.get(good, 0.0) / wanted) if wanted > 0.0 else -1.0


## The same for all goods together, by units: bread counts more than machines, as people want more of it. -1 while
## nobody wants anything.
func share() -> float:
	var wanted: float = 0.0
	var received: float = 0.0
	for good: StringName in _wanted:
		wanted += _wanted[good]
		# Too much of one good doesn't make up for another.
		received += minf(_wanted[good], _received.get(good, 0.0))
	return received / wanted if wanted > 0.0 else -1.0


static func _add(amounts: Dictionary[StringName, float], sums: Dictionary[StringName, float]) -> void:
	for good: StringName in amounts:
		sums[good] = sums.get(good, 0.0) + amounts[good]
