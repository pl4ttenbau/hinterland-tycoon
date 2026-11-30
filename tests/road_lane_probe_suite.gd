extends RefCounted
## The lane ground probe (lanes plan 5): RoadVehicleRoute.keep_right() with a physics space pulls a
## lane in where there is no road under it, first to half the offset, then to the centre. It needs
## built road collision, so this suite waits for physics, unlike road_lane_suite.
##
## Fixture: a straight rural road (5.5 m drivable; its mesh, shoulders included, is 7 m wide and
## carries the collision) running 40 m east from the origin.

const BUS_HALF: float = 1.25
const BUS_LANE: float = 1.375

var failures: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	for test: StringName in [&"test_probe", &"test_pull_in", &"test_normal_lane", &"test_looks_past_obstacles"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)
	print("Road lane probe tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
## A straight rural road view in the tree, its collision built.
func straight() -> RoadWay3D:
	var built := RoadData.of(1, "rural_road")
	for pos: Vector3 in [Vector3.ZERO, Vector3(20, 0, 0), Vector3(40, 0, 0)]:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	var view: RoadWay3D = RoadWay3D.of(built)
	tree.root.add_child(view)
	await settle()
	return view

func settle() -> void:
	# PathMesh3D rebuilds in internal process; physics sees it the following tick.
	for frame: int in range(4):
		await tree.process_frame
	await tree.physics_frame

func space_of(node: Node3D) -> PhysicsDirectSpaceState3D:
	return node.get_world_3d().direct_space_state

## A centre line along the fixture road, a point per metre, every point to be shifted by `shift`.
func centre_line() -> Curve3D:
	var line := Curve3D.new()
	for x: int in range(5, 36):
		line.add_point(Vector3(x, 0, 0))
	return line

func shifts(count: int, shift: float) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(count)
	result.fill(shift)
	return result

## How far right of the eastbound centre line (+z) the middle of `curve` lies.
func side_at_middle(curve: Curve3D) -> float:
	return curve.sample_baked(curve.get_closest_offset(Vector3(20, 0, 0))).z
#endregion

func test_probe() -> bool:
	var view: RoadWay3D = await straight()
	var space: PhysicsDirectSpaceState3D = space_of(view)
	check(RoadVehicleRoute.is_road_under(space, Vector3(20, 0, 0)), "Road under the centre line")
	check(RoadVehicleRoute.is_road_under(space, Vector3(20, 0, 2.5)), "Road under a point inside the drivable strip")
	check(not RoadVehicleRoute.is_road_under(space, Vector3(20, 0, 6.0)), "No road 6 m to the side")
	check(not RoadVehicleRoute.is_road_under(space, Vector3(60, 0, 0)), "No road past the road's end")
	check(not RoadVehicleRoute.is_road_under(space, Vector3(20, 2.0, 0)), "A road 2 m below the probed height doesn't count")
	view.free()
	return true

## A shift that runs off the road is halved where half fits, and dropped to the centre where not.
func test_pull_in() -> bool:
	var view: RoadWay3D = await straight()
	var space: PhysicsDirectSpaceState3D = space_of(view)
	var line: Curve3D = centre_line()
	var count: int = line.point_count
	check(absf(side_at_middle(RoadVehicleRoute.keep_right(line, shifts(count, 2.0), space)) - 2.0) < 0.01, "A lane on the road is kept")
	check(absf(side_at_middle(RoadVehicleRoute.keep_right(line, shifts(count, 5.0), space)) - 2.5) < 0.01, "A lane off the road is halved when half fits")
	check(absf(side_at_middle(RoadVehicleRoute.keep_right(line, shifts(count, 8.0), space))) < 0.01, "A lane far off the road goes back to the centre")
	check(absf(side_at_middle(RoadVehicleRoute.keep_right(line, shifts(count, 8.0))) - 8.0) < 0.01, "Without a space nothing is probed")
	# Past the road's end there is nothing under the centre line either: nothing to judge, kept as is.
	var beyond := Curve3D.new()
	for x: int in range(50, 60):
		beyond.add_point(Vector3(x, 0, 0))
	var kept: Curve3D = RoadVehicleRoute.keep_right(beyond, shifts(beyond.point_count, 8.0), space)
	check(absf(kept.get_point_position(5).z - 8.0) < 0.01, "With no road under the centre the probe changes nothing")
	view.free()
	return true

## A bus route on the built road keeps its ordinary lane: the probe only acts where it must.
func test_normal_lane() -> bool:
	var view: RoadWay3D = await straight()
	var length: float = view.road.length()
	var route := RoadVehicleRoute.new()
	route.vehicle_half_width = BUS_HALF
	var segments: Array[Dictionary] = [{"path": view.get_path_3d(), "from": 0.0, "to": length}]
	check(route.assign_segments(segments), "The route is built")
	check(route.curve != null and absf(side_at_middle(route.curve) - BUS_LANE) < 0.05, "The bus keeps its %.3f m lane" % BUS_LANE)
	view.free()
	return true

## Something solid above the road (a bridge deck, a tram) is looked past to the road below it.
func test_looks_past_obstacles() -> bool:
	var view: RoadWay3D = await straight()
	var deck := StaticBody3D.new()
	deck.collision_layer = CollisionLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 0.3, 10)
	shape.shape = box
	deck.add_child(shape)
	deck.position = Vector3(20, 1.5, 0)
	tree.root.add_child(deck)
	await settle()
	var space: PhysicsDirectSpaceState3D = space_of(view)
	check(RoadVehicleRoute.is_road_under(space, Vector3(20, 0, 1.375)), "The road under a deck is still found")
	check(not RoadVehicleRoute.is_road_under(space, Vector3(20, 0, 6.0)), "Beside the road the deck alone is no road")
	deck.free()
	view.free()
	return true
