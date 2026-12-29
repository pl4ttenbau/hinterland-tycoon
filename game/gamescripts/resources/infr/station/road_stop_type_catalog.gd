## Reads the kinds of bus and tram stops from game/jsondata/road_stop_types.json.
##
## Kept after the first read, unlike StationFacilityCatalog: StationReach asks for every stop and every home, far too
## often to read a file each time.
class_name RoadStopTypeCatalog extends RefCounted

const PATH := "res://game/jsondata/road_stop_types.json"
## What a stop is when its record names no kind. Until 2026-12-28 this was the only one, so all older stops are shelters.
const DEFAULT_KEY: String = "SHELTER"

static var _types: Dictionary[String, RoadStopType] = {}
static var _is_loaded: bool = false


## All of them, in the order of the JSON.
static func all() -> Array[RoadStopType]:
	_ensure_loaded()
	return _types.values()


static func has(key: String) -> bool:
	_ensure_loaded()
	return _types.has(key)


## The kind with this key. Anything else is a shelter: no key, or one from older maps, where some road stops carry a rail
## type such as STATION_GOODS that never meant anything.
static func get_type(key: String) -> RoadStopType:
	_ensure_loaded()
	return _types[key] if _types.has(key) else _types[DEFAULT_KEY]


## The valid entries of a parsed JSON file by key. What is wrong with the others is added to `problems`.
static func read_types(rows: Variant, problems: Array[String]) -> Dictionary[String, RoadStopType]:
	var result: Dictionary[String, RoadStopType] = {}
	if not rows is Array:
		problems.append("The file must contain an array")
		return result
	for row: Variant in rows:
		var type: RoadStopType = _read(row) if row is Dictionary else null
		if type == null:
			problems.append("Invalid road stop type: %s" % [row])
		elif result.has(type.key):
			problems.append("Duplicate road stop type %s" % type.key)
		else:
			result[type.key] = type
	return result


static func _ensure_loaded() -> void:
	if _is_loaded:
		return
	# Set first: a broken file is reported once, not for every stop.
	_is_loaded = true
	var problems: Array[String] = []
	_types = read_types(JSON.parse_string(FileAccess.get_file_as_string(PATH)), problems)
	if not _types.has(DEFAULT_KEY):
		problems.append("%s is missing; such stops now cost nothing and reach nobody" % DEFAULT_KEY)
		_types[DEFAULT_KEY] = RoadStopType.new()
	for problem: String in problems:
		push_error("%s: %s" % [PATH, problem])


static func _read(row: Dictionary) -> RoadStopType:
	for field: String in ["key", "display_name"]:
		if not row.get(field) is String or row[field].is_empty():
			return null
	for field: String in ["cost", "passenger_reach", "cargo_reach"]:
		var number: Variant = row.get(field)
		if not (number is float or number is int) or number < 0:
			return null
	if not row.get("model_scene_path", "") is String:
		return null
	var type := RoadStopType.new()
	type.key = row.key
	type.display_name = row.display_name
	type.cost = int(row.cost)
	type.passenger_reach = row.passenger_reach
	type.cargo_reach = row.cargo_reach
	type.model_scene_path = row.get("model_scene_path", "")
	return type
