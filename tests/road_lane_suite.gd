extends RefCounted
## Right-hand lanes for road vehicles (lanes plan 1): RoadVehicleRoute.assign_segments() shifts the
## driven line right of the road's centre by RoadVehicleRoute.lane_offset(), so vehicles driving a
## road both ways pass each other. Narrow roads stay single-lane (centre) for wide vehicles.
##
## Fixtures: a straight 40 m road running east from the origin, and the right-angle corner of
## road_corner_suite (road 1 east to (40,0,0), road 2 from there 40 m to +z).

## Half the width of a 2.5 m bus.
const BUS_HALF: float = 1.25
## Lane offset of that bus on a rural road (5.5 m wide): a quarter of the width.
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
	for test: Callable in [test_lane_offset, test_straight_both_ways, test_no_lanes_by_default, test_narrow_road, test_corner]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road lane tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
func road(num: int, type_key: String, points: Array[Vector3]) -> RoadData:
	var built := RoadData.of(num, type_key)
	for pos: Vector3 in points:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

## A road with its view in the tree. Returns [road, view].
func straight(type_key: String = "rural_road") -> Array:
	var built := road(1, type_key, [Vector3.ZERO, Vector3(20, 0, 0), Vector3(40, 0, 0)])
	var view: RoadWay3D = RoadWay3D.of(built)
	tree.root.add_child(view)
	return [built, view]

## The route a vehicle of `half_width` (negative: no lanes) drives along `segments`, or null.
func drive(segments: Array[Dictionary], half_width: float) -> RoadVehicleRoute:
	var route := RoadVehicleRoute.new()
	route.vehicle_half_width = half_width
	return route if route.assign_segments(segments) else null

## The closest the curve comes to `pos`.
func nearest(curve: Curve3D, pos: Vector3) -> float:
	return curve.sample_baked(curve.get_closest_offset(pos)).distance_to(pos)
#endregion

## The offset rule: a quarter of the width, pulled in to keep the vehicle on the road, 0 when too narrow.
func test_lane_offset() -> bool:
	check(is_equal_approx(RoadVehicleRoute.lane_offset(5.5, BUS_HALF), BUS_LANE), "A bus on a rural road drives a quarter of the width right")
	check(is_equal_approx(RoadVehicleRoute.lane_offset(4.8, BUS_HALF), 4.8 * 0.5 - BUS_HALF - RoadVehicleRoute.LANE_EDGE_MARGIN),
		"On a cobblestone road the bus is pulled in to keep its side on the road")
	check(RoadVehicleRoute.lane_offset(3.6, BUS_HALF) == 0.0, "A mud road is single-lane for a bus")
	check(is_equal_approx(RoadVehicleRoute.lane_offset(3.6, 0.85), 0.85), "A 1.7 m car still gets a lane on a mud road")
	check(RoadVehicleRoute.lane_offset(0.0, BUS_HALF) == 0.0 and RoadVehicleRoute.lane_offset(5.5, -1.0) == 0.0, "Unknown width or vehicle: centre")
	for width: float in [3.34, 3.6, 4.8, 5.5]:
		for half: float in [0.85, 1.0, BUS_HALF]:
			var offset: float = RoadVehicleRoute.lane_offset(width, half)
			check(offset + half <= width * 0.5 - RoadVehicleRoute.LANE_EDGE_MARGIN + 0.0001, "Never over the edge: %.2f m road, %.2f m half width" % [width, half])
			check(offset <= RoadVehicleRoute.MAX_LANE_OFFSET, "Within the stop slack: %.2f m" % offset)
	return true

## Eastwards the bus keeps to the south side (+z, right of east), westwards to the north side.
func test_straight_both_ways() -> bool:
	var fixture: Array = straight()
	var length: float = (fixture[0] as RoadData).length()
	var path: Path3D = (fixture[1] as RoadWay3D).get_path_3d()
	var east: RoadVehicleRoute = drive([{"path": path, "from": 0.0, "to": length}], BUS_HALF)
	var west: RoadVehicleRoute = drive([{"path": path, "from": length, "to": 0.0}], BUS_HALF)
	check(east != null and west != null, "Both directions are built")
	if east != null and west != null:
		check(nearest(east.curve, Vector3(20, 0, BUS_LANE)) < 0.05, "Eastwards the bus drives %.3f m south of the centre" % BUS_LANE)
		check(nearest(west.curve, Vector3(20, 0, -BUS_LANE)) < 0.05, "Westwards it drives %.3f m north of the centre" % BUS_LANE)
		check(east.curve.sample_baked(0.0).distance_to(Vector3(0, 0, BUS_LANE)) < 0.05, "The lane starts beside the road's start")
		var mid_east: Vector3 = east.curve.sample_baked(east.curve.get_closest_offset(Vector3(20, 0, 0)))
		var mid_west: Vector3 = west.curve.sample_baked(west.curve.get_closest_offset(Vector3(20, 0, 0)))
		check(mid_east.distance_to(mid_west) > 2.0 * BUS_HALF, "Two buses pass with room between them: %.2f m apart" % mid_east.distance_to(mid_west))
		check(absf(east.curve.get_baked_length() - length) < 0.1, "A straight lane is as long as the road")
	(fixture[1] as Node).free()
	return true

## Without a vehicle width (previews, the legacy whole-road API) the centre line is driven as before.
func test_no_lanes_by_default() -> bool:
	var fixture: Array = straight()
	var length: float = (fixture[0] as RoadData).length()
	var path: Path3D = (fixture[1] as RoadWay3D).get_path_3d()
	var plain: RoadVehicleRoute = drive([{"path": path, "from": 0.0, "to": length}], -1.0)
	check(plain != null and nearest(plain.curve, Vector3(20, 0, 0)) < 0.01, "No vehicle width: the centre line")
	var legacy := RoadVehicleRoute.new()
	legacy.vehicle_half_width = BUS_HALF
	check(legacy.assign([path]) and nearest(legacy.curve, Vector3(20, 0, 0)) < 0.01, "assign() always drives the centre")
	(fixture[1] as Node).free()
	return true

## A bus on a mud road keeps to the centre; a small car gets its lane there.
func test_narrow_road() -> bool:
	var fixture: Array = straight("mud_road")
	var length: float = (fixture[0] as RoadData).length()
	var path: Path3D = (fixture[1] as RoadWay3D).get_path_3d()
	var bus: RoadVehicleRoute = drive([{"path": path, "from": 0.0, "to": length}], BUS_HALF)
	var car: RoadVehicleRoute = drive([{"path": path, "from": 0.0, "to": length}], 0.85)
	check(bus != null and nearest(bus.curve, Vector3(20, 0, 0)) < 0.01, "The bus drives the centre of a mud road")
	check(car != null and nearest(car.curve, Vector3(20, 0, 0.85)) < 0.05, "The car keeps right on it")
	(fixture[1] as Node).free()
	return true

## Through the right-angle corner (a right turn east → south) the lane follows both roads and the
## rounded corner, staying the lane offset away from the centre route everywhere.
func test_corner() -> bool:
	var first := road(1, "rural_road", [Vector3.ZERO, Vector3(20, 0, 0), Vector3(40, 0, 0)])
	var second := road(2, "rural_road", [Vector3(40, 0, 0), Vector3(40, 0, 20), Vector3(40, 0, 40)])
	var roads: Array[RoadData] = [first, second]
	RoadJoints.align(roads)
	var views: Array[RoadWay3D] = [RoadWay3D.of(first), RoadWay3D.of(second)]
	for view: RoadWay3D in views:
		tree.root.add_child(view)
	var segments: Array[Dictionary] = [
		{"path": views[0].get_path_3d(), "from": 0.0, "to": first.length()},
		{"path": views[1].get_path_3d(), "from": 0.0, "to": second.length()},
	]
	var centre: RoadVehicleRoute = drive(segments, -1.0)
	var lane: RoadVehicleRoute = drive(segments, BUS_HALF)
	check(centre != null and lane != null, "Both routes through the corner are built")
	if centre != null and lane != null:
		check(nearest(lane.curve, Vector3(20, 0, BUS_LANE)) < 0.05, "On road 1 the bus keeps south of the centre")
		# Southwards (+z), right is west (-x).
		check(nearest(lane.curve, Vector3(40 - BUS_LANE, 0, 20)) < 0.05, "On road 2 it keeps west of the centre")
		var worst: float = 0.0
		var at: float = 0.0
		while at < lane.curve.get_baked_length():
			worst = maxf(worst, absf(nearest(centre.curve, lane.curve.sample_baked(at)) - BUS_LANE))
			at += 0.5
		check(worst < 0.15, "The lane stays %.3f m from the centre route everywhere, corner included (worst error %.3f m)" % [BUS_LANE, worst])
		check(lane.curve.get_baked_length() < centre.curve.get_baked_length(), "A right turn's lane is shorter than the centre route")
	for view: RoadWay3D in views:
		view.free()
	return true
