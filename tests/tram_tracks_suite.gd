extends RefCounted
## Tram track data (T1): the TRAM domain, TramMapper records, and TramTracksLoader laying each track
## on its host road from a throwaway map's trams.json (under tmp/, see MapPaths).

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	for test: Callable in [test_domain, test_mapper, test_follow, test_loader, test_loader_rejects]:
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
	check(EnumInfrDomain.json_stem(EnumInfrDomain.TRAM) == "trams" and EnumInfrDomain.num_key(EnumInfrDomain.TRAM) == "tramTrackNum",
		"Tram tracks live in trams.json and are referenced as tramTrackNum (tramNum is for vehicles)")
	check(EnumInfrDomain.node_name(EnumInfrDomain.TRAM, 4) == "TramTrack_4", "Tram track nodes are named like other lines")
	return true

func test_mapper() -> bool:
	var record: Dictionary = {"num": 3, "roadNum": 12, "name": "Line 1", "tag": "T1"}
	var track: TramTrackData = TramMapper.tram_track_from_dict(record)
	check(track != null and track.num == 3 and track.road_num == 12 and track.line_name == "Line 1" and track.tag == "T1",
		"Every tram track field is read")
	check(JSON.stringify(TramMapper.tram_track_to_dict(track)) == JSON.stringify(record), "Every field is written back, in order")
	var bare: TramTrackData = TramMapper.tram_track_from_dict({"num": 0, "roadNum": 0})
	check(bare != null and TramMapper.tram_track_to_dict(bare).keys() == ["num", "roadNum"], "Optional fields are only written when set")
	print("Checking invalid tram track records; the following errors are expected.")
	for invalid: Variant in [{"roadNum": 1}, {"num": 1}, {"num": -1, "roadNum": 1}, {"num": 1, "roadNum": 1.5},
			{"num": 1, "roadNum": 1, "name": 7}, []]:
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
		"A map without trams.json has no tram track")
	loader.free()
	write(folder.path_join("trams.json"), [{"num": 2, "roadNum": 1}, {"num": 7, "roadNum": 4, "name": "Ring"}])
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
	print("Checking invalid trams.json files; the following errors are expected.")
	for bad: Variant in [{"num": 1}, [{"num": 1, "roadNum": 9}], [{"num": 1, "roadNum": 1}, {"num": 1, "roadNum": 1}], [{"num": 1}], ["text"]]:
		write(folder.path_join("trams.json"), bad)
		var loader := TramTracksLoader.new()
		check(loader.load_tram_tracks(roads_with([1]), key) != OK and loader.storage.get_all().is_empty() and not loader.is_loaded,
			"A bad trams.json leaves no partial tram network: %s" % str(bad))
		loader.free()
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
