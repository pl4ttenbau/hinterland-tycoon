@tool
## Validated identity and world position used to create one rail/road stop label.
class_name EditorStopLabelPlacement extends RefCounted

var stop_num: int
var interchange_num: int
var domain: StringName
var node_index: int
## What the sign shows: the plain name, like a real sign on the platform.
var station_name: String
## With the town ("Stralsund-HBF"), for the Scene dock. The plain name until the store sets it.
var full_name: String
var position: Vector3

## JSON conversion and placement validation happen together at the boundary.
static func from_definition(stop: Dictionary, name: String, world_position: Vector3) -> EditorStopLabelPlacement:
	for field: String in ["num", "interchangeNum", "nodeIndex"]:
		if not InterchangeData.is_valid_num(stop.get(field)):
			return null
	if EnumInfrDomain.from_key(stop.get("domain")) not in [EnumInfrDomain.RAIL, EnumInfrDomain.ROAD] or name.strip_edges().is_empty() or not world_position.is_finite():
		return null
	var placement := EditorStopLabelPlacement.new()
	placement.stop_num = int(stop["num"])
	placement.interchange_num = int(stop["interchangeNum"])
	placement.node_index = int(stop["nodeIndex"])
	placement.domain = EnumInfrDomain.from_key(stop["domain"])
	placement.station_name = name
	placement.full_name = name
	placement.position = world_position
	return placement

## What the label is called in the Scene dock: "Stralsund-HBF (Rail 2)". The number is the stop's own, as a station can
## have several. Godot allows no dots and a few other signs in node names; a dot is left out ("Bhf."), the others become "_".
func node_name() -> String:
	return ("%s (%s %d)" % [full_name, EnumInfrDomain.title(domain), stop_num]).replace(".", "").validate_node_name()
