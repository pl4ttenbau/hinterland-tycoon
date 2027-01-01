## Placing a stop during play: lets it follow the player's view (StopAim), opens the dialog and makes its 3D previews.
## The dialog hands a PlannedStop back to place(): it stays in the world until the player builds it with Enter, through
## StopBuilder, or discards it. The placement is captured before the dialog opens; no authored geometry is edited.
class_name StationCreator extends Node

## How far away the player can place a stop by looking, in metres.
const AIM_DISTANCE: float = 80.0
## How far beside the road or track they may look, e.g. at the pavement where the shelter goes.
const AIM_MARGIN: float = 6.0
## How far beside it they may stand: on its shoulder.
const STAND_MARGIN: float = 2.0
## While aiming, only the lines around the player are searched. They are collected again after this many metres.
const LINES_STEP: float = 20.0

var _message: Label
## The roads and tracks in aiming distance, and where the player was when they were collected.
var _lines: Array[AbstractInfrLine] = []
var _lines_at := Vector3.INF
var _rail_buildings: Dictionary[String, StationBuildingCatalog] = {}

func action_title(player: BasicFpsPlayer) -> String:
	if is_instance_valid(player) and player.is_inside_tree():
		var placement: Dictionary = placement_at(player.global_position)
		if placement.get("domain") == EnumInfrDomain.RAIL:
			return "Build platform"
	return "Create stop"


## Starts building a stop: a green one follows the player's view until Enter (StopAim), then the dialog opens.
func start_aiming() -> bool:
	if not _can_build() or UiState.current_diag != null:
		return false
	_lines_at = Vector3.INF
	var aim := StopAim.new()
	aim.name = "StopAim"
	aim.creator = self
	aim.rejected.connect(_show_message)
	add_child(aim)
	aim.follow(aimed_placement())
	return true


func _can_build() -> bool:
	return StopBuilder.is_available() and is_instance_valid(GlobalState.player) \
		and not GlobalState.player.control.is_in_vehicle() and is_instance_valid(GlobalState.player.walking_body)


## Where a stop would stand now: on the road or track the player looks at, else on the one they stand on. Empty if neither.
func aimed_placement() -> Dictionary:
	if not _can_build():
		return {}
	var player: BasicFpsPlayer = GlobalState.player.walking_body
	if not _lines_at.is_finite() or _lines_at.distance_to(player.global_position) > LINES_STEP:
		_lines_at = player.global_position
		_lines = LineFinder.lines_around(_lines_at, AIM_DISTANCE + AIM_MARGIN + LINES_STEP)
	var camera: Camera3D = GlobalState.player.control.active_camera()
	if not is_instance_valid(camera):
		return placement_at(player.global_position)
	var forward: Vector3 = -camera.global_basis.z
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, camera.global_position + forward * AIM_DISTANCE, CollisionLayers.WORLD)
	query.exclude = [player.get_rid()]
	var hit: Dictionary = get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var line: AbstractInfrLine = LineFinder.nearest_of(_lines, hit.position, AIM_MARGIN)
		if line != null:
			return placement_on(line, hit.position, forward)
	return placement_at(player.global_position, forward)


## Opens the dialog for a stop at `placement`, as StopAim captured it: the place stays the same while it is open.
func open_placement_dialog(placement: Dictionary) -> bool:
	if not _can_build() or UiState.current_diag != null:
		return false
	var problem: String = StopBuilder.placement_error(placement)
	if not problem.is_empty():
		_show_message(problem)
		return false
	var dialog: StationCreatorDialog = StationCreatorDialog.create(self, placement)
	if dialog == null:
		_show_message("The stop preview is unavailable.")
		return false
	add_child(dialog)
	return true


## Puts a planned stop into the world. It replaces an earlier plan.
func place(plan: PlannedStop) -> void:
	plan.rejected.connect(_show_message)
	add_child(plan)


## Instance the art only, that of a kind of stop (a key of RoadStopTypeCatalog). The actual stop owns signs and inventory.
func make_road_preview(placement: Dictionary, stop_type: String = RoadStopTypeCatalog.DEFAULT_KEY) -> Node3D:
	var road := StopBuilder.line_of(placement) as RoadData
	if road == null:
		return null
	var preview := Node3D.new()
	preview.name = "RoadPlacementPreview"
	var scene: PackedScene = RoadStopTypeCatalog.get_type(stop_type).model_scene()
	# Keep both sides ready so switching options only changes visibility.
	for sign: float in [1.0, -1.0]:
		var shelter := scene.instantiate() as RoadStopMesh3D
		shelter.name = "ForwardShelter" if sign > 0.0 else "ReverseShelter"
		BuildPreview.tint_model(shelter)
		preview.add_child(shelter)
	move_preview(preview, placement)
	return preview


## The preview for a stop on a road or a track, of the usual kind.
func make_preview(placement: Dictionary) -> Node3D:
	return make_rail_preview(placement) if placement.domain == EnumInfrDomain.RAIL else make_road_preview(placement)


## Puts an existing preview to another place on a line of the same domain, lined up with it.
func move_preview(preview: Node3D, placement: Dictionary) -> void:
	var line: AbstractInfrLine = StopBuilder.line_of(placement)
	if line == null:
		return
	if line is RoadData:
		preview.position = placement.position
		var heading: Vector3 = RoadStopsLoader.road_heading(line, placement.offset)
		var beside: float = Managers.road_stops.roadside_offset_metres
		preview.get_node("ForwardShelter").transform = RoadStopMesh3D.roadside_transform(heading, beside, 1.0)
		preview.get_node("ReverseShelter").transform = RoadStopMesh3D.roadside_transform(heading, beside, -1.0)
	else:
		preview.transform = Transform3D(
			RailStop3D.placement_basis(line.curve, placement.offset, RailStationData.PlatformSide.RIGHT), placement.position)


func make_rail_preview(placement: Dictionary) -> Node3D:
	var track: AbstractInfrLine = StopBuilder.line_of(placement)
	if track == null or track.curve == null:
		return null
	var model: BuildingMesh3D = make_rail_preview_model("STATION_PASS")
	if model == null:
		return null
	var anchor := Node3D.new()
	anchor.name = "RailPlacementPreview"
	move_preview(anchor, placement)
	anchor.add_child(model)
	var marker := MeshInstance3D.new()
	marker.name = "StopMarker"
	var sphere := SphereMesh.new()
	sphere.radius = 0.18
	sphere.height = 0.36
	marker.mesh = sphere
	marker.position.y = 0.25
	BuildPreview.tint_model(marker)
	marker.hide()
	anchor.add_child(marker)
	return anchor


func make_rail_preview_model(station_type: String) -> BuildingMesh3D:
	var scenes: StationBuildingCatalog = _rail_platform(station_type)
	if scenes == null:
		return null
	var instance: Node = scenes.preview_scene.instantiate()
	if not instance is BuildingMesh3D:
		instance.free()
		return null
	var model := instance as BuildingMesh3D
	model.name = "PlatformModel"
	BuildPreview.tint_model(model)
	return model


func _rail_platform(station_type: String) -> StationBuildingCatalog:
	if not _rail_buildings.has(station_type):
		var scenes: StationBuildingCatalog = StationBuildingCatalog.rail_platform(station_type)
		if scenes != null:
			_rail_buildings[station_type] = scenes
	return _rail_buildings.get(station_type)


## A stop where someone stands at `position`: on the road or track there, at most on its shoulder. Empty if there is none.
func placement_at(position: Vector3, view_forward: Vector3 = Vector3.ZERO) -> Dictionary:
	var line: AbstractInfrLine = LineFinder.nearest(position, STAND_MARGIN)
	# Only road placement uses the view direction.
	return placement_on(line, position, view_forward) if line != null else {}

func placement_on(infrastructure: AbstractInfrLine, position: Vector3, view_forward: Vector3 = Vector3.ZERO) -> Dictionary:
	if infrastructure.curve == null or infrastructure.curve.get_point_count() < 2:
		return {}
	var road := infrastructure as RoadData
	var offset: float = infrastructure.curve.get_closest_offset(position)
	var center: Vector3 = infrastructure.curve.sample_baked(offset)
	var nodes: Array = infrastructure.get_nodes()
	var nearest_index: int = 0
	var nearest_distance: float = INF
	for index: int in nodes.size():
		var distance: float = position.distance_squared_to(nodes[index].position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_index = index
	var placement := {"domain": EnumInfrDomain.ROAD if road != null else EnumInfrDomain.RAIL, "infrastructure_num": infrastructure.num,
		"offset": offset, "node_index": nearest_index, "origin": position,
		"position": center}
	if road != null:
		var heading: Vector3 = RoadStopsLoader.road_heading(road, offset)
		var increasing := Enums.RoadStopDirection.ROAD_NODES_INCREASE
		var decreasing := Enums.RoadStopDirection.ROAD_NODES_DECREASE
		# Default to the player's physical side. Facing the other way changes
		# that side's label, while routing still uses the stored road direction.
		placement.direction = decreasing if (position - center).dot(heading.cross(Vector3.UP)) < 0.0 else increasing
		# Use the road direction closest to the captured view. Exact perpendicular
		# views have no preferred direction, so use the increasing direction there.
		placement.right_direction = decreasing if heading.dot(view_forward) < -0.0001 else increasing
	return placement

func _show_message(message: String) -> void:
	if not is_instance_valid(_message):
		var canvas := CanvasLayer.new()
		add_child(canvas)
		_message = Label.new()
		_message.position = Vector2(24, 80)
		canvas.add_child(_message)
	_message.text = message
	_message.show()
	get_tree().create_timer(3.0).timeout.connect(func():
		if is_instance_valid(_message):
			_message.hide())
