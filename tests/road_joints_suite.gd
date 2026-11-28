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
	for test: Callable in [test_gentle_joint, test_straight_joint, test_sharp_corner, test_crossing, test_realign, test_grade_kept]:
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

## Direction of a road's curve right at an end, pointing into the road: what the mesh's cut face is
## square to. Measured over 5 cm, so it is the end tangent, not the average over the first metres.
func end_direction(line: RoadData, at_last: bool) -> Vector3:
	return InfrUtils.direction_into(line.ensure_curve(), at_last, 0.05, true)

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

## A right-angle corner is beyond MAX_BEND: no headings (rounding sharp corners is a later step).
func test_sharp_corner() -> bool:
	var roads: Array[RoadData] = [road(1, [Vector3.ZERO, Vector3(40, 0, 0)]), road(2, [Vector3(40, 0, 0), Vector3(40, 0, 40)])]
	check(RoadJoints.align(roads) == 0, "A 90° corner is not aligned")
	check(not roads[0].has_headings() and not roads[1].has_headings(), "A 90° corner keeps free ends")
	return true

## Three roads at one point are a crossing: left for the patch mesh, even when two of them are in line.
func test_crossing() -> bool:
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)]),
		road(3, [Vector3(30, 0, 0), Vector3(30, 0, 30)]),
	]
	check(RoadJoints.align(roads) == 0, "A crossing is not aligned")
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
