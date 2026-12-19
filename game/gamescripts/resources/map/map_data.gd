class_name MapData extends Resource

## Name of the map's folder under MapPaths.root (world/<key>).
@export var key: String

@export var name: String

## Serialized as an Enums.Location name in mapinfo.json's "loc" field.
@export var loc: Enums.Location

@export var start_pos_xz: Vector2

@export var size_and_pos: MapSizeAndPosData

# Flags
@export var spawn_vehicles: bool

static func of_dict(_dict: Dictionary) -> MapData:
	var location: Variant = _dict.get("loc")
	if not location is String or not Enums.Location.has(location):
		push_error("Map %s has an unknown location: %s" % [_dict.get("key", ""), location])
		return null
	var inst: MapData = MapData.new()
	inst.key = _dict.get("key")
	inst.name = _dict.get("name")
	inst.loc = Enums.Location[location]
	# optional: start pos
	if _dict.has("startPos") && _dict.get("startPos") != null:
		var pos_xz_arr: Array = _dict.get("startPos")
		inst.start_pos_xz = Vector2(pos_xz_arr[0], pos_xz_arr[1])
	# optional: pos & size (raster, gps)
	if _dict.has("sizeAndPos"):
		inst.size_and_pos = MapSizeAndPosData.of_dict(_dict.get("sizeAndPos"))
	# optional: flags
	if _dict.has("spawnVehicles"):
		inst.spawn_vehicles = _dict.get("spawnVehicles")
	return inst

#region Load From File
static func parse(map_key: String) -> MapData:
	var map_info_file_path := build_map_data_json_file_path(map_key)
	var map_dict: Dictionary = get_map_info_dict(map_info_file_path)
	if !map_dict || map_dict.has("error"):
		return null
	return MapData.of_dict(map_dict)

## The centre of a map's geographic box (mapinfo.json sizeAndPos.longLat, stored as [lat, lon]):
## Vector2(latitude, longitude) in degrees, or Vector2(NAN, NAN) when the map has no usable box.
## Reads the JSON on its own, without of_dict(): that needs the Enums autoload, which does not
## exist in the editor, and the sky (DayEnvironment, a tool script) asks for this there too.
static func geo_center(map_key: String) -> Vector2:
	var unknown := Vector2(NAN, NAN)
	if map_key.is_empty() or not FileAccess.file_exists(build_map_data_json_file_path(map_key)):
		return unknown
	var dict: Variant = get_map_info_dict(build_map_data_json_file_path(map_key))
	if not dict is Dictionary:
		return unknown
	var box: Variant = (dict as Dictionary).get("sizeAndPos", {}).get("longLat", null)
	if not box is Dictionary:
		return unknown
	var top_left: Variant = box.get("topLeft")
	var bottom_right: Variant = box.get("bottomRight")
	if not top_left is Array or not bottom_right is Array or top_left.size() != 2 or bottom_right.size() != 2:
		return unknown
	return Vector2((float(top_left[0]) + float(bottom_right[0])) / 2.0,
		(float(top_left[1]) + float(bottom_right[1])) / 2.0)


static func get_map_info_dict(file_path: String) -> Dictionary:
	var file = FileAccess.open(file_path, FileAccess.READ)
	if !file: return {"error": "Cant load map"}
	var content_str: String = file.get_as_text()
	return JSON.parse_string(content_str)
#endregion

#region Map File Paths
static func build_scene_file_path(map_key: String) -> String:
	return MapPaths.mapscene(map_key, "world_%s.tscn" % map_key)

func get_scene_file_path() -> String:
	return MapData.build_scene_file_path(self.key)

func get_preview_image_path() -> String:
	return MapPaths.map_dir(self.key).path_join("preview.png")

static func build_map_data_json_file_path(map_key: String) -> String:
	return MapPaths.json(map_key, "mapinfo")
#endregion 
