extends RefCounted
## Switch roots (static arms) follow from the saved connectiveTracks (ForkMapper, 2026-12-08): the arm
## that lists two or more tracks is the root. Checked on every map's tracks.json, grouped into junctions
## the way RailJunctionLoader does it, plus a few switches whose root the old hand flags got wrong.

const MAPS: Array[String] = ["franzburger", "harzmountains", "mpsb", "sachalin"]

var failures: int = 0
var checks: int = 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	# Each test returns true at its end, so one that stops on a runtime error counts as a failure.
	check(test_mapper() == true, "test_mapper completed without runtime errors")
	for map: String in MAPS:
		check(test_map(map) == true, "test_map(%s) completed without runtime errors" % map)
	print("Rail fork root tests: %d checks, %d failures" % [checks, failures])
	return 1 if failures > 0 else 0

## The rule itself, on hand-made forks.
func test_mapper() -> bool:
	var node := RailNodeData.new()
	var root: RailJunctionArm = ForkMapper.node_fork_from_dict({"connectiveTracks": [4, 5]}, node)
	var branch: RailJunctionArm = ForkMapper.node_fork_from_dict({"connectiveTracks": [3]}, node)
	var old_flag: RailJunctionArm = ForkMapper.node_fork_from_dict({"connectiveTracks": [3], "static": true}, node)
	var repeated: RailJunctionArm = ForkMapper.node_fork_from_dict({"connectiveTracks": [3, 3.0]}, node)
	check(root.static_track and root.connective_tracks == [4, 5], "An arm listing two tracks is the root")
	check(not branch.static_track, "An arm listing one track is a branch")
	check(not old_flag.static_track, "A hand-set \"static\" is ignored")
	check(not repeated.static_track and repeated.connective_tracks == [3], "A repeated track counts once")
	for arm: RailJunctionArm in [root, branch, old_flag, repeated]:
		arm.railNode = null
	return true

## Every switch of the map has exactly one root; known switches have the right one.
func test_map(map: String) -> bool:
	var records: Array = JSON.parse_string(FileAccess.get_file_as_string("res://world/%s/jsondata/tracks.json" % map))
	var tracks: Array[RailTrackData] = []
	var junctions: Dictionary[Vector3, RailJunctionData] = {}
	for record: Dictionary in records:
		var track: RailTrackData = RailMapper.rail_track_from_dict(record)
		tracks.append(track)
		for node: RailNodeData in track.nodes:
			if node.fork == null:
				continue
			if not junctions.has(node.position):
				junctions[node.position] = RailJunctionData.new(node.position)
			junctions[node.position].connect_rail_node_fork(node.fork)

	var switches: int = 0
	for junction: RailJunctionData in junctions.values():
		var problem: String = junction.root_problem()
		check(problem.is_empty(), "%s: %s" % [map, problem])
		if junction.connected_tracks.size() >= 3:
			switches += 1
	check(switches > 0, "%s has switches to check" % map)

	match map:
		"harzmountains":
			# Schierke: line 20 splits into station tracks 19 and 22 (the old guess was 19).
			check(_root_of(junctions, [19, 20, 22]) == 20, "Schierke's root is the line, track 20")
			# Braunlage: two switches since fd9dea89, the throat 115 is the root of both.
			check(_root_of(junctions, [39, 48, 115]) == 115 and _root_of(junctions, [40, 41, 115]) == 115,
				"The Braunlage throat is the root of both switches")
		"franzburger":
			# Altenpleen: the hand flag sat on branch 10; the line is 8.
			check(_root_of(junctions, [8, 9, 10]) == 8, "Altenpleen's root is the line, track 8")

	# Junctions and arms point at each other, arms and their nodes too: break both so nothing leaks.
	for junction: RailJunctionData in junctions.values():
		junction.release_legs()
	for track: RailTrackData in tracks:
		for node: RailNodeData in track.nodes:
			if node.fork != null:
				node.fork.railNode = null
				node.fork = null
	return true

## The root of the junction joining exactly these tracks, or -1.
func _root_of(junctions: Dictionary[Vector3, RailJunctionData], tracks: Array[int]) -> int:
	for junction: RailJunctionData in junctions.values():
		var joined: Array[int] = junction.connected_tracks.duplicate()
		joined.sort()
		if joined == tracks:
			return junction.static_tracks[0] if junction.static_tracks.size() == 1 else -1
	return -1
