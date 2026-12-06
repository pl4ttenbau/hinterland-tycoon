extends RefCounted
## Train routing step 2a: rail waypoints (RailMarkerData) and their session store (RailMarkerStore), and
## that a marker keeps its track from being edited, like a signal. Straight test tracks along +x.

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
	for test: StringName in [&"test_store", &"test_places", &"test_names", &"test_blocks_track_edits"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	print("Rail marker tests: %d passed, %d failures" % [passed, failures])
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

static func near(a: float, b: float) -> bool:
	return absf(a - b) <= TOLERANCE
#endregion

func test_store() -> bool:
	var store := RailMarkerStore.new()
	check(store.next_num() == 1, "An empty store starts at 1")
	var loop: RailMarkerData = RailMarkerData.of(store.next_num(), "Loop west", 4, 30.0)
	store.add(loop)
	var siding: RailMarkerData = RailMarkerData.of(store.next_num(), "Siding", 7, 12.0, RailMarkerData.SignSide.LEFT)
	store.add(siding)
	check(loop.num == 1 and siding.num == 2 and store.next_num() == 3, "Numbers count up: %d, %d" % [loop.num, siding.num])
	check(store.get_by_num(2) == siding and store.get_by_num(9) == null, "Found by number, null when missing")
	check(store.get_on_track(4) == ([loop] as Array[RailMarkerData]) and store.get_on_track(5).is_empty(), "Found by track")
	check(store.remove(loop) and not store.remove(loop) and store.markers == ([siding] as Array[RailMarkerData]),
		"Removed once; a second removal reports false")
	check(store.next_num() == 3, "A removed low number is not reused while a higher one exists")
	check(siding.side == RailMarkerData.SignSide.LEFT and loop.side == RailMarkerData.SignSide.RIGHT, "The sign side is kept, right by default")
	return true

func test_places() -> bool:
	var tracks := RailTrackStore.new()
	var track: RailTrackData = line(4, [0, 50, 100])
	tracks.add(track)
	var places: Array[TrackStopPoint] = RailMarkerData.of(1, "", 4, 30.0).places(tracks)
	check(places.size() == 2, "Passable both ways: one place per direction (%d)" % places.size())
	if places.size() == 2:
		check(places[0].track == track and near(places[0].offset, 30.0) and places[0].direction == Enums.PathDirection.TRACK_NODES_INCREASE,
			"Node order first: %s" % places[0])
		check(near(places[1].offset, 30.0) and places[1].direction == Enums.PathDirection.TRACK_NODES_DECREASE,
			"Then against it: %s" % places[1])
	check(RailMarkerData.of(1, "", 9, 30.0).places(tracks).is_empty(), "No places on a missing track")
	check(RailMarkerData.of(1, "", 4, 130.0).places(tracks).is_empty() and RailMarkerData.of(1, "", 4, -1.0).places(tracks).is_empty(),
		"Nor off the track's ends")
	check(RailMarkerData.of(1, "", 4, 30.0).places(null).is_empty(), "Nor without a track store")
	return true

func test_names() -> bool:
	check(RailMarkerData.of(3, "Loop west", 4, 0.0).display_name() == "Loop west", "A named marker shows its name")
	check(RailMarkerData.of(3, "  ", 4, 0.0).display_name() == "Marker 3", "An unnamed one shows its number")
	return true

# Like signals, a marker sits at a track offset an edit could not move safely, so it blocks track edits.
func test_blocks_track_edits() -> bool:
	var loader := RailsLoader.new()
	var track: RailTrackData = line(4, [0, 50, 100])
	loader.track_storage.add(track)
	check(not loader._track_has_dependencies(track), "A bare track can be edited")
	var marker: RailMarkerData = RailMarkerData.of(loader.markers.next_num(), "Loop west", 4, 30.0)
	loader.markers.add(marker)
	check(loader._track_has_dependencies(track), "With a marker on it, it can't")
	loader.markers.remove(marker)
	check(not loader._track_has_dependencies(track), "Without the marker it can again")
	loader.free()
	return true
