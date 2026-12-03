class_name InfrTypesLoader extends AbstractGameTypeLoader

const ROAD_CATALOG_PATH := "res://game/jsondata/road_types.json"
## Roadway and shoulder textures the road types name; also the config of tools/roads/textures.sh.
const ROAD_TEXTURES_PATH := "res://game/jsondata/road_textures.json"
const DEFAULT_ROAD_TYPE := "rural_road"
const RAIL_CATALOG_PATH := "res://game/jsondata/rail_types.json"
## Unknown gauges render and measure as standard gauge, as before the catalog existed.
const DEFAULT_RAIL_TYPE := "NORMAL_GAUGE"

func load_types() -> Error:
	var road_definitions: Dictionary[String, RoadType] = {}
	var error: Error = _load_road_types(road_definitions)
	if error != OK:
		return error
	var rail_definitions: Dictionary[String, RailType] = {}
	error = _load_rail_types(rail_definitions)
	if error != OK:
		return error
	var definitions: Array[InfrType] = make_types(rail_definitions)
	error = validate_keys(definitions)
	if error != OK:
		return error
	GameTypes.infr_types = definitions
	GameTypes.road_types = road_definitions
	GameTypes.rail_types = rail_definitions
	self.loading_finished.emit()
	return OK

## Vehicle catalogs validate their usable_infr subtype against these keys.
static func make_types(rail_definitions: Dictionary[String, RailType]) -> Array[InfrType]:
	var infr_types: Array[InfrType] = []
	for rail_type: RailType in rail_definitions.values():
		infr_types.append(InfrType.new(infr_types.size(), rail_type.key, true, rail_type.scene.resource_path))
	# Legacy road key; road vehicles do not name a road subtype.
	infr_types.append(InfrType.new(infr_types.size(), "RURAL_ROAD", false, ""))
	return infr_types

#region Catalog reading
## Both catalogs are JSON arrays of objects; returns null and reports the reason otherwise.
func _read_catalog(path: String, label: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot open %s type catalog: %s" % [label, path])
		return null
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		push_error("Invalid %s type JSON at line %d: %s" % [label, parser.get_error_line(), parser.get_error_message()])
		return null
	if not parser.data is Array:
		push_error("%s type catalog must contain an array" % label.capitalize())
		return null
	return parser.data

static func _is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value)

## Loads the scene and returns an instance for validation; the caller frees it.
static func _preview_scene(scene_path: Variant) -> Node:
	if not scene_path is String or not ResourceLoader.exists(scene_path, "PackedScene"):
		return null
	var scene := load(scene_path) as PackedScene
	return scene.instantiate() if scene != null else null
#endregion

#region Roads
func _load_road_types(definitions: Dictionary[String, RoadType]) -> Error:
	var problems: Array[String] = []
	var textures: Dictionary[String, RoadTexture] = _load_road_textures(problems)
	if textures.is_empty():
		return self.fail(problems[0] if not problems.is_empty() else "No road textures in %s" % ROAD_TEXTURES_PATH)
	var entries: Variant = _read_catalog(ROAD_CATALOG_PATH, "road")
	if entries == null:
		return ERR_INVALID_DATA
	for entry: Variant in entries:
		var definition := _read_road_type(entry, textures)
		if definition == null or definitions.has(definition.key):
			push_error("Invalid or duplicate road type: %s" % str(entry))
			return ERR_INVALID_DATA
		definitions[definition.key] = definition
	if not definitions.has(DEFAULT_ROAD_TYPE):
		push_error("Road type catalog is missing the default type: %s" % DEFAULT_ROAD_TYPE)
		return ERR_INVALID_DATA
	return OK

## The texture entries of ROAD_TEXTURES_PATH, an object keyed by texture name (keys starting with "_"
## are comments and tool settings). Empty, with the reason reported, when the file or an entry is
## broken: a road type must never point at a texture that isn't there. The reason goes into `problems`.
static func _load_road_textures(problems: Array[String]) -> Dictionary[String, RoadTexture]:
	var textures: Dictionary[String, RoadTexture] = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROAD_TEXTURES_PATH))
	if not parsed is Dictionary:
		problems.append("Road texture catalog must be a JSON object: %s" % ROAD_TEXTURES_PATH)
		return textures
	for key: String in parsed:
		if key.begins_with("_"):
			continue
		var entry: Variant = parsed[key]
		var metres: Variant = entry.get("metres") if entry is Dictionary else null
		if not metres is Array or metres.size() != 2 or not _is_number(metres[0]) or not _is_number(metres[1]) \
				or metres[0] <= 0.0 or metres[1] <= 0.0:
			problems.append("Road texture %s needs metres [across, along] above zero" % key)
			textures.clear()
			return textures
		var texture := RoadTexture.of(key, Vector2(metres[0], metres[1]), bool(entry.get("directional", false)))
		var tint: Variant = _tint_of(entry.get("tint", 1.0))
		if tint == null:
			problems.append("Road texture %s: tint must be a number or [r, g, b] from 0 to 2" % key)
			textures.clear()
			return textures
		texture.tint = tint
		if not texture.has_map(RoadTexture.ALBEDO):
			problems.append("Road texture %s has no image at %s; run tools/roads/textures.sh --write %s" % [key, texture.map_path(RoadTexture.ALBEDO), key])
			textures.clear()
			return textures
		textures[key] = texture
	return textures

## A road texture's "tint" as a Color: a number for all three channels, or [r, g, b]. null when
## malformed or outside 0..2 (up to twice as bright is allowed, for a too dark image).
static func _tint_of(value: Variant) -> Variant:
	var channels: Array = [value, value, value] if _is_number(value) else (value as Array if value is Array else [])
	if channels.size() != 3:
		return null
	for channel: Variant in channels:
		if not _is_number(channel) or channel < 0.0 or channel > 2.0:
			return null
	return Color(channels[0], channels[1], channels[2])

func _read_road_type(entry: Variant, textures: Dictionary[String, RoadTexture]) -> RoadType:
	if not entry is Dictionary:
		return null
	var key: Variant = entry.get("key")
	var width: Variant = entry.get("drivable_width_metres")
	var height: Variant = entry.get("mesh_height_metres")
	if not key is String or key.strip_edges().is_empty():
		return null
	if not _is_number(width) or width <= 0.0 or not _is_number(height):
		return null
	# The surfaces of the generated road mesh (RoadMeshBuilder): the roadway's own texture, the shoulder
	# top beside it and the slope down into the terrain.
	var texture: RoadTexture = textures.get(entry.get("texture"))
	var shoulder: RoadTexture = textures.get(entry.get("shoulder"))
	var slope: RoadTexture = textures.get(entry.get("slope"))
	# Optional: what the roadway blends into at its edges; the shoulder top if not given.
	var edge: RoadTexture = textures.get(entry.get("edge", entry.get("shoulder")))
	if texture == null or shoulder == null or slope == null or edge == null:
		push_error("Road type %s needs a texture, a shoulder and a slope from %s" % [key, ROAD_TEXTURES_PATH])
		return null
	var definition := RoadType.new()
	definition.key = key
	definition.texture = texture
	definition.shoulder = shoulder
	definition.slope = slope
	definition.edge = edge
	definition.drivable_width_metres = width
	definition.mesh_height_metres = height
	return definition
#endregion

#region Rails
func _load_rail_types(definitions: Dictionary[String, RailType]) -> Error:
	var entries: Variant = _read_catalog(RAIL_CATALOG_PATH, "rail")
	if entries == null:
		return ERR_INVALID_DATA
	for entry: Variant in entries:
		var definition := _read_rail_type(entry)
		if definition == null or definitions.has(definition.key):
			push_error("Invalid or duplicate rail type: %s" % str(entry))
			return ERR_INVALID_DATA
		definitions[definition.key] = definition
	if not definitions.has(DEFAULT_RAIL_TYPE):
		push_error("Rail type catalog is missing the default type: %s" % DEFAULT_RAIL_TYPE)
		return ERR_INVALID_DATA
	return OK

func _read_rail_type(entry: Variant) -> RailType:
	if not entry is Dictionary:
		return null
	var key: Variant = entry.get("key")
	var gauge: Variant = entry.get("gauge_mm")
	var head_height: Variant = entry.get("rail_head_height_metres")
	# Keys must already be normalized; legacy aliases such as 1067_MM map onto them.
	if not key is String or key.strip_edges().is_empty() or InfrType.normalize_rail_gauge(key) != key:
		return null
	if not _is_number(gauge) or gauge <= 0 or gauge != int(gauge):
		return null
	if not _is_number(head_height) or head_height < 0.0:
		return null
	var preview: Node = _preview_scene(entry.get("scene"))
	if preview == null:
		return null
	var valid_scene: bool = preview is RailTrack3D
	preview.free()
	if not valid_scene:
		return null
	var definition := RailType.new()
	definition.key = key
	definition.scene = load(entry["scene"])
	definition.gauge_mm = int(gauge)
	definition.rail_head_height_metres = head_height
	return definition
#endregion
