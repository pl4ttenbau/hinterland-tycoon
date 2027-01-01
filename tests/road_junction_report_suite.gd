extends RefCounted
## Road junction report (RoadJunctionReport): the measurements and flags per crossing, the order of the
## rows and the argument checks. The map run itself (tools/roads/roads.sh junctions) is checked by hand.
##
## Roads are rural_road: 5.5 m drivable (2.75 m half width), so a right-angled T's ends stop 3 m out
## (see road_crossing_suite) and its patch is 6 m across.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_scene_tree: SceneTree) -> int:
	GameTypes.ensure_initialized()
	for test: Callable in [test_clean_t, test_step, test_slope, test_acute, test_min_angle, test_order,
			test_joints, test_connection_note, test_arguments]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road junction report tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
func road(num: int, points: Array[Vector3]) -> RoadData:
	var built := RoadData.of(num, "rural_road")
	for pos: Vector3 in points:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

## Roads 1 and 2 in line along x, meeting at (30, y, 0), road 3 leaving there towards +z. `side_lift`
## raises road 3's end at the crossing; `slope` is the main road's rise per metre.
func t_crossing(side_lift: float = 0.0, slope: float = 0.0) -> Dictionary:
	var roads: Array[RoadData] = [
		road(1, [Vector3(0, -30.0 * slope, 0), Vector3(30, 0, 0)]),
		road(2, [Vector3(30, 0, 0), Vector3(60, 30.0 * slope, 0)]),
		road(3, [Vector3(30, side_lift, 0), Vector3(30, side_lift, 30)]),
	]
	RoadJoints.align(roads)
	var crossings: Array[RoadCrossing] = RoadJoints.crossings(roads)
	check(crossings.size() == 1, "The fixture is one crossing: %d" % crossings.size())
	return RoadJunctionReport.measure(crossings[0]) if crossings.size() == 1 else {}
#endregion

## A level right-angled T: three arms 90° apart, no step or tilt, a 6 m patch, nothing flagged.
func test_clean_t() -> bool:
	var row: Dictionary = t_crossing()
	if row.is_empty():
		return true
	check(row.arms == 3, "Three arms: %d" % row.arms)
	check(is_equal_approx(row.min_angle, 90.0), "Arms 90° apart: %.1f" % row.min_angle)
	check(absf(row.step) < 0.001 and absf(row.tilt) < 0.001, "Level: step %.3f, tilt %.3f" % [row.step, row.tilt])
	check(absf(row.size - 6.0) < 0.05, "The patch is 6 m across: %.2f" % row.size)
	check((row.capped as Array).is_empty(), "No end hit its trim limit")
	check((row.flags as Array).is_empty(), "Nothing flagged: %s" % [row.flags])
	check((row.members as Array).size() == 3 and str(row.members[0]).begins_with("1 rural_road end"), "Members named: %s" % [row.members])
	check(RoadJunctionReport.format(row).begins_with("x 30 z 0"), "The line starts with the position: %s" % RoadJunctionReport.format(row))
	return true

## The side road arriving 8 cm higher than the main road is still the same crossing, flagged as a step.
func test_step() -> bool:
	var row: Dictionary = t_crossing(0.08)
	if row.is_empty():
		return true
	check(absf(row.step - 0.08) < 0.001, "Step of 8 cm: %.3f" % row.step)
	check((row.flags as Array).has("step"), "Flagged as step: %s" % [row.flags])
	return true

## A main road rising 10 % across the crossing: its edge points 3 m out on both sides lie 0.6 m apart.
func test_slope() -> bool:
	var row: Dictionary = t_crossing(0.0, 0.1)
	if row.is_empty():
		return true
	check(row.tilt > 0.5 and row.tilt < 0.7, "Tilt about 0.6 m: %.2f" % row.tilt)
	check((row.flags as Array).has("slope") and not (row.flags as Array).has("step"), "Flagged as slope only: %s" % [row.flags])
	return true

## A road leaving 30° off the main road: an acute crossing whose slanted end stops 11.6 m out, so the
## patch is large.
func test_acute() -> bool:
	var slant := Vector3(cos(deg_to_rad(30.0)), 0, sin(deg_to_rad(30.0)))
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(40, 0, 0)]),
		road(2, [Vector3(40, 0, 0), Vector3(80, 0, 0)]),
		road(3, [Vector3(40, 0, 0), Vector3(40, 0, 0) + slant * 40.0]),
	]
	RoadJoints.align(roads)
	var row: Dictionary = RoadJunctionReport.measure(RoadJoints.crossings(roads)[0])
	check(absf(row.min_angle - 30.0) < 1.0, "Smallest angle 30°: %.1f" % row.min_angle)
	check((row.flags as Array).has("acute") and row.size > 10.0, "Flagged acute, with a large patch: %s, %.1f m" % [row.flags, row.size])
	return true

## Neighbouring angles wrap around: arms at 350° and 10° are 20° apart.
func test_min_angle() -> bool:
	var directions: Array[Vector2] = [Vector2.from_angle(deg_to_rad(350.0)), Vector2.from_angle(deg_to_rad(10.0)), Vector2.from_angle(deg_to_rad(180.0))]
	check(absf(RoadJunctionReport.min_angle(directions) - 20.0) < 0.01, "Wraps around 0°: %.2f" % RoadJunctionReport.min_angle(directions))
	check(RoadJunctionReport.min_angle([Vector2.RIGHT] as Array[Vector2]) == 360.0, "One arm has no neighbour")
	return true

## Most flags first, then by x and z.
func test_order() -> bool:
	var rows: Array[Dictionary] = [
		{"position": Vector3(5, 0, 0), "flags": [] as Array[String]},
		{"position": Vector3(9, 0, 0), "flags": ["step"] as Array[String]},
		{"position": Vector3(1, 0, 0), "flags": [] as Array[String]},
		{"position": Vector3(7, 0, 0), "flags": ["step", "slope"] as Array[String]},
	]
	RoadJunctionReport.sort_rows(rows)
	var xs: Array[float] = []
	for row: Dictionary in rows:
		xs.append(row.position.x)
	check(xs == ([7.0, 9.0, 1.0, 5.0] as Array[float]), "Flagged first, then by position: %s" % [xs])
	check(RoadJunctionReport.summary(rows) == "4 crossings, 2 flagged (step 2, slope 1)", "Summary: %s" % RoadJunctionReport.summary(rows))
	return true

## Two-road joints: a gentle bend gets one shared direction and is fine; a right angle between two
## roads too short to round keeps its seam and is flagged.
func test_joints() -> bool:
	var bent := Vector3(cos(deg_to_rad(10.0)), 0, sin(deg_to_rad(10.0)))
	var gentle: Array[RoadData] = [road(1, [Vector3.ZERO, Vector3(40, 0, 0)]), road(2, [Vector3(40, 0, 0), Vector3(40, 0, 0) + bent * 40.0])]
	RoadJoints.align(gentle)
	var row: Dictionary = RoadJunctionReport.measure_joint(RoadMeeting.find_all(gentle)[0])
	check(row.outcome == "aligned" and (row.flags as Array).is_empty(), "A 10° joint is aligned and fine: %s %s" % [row.outcome, row.flags])
	# Measured after alignment, over the last 3 m: both ends already turn towards each other there,
	# so an aligned joint reads less than its 10°.
	check(row.bend > 0.0 and row.bend < 10.0, "Bend below 10° once aligned: %.1f" % row.bend)
	var tight: Array[RoadData] = [road(3, [Vector3.ZERO, Vector3(3, 0, 0)]), road(4, [Vector3(3, 0, 0), Vector3(3, 0, 3)])]
	RoadJoints.align(tight)
	var corner: Dictionary = {}
	for meeting: RoadMeeting in RoadMeeting.find_all(tight):
		if meeting.position.is_equal_approx(Vector3(3, 0, 0)):
			corner = RoadJunctionReport.measure_joint(meeting)
	check(not corner.is_empty() and corner.outcome == "seam" and (corner.flags as Array).has("seam"),
		"A right angle of 3 m roads keeps its seam, flagged: %s" % [corner])
	check(RoadJunctionReport.format(corner).contains("joint  bend 90°  seam"), "Joint line: %s" % RoadJunctionReport.format(corner))
	return true

## Roads that only look connected: a side road ending on a main road's middle needs a repair, three linked ends don't.
func test_connection_note() -> bool:
	var loose: Array = [
		{"num": 1, "type": "rural_road", "points": [{"pos": [0, 0, 0]}, {"pos": [30, 0, 0]}, {"pos": [60, 0, 0]}]},
		{"num": 2, "type": "rural_road", "points": [{"pos": [30, 0, 0]}, {"pos": [30, 0, 30]}]}]
	var note: String = RoadJunctionReport.connection_note(loose)
	check(note.contains("1 road(s) cut"), "An end on a road's middle is told: '%s'" % note)
	check(loose[0].points.size() == 3, "and nothing is changed")
	check(RoadJunctionReport.connection_note(RoadRepair.repair(loose).records).is_empty(), "Once repaired there is nothing to tell")
	return true

## Bad arguments are refused with exit code 2 before anything is read.
func test_arguments() -> bool:
	var report := RoadJunctionReport.new()
	check(report.run(PackedStringArray()) == 2, "No --map")
	check(report.run(PackedStringArray(["--map", "../x"])) == 2, "A path is no map key")
	check(report.run(PackedStringArray(["--map", "mpsb", "--near", "12"])) == 2, "--near needs x,z")
	check(report.run(PackedStringArray(["--map", "mpsb", "--radius", "-5"])) == 2, "--radius must be positive")
	check(report.run(PackedStringArray(["--map", "mpsb", "--wrtie"])) == 2, "Unknown flags are refused")
	return true
