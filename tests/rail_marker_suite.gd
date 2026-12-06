extends RefCounted
## Train routing step 2: rail waypoints (RailMarkerData) and their session store (RailMarkerStore), that a
## marker keeps its track from being edited like a signal (2a), and placing and removing them in the game
## through RailMarkerTool (2b), and route points naming them, with where a train stands for a point (2c).
## Straight test tracks along +x.

const TOLERANCE: float = 0.05

var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

var tree: SceneTree

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	for test: StringName in [&"test_store", &"test_places", &"test_names", &"test_blocks_track_edits", &"test_tool", &"test_route_points"]:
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

# The tool in a tree (for its sign's world position and ground ray), on a loader outside it: tracks have
# no spawned view, so curve coordinates are world coordinates. Track 4 runs along +x, so its right-hand
# side in node order is +z.
func test_tool() -> bool:
	var loader := RailsLoader.new()
	var track: RailTrackData = line(4, [0, 50, 100])
	loader.track_storage.add(track)
	var tool := RailMarkerTool.new()
	tool.rails = loader
	tree.root.add_child(tool)

	var right: Dictionary = tool.placement_at(Vector3(40, 0, 1))
	check(right.get("track_num") == 4 and near(right.get("offset", -1.0), 40.0), "Placement finds the track and offset: %s" % right)
	check(right.get("side") == RailMarkerData.SignSide.RIGHT, "Standing at +z is the right side in node order")
	check(tool.placement_at(Vector3(40, 0, -1)).get("side") == RailMarkerData.SignSide.LEFT, "Standing at -z is the left side")
	check(tool.placement_at(Vector3(40, 0, 10)).is_empty(), "Out of reach of any track: no placement")

	var marker: RailMarkerData = tool.place(right, "  ", right.side)
	check(marker != null and marker.num == 1 and marker.marker_name == "Marker 1" and loader.markers.get_by_num(1) == marker,
		"A blank name becomes \"Marker 1\", stored in the loader's markers")
	var view: Node3D = tool.get_node_or_null("RailMarker_1")
	check(view != null and near(view.global_position.x, 40.0), "Placing shows the marker at its track point")
	if view != null and view.get_child_count() > 0:
		var post: Node3D = view.get_child(0)
		check(near(post.position.z, RailMarkerTool.SIGN_SIDE_OFFSET), "The sign stands beside the track on the right: %s" % post.position)
	var named: RailMarkerData = tool.place(right, "Loop west", RailMarkerData.SignSide.LEFT)
	check(named != null and named.num == 2 and named.display_name() == "Loop west" and named.side == RailMarkerData.SignSide.LEFT,
		"A named marker keeps its name and the chosen side")
	check(tool.place({"track_num": 9, "offset": 10.0}, "", RailMarkerData.SignSide.RIGHT) == null, "No marker on a track that has gone")
	check(tool.place({"track_num": 4, "offset": 130.0}, "", RailMarkerData.SignSide.RIGHT) == null, "Nor beyond the track's end")

	check(tool.nearest_marker(Vector3(70, 0, 2)) == null, "No marker within reach far from both")
	check(tool.nearest_marker(Vector3(42, 0, 3)) != null, "A marker within reach is found for removal")
	check(tool.remove(marker) and loader.markers.get_by_num(1) == null, "Removing drops the marker from the store")
	check(tool.get_node_or_null("RailMarker_1") == null, "Removing detaches the sign at once")
	check(not tool.remove(marker), "Removing twice reports failure")
	check(tool.remove(named) and loader.markers.markers.is_empty() and not loader._track_has_dependencies(track),
		"Without markers the track can be edited again")

	tree.root.remove_child(tool)
	tool.free()
	loader.free()
	return true

static func point(kind: RoutePoint.Kind, num: int) -> RoutePoint:
	var result := RoutePoint.new()
	result.kind = kind
	result.target_num = num
	return result

func test_route_points() -> bool:
	var tracks := RailTrackStore.new()
	var track: RailTrackData = line(4, [0, 50, 100])
	tracks.add(track)
	var markers := RailMarkerStore.new()
	markers.add(RailMarkerData.of(3, "Loop west", 4, 30.0))
	markers.add(RailMarkerData.of(5, "", 4, 80.0))
	var stop := RailStationData.new(7, "Town", -1)
	stop.track_num = 4
	stop.anchor = LineAnchor.new(1, 0.0)
	var stops: Dictionary = {7: stop}

	# Naming and identity.
	var loop: RoutePoint = point(RoutePoint.Kind.RAIL_MARKER, 3)
	check(loop.display_name({}, [], null, markers) == "Loop west", "A rail marker point shows the marker's name")
	check(point(RoutePoint.Kind.RAIL_MARKER, 5).display_name({}, [], null, markers) == "Marker 5", "An unnamed one its number")
	check(point(RoutePoint.Kind.RAIL_MARKER, 9).label({}, [], null, markers) == "Marker 9" and loop.describe() == "Marker 3",
		"A missing marker, or none to look in, falls back to the number")
	check(RoutePoint.same_place(loop, point(RoutePoint.Kind.RAIL_MARKER, 3)), "Two points naming rail marker 3 are the same place")
	check(not RoutePoint.same_place(loop, point(RoutePoint.Kind.MARKER, 3)), "Rail marker 3 is not road marker 3")

	# Where a train stands for each point.
	var at_marker: Array[TrackStopPoint] = RailStopPlaces.for_point(loop, stops, tracks, markers)
	check(at_marker.size() == 2 and near(at_marker[0].offset, 30.0) and at_marker[0].direction == Enums.PathDirection.TRACK_NODES_INCREASE
		and at_marker[1].direction == Enums.PathDirection.TRACK_NODES_DECREASE, "A marker point: the marker's place, both ways")
	var at_stop: Array[TrackStopPoint] = RailStopPlaces.for_point(point(RoutePoint.Kind.STOP, 7), stops, tracks, markers)
	check(at_stop.size() == 2 and near(at_stop[0].offset, 50.0), "A stop point: the stop's centres")
	check(RailStopPlaces.for_point(point(RoutePoint.Kind.RAIL_MARKER, 9), stops, tracks, markers).is_empty(), "No places for a missing marker")
	check(RailStopPlaces.for_point(loop, stops, tracks, null).is_empty(), "Nor without a marker store")
	check(RailStopPlaces.for_point(point(RoutePoint.Kind.STOP, 8), stops, tracks, markers).is_empty(), "Nor for a missing stop")
	check(RailStopPlaces.for_point(point(RoutePoint.Kind.MARKER, 3), stops, tracks, markers).is_empty()
		and RailStopPlaces.for_point(point(RoutePoint.Kind.DEPOT, 1), stops, tracks, markers).is_empty(),
		"Nor for road markers and depots")
	check(RailStopPlaces.for_point(null, stops, tracks, markers).is_empty(), "Nor without a point")
	return true
