## A road the player is drawing, see PlannedLine. It starts and ends wherever the player clicks: it needs no other road and can be
## connected later.
##
## A click on another road puts the new road's point exactly on its middle line, and building joins the two there
## (RoadsLoader.build_road()). Green balls show the points of the roads around: a click close to one catches on to it.
@icon("res://assets/icons/nodes_3d/icon_deco.svg")
class_name PlannedRoad extends PlannedLine

const MARKER_SCENE = "res://assets/meshes/markers/infr_end/selected_node.tscn"
## How close to another road or one of its points a click has to be to catch on to it, in metres.
const SNAP_DISTANCE: float = 4.0
## A road is not joined closer to its end than this, in metres, but at the end itself. In a shorter piece between two turnings
## there would be no room for both.
const SHORTEST_PIECE: float = 8.0
## Points this close to the camera are shown, in metres.
const SHOW_DISTANCE: float = 80.0
## They are looked up again after the camera has moved this far, in metres.
const SHOW_STEP: float = 5.0
## Size of their balls compared to the start marker.
const POINT_SCALE: float = 0.5

## The kind of road, a key of road_types.json.
var road_type: String = "rural_road"
## Shows where the road starts. After the first click there is no road to show yet.
var _start_marker: Node3D
var _points := MultiMeshInstance3D.new()
## How many points are shown. Kept here because the hint is already asked for before _points is set up.
var _points_shown: int = 0
## Where the camera was when the points were last looked up.
var _points_from := Vector3.INF


func _ready() -> void:
	super()
	_start_marker = load(MARKER_SCENE).instantiate()
	_start_marker.hide()
	add_child(_start_marker)
	changed.connect(_update_markers)
	_setup_points()


func _process(_delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera != null and not placed and camera.global_position.distance_to(_points_from) >= SHOW_STEP:
		show_points_near(camera.global_position)


#region Drawing
## Exactly on another road if one is close. Otherwise as high above the ground as the roads drawn in the editor.
func _point_for(clicked: Vector3) -> Vector3:
	var joint: Vector3 = nearest_joint(clicked)
	return joint if joint.is_finite() else clicked + Vector3.UP * InfrUtils.GROUND_CLEARANCE


## Out on a wide junction the roads themselves can be too far away to catch on to.
func on_road_clicked(clicked: Vector3) -> bool:
	if not nearest_joint(clicked).is_finite():
		rejected.emit("Click closer to the middle of the road to join it.")
	else:
		on_terrain_clicked(clicked)
	return true


## Where a click at `clicked` joins another road: at one of its points if one is close, else anywhere on its middle line.
## Vector3.INF if there is no road close enough.
func nearest_joint(clicked: Vector3) -> Vector3:
	var node: RoadNode = nearest_node(clicked)
	if node != null:
		return node.position
	var nearest := Vector3.INF
	var best: float = SNAP_DISTANCE
	for road: RoadData in Managers.roads.storage.near(clicked, SNAP_DISTANCE):
		var curve: Curve3D = road.ensure_curve()
		var place: Vector3 = curve.get_closest_point(clicked)
		var distance: float = place.distance_to(clicked)
		if distance > best:
			continue
		best = distance
		nearest = place
		var along: float = curve.get_closest_offset(clicked)
		var rest: float = road.length() - along
		if minf(along, rest) < SHORTEST_PIECE:
			nearest = road.first_node().position if along <= rest else road.last_node().position
	return nearest


## The point of another road that a click at `clicked` catches on to, or null. Measured in all three directions, so a road on
## a bridge overhead doesn't count.
func nearest_node(clicked: Vector3) -> RoadNode:
	var nearest: RoadNode = null
	var best: float = SNAP_DISTANCE
	for road: RoadData in Managers.roads.storage.near(clicked, SNAP_DISTANCE):
		for node: RoadNode in road.nodes:
			var distance: float = node.position.distance_to(clicked)
			if distance <= best:
				best = distance
				nearest = node
	return nearest


func _begin(clicked: Vector3) -> AbstractInfrLine:
	# The real number comes with building, so that a discarded plan doesn't use one up.
	var road := RoadData.of(-1, road_type)
	road.add_node(RoadNode.of(0, clicked, road))
	return road


func _new_node(index: int, point: Vector3) -> AbstractInfrNode:
	return RoadNode.of(index, point, line as RoadData)


func _make_preview() -> InfrLine3D:
	var view: RoadWay3D = RoadWay3D.of(line as RoadData)
	view.name = "RoadConstructionPreview"
	# Neither the player nor clicks may hit a road that isn't there yet. The mesh builds its collision shape anew with
	# every point, so the body stays and is taken off all layers.
	var body: StaticBody3D = view.get_road_mesh().get_node("Body")
	body.collision_layer = 0
	body.collision_mask = 0
	return view


func _update_markers() -> void:
	_points.visible = not placed
	_start_marker.visible = line != null
	if line != null:
		_start_marker.position = line.first_node().position


## All balls are one MultiMesh, since there can be a lot of them in a town.
func _setup_points() -> void:
	var ball: MeshInstance3D = _start_marker.get_node("MeshInstance3D")
	_points.multimesh = MultiMesh.new()
	_points.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_points.multimesh.mesh = ball.mesh
	_points.material_override = ball.get_surface_override_material(0)
	_points.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_points)


## Shows the points of the roads around `place` that the new road can be joined to.
func show_points_near(place: Vector3) -> void:
	_points_from = place
	var found: Array[Vector3] = []
	for road: RoadData in Managers.roads.storage.near(place, SHOW_DISTANCE):
		for node: RoadNode in road.nodes:
			if node.position.distance_to(place) <= SHOW_DISTANCE:
				found.append(node.position)
	_points.multimesh.instance_count = found.size()
	for index: int in found.size():
		_points.multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * POINT_SCALE), found[index]))
	# The hint only mentions the points while there are some.
	var hint_changes: bool = (_points_shown == 0) != found.is_empty()
	_points_shown = found.size()
	if hint_changes:
		changed.emit()
#endregion


#region Price and texts
func price() -> int:
	return roundi(length() * CompanyData.ROAD_METRE_COST)


func caption() -> String:
	if segment_count() == 0:
		return "New road · %s per metre" % DecimalStringHelper.money(CompanyData.ROAD_METRE_COST)
	return "Road · %s m · %s" % [DecimalStringHelper.fixed(length(), 1), DecimalStringHelper.money(price())]
#endregion


## Also says while drawing if a road can't be joined at a point that was clicked.
func details() -> String:
	var text: String = super()
	return Managers.roads.join_problem(line as RoadData) if text.is_empty() and line != null else text


func hint() -> String:
	if placed or _points_shown == 0:
		return super()
	return super() + "\nClick another road to join it · green points catch the click"


#region Building
func build() -> String:
	if segment_count() == 0:
		return "There is no road to build."
	var problem: String = Managers.roads.join_problem(line as RoadData)
	if not problem.is_empty():
		return problem
	var cost: int = price()
	var company := CompanyData.current()
	if company != null and not company.spend(cost):
		return company.spending_error(cost)
	# From here on the road is no longer this plan's.
	var road := line as RoadData
	line = null
	# The preview would follow the curve when the road is joined to its neighbours.
	_preview.free()
	_preview = null
	# As drawn: building may cut the road in two where it crosses another one.
	var drawn: Curve3D = road.curve
	Managers.roads.build_road(road)

	var world: WorldMapScene = Managers.map_spawner.terrain_container
	if is_instance_valid(world):
		world.clear_rail_vegetation(drawn, road.get_road_type().drivable_width_metres / 2.0 + RoadMeshBuilder.SHOULDER_WIDTH)
	Loggie.info("Created road: %s" % road.line_name)
	return ""
#endregion
