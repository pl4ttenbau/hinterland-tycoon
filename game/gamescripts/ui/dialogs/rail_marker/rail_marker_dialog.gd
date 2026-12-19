## Names a rail waypoint and chooses which side of the track its sign stands on. The location is captured
## before opening (RailMarkerTool.placement_at()), so naming never moves the marker.
class_name RailMarkerDialog extends PlacementNameDialog

const SCENE_PATH := "res://scenes/ui/dialogs/rail_marker/rail_marker_dialog.tscn"
const PLACEMENT_TOOL = preload("res://game/gamescripts/nodes/marker/rail_marker_tool.gd")

## Option order in the side selector, relative to where the player stands.
enum Choice { MY_SIDE, OTHER_SIDE }

var tool: PLACEMENT_TOOL
var placement: Dictionary

static func create(source: PLACEMENT_TOOL, position: Dictionary) -> RailMarkerDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as RailMarkerDialog
	dialog.tool = source
	dialog.placement = position.duplicate()
	return dialog

func _ready() -> void:
	_choice.select(Choice.MY_SIDE)
	super()

func default_name() -> String:
	return "Marker %d" % tool.rails.markers.next_num()

## Translate the choice relative to the player into a side along the track's node order.
func selected_side() -> RailMarkerData.SignSide:
	var my_side: RailMarkerData.SignSide = placement.side
	if _choice.selected == Choice.OTHER_SIDE:
		return RailMarkerData.SignSide.LEFT if my_side == RailMarkerData.SignSide.RIGHT else RailMarkerData.SignSide.RIGHT
	return my_side

## Places the marker and closes with its number, or explains why it cannot.
func submit() -> String:
	if not is_instance_valid(tool):
		return "The track is no longer available."
	var marker: RailMarkerData = tool.place(placement, _name.text, selected_side())
	if marker == null:
		return "The track has changed. Close this dialog and place again."
	close_with(marker.num)
	return ""
