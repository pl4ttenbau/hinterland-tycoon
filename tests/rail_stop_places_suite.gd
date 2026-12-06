extends RefCounted
## Train routing step 1: RailStopPlaces, where a train stands at a rail stop. Straight test tracks along
## +x, so distances along the curve equal x and are easy to check.

const TOLERANCE: float = 0.05

var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	for test: StringName in [&"test_centres", &"test_missing", &"test_lead_distance", &"test_lead_place", &"test_targets"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	print("Rail stop places tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
## A straight track along +x through the given x positions, so curve distance == x.
static func line(num: int, xs: Array) -> RailTrackData:
	var track := RailTrackData.new()
	track.num = num
	for index: int in range(xs.size()):
		track.add_node(RailNodeData.of(index, Vector3(xs[index], 0, 0), track), false)
	track.build_curve()
	return track

static func store(tracks: Array) -> RailTrackStore:
	var result := RailTrackStore.new()
	for track: RailTrackData in tracks:
		result.add(track)
	return result

## A rail stop on `track_num` at node `node` plus `offset` metres.
static func stop(track_num: int, node: int, offset: float = 0.0) -> RailStationData:
	var result := RailStationData.new(7, "Town", -1)
	result.track_num = track_num
	result.anchor = LineAnchor.new(node, offset)
	return result

static func near(a: float, b: float) -> bool:
	return absf(a - b) <= TOLERANCE
#endregion

func test_centres() -> bool:
	var track: RailTrackData = line(1, [0, 50, 100])
	var places: Array[TrackStopPoint] = RailStopPlaces.centres(stop(1, 1, 5.0), store([track]))
	check(places.size() == 2, "One place per direction: %d" % places.size())
	if places.size() == 2:
		check(places[0].track == track and near(places[0].offset, 55.0) and places[0].direction == Enums.PathDirection.TRACK_NODES_INCREASE,
			"First the place in node order, at the stop (55 m): %s" % places[0])
		check(places[1].track == track and near(places[1].offset, 55.0) and places[1].direction == Enums.PathDirection.TRACK_NODES_DECREASE,
			"Then against node order, at the same spot: %s" % places[1])
	return true

func test_missing() -> bool:
	var tracks: RailTrackStore = store([line(1, [0, 50, 100])])
	check(RailStopPlaces.centres(stop(2, 1), tracks).is_empty(), "A stop on a track that doesn't exist has no place")
	check(RailStopPlaces.centres(stop(1, 9), tracks).is_empty(), "Nor one whose node is not on the track")
	check(RailStopPlaces.centres(null, tracks).is_empty() and RailStopPlaces.centres(stop(1, 1), null).is_empty(),
		"Nor without a stop or a track store")
	return true

func test_lead_distance() -> bool:
	# A 60 m train whose 12 m locomotive leads: its centre stands 30 − 6 = 24 m ahead of the train's middle.
	check(near(RailStopPlaces.lead_distance(60.0, 6.0), 24.0), "60 m train, 12 m leader: 24 m ahead")
	check(near(RailStopPlaces.lead_distance(12.0, 6.0), 0.0), "A single vehicle: its centre is the middle")
	check(near(RailStopPlaces.lead_distance(0.0, 6.0), 0.0), "Unknown lengths never give a negative distance")
	check(near(RailStopPlaces.lead_distance_of(null), 0.0), "No train: no lead distance")
	return true

func test_lead_place() -> bool:
	var track: RailTrackData = line(1, [0, 50, 100])
	var up: TrackStopPoint = TrackStopPoint.of(track, 50.0, Enums.PathDirection.TRACK_NODES_INCREASE)
	var down: TrackStopPoint = TrackStopPoint.of(track, 50.0, Enums.PathDirection.TRACK_NODES_DECREASE)
	var ahead_up: TrackStopPoint = RailStopPlaces.lead_place(up, 24.0)
	check(near(ahead_up.offset, 74.0) and ahead_up.direction == up.direction and ahead_up.track == track,
		"In node order the leader stands further along: %s" % ahead_up)
	check(near(RailStopPlaces.lead_place(down, 24.0).offset, 26.0), "Against node order it stands further back")
	# Near the end the place is held at the track's end (a terminus against a buffer).
	var near_end: TrackStopPoint = TrackStopPoint.of(track, 90.0, Enums.PathDirection.TRACK_NODES_INCREASE)
	check(near(RailStopPlaces.lead_place(near_end, 24.0).offset, 100.0), "Held at the track end: never beyond 100 m")
	var near_start: TrackStopPoint = TrackStopPoint.of(track, 10.0, Enums.PathDirection.TRACK_NODES_DECREASE)
	check(near(RailStopPlaces.lead_place(near_start, 24.0).offset, 0.0), "And at the start when travelling against node order")
	check(near(RailStopPlaces.lead_place(up, -5.0).offset, 50.0), "A negative distance moves nothing")
	return true

func test_targets() -> bool:
	# Without a train (or with an empty one) the targets are the centres themselves.
	var track: RailTrackData = line(1, [0, 50, 100])
	var targets: Array[TrackStopPoint] = RailStopPlaces.targets_for(null, stop(1, 1), store([track]))
	check(targets.size() == 2 and near(targets[0].offset, 50.0) and near(targets[1].offset, 50.0),
		"No train: both targets lie at the stop")
	return true
