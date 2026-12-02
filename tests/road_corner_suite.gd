extends RefCounted
## Rounded road corners in the scene: the road meshes stop short (RoadWay3D's mesh path), a
## RoadCorner3D draws the rounded piece between them, and road vehicles drive the rounded line
## (RoadVehicleRoute.assign_segments). The roads' own driving paths stay whole.
##
## Fixture: road 1 runs east from (0,0,0) to the corner at (40,0,0), road 2 runs from there 40 m to
## +z. A right angle, so both roads stop 8 m short (see road_joints_suite.test_sharp_corner).

const CORNER := Vector3(40, 0, 0)
const TRIM: float = 8.0

var failures: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	for test: Callable in [test_road_views, test_corner_view, test_route_through_corner, test_route_backwards, test_route_stopping_in_corner]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road corner tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
## The two roads, aligned, each with its view in the tree. Returns [road 1, road 2, view 1, view 2].
func corner_fixture() -> Array:
	var first := road(1, [Vector3.ZERO, Vector3(20, 0, 0), CORNER])
	var second := road(2, [CORNER, Vector3(40, 0, 20), Vector3(40, 0, 40)])
	var roads: Array[RoadData] = [first, second]
	RoadJoints.align(roads)
	var first_view: RoadWay3D = RoadWay3D.of(first)
	var second_view: RoadWay3D = RoadWay3D.of(second)
	tree.root.add_child(first_view)
	tree.root.add_child(second_view)
	return [first, second, first_view, second_view]

func road(num: int, points: Array[Vector3]) -> RoadData:
	var built := RoadData.of(num, "rural_road")
	for pos: Vector3 in points:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

func free_views(fixture: Array) -> void:
	for view: Node in [fixture[2], fixture[3]]:
		if is_instance_valid(view):
			view.free()

## The closest the curve comes to `pos`.
func nearest(curve: Curve3D, pos: Vector3) -> float:
	return curve.sample_baked(curve.get_closest_offset(pos)).distance_to(pos)
#endregion

## The mesh stops short of the corner; the driving path (child 0) keeps the road's whole curve.
func test_road_views() -> bool:
	var fixture: Array = corner_fixture()
	var first: RoadData = fixture[0]
	var first_view: RoadWay3D = fixture[2]
	check(first_view.get_path_3d().curve == first.curve, "The driving path shows the road's own, whole curve")
	var drawn: float = _drawn_length(first_view, first)
	check(absf(drawn - (first.length() - TRIM)) < 0.1, "The mesh stops 8 m before the corner: %.2f m of %.2f m" % [drawn, first.length()])
	# Without its corner the road draws to its end again.
	first.end_corner_trim = 0.0
	first.build_curve()
	drawn = _drawn_length(first_view, first)
	check(absf(drawn - first.length()) < 0.1, "Without a trim the mesh reaches the end again: %.2f m" % drawn)
	free_views(fixture)
	return true

## How far along the road's curve its roadway mesh reaches, from the start.
func _drawn_length(view: RoadWay3D, data: RoadData) -> float:
	var mesh: ArrayMesh = view.get_road_mesh().mesh
	if mesh == null:
		return 0.0
	var reach: float = 0.0
	for point: Vector3 in mesh.surface_get_arrays(RoadMeshBuilder.ROADWAY_SURFACE)[Mesh.ARRAY_VERTEX]:
		reach = maxf(reach, data.curve.get_closest_offset(point))
	return reach

## The corner piece runs from one road's stop point to the other's, looking like the road.
func test_corner_view() -> bool:
	var fixture: Array = corner_fixture()
	var roads: Array[RoadData] = [fixture[0], fixture[1]]
	var corners: Array[RoadCorner] = RoadJoints.corners(roads)
	check(corners.size() == 1, "One rounded corner")
	if corners.size() != 1:
		free_views(fixture)
		return true
	var look: RoadWay3D = fixture[2]
	var view: RoadCorner3D = RoadCorner3D.of(corners[0], look)
	tree.root.add_child(view)
	var shown: Curve3D = view.get_path_3d().curve
	var ends: Array[Vector3] = [shown.get_point_position(0), shown.get_point_position(shown.point_count - 1)]
	check(ends.has(corners[0].stop_point(corners[0].first)) and ends.has(corners[0].stop_point(corners[0].second)),
		"The corner piece spans both stop points")
	check(nearest(shown, CORNER) > 2.5, "The corner piece cuts the corner on the inside")
	var piece: MeshInstance3D = view.get_corner_mesh()
	check(piece.mesh != null and piece.mesh.get_surface_count() == 3, "The corner piece has roadway, shoulders and slopes")
	if piece.mesh != null and piece.mesh.get_surface_count() == 3:
		check(piece.mesh.surface_get_material(RoadMeshBuilder.ROADWAY_SURFACE) == look.get_road_mesh().mesh.surface_get_material(RoadMeshBuilder.ROADWAY_SURFACE),
			"The corner piece uses the road's material")
	check((piece.get_node("Body/Shape") as CollisionShape3D).shape != null, "The corner piece has collision")
	view.free()
	free_views(fixture)
	return true

## Driving road 1 then road 2 end to end: the route takes the rounded line, not the sharp node.
func test_route_through_corner() -> bool:
	var fixture: Array = corner_fixture()
	var first: RoadData = fixture[0]
	var second: RoadData = fixture[1]
	var segments: Array[Dictionary] = [
		{"path": (fixture[2] as RoadWay3D).get_path_3d(), "from": 0.0, "to": first.length()},
		{"path": (fixture[3] as RoadWay3D).get_path_3d(), "from": 0.0, "to": second.length()},
	]
	var route := RoadVehicleRoute.new()
	check(route.assign_segments(segments), "The route through the corner is built")
	check(nearest(route.curve, CORNER) > 2.5, "The route keeps off the sharp corner node: %.2f m from it" % nearest(route.curve, CORNER))
	check(nearest(route.curve, Vector3(32, 0, 0)) < 0.1 and nearest(route.curve, Vector3(40, 0, 8)) < 0.1, "The route passes both stop points")
	check(route.curve.get_baked_length() < first.length() + second.length() - 2.0, "The rounded route is shorter than the sharp one")
	check(is_equal_approx(float(segments[0].to), first.length()), "The caller's segments are not changed")
	free_views(fixture)
	return true

## The same corner driven the other way: road 2 back to its start, then road 1 back to its start.
func test_route_backwards() -> bool:
	var fixture: Array = corner_fixture()
	var first: RoadData = fixture[0]
	var second: RoadData = fixture[1]
	var segments: Array[Dictionary] = [
		{"path": (fixture[3] as RoadWay3D).get_path_3d(), "from": second.length(), "to": 0.0},
		{"path": (fixture[2] as RoadWay3D).get_path_3d(), "from": first.length(), "to": 0.0},
	]
	var route := RoadVehicleRoute.new()
	check(route.assign_segments(segments), "The backwards route is built")
	check(nearest(route.curve, CORNER) > 2.5, "Backwards, the route also keeps off the sharp node")
	var start: Vector3 = route.curve.sample_baked(0.0)
	var finish: Vector3 = route.curve.sample_baked(route.curve.get_baked_length())
	check(start.distance_to(Vector3(40, 0, 40)) < 0.1 and finish.distance_to(Vector3.ZERO) < 0.1, "It runs from road 2's far end to road 1's start")
	free_views(fixture)
	return true

## A route ending 3 m before the corner (inside the trimmed stretch) on road 1 has no corner to round.
func test_route_stopping_in_corner() -> bool:
	var fixture: Array = corner_fixture()
	var first: RoadData = fixture[0]
	var segments: Array[Dictionary] = [{"path": (fixture[2] as RoadWay3D).get_path_3d(), "from": 0.0, "to": first.length() - 3.0}]
	var route := RoadVehicleRoute.new()
	check(route.assign_segments(segments) and absf(route.curve.get_baked_length() - (first.length() - 3.0)) < 0.1,
		"A route that stops before the corner is just the road")
	free_views(fixture)
	return true
