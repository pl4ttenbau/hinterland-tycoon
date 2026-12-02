extends RefCounted
## RoadJoints.align(): roads meeting at a gentle joint leave the shared node along one line, so their
## square-cut mesh ends coincide. Sharp corners and crossings stay untouched (later steps).
## Pure data: roads are built in memory, nothing is spawned.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	for test: Callable in [test_gentle_joint, test_straight_joint, test_sharp_corner, test_hairpin, test_crossing, test_realign, test_grade_kept, test_small_swing, test_fold_keeps_seam, test_texture_chain]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road joint tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## A road through `points`, in order.
func road(num: int, points: Array[Vector3]) -> RoadData:
	var built := RoadData.of(num, "rural_road")
	for pos: Vector3 in points:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

## Direction of a road's curve right at an end, pointing into the road (horizontal): what the mesh's
## cut face is square to. Read from the end handle, which is the exact end tangent; the baked points
## are 0.2 m apart, and near a tight turn their first chord is off by about a degree.
func end_direction(line: RoadData, at_last: bool) -> Vector3:
	var curve: Curve3D = line.ensure_curve()
	var handle: Vector3 = curve.get_point_in(curve.point_count - 1) if at_last else curve.get_point_out(0)
	handle.y = 0.0
	return handle.normalized()

## Road 1 runs east, road 2 continues 20° to the north-east of it: a gentle joint at (40, 0, 0).
func gentle_pair() -> Array[RoadData]:
	var bend := Vector3(cos(deg_to_rad(20.0)), 0, -sin(deg_to_rad(20.0)))
	var corner := Vector3(40, 0, 0)
	return [road(1, [Vector3.ZERO, Vector3(20, 0, 0), corner]), road(2, [corner, corner + bend * 20.0, corner + bend * 40.0])]

func test_gentle_joint() -> bool:
	var roads := gentle_pair()
	var before: float = end_direction(roads[0], true).angle_to(-end_direction(roads[1], false))
	check(before > deg_to_rad(5.0), "Before aligning, the end directions differ (%.1f°)" % rad_to_deg(before))
	check(RoadJoints.align(roads) == 1, "One joint is aligned")
	var after: float = end_direction(roads[0], true).angle_to(-end_direction(roads[1], false))
	check(after < deg_to_rad(0.5), "After aligning, both roads leave the joint along one line (%.2f° apart)" % rad_to_deg(after))
	check(roads[0].end_heading != Vector3.ZERO and roads[0].start_heading == Vector3.ZERO, "Only the joined end of road 1 is fixed")
	check(roads[1].start_heading != Vector3.ZERO and roads[1].end_heading == Vector3.ZERO, "Only the joined end of road 2 is fixed")
	# Halfway: 10° off each road's own direction, so neither road bends much.
	check(absf(rad_to_deg(roads[0].end_heading.angle_to(Vector3.LEFT)) - 10.0) < 1.0, "The shared direction lies halfway between the roads")
	check(roads[0].first_node().position == Vector3.ZERO and roads[1].last_node().position.distance_to(Vector3(40, 0, 0)) > 30.0,
		"Node positions stay where they were")
	return true

## Roads already in line: aligned, and their shape doesn't change.
func test_straight_joint() -> bool:
	var roads: Array[RoadData] = [road(1, [Vector3.ZERO, Vector3(30, 0, 0)]), road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)])]
	var length_before: float = roads[0].length()
	check(RoadJoints.align(roads) == 1, "A straight joint counts as aligned")
	check(absf(roads[0].length() - length_before) < 0.01, "A straight road keeps its length")
	return true

## A right-angle corner is beyond MAX_BEND: no shared heading, but both roads stop 8 m short
## (8 m radius × tan 45°) and a RoadCorner rounds it on the inside.
func test_sharp_corner() -> bool:
	var roads: Array[RoadData] = [road(1, [Vector3.ZERO, Vector3(40, 0, 0)]), road(2, [Vector3(40, 0, 0), Vector3(40, 0, 40)])]
	check(RoadJoints.align(roads) == 1, "A 90° corner is rounded")
	check(not roads[0].has_headings() and not roads[1].has_headings(), "A rounded corner keeps the roads' own end directions")
	check(is_equal_approx(roads[0].end_corner_trim, 8.0) and is_equal_approx(roads[1].start_corner_trim, 8.0),
		"Both roads stop 8 m short: %.2f / %.2f" % [roads[0].end_corner_trim, roads[1].start_corner_trim])
	check(roads[0].start_corner_trim == 0.0 and roads[1].end_corner_trim == 0.0, "The free ends don't stop short")
	var corners: Array[RoadCorner] = RoadJoints.corners(roads)
	check(corners.size() == 1, "corners() finds the rounded corner")
	if corners.size() != 1:
		return true
	var points: Array[Vector3] = corners[0].points()
	var at_first: Vector3 = Vector3(32, 0, 0) if corners[0].first.road == roads[0] else Vector3(40, 0, 8)
	check(points[0].distance_to(at_first) < 0.05, "The rounded line starts where the first road stops: %s" % points[0])
	check((points[1] - points[0]).normalized().dot(corners[0].towards_corner(corners[0].first)) > 0.99,
		"The rounded line leaves the road along its direction (no kink)")
	var nearest: float = INF
	for point: Vector3 in points:
		nearest = minf(nearest, point.distance_to(Vector3(40, 0, 0)))
	# An 8 m circle passes 8·(√2 - 1) ≈ 3.3 m inside the sharp corner.
	check(nearest > 2.5 and nearest < 4.0, "The corner is cut on the inside, about 3.3 m from the node: %.2f m" % nearest)
	check(RoadCorner.between(RoadEnd.of(roads[0], true), RoadEnd.of(roads[1], false)) != null
		and RoadCorner.between(RoadEnd.of(roads[0], false), RoadEnd.of(roads[1], false)) == null,
		"between() finds the corner from its two ends only")
	return true

## A hairpin (160°) would need a circle tighter than the road is wide: it keeps its seam.
func test_hairpin() -> bool:
	var back := Vector3(-cos(deg_to_rad(20.0)), 0, -sin(deg_to_rad(20.0)))
	var roads: Array[RoadData] = [road(1, [Vector3.ZERO, Vector3(40, 0, 0)]), road(2, [Vector3(40, 0, 0), Vector3(40, 0, 0) + back * 40.0])]
	check(RoadJoints.align(roads) == 0, "A hairpin is not rounded")
	check(not roads[0].has_corner_trims() and not roads[1].has_corner_trims(), "A hairpin's roads don't stop short")
	return true

## Three roads at one point are a crossing: no shared headings, even for the two in line; each end
## stops where it clears the others (details in road_crossing_suite) and a patch covers the middle.
func test_crossing() -> bool:
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)]),
		road(3, [Vector3(30, 0, 0), Vector3(30, 0, 30)]),
	]
	check(RoadJoints.align(roads) == 1, "The crossing is handled")
	check(not roads[0].has_headings() and not roads[1].has_headings(), "Roads at a crossing get no shared heading")
	check(roads[0].end_corner_trim > 0.0 and roads[1].start_corner_trim > 0.0 and roads[2].start_corner_trim > 0.0,
		"Every road end at the crossing stops short")
	check(RoadJoints.crossings(roads).size() == 1 and RoadJoints.corners(roads).is_empty(), "One crossing, no corners")
	return true

## Running again after the network changed clears joints that no longer exist, and a repeat run
## gives the same result (it measures the roads' own directions, not the ones it imposed).
func test_realign() -> bool:
	var roads := gentle_pair()
	RoadJoints.align(roads)
	var heading: Vector3 = roads[0].end_heading
	RoadJoints.align(roads)
	check(roads[0].end_heading.is_equal_approx(heading), "Aligning twice gives the same direction")
	var alone: Array[RoadData] = [roads[0]]
	check(RoadJoints.align(alone) == 0 and not roads[0].has_headings(), "A road whose partner is gone gets its free end back")
	var corner: Array[RoadData] = [road(3, [Vector3.ZERO, Vector3(40, 0, 0)]), road(4, [Vector3(40, 0, 0), Vector3(40, 0, 40)])]
	RoadJoints.align(corner)
	var lone_corner_road: Array[RoadData] = [corner[0]]
	RoadJoints.align(lone_corner_road)
	check(not corner[0].has_corner_trims(), "A road whose corner partner is gone draws to its end again")
	return true

## A joint on a slope keeps climbing: only the horizontal direction is shared, the grade stays.
func test_grade_kept() -> bool:
	var bend := Vector3(cos(deg_to_rad(15.0)), 0, -sin(deg_to_rad(15.0)))
	var corner := Vector3(40, 2, 0)
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(20, 1, 0), corner]),
		road(2, [corner, corner + bend * 20.0 + Vector3.UP, corner + bend * 40.0 + Vector3.UP * 2.0]),
	]
	RoadJoints.align(roads)
	var into_road_1: Vector3 = InfrUtils.direction_into(roads[0].ensure_curve(), true, 0.05)
	check(into_road_1.y < -0.02, "Road 1 still falls away from the joint (grade %.3f)" % into_road_1.y)
	return true

## A 30° joint at the end of a long straight segment: the road swings out only a little before the
## joint (the shortest handle that doesn't fold is used, 6 m here, not 8 m or a third of the 60 m).
func test_small_swing() -> bool:
	var bend := Vector3(cos(deg_to_rad(30.0)), 0, -sin(deg_to_rad(30.0)))
	var corner := Vector3(60, 0, 0)
	var roads: Array[RoadData] = [road(1, [Vector3.ZERO, corner]), road(2, [corner, corner + bend * 60.0])]
	check(RoadJoints.align(roads) == 1, "A 30° joint on long segments is aligned")
	var curve: Curve3D = roads[0].ensure_curve()
	var swing: float = 0.0
	for point: Vector3 in curve.get_baked_points():
		swing = maxf(swing, absf(point.z))
	check(swing < 0.75, "Road 1 swings out under 0.75 m before the joint, not the 1.5 m a third-of-segment handle gives: %.2f m" % swing)
	check(RoadJoints.min_radius_near(RoadEnd.of(roads[0], true), 16.0) >= RoadJoints.half_width(roads[0]) + RoadJoints.MIN_RADIUS_MARGIN,
		"The turn stays wider than half the road plus the margin")
	return true

## A node 1 m before the joint leaves no room to turn without folding the mesh: the joint keeps its
## seam, and neither road gets a heading.
func test_fold_keeps_seam() -> bool:
	var bend := Vector3(cos(deg_to_rad(25.0)), 0, -sin(deg_to_rad(25.0)))
	var corner := Vector3(40, 0, 0)
	var roads: Array[RoadData] = [road(1, [Vector3.ZERO, Vector3(39, 0, 0), corner]), road(2, [corner, corner + bend * 40.0])]
	check(RoadJoints.align(roads) == 0, "A joint without room to turn is not aligned")
	check(not roads[0].has_headings() and not roads[1].has_headings(), "Both roads keep free ends")
	return true

## The texture carries on across joints: a straight continuation starts where the first road stops; a
## road drawn the other way round runs reversed; past a rounded corner it continues after the corner's
## length; a road on its own starts at 0.
func test_texture_chain() -> bool:
	# 1 east to (30,0,0); 2 drawn backwards from (60,0,0) to it; 3 on from 2's start, turning north.
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, [Vector3(60, 0, 0), Vector3(30, 0, 0)]),
		road(3, [Vector3(60, 0, 0), Vector3(60, 0, -30)]),
		road(4, [Vector3(200, 0, 0), Vector3(230, 0, 0)]),
	]
	RoadJoints.align(roads)
	var one: RoadData = roads[0]
	var two: RoadData = roads[1]
	var three: RoadData = roads[2]
	check(not one.texture_reversed and is_zero_approx(one.texture_offset), "The first road starts at 0 along its curve")
	check(two.texture_reversed, "Road 2, drawn the other way round, runs reversed")
	var at_joint: float = one.texture_at(one.length())
	var on_two: float = two.texture_at(two.length())
	check(absf(on_two - at_joint) < 0.01, "Road 2 carries on where road 1 stops: %.2f / %.2f" % [on_two, at_joint])
	# Road 2's start, at (60,0,0), is about 60 m along the chain.
	check(absf(two.texture_at(0.0) - (at_joint + two.length())) < 0.01, "and grows on along it: %.2f" % two.texture_at(0.0))
	# Round the corner at (60,0,0): road 3 starts after road 2's stop plus the rounded piece.
	var corners: Array[RoadCorner] = RoadJoints.corners(roads)
	check(corners.size() == 1, "One rounded corner: %d" % corners.size())
	if corners.size() == 1:
		var corner: RoadCorner = corners[0]
		var corner_end: RoadEnd = corner.second if corner.first.road == two else corner.first
		var leaving: RoadEnd = corner.first if corner.first.road == two else corner.second
		var gap: float = corner.curve_from(leaving).get_baked_length()
		var expected: float = two.texture_at(leaving.stop_distance()) + gap
		check(not three.texture_reversed and absf(three.texture_at(corner_end.stop_distance()) - expected) < 0.01,
			"Road 3 carries on after the corner: %.2f / %.2f" % [three.texture_at(corner_end.stop_distance()), expected])
		# The corner piece itself starts at its first road's stop and runs its way.
		var start: float = corner.texture_offset()
		check(absf(start - corner.first.road.texture_at(corner.first.stop_distance())) < 0.001, "The corner starts at its first road's stop")
	check(is_zero_approx(roads[3].texture_offset) and not roads[3].texture_reversed, "A road on its own starts at 0")
	return true
