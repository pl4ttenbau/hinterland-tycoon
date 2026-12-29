## The base prices that tests calculate with, so that tuning goods.json doesn't break tests that expect exact amounts:
## one price for each kind of good, as goods.json had them until 2026-12-28. Every run is a process of its own, so this
## changes nothing for other suites. Call it after GameTypes.ensure_initialized().
extends RefCounted

const RAW: float = 150.0
const PROCESSED: float = 250.0
const FOOD_AND_TOOLS: float = 350.0
const MACHINERY: float = 500.0

const RAW_GOODS: Array[StringName] = [&"grains", &"beets", &"lumber", &"gravel", &"oil", &"stone", &"coal", &"ore"]
const FOOD_AND_TOOL_GOODS: Array[StringName] = [&"meat", &"bread", &"alcohol", &"tools"]
const MACHINERY_GOODS: Array[StringName] = [&"weapons", &"machines", &"rail_tracks"]


static func apply() -> void:
	for good: GoodsType in GoodsType.get_all():
		if good.is_cargo():
			good.price = _price_of(StringName(good.key))


static func _price_of(key: StringName) -> float:
	if RAW_GOODS.has(key):
		return RAW
	if FOOD_AND_TOOL_GOODS.has(key):
		return FOOD_AND_TOOLS
	return MACHINERY if MACHINERY_GOODS.has(key) else PROCESSED
