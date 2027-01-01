extends RefCounted
## Tram track data (T1): the TRAM domain, TramMapper records, and TramTracksLoader laying each track
## on its host road from a throwaway map's tram_tracks.json (under tmp/, see MapPaths).

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

var tree: SceneTree

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	for test: Callable in [test_domain, test_mapper, test_follow, test_loader, test_loader_rejects, test_caps, test_view, test_network_line_end, test_network_joint, test_corner_clearance, test_network_corner, test_network_fork, test_switch_views, test_franzburger_line, test_editor_preview, test_authoring]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Tram track tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## A road with a bend, so a copied curve differs from a straight line between its ends.
func road(num: int) -> RoadData:
	var built := RoadData.of(num, "rural_road")
	for pos: Vector3 in [Vector3.ZERO, Vector3(30, 0, 0), Vector3(50, 1, 25)]:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

func roads_with(nums: Array[int]) -> RoadStore:
	var store := RoadStore.new()
	for num: int in nums:
		store.add(road(num))
	return store

func test_domain() -> bool:
	check(EnumInfrDomain.is_valid("TRAM") and EnumInfrDomain.from_key("TRAM") == EnumInfrDomain.TRAM, "TRAM is a domain")
	check(EnumInfrDomain.json_stem(EnumInfrDomain.TRAM) == "tram_tracks" and EnumInfrDomain.num_key(EnumInfrDomain.TRAM) == "tramTrackNum",
		"Tram tracks live in tram_tracks.json and are referenced as tramTrackNum (tramNum is for vehicles)")
	check(EnumInfrDomain.node_name(EnumInfrDomain.TRAM, 4) == "TramTrack_4", "Tram track nodes are named like other lines")
	return true

func test_mapper() -> bool:
	var record: Dictionary = {"num": 3, "roadNum": 12, "name": "Line 1", "tag": "T1", "forkSide": true}
	var track: TramTrackData = TramMapper.tram_track_from_dict(record)
	check(track != null and track.num == 3 and track.road_num == 12 and track.line_name == "Line 1" and track.tag == "T1" and track.fork_side,
		"Every tram track field is read")
	check(JSON.stringify(TramMapper.tram_track_to_dict(track)) == JSON.stringify(record), "Every field is written back, in order")
	var bare: TramTrackData = TramMapper.tram_track_from_dict({"num": 0, "roadNum": 0})
	check(bare != null and TramMapper.tram_track_to_dict(bare).keys() == ["num", "roadNum"], "Optional fields are only written when set")
	print("Checking invalid tram track records; the following errors are expected.")
	for invalid: Variant in [{"roadNum": 1}, {"num": 1}, {"num": -1, "roadNum": 1}, {"num": 1, "roadNum": 1.5},
			{"num": 1, "roadNum": 1, "name": 7}, {"num": 1, "roadNum": 1, "forkSide": "yes"}, []]:
		check(not TramMapper.validation_error(invalid).is_empty(), "Invalid record is rejected: %s" % str(invalid))
	return true

func test_follow() -> bool:
	var host: RoadData = road(5)
	var track := TramTrackData.of(1, 5)
	track.follow(host)
	check(track.host_road() == host and track.node_count() == host.node_count(), "A track gets one node per road node")
	check(track.nodes[1].position == host.nodes[1].position and track.nodes[2].parent_line == track and track.nodes[2].index == 2,
		"Track nodes mirror the road nodes and belong to the track")
	check(track.curve != host.curve and is_equal_approx(track.length(), host.length())
		and track.position_at(20.0).is_equal_approx(host.position_at(20.0)), "The track follows the road's own curve, as a copy")
	return true

func test_loader() -> bool:
	var key: String = "__tram_tracks_test_%d" % OS.get_process_id()
	MapPaths.use_test_root()
	var folder: String = MapPaths.json_dir(key)
	DirAccess.make_dir_recursive_absolute(folder)
	var loader := TramTracksLoader.new()
	check(loader.load_tram_tracks(roads_with([1]), key) == OK and loader.storage.get_all().is_empty() and loader.is_loaded,
		"A map without tram_tracks.json has no tram track")
	loader.free()
	write(folder.path_join("tram_tracks.json"), [{"num": 2, "roadNum": 1}, {"num": 7, "roadNum": 4, "name": "Ring"}])
	var roads: RoadStore = roads_with([1, 4])
	loader = TramTracksLoader.new()
	check(loader.load_tram_tracks(roads, key) == OK and loader.storage.get_all().size() == 2, "Both tram tracks load")
	var ring: TramTrackData = loader.storage.find(7)
	check(ring != null and ring.host_road() == roads.find(4) and ring.line_name == "Ring" and ring.node_count() == 3,
		"Each track is laid on its host road")
	var on_road_1: Array[TramTrackData] = loader.storage.on_road(1)
	check(on_road_1.size() == 1 and on_road_1[0] == loader.storage.find(2) and loader.storage.next_num() == 8,
		"Tracks are found by road and number")
	loader.free()
	remove(folder, key)
	return true

func test_loader_rejects() -> bool:
	var key: String = "__tram_tracks_bad_%d" % OS.get_process_id()
	MapPaths.use_test_root()
	var folder: String = MapPaths.json_dir(key)
	DirAccess.make_dir_recursive_absolute(folder)
	print("Checking invalid tram_tracks.json files; the following errors are expected.")
	for bad: Variant in [{"num": 1}, [{"num": 1, "roadNum": 9}], [{"num": 1, "roadNum": 1}, {"num": 1, "roadNum": 1}], [{"num": 1}], ["text"]]:
		write(folder.path_join("tram_tracks.json"), bad)
		var loader := TramTracksLoader.new()
		check(loader.load_tram_tracks(roads_with([1]), key) != OK and loader.storage.get_all().is_empty() and not loader.is_loaded,
			"A bad tram_tracks.json leaves no partial tram network: %s" % str(bad))
		loader.free()
	remove(folder, key)
	return true

## Two roads meeting at (30, 0, 0) and a third one far away.
func laid(num: int, points: Array[Vector3]) -> TramTrackData:
	var host := RoadData.of(num, "rural_road")
	for pos: Vector3 in points:
		host.add_node(RoadNode.of(host.nodes.size(), pos, host))
	host.build_curve()
	_keep_alive.append(host)
	var track := TramTrackData.of(num, num)
	track.follow(host)
	return track

## The capped ends (start, end) as text, e.g. "[true, false]", as the network of `tracks` sees them.
func caps(track: TramTrackData, tracks: Array[TramTrackData]) -> String:
	var network := TramTrackNetwork.build(tracks)
	var result: String = str([network.is_capped(track.num, false), network.is_capped(track.num, true)])
	network.release()
	return result

## Whether a drive keeps right: right tracks driven in node order, left tracks against it.
func keeps_right(driven: Array[Array]) -> bool:
	for step: Array in driven:
		var track_name: String = step[0].line_name
		if (track_name.ends_with("right") and not step[1]) or (track_name.ends_with("left") and step[1]):
			return false
	return true

## Tracks hold their road weakly; the test keeps the roads alive like the road store does in the game.
var _keep_alive: Array[RoadData] = []

func test_caps() -> bool:
	var a: TramTrackData = laid(1, [Vector3.ZERO, Vector3(30, 0, 0)])
	var b: TramTrackData = laid(2, [Vector3(30, 0, 0.5), Vector3(60, 0, 10)])
	var lonely: TramTrackData = laid(3, [Vector3(500, 0, 0), Vector3(540, 0, 0)])
	var all: Array[TramTrackData] = [a, b, lonely]
	check(caps(a, all) == "[true, false]" and caps(b, all) == "[false, true]",
		"Only the outer ends of a chain get a U-turn")
	check(caps(lonely, all) == "[true, true]", "A single track gets a U-turn at both ends")
	var side_road: TramTrackData = laid(4, [Vector3(15, 0, 40), Vector3(15, 0, 1)])
	var with_mid_node: TramTrackData = laid(5, [Vector3.ZERO, Vector3(15, 0, 0), Vector3(30, 0, 0)])
	var junction: Array[TramTrackData] = [with_mid_node, side_road]
	check(caps(side_road, junction) == "[true, false]", "A track ending at another track's middle node joins it")
	return true

func test_view() -> bool:
	var track: TramTrackData = laid(6, [Vector3.ZERO, Vector3(40, 0, 0), Vector3(60, 0, 20)])
	var view: TramTrack3D = TramTrack3D.of(track, TramTrack3D.ENDCAP_LENGTH, 0.0, true, false)
	var height: float = view.surface_height()
	var straight: Curve3D = view.get_path_3d().curve
	check(view.name == "TramTrack_6_Container" and view.tram_track == track, "The view shows its track")
	check(absf(straight.get_baked_length() - (track.length() - TramTrack3D.ENDCAP_LENGTH)) < 0.5,
		"The straight tiles stop where the U-turn begins")
	check(straight.get_point_position(0).distance_to(track.position_at(TramTrack3D.ENDCAP_LENGTH) + Vector3.UP * height) < 0.05
		and height > 0.1, "The rails lie on the road surface, not on its centre curve")
	var endcaps: Array[MeshInstance3D] = view.get_endcaps()
	check(endcaps.size() == 1 and endcaps[0].name == "StartCap" and endcaps[0].mesh == TramTrack3D.ENDCAP_MESH, "Only the capped end gets an endcap")
	var cap_inward: Vector3 = endcaps[0].transform.basis.z
	check(endcaps[0].transform.origin.distance_to(Vector3.UP * height) < 0.01 and cap_inward.dot(Vector3.RIGHT) > 0.95,
		"The endcap sits at the line end with its open side facing into the line")
	var short: TramTrackData = laid(7, [Vector3.ZERO, Vector3(10, 0, 0)])
	var stub: TramTrack3D = TramTrack3D.of(short, TramTrack3D.ENDCAP_LENGTH, TramTrack3D.ENDCAP_LENGTH, true, true)
	check(not stub.get_track_mesh().visible and stub.get_endcaps().size() == 2, "A track shorter than two endcaps shows only the endcaps")
	view.free()
	stub.free()
	return true

#region Running tracks (TramTrackNetwork)
## Where a tram goes after driving off one end of `track`: through the junction there, the next track
## and whether it is entered at its first node (then it drives on in node order). [null, false] at an
## open end. Reads the junction setting directly, as VehiclePathSegmentBuilder does for rails.
func next_after(track: RailTrackData, at_last: bool) -> Array:
	var junction: RailJunctionData = track.end_junction() if at_last else track.start_junction()
	if junction == null:
		return [null, false]
	var arm: RailJunctionArm = junction.get_node_fork(junction.setting.get_next_track_from_track(track.num))
	return [arm.track, arm.railNode.is_first()] if arm != null else [null, false]

## Whether `driven` uses both running tracks of each of these tram tracks.
func visits_both_ways(network: TramTrackNetwork, driven: Array[Array], tram_track_nums: Array[int]) -> bool:
	var used: Array = driven.map(func(step: Array) -> RailTrackData: return step[0])
	for num: int in tram_track_nums:
		if not used.has(network.right_track(num)) or not used.has(network.left_track(num)):
			return false
	return true

## Whether `driven` uses any running track of these tram tracks.
func visits_any(network: TramTrackNetwork, driven: Array[Array], tram_track_nums: Array[int]) -> bool:
	for step: Array in driven:
		for num: int in tram_track_nums:
			if step[0] == network.right_track(num) or step[0] == network.left_track(num):
				return true
	return false

## Whether the drive ends where the next track would be the start again: the route is a closed loop.
func comes_back(driven: Array[Array], start: RailTrackData) -> bool:
	return not driven.is_empty() and next_after(driven[-1][0], driven[-1][1])[0] == start

## Whether `second` is the next road track after `first` (fork and corner pieces in between skipped).
func follows(driven: Array[Array], first: RailTrackData, second: RailTrackData) -> bool:
	for index: int in driven.size():
		if driven[index][0] != first:
			continue
		for later: int in range(index + 1, driven.size()):
			var track: RailTrackData = driven[later][0]
			if track.line_name.begins_with("Tram ") and (track.line_name.ends_with(" right") or track.line_name.ends_with(" left")):
				return track == second
	return false

## Every loaded tram track that is not part of `line`.
func side_roads(loader: TramTracksLoader, line: Array[int]) -> Array[int]:
	var others: Array[int] = []
	for track: TramTrackData in loader.storage.get_all():
		if not line.has(track.num):
			others.append(track.num)
	return others

## Drive from `start` in node order until the route ends or comes back to `start`. Returns the
## driven tracks, each as [track, drove in node order].
func drive(start: RailTrackData) -> Array[Array]:
	var driven: Array[Array] = []
	var track: RailTrackData = start
	var forward: bool = true
	while driven.size() < 100:
		driven.append([track, forward])
		var next: Array = next_after(track, forward)
		if next[0] == null or next[0] == start:
			break
		track = next[0]
		forward = next[1]
	return driven

## One straight road along +X: both ends are line ends with a U-turn; trams keep right.
func test_network_line_end() -> bool:
	var tram: TramTrackData = laid(20, [Vector3.ZERO, Vector3(30, 0, 0), Vector3(60, 0, 0)])
	var network := TramTrackNetwork.build([tram])
	var h: float = tram.surface_height()
	var right: RailTrackData = network.right_track(20)
	var left: RailTrackData = network.left_track(20)
	check(network.tracks.size() == 4 and network.junctions.size() == 4, "A lone road gets two running tracks and two U-turns, joined four times")
	check(network.is_capped(20, false) and network.is_capped(20, true), "Both ends of a lone road are line ends")
	# Facing +X with +Y up, the right-hand side is +Z.
	check(right.get_rail_node(0).position.distance_to(Vector3(6, h, 1.2)) < 0.05
		and left.get_rail_node(0).position.distance_to(Vector3(6, h, -1.2)) < 0.05,
		"Running tracks lie 1.2 m right and left of the road centre, on the road surface")
	check(right.get_end_node().position.distance_to(Vector3(54, h, 1.2)) < 0.05, "At a line end the running tracks stop where the endcap begins")
	check(right.infr_type_key == "1000_MM" and right.curve != null and right.curve.get_baked_length() > 47.0, "Running tracks are finished metre-gauge rail tracks")
	var driven: Array[Array] = drive(right)
	check(driven.size() == 4 and driven[2][0] == left and driven[2][1] == false and next_after(driven[3][0], true)[0] == right,
		"A tram goes round: right track forwards, U-turn, left track backwards, U-turn, back to the start")
	var uturn: RailTrackData = driven[1][0]
	var centre := Vector3(60 - TramTrackNetwork.LOOP_CENTRE, h, 0)
	var on_circle: bool = true
	for index: int in range(1, uturn.nodes.size() - 1):
		on_circle = on_circle and absf(uturn.nodes[index].position.distance_to(centre) - 1.2) < 0.01
	var tip: float = 0.0
	for pos: Vector3 in uturn.curve.get_baked_points():
		tip = maxf(tip, pos.x)
	check(on_circle and absf(tip - 59.5) < 0.05, "The U-turn follows the endcap: a 1.2 m semicircle that reaches 0.5 m before the road end")
	network.release()
	check(right.nodes.is_empty() and network.junctions.is_empty(), "Releasing the network breaks its node and junction links")
	return true

## Two roads meeting end to end continue into each other on the same side, whichever way they're drawn.
func test_network_joint() -> bool:
	var a: TramTrackData = laid(21, [Vector3.ZERO, Vector3(30, 0, 0)])
	var same_way: TramTrackData = laid(22, [Vector3(30, 0, 0.5), Vector3(60, 0, 0)])
	var network := TramTrackNetwork.build([a, same_way])
	var meeting: TramMeeting = network.meeting_at(21, true)
	check(meeting != null and meeting.kind() == TramMeeting.Kind.JOINT and network.meeting_at(22, false) == meeting, "Two road ends form a joint")
	check(network.tracks.size() == 6 and not network.is_capped(21, true), "A joint gets no U-turn, only the two outer ends do")
	var next: Array = next_after(network.right_track(21), true)
	check(next[0] == network.right_track(22) and next[1] == true, "Right track continues into the next road's right track")
	check(network.right_track(21).get_end_node().position == network.right_track(22).get_rail_node(0).position,
		"Joined track ends share one point")
	check(drive(network.right_track(21)).size() == 6, "A tram drives the whole two-road line round")
	network.release()
	var other_way: TramTrackData = laid(23, [Vector3(60, 0, 0), Vector3(30, 0, 0)])
	network = TramTrackNetwork.build([a, other_way])
	next = next_after(network.right_track(21), true)
	check(next[0] == network.left_track(23) and next[1] == false,
		"Into a road drawn the other way, the right track continues into its left track, driven against its node order")
	network.release()
	# Both roads start at a right-angle corner, like roads 355 and 133 at Knieper: by distance every
	# track end there is equally near both of the other road's ends. Trams must still keep right.
	var east: TramTrackData = laid(29, [Vector3(100, 0, 0), Vector3(130, 0, 0)])
	var north: TramTrackData = laid(30, [Vector3(100, 0, 0), Vector3(100, 0, -30)])
	network = TramTrackNetwork.build([east, north])
	next = next_after(network.left_track(29), false)
	var after_corner: Array = next_after(next[0], next[1]) if next[0] != null else [null, false]
	check(network.corner_tracks.has(next[0]) and after_corner[0] == network.right_track(30) and after_corner[1] == true,
		"Arriving at a corner where both roads start, the left track continues round the corner into the other road's right track")
	check(keeps_right(drive(network.right_track(29))), "Round the corner trams keep right both ways")
	network.release()
	return true

## Corner clearances: none at a nearly straight joint, radius × tan(bend / 2) at a bend, capped at
## CORNER_MAX_CLEARANCE and at CORNER_ROAD_SHARE of the shorter road.
func test_corner_clearance() -> bool:
	for case: Array in [[2.0, 0.0], [20.0, 8.0 * tan(deg_to_rad(10.0))], [73.0, 8.0 * tan(deg_to_rad(36.5))], [90.0, 8.0], [104.0, 10.0]]:
		var bend: float = deg_to_rad(case[0])
		var a: TramTrackData = laid(40, [Vector3(-40, 0, 0), Vector3.ZERO])
		var b: TramTrackData = laid(41, [Vector3.ZERO, Vector3(cos(bend), 0, sin(bend)) * 40.0])
		var meeting: TramMeeting = TramTrackNetwork.find_meetings([a, b]).filter(func(m: TramMeeting) -> bool: return m.ends.size() == 2)[0]
		check(absf(rad_to_deg(meeting.bend()) - case[0]) < 0.5, "A %d° joint bends by %.1f°" % [case[0], rad_to_deg(meeting.bend())])
		check(absf(TramTrackNetwork.corner_clearance(meeting) - case[1]) < 0.05,
			"A %d° joint has a clearance of %.2f m: %.2f" % [case[0], case[1], TramTrackNetwork.corner_clearance(meeting)])
	var long_road: TramTrackData = laid(42, [Vector3(-40, 0, 0), Vector3.ZERO])
	var short_road: TramTrackData = laid(43, [Vector3.ZERO, Vector3(0, 0, 15)])
	var short_corner: TramMeeting = TramTrackNetwork.find_meetings([long_road, short_road]).filter(func(m: TramMeeting) -> bool: return m.ends.size() == 2)[0]
	check(absf(TramTrackNetwork.corner_clearance(short_corner) - 6.0) < 0.05, "A short road caps the clearance at 40 % of its 15 m")
	return true

## A right-angle corner: both roads' running tracks stop 8 m short of it, and two curved corner tracks
## join them smoothly, so trams round the corner without a kink and keep right both ways.
func test_network_corner() -> bool:
	var a: TramTrackData = laid(44, [Vector3(-50, 0, 0), Vector3.ZERO])
	var b: TramTrackData = laid(45, [Vector3.ZERO, Vector3(0, 0, 50)])
	var network := TramTrackNetwork.build([a, b])
	var meeting: TramMeeting = network.meeting_at(44, true)
	check(TramTrackNetwork.is_corner(meeting) and absf(network.end_trim(44, true) - 8.0) < 0.05 and absf(network.end_trim(45, false) - 8.0) < 0.05,
		"A right-angle joint is a corner with 8 m clearance on both roads")
	check(network.corner_tracks.size() == 2 and network.tracks.size() == 8 and network.junctions.size() == 8,
		"Two running tracks per road, two U-turns, two corner tracks; each corner track is joined at both ends")
	var h: float = a.surface_height()
	check(network.right_track(44).get_end_node().position.distance_to(Vector3(-8, h, 1.2)) < 0.05,
		"Road a's right track stops 8 m before the corner")
	var arriving: RailTrackData = network.right_track(44)
	var next: Array = next_after(arriving, true)
	var corner: RailTrackData = next[0]
	check(network.corner_tracks.has(corner) and next[1] == true and next_after(corner, true)[0] == network.right_track(45),
		"Road a's right track continues round the corner into road b's right track")
	# Smooth: the corner track leaves along the running track and arrives along the next one.
	var leave_dir: Vector3 = (corner.get_rail_node(1).position - corner.get_rail_node(0).position).normalized()
	var arrive_dir: Vector3 = (corner.get_end_node().position - corner.get_rail_node(corner.nodes.size() - 2).position).normalized()
	check(leave_dir.dot(Vector3.RIGHT) > 0.99 and arrive_dir.dot(Vector3.BACK) > 0.99,
		"No kink: the corner track leaves along +X and arrives along +Z: %s, %s" % [leave_dir, arrive_dir])
	# Both start 8 m before the corner, 1.2 m apart, so one turns tighter than the other.
	var lengths: Array[float] = []
	for track: RailTrackData in network.corner_tracks:
		lengths.append(track.curve.get_baked_length())
	check(absf(lengths[0] - lengths[1]) > 1.0 and lengths.all(func(l: float) -> bool: return l > 9.0 and l < 17.0),
		"An inner and an outer corner track, quarter turns of about 6.8 and 9.2 m radius: %s" % [lengths])
	check(keeps_right(drive(network.right_track(44))) and drive(network.right_track(44)).size() == 8,
		"A tram drives round: right track, corner, b's right track, U-turn, b's left track, corner, a's left track, U-turn")
	network.release()
	return true

## Point the switch at `junction` to the movable arm that leads on to `target` (the arm's track has
## its far end joined to it). Returns false if no movable arm does.
func route_to(junction: RailJunctionData, target: RailTrackData) -> bool:
	for arm: RailJunctionArm in junction.node_forks:
		if arm.static_track:
			continue
		var movable: RailTrackData = arm.track
		var far: RailNodeData = movable.get_end_node() if arm.railNode.is_first() else movable.get_rail_node(0)
		if far.junction() != null and far.junction().connected_tracks.has(target.num):
			return junction.set_connected_track(movable.num)
	return false

## Three road ends make a T: the straight pair is the main road, the third the side road. Trams go
## straight on by default and turn into and out of the side road when the switches are set.
func test_network_fork() -> bool:
	var a: TramTrackData = laid(24, [Vector3.ZERO, Vector3(30, 0, 0)])
	var b: TramTrackData = laid(25, [Vector3(30, 0, 0), Vector3(60, 0, 0)])
	var c: TramTrackData = laid(26, [Vector3(30, 0, 40), Vector3(30, 0, 0)])
	var network := TramTrackNetwork.build([a, b, c])
	var meeting: TramMeeting = network.meeting_at(24, true)
	check(meeting.kind() == TramMeeting.Kind.FORK and meeting.ends.size() == 3, "Three road ends form a fork")
	var parts: Dictionary = meeting.t_parts()
	check(not parts.is_empty() and parts.side.tram == c and parts.main[0].tram == a and parts.main[1].tram == b,
		"The two roads in line are the main road, the third one the side road")
	a.fork_side = true
	check(meeting.t_parts().side.tram == a, "A road marked forkSide is the side road, even when it lines up with another")
	b.fork_side = true
	check(meeting.t_parts().side.tram == c, "With two roads marked, the geometry decides")
	a.fork_side = false
	b.fork_side = false
	check(network.tracks.size() == 15 and network.junctions.size() == 12,
		"A T: six running tracks, three U-turns, two through pieces and four turns; six switches")
	var h: float = a.surface_height()
	check(network.right_track(24).get_end_node().position.distance_to(Vector3(24, h, 1.2)) < 0.05
		and network.left_track(26).get_end_node().position.distance_to(Vector3(30 - 1.2, h, 6)) < 0.05,
		"At a T every running track stops FORK_CLEARANCE before the meeting")
	var facing: RailJunctionData = network.right_track(24).end_junction()
	check(facing.node_forks.size() == 3 and facing.get_root_track_num() == network.right_track(24).num and facing.is_changable(),
		"Where a main track arrives, a switch with the running track as its static arm")
	var straight: Array[Array] = drive(network.right_track(24))
	check(straight.size() == 8 and straight[2][0] == network.right_track(25) and straight[6][0] == network.left_track(24),
		"By default trams go straight through the T, both ways")
	var through: RailTrackData = next_after(network.right_track(24), true)[0]
	check(through != null and through.line_name.contains("through") and through.get_end_node().position == network.right_track(25).get_rail_node(0).position,
		"The through piece joins the main road's running tracks across the fork")
	check(route_to(facing, network.left_track(26)), "The facing switch can be set to turn into the side road")
	var turning: Array[Array] = drive(network.right_track(24))
	check(turning.size() == 8 and turning[2][0] == network.left_track(26) and turning[2][1] == false
		and turning[4][0] == network.right_track(26) and turning[4][1] == true and turning[6][0] == network.left_track(24),
		"Turning in, trams keep right on the side road, U-turn at its end, and turn back out onto the main road")
	network.release()
	var main: TramTrackData = laid(27, [Vector3(100, 0, 0), Vector3(115, 0, 0), Vector3(130, 0, 0)])
	var side: TramTrackData = laid(28, [Vector3(115, 0, 40), Vector3(115, 0, 1)])
	network = TramTrackNetwork.build([main, side])
	var t_meeting: TramMeeting = network.meeting_at(28, true)
	check(t_meeting.kind() == TramMeeting.Kind.FORK and t_meeting.through.size() == 1 and t_meeting.through[0] == main and network.is_capped(27, false) and network.is_capped(27, true),
		"A road ending at another road's middle is a fork; the main road still ends in U-turns")
	network.release()
	return true
#endregion

## Clickable switch posts at a T: one RailJunction3D per facing switch (where a tram chooses), none
## at trailing switches. Also the T's drawn rails: trimmed road tiles and single-track connectors. Flipping one turns the tram into the side road; the post works without the rail
## track store, since tram track numbers are not rail track numbers.
func test_switch_views() -> bool:
	var a: TramTrackData = laid(31, [Vector3(200, 0, 0), Vector3(230, 0, 0)])
	var b: TramTrackData = laid(32, [Vector3(230, 0, 0), Vector3(260, 0, 0)])
	var c: TramTrackData = laid(33, [Vector3(230, 0, 40), Vector3(230, 0, 0)])
	var loader := TramTracksLoader.new()
	tree.root.add_child(loader)
	loader.network = TramTrackNetwork.build([a, b, c])
	var facing: Array[RailJunctionData] = loader.network.facing_switches
	check(facing.size() == 3 and facing.has(loader.network.right_track(31).end_junction())
		and facing.has(loader.network.right_track(33).end_junction()),
		"A T has three facing switches: both main directions and the way out of the side road")
	loader.spawn_switches()
	loader.spawn_switches()
	var views: Array[RailJunction3D] = []
	for child: Node in loader.get_children():
		if child is RailJunction3D:
			views.append(child)
	check(views.size() == 3, "One switch post per facing switch, spawned once: %d" % views.size())
	var switch: RailJunctionData = loader.network.right_track(31).end_junction()
	var view: RailJunction3D = switch.fork3d
	check(view != null and view.fork_obj == switch and view.position == switch.pos and view.fork_mesh.visible and view.fork_arrow_mesh.visible,
		"The post stands at the switch and shows its arrow")
	var straight: int = switch.setting.current.connected
	switch.switch()
	var turned: RailTrackData = loader.network.find(switch.setting.current.connected)
	check(switch.setting.current.connected != straight and turned.line_name.contains("turn in"),
		"Clicking the post (switching) sends trams into the side road")

	# What is drawn at the T is what trams drive: road tiles stop at the clearance, single-track rails
	# follow the through pieces and turns in between.
	check(loader.network.fork_tracks.size() == 6, "A T adds six tracks: two through pieces and four turns")
	loader.spawn_connectors()
	loader.spawn_connectors()
	var connectors: Array[TramConnector3D] = []
	for child: Node in loader.get_children():
		if child is TramConnector3D:
			connectors.append(child)
	check(connectors.size() == 6, "One single-track view per fork track, spawned once: %d" % connectors.size())
	var through: RailTrackData = loader.network.find(straight)
	var through_view: TramConnector3D = loader.get_node("TramConnector_%d" % through.num)
	check(through_view.track == through and absf(through_view.get_path_3d().curve.get_baked_length() - through.curve.get_baked_length()) < 0.01
		and through_view.get_path_3d().curve.get_point_position(0) == loader.network.right_track(31).get_end_node().position,
		"The through piece's rails follow its track and start where the road's running track ends")
	var main_view: TramTrack3D = TramTrack3D.of(a, loader.network.end_trim(31, false), loader.network.end_trim(31, true), true, false)
	check(absf(main_view.get_path_3d().curve.get_baked_length() - (a.length() - TramTrack3D.ENDCAP_LENGTH - TramTrackNetwork.FORK_CLEARANCE)) < 0.5,
		"The road's tiles stop at the U-turn on one end and at the fork clearance on the other")
	main_view.free()
	loader.free()
	return true

## The temporary Stralsund test line: a chain of seven roads, so U-turns only at its two outer ends.
func test_franzburger_line() -> bool:
	var roads := RoadStore.new()
	for record: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(MapPaths.json("franzburger", "roads"))):
		roads.add(RoadMapper.road_from_data_json(record))
	var loader := TramTracksLoader.new()
	# The map grows (tracks 11/12 on roads 33/122 were added at the 366/367 joint as a side road), so
	# the expected numbers come from the map's own meetings instead of being written in here. What
	# stays fixed is Line 1 itself: tracks 1-7, 9, 10, and the depot spur, track 8.
	check(loader.load_tram_tracks(roads, "franzburger") == OK and loader.storage.get_all().size() >= 10, "Franzburger's tram line loads")
	var network: TramTrackNetwork = loader.network
	var line_ends: int = 0
	var joints: int = 0
	var ts: int = 0
	for meeting: TramMeeting in network.meetings:
		match meeting.kind():
			TramMeeting.Kind.LINE_END: line_ends += 1
			TramMeeting.Kind.JOINT: joints += 1
			TramMeeting.Kind.FORK:
				check(not meeting.t_parts().is_empty(), "Every Franzburger fork is a T: %s" % [meeting.ends])
				ts += 1
	var capped: int = 0
	for track: TramTrackData in loader.storage.get_all():
		for at_last: bool in [false, true]:
			capped += 1 if network.is_capped(track.num, at_last) else 0
	check(capped == line_ends and capped >= 3, "A U-turn at every line end, at least at Altstadt, Knieper and the depot: %d" % capped)
	# Roads 115 (track 6) and 114 (track 8, the depot spur) leave the fork almost in line, but the spur
	# is marked forkSide, so the line 115 -> 137 (on to Knieper) is the main road.
	var parts: Dictionary = network.meeting_at(8, true).t_parts()
	check(not parts.is_empty() and parts.side.tram.num == 8, "The depot spur, marked forkSide, is the side road of the T")
	# Corners each add two corner tracks and turn one joint per direction into two.
	var corners: int = network.corner_tracks.size() / 2
	check(corners >= 3, "At least the three sharp corners (roads 368/116, 137/355, 355/133) get corner tracks: %d corners" % corners)
	var road_count: int = loader.storage.get_all().size()
	check(network.tracks.size() == 2 * road_count + line_ends + 6 * ts + 2 * corners,
		"Two running tracks per road, one per U-turn, six per T, two per corner: %d tracks" % network.tracks.size())
	check(network.junctions.size() == 2 * joints + 2 * line_ends + 6 * ts + 2 * corners,
		"Two junctions per joint and per U-turn, six switches per T, two more per corner: %d junctions" % network.junctions.size())
	var driven: Array[Array] = drive(network.right_track(1))
	var line: Array[int] = [1, 2, 3, 4, 5, 6, 7, 9, 10]
	check(visits_both_ways(network, driven, line) and comes_back(driven, network.right_track(1)),
		"By default a tram drives the whole of Line 1 past the Knieper stop (road 355) and back, whichever way each road is drawn")
	check(not visits_any(network, driven, side_roads(loader, line)), "By default a tram stays off the depot spur and the side roads")
	check(follows(driven, network.left_track(7), network.left_track(9)), "Coming back from Knieper, road 355 leads onto road 137")
	check(keeps_right(driven), "Right tracks are driven in node order and left tracks against it: trams keep right")
	# Set the route into the depot: into the spur at the fork, and back out towards the Altstadt.
	# Road 115 starts at the fork, so trams arrive there on its left track (at node 0) and leave on
	# its right one; road 114 ends there, so its right track arrives and its left one leaves.
	check(route_to(network.left_track(6).start_junction(), network.left_track(8))
		and route_to(network.right_track(8).end_junction(), network.right_track(6)),
		"The switches can be set for the depot spur")
	var to_depot: Array[Array] = drive(network.right_track(1))
	var outbound: Array[int] = [1, 2, 3, 4, 5, 6]
	check(visits_both_ways(network, to_depot, outbound) and visits_both_ways(network, to_depot, [8])
		and not visits_any(network, to_depot, [7, 9, 10]) and comes_back(to_depot, network.right_track(1)) and keeps_right(to_depot),
		"With the switches set, a tram goes into the depot spur and back")
	loader.free()
	return true

## The editor preview: two thin lines per tram track, on the track centrelines beside the road centre.
func test_editor_preview() -> bool:
	var key: String = "__tram_preview_test_%d" % OS.get_process_id()
	MapPaths.use_test_root()
	var folder: String = MapPaths.json_dir(key)
	DirAccess.make_dir_recursive_absolute(folder)
	var road_record: Dictionary = {"num": 3, "type": "rural_road", "points": [{"pos": [0, 0, 0]}, {"pos": [40, 2, 0]}, {"pos": [70, 2, 30]}]}
	write(folder.path_join("roads.json"), [road_record])
	write(folder.path_join("tram_tracks.json"), [{"num": 9, "roadNum": 3}])
	var world := WorldEditorObjects.new()
	world.map_key = key
	tree.root.add_child(world)
	var infr := GeneratedInfrContainer.new()
	infr.name = "EditorInfr"
	infr.position = Vector3(5, 0, 0)
	world.add_child(infr)
	var store := EditorTramTracksStore.new()
	var result: EditorActionResult = store.load_world(world)
	check(result.ok and result.count == 1, "The tram track preview loads")
	var trams: EditorTrams = EditorTrams.find(world)
	check(trams != null and trams.get_parent() == infr and store.load_world(world).ok and EditorTrams.find(world) == trams, "EditorTrams is added once, below EditorInfr")
	var line := world.get_node_or_null("EditorInfr/EditorTrams/TramTrack_9") as LinePath3D
	check(line != null and line.get_meta("road_num") == 3, "Each tram track is one path")
	if line != null:
		check(line.curve.point_count == 3 and line.owner == world and trams.owner == world, "It has the road's few points and is saved with the scene")
		var road_curve: Curve3D = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, road_record).ensure_curve()
		var furthest: float = 0.0
		for step: int in 11:
			var share: float = step / 10.0
			var place: Vector3 = line.to_global(line.curve.sample_baked(line.curve.get_baked_length() * share))
			furthest = maxf(furthest, place.distance_to(road_curve.sample_baked(road_curve.get_baked_length() * share) + Vector3.UP * EditorTramTracksStore.LIFT))
		check(furthest < 0.05, "It follows the road through the bend, a little above it: %.3f m off" % furthest)
		var material := line.material as ShaderMaterial
		check(material.get_shader_parameter("as_two_lines") == true
			and is_equal_approx(material.get_shader_parameter("track_offset"), EditorTramTracksStore.TRACK_OFFSET), "The material draws two lines, on the middle of each track")
	print("Checking a tram preview with a missing road; the following error is expected.")
	write(folder.path_join("tram_tracks.json"), [{"num": 9, "roadNum": 3}, {"num": 10, "roadNum": 77}])
	check(not store.load_world(world).ok and world.get_node_or_null("EditorInfr/EditorTrams/TramTrack_9") == line,
		"A bad tram_tracks.json keeps the earlier preview")
	world.free()
	remove(folder, key)
	return true

## The road inspector's Add/Remove Tram Track buttons, through EditorTramTracksStore.
func test_authoring() -> bool:
	var key: String = "__tram_authoring_test_%d" % OS.get_process_id()
	MapPaths.use_test_root()
	var folder: String = MapPaths.json_dir(key)
	DirAccess.make_dir_recursive_absolute(folder)
	var tram_path: String = folder.path_join("tram_tracks.json")
	write(folder.path_join("roads.json"), [
		{"num": 3, "type": "rural_road", "points": [{"pos": [0, 0, 0]}, {"pos": [40, 0, 0]}]},
		{"num": 4, "type": "rural_road", "points": [{"pos": [40, 0, 0]}, {"pos": [80, 0, 0]}]}])
	var first: EditorActionResult = EditorTramTracksStore.add_on_road(key, 3)
	check(first.ok and first.count == 1 and FileAccess.file_exists(tram_path), "The first tram track creates tram_tracks.json")
	var second: EditorActionResult = EditorTramTracksStore.add_on_road(key, 4, "Line 1")
	check(second.ok and second.count == 2 and not second.backup.is_empty(), "Later tracks take the next number; the file is backed up")
	check(FileAccess.get_file_as_string(tram_path) == '[\n\t{"num": 1, "roadNum": 3},\n\t{"num": 2, "roadNum": 4, "name": "Line 1"}\n]\n',
		"tram_tracks.json is written one track per line, with integer numbers")
	print("Checking refused tram track edits; the following messages are expected.")
	check(not EditorTramTracksStore.add_on_road(key, 3).ok, "A road gets at most one tram track")
	check(not EditorTramTracksStore.add_on_road(key, 99).ok, "Only saved roads get tram track")
	check(not EditorTramTracksStore.remove_from_road(key, 99).ok, "Removing from a road without tram track fails")
	var removed: EditorActionResult = EditorTramTracksStore.remove_from_road(key, 3)
	var left: Array = EditorTramTracksStore.read_tracks(key).tracks
	check(removed.ok and removed.count == 1 and left.size() == 1 and left[0].road_num == 4, "Removing takes away only that road's track")
	check(EditorTramTracksStore.add_on_road(key, 3).count == 3, "Numbers are not reused within a file's highest number")
	write(tram_path, {"broken": true})
	check(not EditorTramTracksStore.add_on_road(key, 3).ok and FileAccess.get_file_as_string(tram_path) == '{"broken":true}',
		"An invalid tram_tracks.json is never overwritten")
	for name: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	remove(folder, key)
	return true

func write(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()

func remove(folder: String, key: String) -> void:
	for name: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(MapPaths.map_dir(key))
	MapPaths.use_default_root()
