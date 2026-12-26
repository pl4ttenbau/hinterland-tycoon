@tool
class_name EditorResidenceRoadPreview extends Node
## Draws a line from the selected house to the road it would connect to.
##
## It follows the house while it is moved, so it must stay cheap: collecting the roads means searching the
## whole map scene, so that happens once when a house is selected, not on every update. A road changed while
## the same house stays selected is seen after selecting the house again.

var _visual: MeshInstance3D
var _elapsed: float = 0.0
## What the line was last drawn for: the house, the map's roads at that time, and the house's exit.
var _house_id: int = 0
var _roads: Array[RoadCurveCandidate] = []
var _origin: Vector3 = Vector3.INF

func _enter_tree() -> void:
	set_process(Engine.is_editor_hint())

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 0.15:
		return
	_elapsed = 0.0
	var world: Node = EditorInterface.get_edited_scene_root()
	var house: Node3D
	for selected: Node in EditorInterface.get_selection().get_selected_nodes():
		# TODO pls explain this better
		var candidate: Node = selected
		while candidate != null and candidate != world:
			if candidate is EditorResidence3D:
				house = candidate
				break
			candidate = candidate.get_parent()
		if house != null:
			break
	if house == null or world == null:
		clear_preview()
		return
	if house.get_instance_id() != _house_id:
		update_for_house(house, world)
	elif ResidenceRoadConnector.exit_for(house) != _origin:
		_draw_connection(house, world)

## Live debug only: does not modify the saved house connection or mark a scene dirty.
func update_for_house(house: Node3D, world: Node) -> void:
	_house_id = house.get_instance_id()
	_roads = ResidenceRoadConnector.prepare_editor_roads(ResidenceRoadConnector.editor_roads(world))
	_draw_connection(house, world)

func _draw_connection(house: Node3D, world: Node) -> void:
	var origin: Vector3 = ResidenceRoadConnector.exit_for(house)
	_origin = origin
	var connection: RoadConnection = ResidenceRoadConnector.find_prepared(origin, _roads)
	if connection == null:
		# Only the line goes: the house may come back into reach of a road.
		_remove_visual()
		return
	var endpoint: Vector3
	for road: RoadCurveCandidate in _roads:
		if road.num == connection.road_num:
			endpoint = road.curve.sample_baked(connection.dist_from_zero)
			break
	_ensure_preview_visual(world)
	_visual.mesh = _create_connection_mesh(origin, endpoint)

func _ensure_preview_visual(world: Node) -> void:
	if is_instance_valid(_visual) and _visual.get_parent() != world:
		_remove_visual()
	if not is_instance_valid(_visual):
		_visual = MeshInstance3D.new()
		_visual.name = "_ResidenceRoadPreview"
		_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color("65e6c4")
		_visual.material_override = material
		world.add_child(_visual) # No owner: never saved into the map.
		_visual.top_level = true
		_visual.global_transform = Transform3D.IDENTITY

func _create_connection_mesh(origin: Vector3, endpoint: Vector3) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	mesh.surface_add_vertex(origin)
	mesh.surface_add_vertex(endpoint)
	for point: Vector3 in [origin, endpoint]:
		for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			mesh.surface_add_vertex(point - axis * 0.2)
			mesh.surface_add_vertex(point + axis * 0.2)
	mesh.surface_end()
	return mesh


func clear_preview() -> void:
	_house_id = 0
	_roads = []
	_origin = Vector3.INF
	_remove_visual()

func _remove_visual() -> void:
	if is_instance_valid(_visual):
		_visual.get_parent().remove_child(_visual)
		_visual.queue_free()
	_visual = null

func _exit_tree() -> void:
	clear_preview()
