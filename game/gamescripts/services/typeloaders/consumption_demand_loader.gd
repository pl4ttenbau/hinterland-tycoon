@tool
## Reads what the residents buy (resident_demand.json): shop kind (EnumShopKind) → good → units per 100 residents and
## game day. IndustryRecipeCatalog fills in the goods of the shops with it, in the game as in the map editor.
##
## Later the peasants and the bourgeois can get a table each here (user, 2026-12-26).
class_name ConsumptionDemandLoader extends RefCounted

const DEMAND_PATH := "res://game/jsondata/resident_demand.json"

## Why read() failed, or "".
var problem: String = ""
var _demand: Dictionary = {}


func read(path: String = DEMAND_PATH) -> Error:
	_demand = {}
	problem = ""
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return _fail(path, "Expected an object of shop kinds.")
	for kind: String in json.data:
		var goods: Variant = json.data[kind]
		if not EnumShopKind.ALL.has(StringName(kind)) or not goods is Dictionary:
			return _fail(path, "Unknown shop kind %s." % kind)
		for good: String in goods:
			var units: Variant = goods[good]
			if not (units is int or units is float) or not is_finite(float(units)) or float(units) <= 0.0:
				return _fail(path, "%s needs an amount above 0." % good)
	_demand = json.data
	return OK


## What 100 residents buy of `good` per game day in this kind of shop; 0 when they don't buy it there.
func units_per_day(kind: StringName, good: String) -> float:
	var goods: Dictionary = _demand.get(String(kind), {})
	return float(goods.get(good, 0.0))


## What 100 residents want per game day in all kinds of shops together: good → units.
func all_units_per_day() -> Dictionary[StringName, float]:
	var sums: Dictionary[StringName, float] = {}
	for kind: String in _demand:
		for good: String in _demand[kind]:
			sums[StringName(good)] = sums.get(StringName(good), 0.0) + float(_demand[kind][good])
	return sums


func _fail(path: String, message: String) -> Error:
	problem = "%s: %s" % [path, message]
	return ERR_INVALID_DATA
