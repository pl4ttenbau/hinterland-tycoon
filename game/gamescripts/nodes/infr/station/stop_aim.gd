## The first part of building a stop: a green stop that follows the player's view along roads and tracks. Enter holds it there
## and opens StationCreatorDialog, which replaces this by a PlannedStop. Cancelling the dialog goes back to aiming.
##
## It looks like the usual kind, a shelter or a passenger platform; the dialog offers the others.
@icon("res://assets/icons/nodes_3d/icon_station.svg")
class_name StopAim extends BuildPlan

## The catchment is only worked out again after the stop has moved this far, in metres.
const CATCHMENT_STEP: float = 1.0

var creator: StationCreator
## Where the stop is now, see StationCreator.placement_on(). Empty while no road or track is in sight.
var placement: Dictionary = {}
var _preview: Node3D
var _preview_domain: StringName
var _catchment: PlannedCatchment
var _highlight := CoverageHighlight.new()
## Where _catchment was worked out.
var _catchment_at := Vector3.INF
## The view the stop was last moved for.
var _view: Transform3D


func _exit_tree() -> void:
	_highlight.clear()
	super()


func discard() -> void:
	_highlight.clear()
	super()


## In physics frames, because looking for the ground asks the physics.
func _physics_process(_delta: float) -> void:
	if UiState.build_plan != self:
		return
	# The open dialog shows a preview of its own.
	visible = not UiState.is_world_input_blocked()
	var camera: Camera3D = GlobalState.player.control.active_camera() if is_instance_valid(GlobalState.player) else null
	# Nothing to do while the player stands still and looks at the same place.
	if not visible or (is_instance_valid(camera) and camera.global_transform.is_equal_approx(_view)):
		return
	if is_instance_valid(camera):
		_view = camera.global_transform
	follow(creator.aimed_placement())


## Moves the preview to `place`, or hides it if that is empty.
func follow(place: Dictionary) -> void:
	var was_empty: bool = placement.is_empty()
	var same: bool = was_empty == place.is_empty() and (was_empty or (place.position.is_equal_approx(placement.position)
		and place.get("direction") == placement.get("direction") and place.infrastructure_num == placement.infrastructure_num
		and place.domain == placement.domain))
	placement = place
	if same:
		return
	if place.is_empty():
		if is_instance_valid(_preview):
			_preview.hide()
		_highlight.clear()
		_catchment = null
		_catchment_at = Vector3.INF
		changed.emit()
		return
	_show_preview()
	if _catchment == null or _catchment_at.distance_to(place.position) >= CATCHMENT_STEP:
		var nearby: Array[InterchangeData] = StopBuilder.nearby_interchanges(place.origin)
		_catchment = PlannedCatchment.of(place, _station_type(), nearby[0] if not nearby.is_empty() else null)
		_catchment_at = place.position
		_highlight.show_planned(_catchment)
		changed.emit()


func _show_preview() -> void:
	if not is_instance_valid(_preview) or _preview_domain != placement.domain:
		if is_instance_valid(_preview):
			_preview.free()
		_preview = creator.make_preview(placement)
		_preview_domain = placement.domain
		if _preview == null:
			return
		for body: CollisionObject3D in _preview.find_children("*", "CollisionObject3D", true, false):
			body.collision_layer = 0
			body.collision_mask = 0
		add_child(_preview)
	else:
		creator.move_preview(_preview, placement)
	if placement.domain == EnumInfrDomain.ROAD:
		PlannedStop.show_sides(_preview, placement.direction)
	_preview.show()


func _station_type() -> String:
	return RoadStopTypeCatalog.DEFAULT_KEY if placement.domain == EnumInfrDomain.ROAD else RailPlatformOptions.STATION_TYPES[0]


func caption() -> String:
	if placement.is_empty():
		return "Look at a road or track"
	return "Stop on %s" % ("a road" if placement.domain == EnumInfrDomain.ROAD else "a track")


func details() -> String:
	return _catchment.describe() if _catchment != null else ""


func hint() -> String:
	return "Enter to place · Esc to cancel"


## Opens the dialog and keeps aiming, so that there is something to go back to. Placing the stop there replaces this plan.
func confirm() -> void:
	if placement.is_empty():
		rejected.emit("Look at a road or track to place the stop.")
		return
	creator.open_placement_dialog(placement)
