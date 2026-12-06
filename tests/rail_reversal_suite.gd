extends RefCounted
## Train routing step 3: railway paths that turn round where a track leads nowhere (3a: RailNetworkGraph
## built with reverse_at_track_ends, RailRoutePath.reversals), and route sections that may start by reversing in
## place (3b: RailRouteSection).
##
## Fixture, all along +x except the siding:
##   main_in  (0..100) ──switch── main_out (100..200, buffer at 200)
##                          └──── siding (100,0,0 → 180,0,20, buffer at its end)
## main_in's first node is a buffer too. The switch's static arm is main_in.

const TOLERANCE: float = 0.05

var INC: Enums.PathDirection = Enums.PathDirection.TRACK_NODES_INCREASE
var DEC: Enums.PathDirection = Enums.PathDirection.TRACK_NODES_DECREASE

var passed: int = 0
var failures: int = 0
var rails: RailsLoader
var forks: RailJunctionLoader
var main_in: RailTrackData
var main_out: RailTrackData
var siding: RailTrackData

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	_build_fixture()
	for test: StringName in [&"test_graph", &"test_into_siding", &"test_zigzag", &"test_behind_on_same_track", &"test_section"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	_free_fixture()
	print("Rail reversal tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _build_fixture() -> void:
	rails = RailsLoader.new()
	Managers.rails = rails
	forks = RailJunctionLoader.new()
	Managers.forks = forks
	main_in = make_track(1, [Vector3(0, 0, 0), Vector3(100, 0, 0)])
	main_out = make_track(2, [Vector3(100, 0, 0), Vector3(200, 0, 0)])
	siding = make_track(3, [Vector3(100, 0, 0), Vector3(180, 0, 20)])
	make_junction([main_in.nodes[1], main_out.nodes[0], siding.nodes[0]])

func make_track(num: int, points: Array[Vector3]) -> RailTrackData:
	var track := RailTrackData.new()
	track.num = num
	track.infr_type_key = "750_MM"
	for index: int in range(points.size()):
		track.add_node(RailNodeData.of(index, points[index], track), false)
	track.build_curve()
	rails.track_storage.add(track)
	return track

## Join track endpoints at one position. The first listed track is the static root.
func make_junction(legs: Array[RailNodeData]) -> RailJunctionData:
	for node: RailNodeData in legs:
		var leg := RailJunctionArm.new()
		leg.railNode = node
		leg.static_track = legs.size() > 2 and node == legs[0]
		node.fork = leg
		forks.add_new_or_connection(leg)
	var junction: RailJunctionData = legs[0].fork.junction
	junction.setting.init_current_setting()
	return junction

## Break the track ↔ junction cycles, then free the loaders (outside the tree they would leak).
func _free_fixture() -> void:
	for track: RailTrackData in [main_in, main_out, siding]:
		for rail_node: RailNodeData in track.nodes:
			if rail_node.fork != null:
				if rail_node.fork.junction != null:
					rail_node.fork.junction.setting.parent = null
				rail_node.fork.junction = null
				rail_node.fork.railNode = null
				rail_node.fork = null
	Managers.rails = null
	Managers.forks = null
	rails.free()
	forks.free()

func id(track: RailTrackData, direction: Enums.PathDirection) -> int:
	return RailNetworkGraph.vertex_id(track.num, direction)

func plain_graph() -> RailNetworkGraph:
	var graph := RailNetworkGraph.new()
	graph.build(rails.track_storage.get_all())
	return graph

func length_of(track: RailTrackData) -> float:
	return track.curve.get_baked_length()

static func near(a: float, b: float) -> bool:
	return absf(a - b) <= TOLERANCE
#endregion

func test_graph() -> bool:
	var graph: RailNetworkGraph = rails.get_network_graph()
	check(graph.get_successors(id(main_out, INC)) == [id(main_out, DEC)], "At a buffer the train graph turns round")
	check(graph.get_successors(id(main_in, DEC)) == [id(main_in, INC)], "Also at a track's first node")
	check(graph.get_successors(id(main_in, INC)) == [id(main_out, INC), id(siding, INC)], "Where a track goes on, nothing turns round")
	check(plain_graph().get_successors(id(main_out, INC)).is_empty(), "A graph built without reversals (trams) stays as it was")
	check(RailNetworkGraph.is_reversal(id(siding, INC), id(siding, DEC)) and not RailNetworkGraph.is_reversal(id(siding, INC), id(siding, INC))
		and not RailNetworkGraph.is_reversal(id(main_in, INC), id(main_out, INC)), "A reversal is the same track, the other way")
	return true

# Into the siding and back out towards the switch: one reversal at the siding's buffer.
func test_into_siding() -> bool:
	var from: TrackStopPoint = TrackStopPoint.of(main_in, 50.0, INC)
	var to: TrackStopPoint = TrackStopPoint.of(siding, 40.0, DEC)
	check(RailRoutePath.find(plain_graph(), from, to) == null, "Without reversals the siding can't be left again")
	var path: RailRoutePath = RailRoutePath.find(rails.get_network_graph(), from, to)
	check(path != null, "With reversals there is a path")
	if path == null:
		return true
	check(path.vertices == [id(main_in, INC), id(siding, INC), id(siding, DEC)], "In, then back: %s" % [path.vertices])
	check(near(path.length, 50.0 + length_of(siding) + (length_of(siding) - 40.0)), "Length runs to the buffer and back: %.1f" % path.length)
	check(path.reversals.size() == 1 and path.reversals[0].track == siding and near(path.reversals[0].offset, length_of(siding))
		and path.reversals[0].direction == INC, "It turns at the siding's far end")
	check(path.switch_settings.size() == 1 and path.switch_settings[0].movable_track_num == siding.num,
		"Only the switch into the siding is set, the turn sets none")
	return true

# From the main line beyond the switch into the siding: back through the switch, turn at main_in's buffer,
# then forward into the siding.
func test_zigzag() -> bool:
	var from: TrackStopPoint = TrackStopPoint.of(main_out, 50.0, DEC)
	var to: TrackStopPoint = TrackStopPoint.of(siding, 40.0, INC)
	var path: RailRoutePath = RailRoutePath.find(rails.get_network_graph(), from, to)
	check(path != null, "A zig-zag path exists")
	if path == null:
		return true
	check(path.vertices == [id(main_out, DEC), id(main_in, DEC), id(main_in, INC), id(siding, INC)], "Back, turn, forward: %s" % [path.vertices])
	check(path.reversals.size() == 1 and path.reversals[0].track == main_in and near(path.reversals[0].offset, 0.0)
		and path.reversals[0].direction == DEC, "It turns at main_in's first node")
	check(near(path.length, 50.0 + 2.0 * length_of(main_in) + 40.0), "Length: %.1f" % path.length)
	check(path.switch_settings.size() == 1 and path.switch_settings[0].movable_track_num == siding.num
		and path.switch_settings[0].approach_track == main_in, "Arriving on a branch sets nothing; leaving the root sets the siding")
	return true

# A target behind the train on its own track: round via the shorter dead end (the siding), two turns.
func test_behind_on_same_track() -> bool:
	var from: TrackStopPoint = TrackStopPoint.of(main_in, 50.0, INC)
	var to: TrackStopPoint = TrackStopPoint.of(main_in, 20.0, INC)
	var path: RailRoutePath = RailRoutePath.find(rails.get_network_graph(), from, to)
	check(path != null, "A target behind is reached by turning round")
	if path == null:
		return true
	check(path.vertices == [id(main_in, INC), id(siding, INC), id(siding, DEC), id(main_in, DEC), id(main_in, INC)],
		"Through the shorter siding, then back past the start to the buffer: %s" % [path.vertices])
	check(path.reversals.size() == 2, "Two turns: %d" % path.reversals.size())
	check(near(path.length, 50.0 + 2.0 * length_of(siding) + length_of(main_in) + 20.0), "Length: %.1f" % path.length)
	var ahead: RailRoutePath = RailRoutePath.find(rails.get_network_graph(), from, TrackStopPoint.of(main_in, 80.0, INC))
	check(ahead != null and ahead.reversals.is_empty() and near(ahead.length, 30.0), "A target ahead needs no turn")
	return true

## A stop's two places at `offset` on `track`, node order first (as RailStopPlaces gives them).
func both_ways(track: RailTrackData, offset: float) -> Array[TrackStopPoint]:
	var places: Array[TrackStopPoint] = [TrackStopPoint.of(track, offset, INC), TrackStopPoint.of(track, offset, DEC)]
	return places

# A 20 m train on main_in, front at 50 m heading for the switch, rear at 30 m.
func test_section() -> bool:
	var graph: RailNetworkGraph = rails.get_network_graph()
	var front: TrackStopPoint = TrackStopPoint.of(main_in, 50.0, INC)
	var rear: TrackStopPoint = TrackStopPoint.of(main_in, 30.0, DEC)

	var ahead: RailRouteSection = RailRouteSection.plan(graph, front, rear, both_ways(main_out, 50.0))
	check(ahead != null and not ahead.reverse_first and ahead.target.direction == INC and ahead.reversal_count() == 0
		and near(ahead.path.length, 100.0), "A point ahead: straight on, arriving in node order: %s" % ahead)

	var behind: RailRouteSection = RailRouteSection.plan(graph, front, rear, both_ways(main_in, 10.0))
	check(behind != null and behind.reverse_first and behind.start == rear and behind.target.direction == DEC
		and behind.reversal_count() == 1 and near(behind.path.length, 20.0), "A point behind: reverse in place, then 20 m: %s" % behind)
	check(behind != null and near(behind.cost(), 20.0 + RailNetworkGraph.REVERSAL_COST), "Cost: metres plus one reversal")

	var no_turn: RailRouteSection = RailRouteSection.plan(graph, front, null, both_ways(main_in, 10.0))
	check(no_turn != null and not no_turn.reverse_first and no_turn.path.reversals.size() == 1 and no_turn.target.direction == DEC,
		"Not allowed to reverse in place: into the siding, turn at its buffer, arrive against node order: %s" % no_turn)

	# Into the siding from beyond the switch: reversing first saves running to main_out's buffer and back.
	var out_front: TrackStopPoint = TrackStopPoint.of(main_out, 50.0, INC)
	var out_rear: TrackStopPoint = TrackStopPoint.of(main_out, 30.0, DEC)
	var zigzag: RailRouteSection = RailRouteSection.plan(graph, out_front, out_rear, both_ways(siding, 40.0))
	check(zigzag != null and zigzag.reverse_first and zigzag.target.direction == INC and zigzag.reversal_count() == 2,
		"Reverse, back to main_in's buffer, turn, into the siding: %s" % zigzag)

	var empty: Array[TrackStopPoint] = []
	check(RailRouteSection.plan(graph, front, rear, empty) == null, "No places: no section")
	return true
