## A road the player is drawing, see PlannedLine. It starts and ends wherever the player clicks: it needs no other road and can be
## connected later.
@icon("res://assets/icons/nodes_3d/icon_deco.svg")
class_name PlannedRoad extends PlannedLine

const MARKER_SCENE = "res://assets/meshes/markers/infr_end/selected_node.tscn"

## The kind of road, a key of road_types.json.
var road_type: String = "rural_road"
## Shows where the road starts. After the first click there is no road to show yet.
var _start_marker: Node3D


func _ready() -> void:
	super()
	_start_marker = load(MARKER_SCENE).instantiate()
	_start_marker.hide()
	add_child(_start_marker)
	changed.connect(_update_start_marker)


#region Drawing
## As high above the ground as the roads drawn in the editor.
func _point_for(clicked: Vector3) -> Vector3:
	return clicked + Vector3.UP * InfrUtils.GROUND_CLEARANCE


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


func _update_start_marker() -> void:
	_start_marker.visible = line != null
	if line != null:
		_start_marker.position = line.first_node().position
#endregion


#region Price and texts
func price() -> int:
	return roundi(length() * CompanyData.ROAD_METRE_COST)


func caption() -> String:
	if segment_count() == 0:
		return "New road · %s per metre" % DecimalStringHelper.money(CompanyData.ROAD_METRE_COST)
	return "Road · %s m · %s" % [DecimalStringHelper.fixed(length(), 1), DecimalStringHelper.money(price())]
#endregion


#region Building
func build() -> String:
	if segment_count() == 0:
		return "There is no road to build."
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
	Managers.roads.build_road(road)

	var world: WorldMapScene = Managers.map_spawner.terrain_container
	if is_instance_valid(world):
		world.clear_rail_vegetation(road.curve, road.get_road_type().drivable_width_metres / 2.0 + RoadMeshBuilder.SHOULDER_WIDTH)
	Loggie.info("Created road: %s" % road.line_name)
	return ""
#endregion
