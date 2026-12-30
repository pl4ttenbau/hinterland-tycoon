## Reads the buildings for stations from game/jsondata/station_facilities.json. A new one needs an entry there, a scene
## with a StationFacility3D root and a Constructable child, and a button in build_option_list.tscn.
class_name StationFacilityCatalog extends RefCounted

const PATH := "res://game/jsondata/station_facilities.json"


## The building with this key, or null (with an error in the log) if there is none or its entry is broken.
static func find(key: String) -> StationFacilityType:
	for facility: StationFacilityType in load_all():
		if facility.key == key:
			return facility
	push_error("No station facility %s in %s" % [key, PATH])
	return null


## All of them. Broken entries are left out and reported.
static func load_all() -> Array[StationFacilityType]:
	var result: Array[StationFacilityType] = []
	var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not rows is Array:
		push_error("%s must contain an array" % PATH)
		return result
	for row: Variant in rows:
		var facility: StationFacilityType = _read(row) if row is Dictionary else null
		if facility == null:
			push_error("Invalid station facility in %s: %s" % [PATH, row])
		else:
			result.append(facility)
	return result


static func _read(row: Dictionary) -> StationFacilityType:
	for field: String in ["key", "display_name", "scene_path", "preview_scene_path"]:
		if not row.get(field) is String or row[field].is_empty():
			return null
	var benefit: Variant = row.get("benefit")
	if not benefit is Dictionary:
		return null
	for number: Variant in [row.get("cost"), benefit.get("patience_minutes", 0.0), benefit.get("passenger_room", 0.0), benefit.get("cargo_room", 0.0),
			benefit.get("passenger_reach", 0.0), benefit.get("cargo_reach", 0.0), benefit.get("join_reach", 0.0)]:
		if not (number is float or number is int) or number < 0:
			return null
	var facility := StationFacilityType.new()
	facility.key = row.key
	facility.display_name = row.display_name
	facility.scene_path = row.scene_path
	facility.preview_scene_path = row.preview_scene_path
	facility.construction_cost = int(row.cost)
	facility.benefit = StationBenefit.of(benefit.get("patience_minutes", 0.0) * 60.0, benefit.get("passenger_room", 0.0),
		benefit.get("cargo_room", 0.0), benefit.get("passenger_reach", 0.0), benefit.get("cargo_reach", 0.0),
		benefit.get("join_reach", 0.0))
	return facility
