extends RefCounted
## RoadMeeting.find_all(): where roads meet, grouped into joints (two ends) and crossings (three or
## more ends, or a road passing through). Pure data: roads are built in memory, nothing is spawned.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	for test: Callable in [test_lone_road, test_corner, test_straight_joint, test_t_at_ends, test_t_through_middle,
			test_x_by_crosses, test_bridge, test_tolerance, test_own_nodes]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road meeting tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## A road through `points`, in order.
func road(num: int, points: Array[Vector3]) -> RoadData:
	var built := RoadData.of(num, "rural_road")
	for pos: Vector3 in points:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

func find(roads: Array[RoadData]) -> Array[RoadMeeting]:
	return RoadMeeting.find_all(roads)

## A single road has two dead ends and no meeting.
func test_lone_road() -> bool:
	check(find([road(1, [Vector3.ZERO, Vector3(40, 0, 0)])]).is_empty(), "A lone road's dead ends are no meetings")
	return true

## Two roads ending at one point at a right angle: one JOINT bending about 90°.
func test_corner() -> bool:
	var a := road(1, [Vector3.ZERO, Vector3(20, 0, 0), Vector3(40, 0, 0)])
	var b := road(2, [Vector3(40, 0, 0), Vector3(40, 0, 20), Vector3(40, 0, 40)])
	var meetings := find([a, b])
	check(meetings.size() == 1, "A corner is one meeting, got %d" % meetings.size())
	if meetings.size() != 1:
		return true
	var corner: RoadMeeting = meetings[0]
	check(corner.kind() == RoadMeeting.Kind.JOINT, "Two road ends make a joint")
	check(corner.has_end(1, true) and corner.has_end(2, false), "The corner holds road 1's last and road 2's first node")
	check(absf(corner.bend() - PI / 2.0) < deg_to_rad(3.0), "A right-angle corner bends 90°, got %.1f°" % rad_to_deg(corner.bend()))
	check(corner.ends[0].away().dot(Vector3.LEFT) > 0.99, "Road 1 leaves the corner westwards")
	return true

## Two roads in line: a JOINT that does not bend.
func test_straight_joint() -> bool:
	var meetings := find([road(1, [Vector3.ZERO, Vector3(30, 0, 0)]), road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)])])
	check(meetings.size() == 1 and meetings[0].kind() == RoadMeeting.Kind.JOINT, "Two roads in line make a joint")
	check(meetings.size() == 1 and meetings[0].bend() < deg_to_rad(1.0), "A straight joint does not bend")
	return true

## Three road ends at one point: a CROSSING, and bend() is only for joints.
func test_t_at_ends() -> bool:
	var meetings := find([
		road(1, [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)]),
		road(3, [Vector3(30, 0, 0), Vector3(30, 0, 30)]),
	])
	check(meetings.size() == 1, "A T of three road ends is one meeting, got %d" % meetings.size())
	if meetings.size() == 1:
		check(meetings[0].kind() == RoadMeeting.Kind.CROSSING and meetings[0].ends.size() == 3, "Three ends make a crossing")
		check(meetings[0].bend() == 0.0, "A crossing has no bend")
	return true

## A side road ending at the middle node of a main road, with no RoadCross recorded: still a crossing.
func test_t_through_middle() -> bool:
	var main := road(1, [Vector3.ZERO, Vector3(30, 0, 0), Vector3(60, 0, 0)])
	var side := road(2, [Vector3(30, 0, 0), Vector3(30, 0, 30)])
	var meetings := find([main, side])
	check(meetings.size() == 1, "A T at a middle node is one meeting, got %d" % meetings.size())
	if meetings.size() == 1:
		var t: RoadMeeting = meetings[0]
		check(t.kind() == RoadMeeting.Kind.CROSSING, "A road passing through makes a crossing")
		check(t.ends.size() == 1 and t.through.size() == 1 and t.through[0] == main.nodes[1], "The main road passes through at its middle node")
	return true

## Two roads crossing at shared middle nodes, found through their RoadCross records (no ends there).
func test_x_by_crosses() -> bool:
	var a := road(1, [Vector3(-30, 0, 0), Vector3.ZERO, Vector3(30, 0, 0)])
	var b := road(2, [Vector3(0, 0, -30), Vector3.ZERO, Vector3(0, 0, 30)])
	var to_b: Array[int] = [2]
	var to_a: Array[int] = [1]
	RoadCross.of(a.nodes[1], to_b)
	RoadCross.of(b.nodes[1], to_a)
	var meetings := find([a, b])
	check(meetings.size() == 1, "An X of two passing roads is one meeting, got %d" % meetings.size())
	if meetings.size() == 1:
		check(meetings[0].kind() == RoadMeeting.Kind.CROSSING and meetings[0].ends.is_empty(), "An X has no ends")
		check(meetings[0].through.size() == 2, "Both roads pass through, each once")
	return true

## A road ending above another road's end (a bridge ramp above a road) does not meet it: heights count.
func test_bridge() -> bool:
	var meetings := find([road(1, [Vector3.ZERO, Vector3(30, 0, 0)]), road(2, [Vector3(30, 6, 0), Vector3(30, 6, 30)])])
	check(meetings.is_empty(), "Roads 6 m apart in height do not meet")
	return true

## Within RoadPathfinder.JOIN_TOLERANCE ends meet; a little further they don't, like routing.
func test_tolerance() -> bool:
	var near := RoadMeeting.JOIN_TOLERANCE * 0.5
	var far := RoadMeeting.JOIN_TOLERANCE * 2.0
	check(find([road(1, [Vector3.ZERO, Vector3(30, 0, 0)]), road(2, [Vector3(30 + near, 0, 0), Vector3(30, 0, 30)])]).size() == 1,
		"Ends within the tolerance meet")
	check(find([road(1, [Vector3.ZERO, Vector3(30, 0, 0)]), road(2, [Vector3(30 + far, 0, 0), Vector3(30, 0, 30)])]).is_empty(),
		"Ends beyond the tolerance do not meet")
	return true

## A road whose middle node lies within the tolerance of its own end does not pass through its corner.
func test_own_nodes() -> bool:
	var a := road(1, [Vector3.ZERO, Vector3(10, 0, 0), Vector3(10.05, 0, 0)])
	var b := road(2, [Vector3(10.05, 0, 0), Vector3(10.05, 0, 20)])
	var meetings := find([a, b])
	check(meetings.size() == 1 and meetings[0].kind() == RoadMeeting.Kind.JOINT, "A road's own middle node does not turn its corner into a crossing")
	return true
