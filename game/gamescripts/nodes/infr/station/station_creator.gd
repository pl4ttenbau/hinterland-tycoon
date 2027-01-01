## Placing a stop during play: finds the road or track under the player, opens the dialog and makes its 3D previews.
## The dialog hands a PlannedStop back to place(): it stays in the world until the player builds it with Enter, through
## StopBuilder, or discards it. The placement is captured before the dialog opens; no authored geometry is edited.
class_name StationCreator extends Node

var _message: Label
var _rail_buildings: Dictionary[String, StationBuildingCatalog] = {}

func action_title(player: BasicFpsPlayer) -> String:
	if is_instance_valid(player) and player.is_inside_tree():
		var placement: Dictionary = placement_at(player.global_position, player.get_rid())
		if placement.get("domain") == EnumInfrDomain.RAIL:
			return "Build platform"
	return "Create stop"


func open_placement_dialog() -> bool:
	if not StopBuilder.is_available() or UiState.current_diag != null or not is_instance_valid(GlobalState.player):
		return false
	if GlobalState.player.control.is_in_vehicle():
		return false
	var player: BasicFpsPlayer = GlobalState.player.walking_body
	if not is_instance_valid(player):
		return false
	# The modal takes over input. Capture the view now so the two road-side
	# choices keep their meaning for the entire confirmation.
	var camera: Camera3D = GlobalState.player.control.active_camera()
	var view_forward: Vector3 = -camera.global_basis.z if is_instance_valid(camera) else Vector3.ZERO
	var placement: Dictionary = placement_at(player.global_position, player.get_rid(), view_forward)
	if placement.is_empty():
		_show_message("Stand on a road or track to create a stop.")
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
	preview.position = placement.position
	var heading: Vector3 = RoadStopsLoader.road_heading(road, placement.offset)
	var scene: PackedScene = RoadStopTypeCatalog.get_type(stop_type).model_scene()
	# Keep both sides ready so switching options only changes visibility.
	for sign: float in [1.0, -1.0]:
		var shelter := scene.instantiate() as RoadStopMesh3D
		shelter.name = "ForwardShelter" if sign > 0.0 else "ReverseShelter"
		shelter.transform = RoadStopMesh3D.roadside_transform(heading, Managers.road_stops.roadside_offset_metres, sign)
		BuildPreview.tint_model(shelter)
		preview.add_child(shelter)
	return preview

func make_rail_preview(placement: Dictionary) -> Node3D:
	var track: AbstractInfrLine = StopBuilder.line_of(placement)
	if track == null or track.curve == null:
		return null
	var model: BuildingMesh3D = make_rail_preview_model("STATION_PASS")
	if model == null:
		return null
	var anchor := Node3D.new()
	anchor.name = "RailPlacementPreview"
	anchor.transform = Transform3D(
		RailStop3D.placement_basis(track.curve, placement.offset, RailStationData.PlatformSide.RIGHT),
		placement.position)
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


## Hit the supporting surface, so a nearby road or a bridge cannot steal placement.
func placement_at(position: Vector3, exclude: RID = RID(), view_forward: Vector3 = Vector3.ZERO) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * 0.5, position - Vector3.UP * 2.0, CollisionLayers.WORLD)
	if exclude.is_valid():
		query.exclude = [exclude]
	var hit: Dictionary = get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
	var surface: Node = hit.get("collider")
	while surface != null and not surface is InfrLine3D:
		surface = surface.get_parent()
	if surface is InfrLine3D:
		# Only road placement uses the view direction.
		return placement_on(surface.get_line(), position, view_forward)
	return {}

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
