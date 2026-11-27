@tool
## The infrastructure domains as named constants instead of a numbered enum.
##
## Each value is a StringName equal to its own constant name (`RAIL == &"RAIL"`), which is also how
## the domain is written in JSON ("domain": "RAIL") and in scenes. Reordering, adding or removing a
## domain therefore never changes what an existing value means, unlike enum indices stored as numbers.
## Compare with `==` or `match`; a String read from JSON compares equal too, but convert it once with
## `from_key()` at the load boundary so dictionaries never mix String and StringName keys.
##
## The class also holds what differs between rail and road by name only: files, labels, default
## types, editor colours and materials, node names. One table instead of `x if domain == ROAD else y`
## switches spread over the code. Real behaviour that differs (crossings for roads, gauge handling for
## rails, ...) stays in the code that does it. Water, air and stationary have no infrastructure tools
## yet; asking for their table values is a programming error and returns empty values (with an error),
## never rail or road data by accident.
class_name EnumInfrDomain extends RefCounted

const RAIL := &"RAIL"
const ROAD := &"ROAD"
const WATER := &"WATER"
const AIR := &"AIR"
const STATIONARY := &"STATIONARY"
## Tram track: its own line type, laid on a host road (see TramTrackData).
const TRAM := &"TRAM"

const ALL: Array[StringName] = [RAIL, ROAD, WATER, AIR, STATIONARY, TRAM]

## Per-domain values. Keys:
## json_stem: file name of the map's catalog, world/<map>/jsondata/<json_stem>.json
## singular / plural / title: wording for messages, history entries and labels
## default_type: record "type" when a new line has none (road type key or rail gauge)
## num_key: field naming the line a stop or depot is anchored to ("trackNum"/"roadNum")
## node_prefix: node name of a line, followed by "_<num>" (RoadWay_12, RailTrack_7), matching runtime nodes
## editor_color: colour of an EditorInfrLine3D
## preview_color: colour of the line being drawn, brighter so it stands out from saved lines
## line_material: material of an EditorInfrLine3D
const _ROWS: Dictionary = {
	RAIL: {
		"json_stem": "tracks",
		"singular": "rail",
		"plural": "rails",
		"title": "Rail",
		"default_type": "NORMAL_GAUGE",
		"num_key": "trackNum",
		"node_prefix": "RailTrack",
		"editor_color": Color.BLACK,
		"preview_color": Color.CYAN,
		"line_material": "res://assets/packed/materials/line3d_rail_track_mat.tres",
	},
	ROAD: {
		"json_stem": "roads",
		"singular": "road",
		"plural": "roads",
		"title": "Road",
		"default_type": "rural_road",
		"num_key": "roadNum",
		"node_prefix": "RoadWay",
		"editor_color": Color.DARK_ORANGE,
		"preview_color": Color.ORANGE,
		"line_material": "res://assets/packed/materials/line3d_roadway_mat.tres",
	},
	## No default_type: all tram track is 1000 mm for now. "tramNum" stays free for tram vehicles.
	## line_material draws each of the two tracks thinly in the editor (EditorTramTracksStore).
	TRAM: {
		"json_stem": "tram_tracks",
		"singular": "tram track",
		"plural": "tram tracks",
		"title": "Tram",
		"num_key": "tramTrackNum",
		"node_prefix": "TramTrack",
		"editor_color": Color.DARK_RED,
		"preview_color": Color.RED,
		"line_material": "res://assets/packed/materials/line3d_tram_track_mat.tres",
	},
}

#region Values
static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL

## The domain for a JSON or metadata value ("RAIL", "ROAD", ...), or &"" when it names none.
## Use at load boundaries, so the rest of the code only ever sees StringName values.
static func from_key(value: Variant) -> StringName:
	return StringName(value) if is_valid(value) else &""

## Inspector hint for an exported domain property (`PROPERTY_HINT_ENUM` with this string).
static func hint_string() -> String:
	return ",".join(PackedStringArray(ALL))
#endregion

#region Lookups
static func json_stem(domain: StringName) -> String:
	return _row(domain).get("json_stem", "")

static func singular(domain: StringName) -> String:
	return _row(domain).get("singular", "")

static func plural(domain: StringName) -> String:
	return _row(domain).get("plural", "")

static func title(domain: StringName) -> String:
	return _row(domain).get("title", "")

static func default_type(domain: StringName) -> String:
	return _row(domain).get("default_type", "")

## Field naming the line a stop is anchored to: "trackNum" for rail, "roadNum" for road.
static func num_key(domain: StringName) -> String:
	return _row(domain).get("num_key", "")

## Node name of line `num`, e.g. "RailTrack_7".
static func node_name(domain: StringName, num: int) -> String:
	return "%s_%d" % [_row(domain).get("node_prefix", "Infr"), num]

static func editor_color(domain: StringName) -> Color:
	return _row(domain).get("editor_color", Color.MAGENTA)

static func preview_color(domain: StringName) -> Color:
	return _row(domain).get("preview_color", Color.MAGENTA)

static func line_material(domain: StringName) -> ShaderMaterial:
	var path: String = _row(domain).get("line_material", "")
	return load(path) as ShaderMaterial if not path.is_empty() else null

## Whether `node` is the EditorObjects container holding this domain's reference lines.
static func is_reference_container(node: Node, domain: StringName) -> bool:
	match domain:
		RAIL:
			return node is GeneratedRailLines
		ROAD:
			return node is GeneratedRoadWays
	return false
#endregion

static func _row(domain: StringName) -> Dictionary:
	if _ROWS.has(domain):
		return _ROWS[domain]
	push_error("No infrastructure tools exist for domain \"%s\"." % domain)
	return {}
