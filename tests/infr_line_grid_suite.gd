## Tests the grid that finds roads and tracks by place (InfrLineGridStore, AbstractInfrLineStore.near()).
##
## The one thing that must never happen is a line missing from an answer: the game would then not see a road that is
## plainly there. So the main test compares with the plain search through all lines, at many places of a real map.
class_name InfrLineGridSuite extends RefCounted

const MAP: String = "franzburger"
const SPOTS: int = 1500

var failures: int = 0
var checks: int = 0


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func run(_tree: SceneTree) -> int:
	check(GameTypes.ensure_initialized() == OK, "Types initialize")
	for test: String in ["test_widths", "test_real_map", "test_long_line", "test_changes", "test_store"]:
		check(call(test) == true, test + " completed")
	print("Line grid: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0


func test_widths() -> bool:
	var widest: float = 0.0
	for road: RoadData in _map_roads().get_all():
		widest = maxf(widest, RoadJoints.half_width(road))
	check(widest > 0.0 and widest <= LineFinder.MAX_HALF_WIDTH, "No road is wider than the finder assumes: %s" % widest)
	return true


func test_real_map() -> bool:
	var roads: RoadStore = _map_roads()
	var tracks: RailTrackStore = _map_tracks()
	var all: Array[AbstractInfrLine] = []
	all.append_array(roads.get_all())
	all.append_array(tracks.get_all())
	check(roads.get_all().size() > 100 and tracks.get_all().size() > 50, "The map has roads and tracks")
	# A fixed seed: a failure can be repeated.
	var random := RandomNumberGenerator.new()
	random.seed = 20270101
	var spots: Array[Vector3] = []
	for index: int in range(SPOTS):
		var line: AbstractInfrLine = all[random.randi_range(0, all.size() - 1)]
		var away := Vector3(random.randf_range(-30, 30), random.randf_range(-4, 4), random.randf_range(-30, 30))
		# Some right on a line, as a vehicle is, the others beside it.
		spots.append(line.position_at(random.randf() * line.length()) + (Vector3.ZERO if index % 3 == 0 else away))
	var margin: float = 6.0
	var reach: float = margin + LineFinder.MAX_HALF_WIDTH
	# The first search enters all lines. Not part of the comparison.
	var start: int = Time.get_ticks_usec()
	roads.near(Vector3.ZERO, 1.0)
	tracks.near(Vector3.ZERO, 1.0)
	var entering: int = Time.get_ticks_usec() - start
	for line: AbstractInfrLine in all:
		line.get_bounds()
	var different: int = 0
	var found: int = 0
	var candidates: int = 0
	var slow: int = 0
	var quick: int = 0
	for spot: Vector3 in spots:
		start = Time.get_ticks_usec()
		var expected: AbstractInfrLine = LineFinder.nearest_of(all, spot, margin)
		slow += Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		var near: Array[AbstractInfrLine] = []
		near.append_array(roads.near(spot, reach))
		near.append_array(tracks.near(spot, reach))
		var actual: AbstractInfrLine = LineFinder.nearest_of(near, spot, margin)
		quick += Time.get_ticks_usec() - start
		candidates += near.size()
		found += 1 if expected != null else 0
		if actual != expected:
			different += 1
	check(found > SPOTS / 3, "Most places are near a line: %d" % found)
	check(different == 0, "The grid finds the same line as the search through all: %d of %d differ" % [different, SPOTS])
	check(candidates < SPOTS * all.size() / 10, "Only a small part of the lines is looked at: %.1f of %d" % [float(candidates) / SPOTS, all.size()])
	print("Entering %d lines took %.1f ms. A search takes %.3f ms, through all lines %.3f ms; it looks at %.1f lines." % [
		all.size(), entering / 1000.0, quick / 1000.0 / SPOTS, slow / 1000.0 / SPOTS, float(candidates) / SPOTS])
	return true


## Every place along a line finds it, also far from its nodes, across zero, and with squares of any size.
func test_long_line() -> bool:
	for cell_size: float in [32.0, 100.0]:
		var grid := InfrLineGridStore.new()
		grid.cell_size = cell_size
		var line: RailTrackData = _track(1, Vector3(-700, 0, -300), Vector3(500, 0, 410))
		grid.add(line)
		var missed: int = 0
		for metre: int in range(0, int(line.length()), 3):
			if not grid.near(line.position_at(metre), 0.0).has(line):
				missed += 1
		check(missed == 0, "The line is found all along, squares of %s m: %d missed" % [cell_size, missed])
		check(grid.near(Vector3(400, 0, -290), 20.0).is_empty(), "Nothing is found far away from it")
		check(grid.near(Vector3.ZERO, 1e6) == [line] and grid.near(Vector3.ZERO, INF) == [line], "Searching very far gives all lines")
	return true


func test_changes() -> bool:
	var grid := InfrLineGridStore.new()
	var line: RailTrackData = _track(1, Vector3(0, 0, 0), Vector3(100, 0, 0))
	var second: RailTrackData = _track(2, Vector3(0, 0, 5), Vector3(100, 0, 5))
	grid.add(line)
	grid.add(second)
	grid.add(second)
	check(grid.size() == 2 and grid.near(Vector3(50, 0, 0), 5.0) == [line, second], "Both lines are found, in the order they were added")
	line.curve.set_point_position(1, Vector3(0, 0, 400))
	check(grid.near(Vector3(0, 0, 395), 2.0) == [line], "A moved point is followed")
	check(grid.near(Vector3(95, 0, 0), 2.0) == [second], "The line is gone from where it was")
	var elsewhere := Curve3D.new()
	elsewhere.add_point(Vector3(1000, 0, 1000))
	elsewhere.add_point(Vector3(1050, 0, 1000))
	line.curve = elsewhere
	check(grid.near(Vector3(1020, 0, 1000), 2.0) == [line] and grid.near(Vector3(0, 0, 395), 2.0).is_empty(), "So is a new curve")
	grid.remove(line)
	grid.remove(line)
	line.curve.set_point_position(0, Vector3(0, 0, 0))
	check(grid.size() == 1 and grid.near(Vector3(1020, 0, 1000), 2.0).is_empty(), "A removed line is gone, also after changing")
	var empty := RailTrackData.new()
	grid.add(empty)
	check(not grid.near(Vector3(-500, 0, -500), 5.0).has(empty), "A line without points is nowhere")
	_fill(empty, Vector3(-500, 0, -500), Vector3(-450, 0, -500))
	check(grid.near(Vector3(-500, 0, -500), 5.0) == [empty], "It is found once it has points")
	grid.clear()
	check(grid.size() == 0 and grid.near(Vector3(50, 0, 5), 5.0).is_empty(), "Cleared")
	return true


func test_store() -> bool:
	var store := RailTrackStore.new()
	var first: RailTrackData = _track(1, Vector3(0, 0, 0), Vector3(50, 0, 0))
	var second: RailTrackData = _track(2, Vector3(0, 0, 200), Vector3(50, 0, 200))
	store.add(first)
	store.add(second)
	check(store.near(Vector3(25, 0, 0), 3.0) == [first] and store.near(Vector3(25, 0, 200), 3.0) == [second], "The store finds its lines")
	store.remove(first)
	check(store.near(Vector3(25, 0, 0), 3.0).is_empty(), "Not the removed one")
	# Several tests fill the array like this.
	store._list.append(first)
	check(store.near(Vector3(25, 0, 0), 3.0) == [first], "A line put straight into the array is found too")
	return true


func _map_roads() -> RoadStore:
	var store := RoadStore.new()
	for json: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://world/%s/jsondata/roads.json" % MAP)):
		store.add(RoadMapper.road_from_data_json(json))
	return store


func _map_tracks() -> RailTrackStore:
	var store := RailTrackStore.new()
	for json: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://world/%s/jsondata/tracks.json" % MAP)):
		store.add(RailMapper.rail_track_from_dict(json))
	return store


func _track(num: int, from: Vector3, to: Vector3) -> RailTrackData:
	var track := RailTrackData.new()
	track.num = num
	_fill(track, from, to)
	return track


func _fill(track: RailTrackData, from: Vector3, to: Vector3) -> void:
	for position: Vector3 in [from, to]:
		var node := RailNodeData.new()
		node.position = position
		node.parent_line = track
		node.index = track.node_count()
		track.add_node(node)
	track.build_curve()
