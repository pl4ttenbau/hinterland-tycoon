extends RefCounted
## DepotLoader reads all depots of a map from one file (vehicles_depots.json), one list per network.
## Uses throwaway maps under tmp/ (MapPaths.use_test_root()), never world/.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	MapPaths.use_test_root()
	# GlobalState keeps the loaded depots; restore whatever was there before.
	var previous: Array = [GlobalState.rail_depots, GlobalState.road_depots, GlobalState.tram_depots]
	for test: Callable in [test_all_sections, test_missing]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	GlobalState.rail_depots = previous[0]
	GlobalState.road_depots = previous[1]
	GlobalState.tram_depots = previous[2]
	for key: String in _maps:
		var folder: String = MapPaths.json_dir(key)
		for file_name: String in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(file_name))
		DirAccess.remove_absolute(folder)
		DirAccess.remove_absolute(MapPaths.map_dir(key))
	MapPaths.use_default_root()
	print("Depot loader tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## Throwaway maps made by map_with(), removed at the end.
var _maps: Array[String] = []

## A throwaway map folder; `depots` is written as its vehicles_depots.json unless it is null.
func map_with(suffix: String, depots: Variant) -> String:
	var key: String = "__depot_loader_test_%s_%d" % [suffix, OS.get_process_id()]
	var folder: String = MapPaths.json_dir(key)
	DirAccess.make_dir_recursive_absolute(folder)
	_maps.append(key)
	var path: String = folder.path_join(DepotLoader.DEPOTS_FILE_STEM + ".json")
	if depots == null:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	else:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(depots))
		file.close()
	return key

func test_all_sections() -> bool:
	var key: String = map_with("all", {
		"railDepots": [{"num": 1, "name": "Rail", "trackNum": 16, "trackPos": "END"}],
		"roadDepots": [{"num": 1, "name": "Road", "roadNum": 363, "roadPos": "END"}, "not a depot"],
		"tramDepots": [{"num": 2, "name": "Tram", "tramTrackNum": 1, "trackPos": "START"}],
	})
	var loader := DepotLoader.new()
	loader.load_rail_depots(key)
	print("Checking a broken depot entry; the following error is expected.")
	loader.load_road_depots(key)
	loader.load_tram_depots(key)
	check(loader.rail_depots.size() == 1 and loader.rail_depots[0].track_num == 16 and GlobalState.rail_depots == loader.rail_depots,
		"Rail depots load from their list")
	check(loader.road_depots.size() == 1 and loader.road_depots[0].road_num == 363 and GlobalState.road_depots == loader.road_depots,
		"Road depots load; an entry that isn't an object is skipped, not fatal")
	check(loader.tram_depots.size() == 1 and loader.tram_depots[0].tram_track_num == 1 and loader.tram_depots[0].is_at_start()
		and GlobalState.tram_depots == loader.tram_depots, "Tram depots load from their list")
	loader.free()
	return true

## A map without a depots file, or without one network's list, has no depots of that kind; it doesn't
## stop the map from loading (it used to fail on a missing file).
func test_missing() -> bool:
	var loader := DepotLoader.new()
	var no_file: String = map_with("none", null)
	loader.load_rail_depots(no_file)
	loader.load_road_depots(no_file)
	loader.load_tram_depots(no_file)
	check(loader.rail_depots.is_empty() and loader.road_depots.is_empty() and loader.tram_depots.is_empty(),
		"A map without a depots file has no depots")
	check(DepotLoader.read_section(map_with("rail_only", {"railDepots": []}), "tramDepots").is_empty(),
		"A missing list means no depots of that network")
	loader.free()
	return true
