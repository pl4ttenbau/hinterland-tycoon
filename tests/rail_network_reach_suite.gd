extends RefCounted
## Which rail stops a train can reach from which, on every map's real tracks.json (2026-12-16). Built the
## way the game builds it: tracks from RailMapper, junctions grouped by exact node position (as
## RailJunctionLoader does), and the route graph from RailNetworkGraph with reversing at track ends.
##
## Why: a join can look fine in the editor and still not connect in the game. Harz track 64 ended 0.4 m
## from track 20 at Schierke, so the fork generator (2 cm join distance) dropped their forks on
## 2026-11-23 and Schierke Ort and the Brocken became unreachable. Two Sachalin bridges had forks but
## ends 3 and 10 cm apart in height, which the exact-position grouping never joins. Nobody noticed,
## because only an in-game route would show it.
##
## Two checks per map:
## - The rail stops fall onto exactly the expected islands: stops on one island reach each other, stops on
##   different islands don't. A gauge change (750 mm, 1000 mm, standard) always makes a new island.
## - No two track ends lie between JOIN_DISTANCE and NEAR_MISS apart: such ends were meant to join but
##   don't. Ends further apart are buffers or genuinely open line ends.

const MAPS: Array[String] = ["franzburger", "harzmountains", "mpsb", "sachalin"]

## Stop numbers (interchanges.json) per island, a network no train can leave, as the maps are meant to
## be. Change these when a map's network is changed on purpose.
const EXPECTED_ISLANDS: Dictionary = {
	"franzburger": [
		# Standard gauge: Stralsund HBF and Hafen, Altefähr, Samtens, Bergen-Süd, Putbus
		[4, 5, 7, 9, 17, 19, 34, 36],
		[2, 13, 14, 15, 16],  # 1000 mm: Stralsund HBF, Altenpleen, Klausdorf, Gr. Kordshagen, Barth
		# 750 mm RüKB: Altefähr, Gustow, Poseritz, Puddemin with its chalk harbour, Garz, Ketelshagen, Putbus
		[10, 20, 21, 22, 23, 24, 26, 30, 32],
		[25, 28],  # 600 mm: Ketelshagen brickworks and clay pit
	],
	"harzmountains": [
		# HSB (1000 mm): Wernigerode to Drei Annen Hohne, Elend, Schierke and the Brocken.
		[1, 7, 8, 10, 11, 17, 18, 19, 23, 27],
		# Braunlage (1000 mm) on its own: the real link to Elend ran through Tanne, which the map leaves out.
		[15, 16],
		[24, 25],  # standard gauge at Wernigerode HBF
		[6, 13, 20, 21, 22, 26],  # Rübelandbahn: Rübeland, Elbingerode, Königshütte
	],
	"mpsb": [
		# Jarmen has a harbour stop on each narrow-gauge network (8, 33).
		# 600 mm MPSB from Friedland through Wegezin-Dennin to Jarmen and Anklam.
		[1, 2, 3, 4, 5, 6, 8, 11, 12, 13, 14, 15, 16, 23, 24],
		# 750 mm DKBO and GJK, through Jarmen to Gützkow and Züssow.
		[7, 9, 10, 17, 18, 19, 20, 21, 22, 33],
		[25, 26],  # standard gauge at Anklam HBF
	],
	"sachalin": [
		[1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 20, 21, 22,
			24, 25],  # Kostromskoje (2026-12-21)
	],
}

## Ends closer than this join (RailForkGenerator uses the same 2 cm).
const JOIN_DISTANCE: float = 0.02
## Ends closer than this but not joined are a mistake.
const NEAR_MISS: float = 1.0

var failures: int = 0
var checks: int = 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	# Each test returns true at its end, so one that stops on a runtime error counts as a failure.
	for map: String in MAPS:
		check(test_map(map) == true, "test_map(%s) completed without runtime errors" % map)
	print("Rail network reach tests: %d checks, %d failures" % [checks, failures])
	return 1 if failures > 0 else 0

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
	var graph := RailNetworkGraph.new()
	graph.build(tracks, true)

	_check_near_misses(map, tracks)
	_check_islands(map, graph, _rail_stops(map))
	if map == "mpsb":
		_check_mpsb_harbours(graph, tracks)

	# Junctions and arms point at each other, arms and their nodes too: break both so nothing leaks.
	for junction: RailJunctionData in junctions.values():
		junction.release_legs()
	for track: RailTrackData in tracks:
		for node: RailNodeData in track.nodes:
			if node.fork != null:
				node.fork.railNode = null
				node.fork = null
	return true

func _check_mpsb_harbours(graph: RailNetworkGraph, tracks: Array[RailTrackData]) -> void:
	var by_num: Dictionary[int, RailTrackData] = {}
	for track: RailTrackData in tracks:
		by_num[track.num] = track
	for harbour_tracks: Array in [[15, 103, "DKBO"], [73, 74, "ALKB"]]:
		var mpsb: RailTrackData = by_num.get(harbour_tracks[0])
		var other: RailTrackData = by_num.get(harbour_tracks[1])
		check(mpsb != null and mpsb.tag == "MPSB" and mpsb.infr_type_key == "600_MM",
			"Track %d is a 600 mm MPSB harbour track" % harbour_tracks[0])
		check(other != null and other.tag == harbour_tracks[2] and other.infr_type_key == "750_MM",
			"Track %d is a 750 mm %s harbour track" % [harbour_tracks[1], harbour_tracks[2]])
		check(not _reaches(graph, harbour_tracks[0], harbour_tracks[1]) and not _reaches(graph, harbour_tracks[1], harbour_tracks[0]),
			"Harbour tracks %d and %d are on separate rail networks" % [harbour_tracks[0], harbour_tracks[1]])
	check(not by_num.has(16), "Jarmen has one MPSB harbour siding")
	check(_reaches(graph, 50, 73) and _reaches(graph, 74, 75), "Anklam's harbour sidings connect to their respective approaches")
	check(by_num[73].last_node().fork == null and by_num[74].first_node().fork == null,
		"Anklam's separate harbour sidings have no turnout at their buffer ends")
	check(by_num[32].tag == "GJK" and _reaches(graph, 103, 32), "Jarmen's 750 mm harbour track can reach the GJK")

## Rail stop number -> {"track": int, "name": String} from the map's interchanges.json.
func _rail_stops(map: String) -> Dictionary:
	var stops: Dictionary = {}
	var interchanges: Array = JSON.parse_string(FileAccess.get_file_as_string("res://world/%s/jsondata/interchanges.json" % map))
	for interchange: Dictionary in interchanges:
		for stop: Dictionary in interchange["stops"]:
			if stop["domain"] == "RAIL":
				var town: String = str(interchange.get("townName", ""))
				stops[int(stop["num"])] = {"track": int(stop["trackNum"]), "name": ("%s %s" % [town, interchange["name"]]).strip_edges()}
	return stops

## Whether a train standing on track `from` (either way round) can get to track `to` (either way round).
func _reaches(graph: RailNetworkGraph, from: int, to: int) -> bool:
	if from == to:
		return true
	for from_direction: Enums.PathDirection in [Enums.PathDirection.TRACK_NODES_INCREASE, Enums.PathDirection.TRACK_NODES_DECREASE]:
		for to_direction: Enums.PathDirection in [Enums.PathDirection.TRACK_NODES_INCREASE, Enums.PathDirection.TRACK_NODES_DECREASE]:
			if not graph.find_path(RailNetworkGraph.vertex_id(from, from_direction), RailNetworkGraph.vertex_id(to, to_direction)).is_empty():
				return true
	return false

func _check_islands(map: String, graph: RailNetworkGraph, stops: Dictionary) -> void:
	var island_of: Dictionary = {}
	var islands: Array = EXPECTED_ISLANDS[map]
	for index: int in range(islands.size()):
		for num: int in islands[index]:
			island_of[num] = index
	# Every rail stop of the map is on an island, and every listed stop exists.
	for num: int in stops:
		check(island_of.has(num), "%s: rail stop %d (%s) is on no expected island" % [map, num, stops[num]["name"]])
	for num: int in island_of:
		check(stops.has(num), "%s: expected rail stop %d does not exist" % [map, num])
	for a: int in stops:
		for b: int in stops:
			if a == b or not island_of.has(a) or not island_of.has(b):
				continue
			var expected: bool = island_of[a] == island_of[b]
			var actual: bool = _reaches(graph, stops[a]["track"], stops[b]["track"])
			if expected != actual:
				check(false, "%s: stop %d (%s) %s stop %d (%s)" % [map, a, stops[a]["name"],
					"cannot reach" if expected else "unexpectedly reaches", b, stops[b]["name"]])
	check(true, "%s: %d rail stops on %d islands" % [map, stops.size(), islands.size()])

func _check_near_misses(map: String, tracks: Array[RailTrackData]) -> void:
	var ends: Array = []
	for track: RailTrackData in tracks:
		if track.nodes.size() >= 2:
			ends.append([track.num, "start", track.nodes[0].position])
			ends.append([track.num, "end", track.nodes.back().position])
	var misses: Array[String] = []
	for i: int in range(ends.size()):
		for j: int in range(i + 1, ends.size()):
			if ends[i][0] == ends[j][0]:
				continue
			var gap: float = (ends[i][2] as Vector3).distance_to(ends[j][2])
			if gap > JOIN_DISTANCE and gap < NEAR_MISS:
				misses.append("track %d %s and track %d %s are %.2f m apart" % [ends[i][0], ends[i][1], ends[j][0], ends[j][1], gap])
	check(misses.is_empty(), "%s: track ends almost meet but don't join: %s" % [map, "; ".join(misses)])
