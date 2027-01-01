## A bus stop or platform the player has placed but not built: the green preview, which stays where it is, and the choices
## made in StationCreatorDialog. Building it goes through StopBuilder, which checks everything again, because the player
## may have spent the money or built another stop in the meantime.
##
## While it stands there, the homes and industries it would serve are tinted (PlannedCatchment), so the player can walk around
## and see what is in and what is out.
@icon("res://assets/icons/nodes_3d/icon_station.svg")
class_name PlannedStop extends BuildPlan

## The sides of the road a stop can serve, in the order R goes through them.
const SIDES: Array[Enums.RoadStopDirection] = [Enums.RoadStopDirection.ROAD_NODES_INCREASE,
	Enums.RoadStopDirection.ROAD_NODES_DECREASE, Enums.RoadStopDirection.BOTH_DIRECTIONS]

## These are the arguments of StopBuilder.build(), explained there.
var placement: Dictionary
var interchange_num: int = -1
var station_name: String = ""
var town_num: int = -1
var station_type: String = ""
var direction := Enums.RoadStopDirection.ROAD_NODES_INCREASE

var _preview: Node3D
var _catchment: PlannedCatchment
var _highlight := CoverageHighlight.new()


func _enter_tree() -> void:
	# Before super(), which shows the texts. Turning the stop doesn't change what it reaches.
	_catchment = PlannedCatchment.of(placement, station_type,
		Managers.interchanges.by_num.get(interchange_num) if is_instance_valid(Managers.interchanges) else null)
	super()
	# After super(), which removes an earlier plan and with it that plan's tint.
	_highlight.show_planned(_catchment)


func _exit_tree() -> void:
	_highlight.clear()
	super()


## Cleared at once and not only when the node is freed, so that the next plan finds the buildings in their own colours.
func discard() -> void:
	_highlight.clear()
	super()


## Takes over the dialog's preview. Its bodies become intangible: the player walks through a stop that isn't there yet.
func take_preview(preview: Node3D) -> void:
	if preview.get_parent() != null:
		preview.get_parent().remove_child(preview)
	for body: CollisionObject3D in preview.find_children("*", "CollisionObject3D", true, false):
		body.collision_layer = 0
		body.collision_mask = 0
	_preview = preview
	add_child(preview)


## Shows the models of a road stop's preview on the side or sides it serves. Also used by the dialog.
static func show_sides(preview: Node3D, served: Enums.RoadStopDirection) -> void:
	preview.get_node("ForwardShelter").visible = served != Enums.RoadStopDirection.ROAD_NODES_DECREASE
	preview.get_node("ReverseShelter").visible = served != Enums.RoadStopDirection.ROAD_NODES_INCREASE


## A stop always lines up with its road or track, so turning it means the other side: a road stop goes through left, right
## and both sides, a platform makes half a turn.
func turn(step: int) -> void:
	if placement.domain == EnumInfrDomain.ROAD:
		direction = SIDES[posmod(SIDES.find(direction) + step, SIDES.size())]
		show_sides(_preview, direction)
		return
	var on_left: bool = placement.get("platform_side", RailStationData.PlatformSide.RIGHT) == RailStationData.PlatformSide.LEFT
	placement.platform_side = RailStationData.PlatformSide.RIGHT if on_left else RailStationData.PlatformSide.LEFT
	_preview.rotate_y(PI)


func hint() -> String:
	return "Enter to build · R or mouse wheel to change the side · Esc to discard"


## Why it can't be built now, or "".
func build_error() -> String:
	return StopBuilder.build_error(placement, interchange_num, station_name, town_num, station_type, direction)


func caption() -> String:
	var what: String = "Platform" if placement.domain == EnumInfrDomain.RAIL else RoadStopTypeCatalog.get_type(station_type).display_name
	return "%s · %s" % [what, DecimalStringHelper.money(StopBuilder.cost(placement.domain, station_type))]


func details() -> String:
	return _catchment.describe()


func build() -> String:
	return StopBuilder.build(placement, interchange_num, station_name, town_num, station_type, direction).get("error", "")
