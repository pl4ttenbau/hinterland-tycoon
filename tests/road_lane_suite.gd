extends RefCounted
## Right-hand lanes for road vehicles (lanes plan 1): RoadVehicleRoute.assign_segments() shifts the
## driven line right of the road's centre by RoadVehicleRoute.lane_offset(), so vehicles driving a
## road both ways pass each other. Narrow roads stay single-lane (centre) for wide vehicles.
##
## Fixtures: a straight 40 m road running east from the origin, the right-angle corner of
## road_corner_suite (road 1 east to (40,0,0), road 2 from there 40 m to +z), and the T crossings of
## road_crossing_suite (ends trimmed 3 m, so turns across the patch are tighter than the lane offset
## allows without care).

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
	for test: Callable in [test_lane_offset, test_straight_both_ways, test_no_lanes_by_default, test_narrow_road, test_corner,
			test_turns_across_crossing, test_sharp_joins, test_uturn_lanes]:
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

## Road views in the tree for `roads`, after aligning their joints like the loader does.
func views_of(roads: Array[RoadData]) -> Array[RoadWay3D]:
	RoadJoints.align(roads)
	var views: Array[RoadWay3D] = []
	for built: RoadData in roads:
		views.append(RoadWay3D.of(built))
		tree.root.add_child(views[-1])
	return views

func free_all(views: Array[RoadWay3D]) -> void:
	for view: RoadWay3D in views:
		view.free()

## Checks that `lane` only ever moves forward along `centre` (no loop driven backwards), starts and
## ends beside the centre route's ends, and keeps at least `least` metres from `avoid` (a sharp node).
func check_turn(name: String, centre: RoadVehicleRoute, lane: RoadVehicleRoute, avoid: Vector3, least: float) -> void:
	check(centre != null and lane != null, "%s: both routes are built" % name)
	if centre == null or lane == null:
		return
	var previous: float = -INF
	var backwards: float = 0.0
	var at: float = 0.0
	while at <= lane.curve.get_baked_length():
		var along: float = centre.curve.get_closest_offset(lane.curve.sample_baked(at))
		backwards = maxf(backwards, previous - along)
		previous = maxf(previous, along)
		at += 0.25
	check(backwards < 0.3, "%s: the lane never runs back along the route (worst %.2f m)" % [name, backwards])
	var ends: Array[float] = [0.0, centre.curve.get_baked_length()]
	var lane_ends: Array[float] = [0.0, lane.curve.get_baked_length()]
	for index: int in 2:
		var gap: float = centre.curve.sample_baked(ends[index]).distance_to(lane.curve.sample_baked(lane_ends[index]))
		check(absf(gap - BUS_LANE) < 0.05, "%s: the lane %s beside the route (%.2f m off)" % [name, "starts" if index == 0 else "ends", gap])
	check(nearest(lane.curve, avoid) >= least, "%s: the lane keeps %.2f m off the node (%.2f m)" % [name, least, nearest(lane.curve, avoid)])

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

## At a T of three ends (roads 1 and 2 in line along x meeting at (30,0,0), road 3 leaving towards
## +z) every end stops only 3 m out: a right turn across the patch has a ~3 m radius, less than two
## lane offsets. Turning right (east → south) and left (north → west) both stay forward-only.
func test_turns_across_crossing() -> bool:
	var roads: Array[RoadData] = [
		road(1, "rural_road", [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, "rural_road", [Vector3(30, 0, 0), Vector3(60, 0, 0)]),
		road(3, "rural_road", [Vector3(30, 0, 0), Vector3(30, 0, 30)]),
	]
	var views: Array[RoadWay3D] = views_of(roads)
	var node := Vector3(30, 0, 0)
	var right: Array[Dictionary] = [
		{"path": views[0].get_path_3d(), "from": 0.0, "to": roads[0].length()},
		{"path": views[2].get_path_3d(), "from": 0.0, "to": roads[2].length()},
	]
	# Right of a right turn lies the inside of the corner, away from the node.
	check_turn("Right turn across the crossing", drive(right, -1.0), drive(right, BUS_HALF), node, 0.5)
	var left: Array[Dictionary] = [
		{"path": views[2].get_path_3d(), "from": roads[2].length(), "to": 0.0},
		{"path": views[0].get_path_3d(), "from": roads[0].length(), "to": 0.0},
	]
	# A left turn's lane runs on the outside, close past the node: still on the patch, so no distance
	# to check there.
	check_turn("Left turn across the crossing", drive(left, -1.0), drive(left, BUS_HALF), node, 0.0)
	free_all(views)
	return true

## Two roads at a right angle whose corner is not rounded, as where roads are too short for it: the route turns sharply at
## the node. The shifted lane must not loop.
func test_sharp_joins() -> bool:
	var roads: Array[RoadData] = [
		road(1, "rural_road", [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, "rural_road", [Vector3(30, 0, 0), Vector3(30, 0, 30)]),
	]
	# Without views_of(), which would round the corner.
	var views: Array[RoadWay3D] = []
	for built: RoadData in roads:
		views.append(RoadWay3D.of(built))
		tree.root.add_child(views[-1])
	var node := Vector3(30, 0, 0)
	var right: Array[Dictionary] = [
		{"path": views[0].get_path_3d(), "from": 0.0, "to": roads[0].length()},
		{"path": views[1].get_path_3d(), "from": 0.0, "to": roads[1].length()},
	]
	check_turn("Sharp right turn", drive(right, -1.0), drive(right, BUS_HALF), node, 0.5)
	var left: Array[Dictionary] = [
		{"path": views[1].get_path_3d(), "from": roads[1].length(), "to": 0.0},
		{"path": views[0].get_path_3d(), "from": roads[0].length(), "to": 0.0},
	]
	# A left turn's lane runs round the outside, where an unrounded corner has no road. There the ground probe pulls it in,
	# at most to the node itself, so no distance to check.
	check_turn("Sharp left turn", drive(left, -1.0), drive(left, BUS_HALF), node, 0.0)
	free_all(views)
	return true

## A bus that drove east on the right-hand lane and stopped 3 m before the road end turns left round
## the end into the westbound lane, never swinging further out than the two lanes. Without a lane
## (narrow road) the old teardrop still rejoins at the entry position.
func test_uturn_lanes() -> bool:
	var fixture: Array = straight()
	var length: float = (fixture[0] as RoadData).length()
	var path: Path3D = (fixture[1] as RoadWay3D).get_path_3d()
	var start := Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP, true), Vector3(length - 3.0, 0.6, BUS_LANE))
	var turn := RoadVehicleUTurn.new()
	check(turn.build(start, path, length, 1.25, BUS_LANE), "The lane U-turn builds")
	if turn.curve != null:
		var total: float = turn.curve.get_baked_length()
		var finish: Transform3D = turn.sample(total)
		check(turn.sample(0).is_equal_approx(start), "It starts at the entry pose without a jump")
		check(finish.origin.distance_to(Vector3(length - 3.0, 0.6, -BUS_LANE)) < 0.05, "It ends in the westbound lane beside the entry: %s" % finish.origin)
		check(finish.basis.z.dot(Vector3.LEFT) > 0.99, "It ends facing west")
		var widest: float = 0.0
		var farthest: float = 0.0
		var at: float = 0.0
		while at <= total:
			var point: Vector3 = turn.curve.sample_baked(at)
			widest = maxf(widest, absf(point.z))
			farthest = maxf(farthest, point.x)
			at += 0.1
		check(widest <= BUS_LANE + 0.05, "It stays between the lanes: %.2f m from the centre at most" % widest)
		check(farthest <= length + BUS_LANE + 0.05, "It reaches no further past the end than a lane offset: %.2f m" % (farthest - length))
	var plain := RoadVehicleUTurn.new()
	var centred := Transform3D(start.basis, Vector3(length - 3.0, 0.6, 0.0))
	check(plain.build(centred, path, length, 1.25) and plain.sample(plain.curve.get_baked_length()).origin.distance_to(centred.origin) < 0.05,
		"Without a lane the old turn still rejoins at its entry position")
	(fixture[1] as Node).free()
	return true
