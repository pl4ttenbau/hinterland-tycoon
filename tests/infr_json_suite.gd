## Regression checks for infrastructure JSON persistence, scene ownership and undo.
class_name InfrJsonSuite extends RefCounted

var failures: int = 0
var checks: int = 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func run(tree: SceneTree) -> int:
	for test: String in ["test_save_selection_diagnostics", "test_save", "test_rail_forks_on_save", "test_stops_follow_point_changes", "test_stops_on_road_saves", "test_stop_catalog_problems", "test_stop_anchors", "test_interchanges_text", "test_formatting", "test_load", "test_number_groups", "test_edit_in_cache_button", "test_standalone_editorobjects", "test_cache_upgrade", "test_runtime_cache", "test_project_json"]:
		check(call(test, tree) == true, test + " completed")
	print("Infrastructure JSON tests: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0

## Reproduce the observed omission without assuming how authored lines reached the reference tree.
## Also exercise the actual drawing/undo/save path with sparse IDs; never use the live map files.
func test_save_selection_diagnostics(tree: SceneTree) -> bool:
	MapPaths.use_test_root()
	var world := WorldMapScene.new()
	world.map_key = "__save_selection_%d" % OS.get_process_id()
	tree.root.add_child(world)
	var directory: String = MapPaths.json_dir(world.map_key)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var path: String = InfrJsonStore.path_for(world, EnumInfrDomain.RAIL)
	var records: Array = []
	for num: int in [36, 40, 121]:
		records.append({"num": num, "name": "Saved", "type": "1000_MM",
			"points": [{"pos": [num * 10, 0, 0]}, {"pos": [num * 10 + 5, 0, 0]}]})
	write_text(path, JSON.stringify(records))
	var rails := GeneratedRailLines.new()
	world.add_child(rails)
	rails.owner = world
	var store := InfrJsonStore.new()
	check(store.load_world(world, EnumInfrDomain.RAIL).ok, "Sparse rail IDs load")
	var history := History.new()
	var drawing := InfrDrawingTool.new()
	drawing.begin(world, EnumInfrDomain.RAIL)
	for offset: int in range(4):
		drawing.points.assign([Vector3(10 * offset, 0, 20), Vector3(10 * offset + 5, 0, 20)])
		check(drawing.finish(history), "Replacement rail commits")
	var cache: Node3D = EditorCache.find(world)
	check(cache.get_child_count() == 4 and cache.has_node("RailTrack_122") and cache.has_node("RailTrack_125"),
		"Gaps are not reused; all new rails are in the cache")
	history.undo.undo()
	history.undo.redo()
	check(cache.has_node("RailTrack_125"), "Undo/redo keeps drawn rails in the cache")
	# Scene persistence keeps the same IDs and cache ownership, independently of JSON persistence.
	var packed := PackedScene.new()
	check(packed.pack(world) == OK, "Authored world packs")
	var restored: Node = packed.instantiate()
	check(restored.get_node("EditorCache/RailTrack_122").num == 122 and
		restored.get_node("EditorCache/RailTrack_125").num == 125, "Scene round trip preserves cache location and IDs")
	restored.free()
	# Deliberately reproduce the on-disk symptom: move all four outside the save selection.
	for line: Node in cache.get_children():
		line.reparent(rails)
	var report: Dictionary = InfrJsonStore.describe_save(path, [], EnumInfrDomain.RAIL, world, "bulk")
	check(report.map == world.map_key and report.selected_ids.is_empty() and report.skipped.size() == 7,
		"Diagnostics identify the map, empty selection and all skipped references")
	check(report.skipped[0].has("path") and report.skipped[0].has("num") and report.skipped[0].points == 2,
		"Diagnostics include scene path, exported ID and point count")
	var saved: EditorActionResult = store.save_world(world, EnumInfrDomain.RAIL)
	check(saved.ok and saved.count == 3 and saved.saved_ids.is_empty() and saved.notice.contains("122, 123, 124, 125"),
		"Bulk save exposes missing excluded rails without claiming to have saved them")
	check(InfrJsonStore.read_records(path).records.size() == 3, "References are never silently resurrected")
	var selected: Array[EditorInfrLine3D] = [rails.get_node("RailTrack_122")]
	saved = store.save_lines(path, selected, EnumInfrDomain.RAIL, world)
	check(saved.ok and saved.saved_ids == [122] and saved.count == 4 and not saved.backup.is_empty(),
		"Save Single writes the selected reference's exported ID and reports its backup")
	check(saved.notice.contains("123, 124, 125") and not saved.notice.contains("122,"),
		"Single save still identifies excluded missing siblings")
	# Recover intended authoring through the existing cache workflow, preserving transforms.
	for num: int in [123, 124, 125]:
		rails.get_node("RailTrack_%d" % num).reparent(cache)
	saved = store.save_world(world, EnumInfrDomain.RAIL)
	check(saved.ok and saved.saved_ids == [123, 124, 125] and saved.count == 7 and saved.notice.is_empty(),
		"Bulk save merges exactly the cached IDs; gaps and reference siblings stay intact")
	drawing.clear()
	history.undo.clear_history()
	history.undo.free()
	world.free()
	for name: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	MapPaths.use_default_root()
	return true

func fixture() -> Array:
	return [{"num": 7, "name": "Original", "type": "750_MM", "tag": "keep", "hideBed": true,
		"extension": {"keep": 4}, "points": [
			{"pos": [1, 2, 3], "fork": {"connectiveTracks": [8]}, "custom": "keep"},
			{"pos": [8, 3, 4], "station": {"name": "keep"}}
			## Track 8 runs straight into the start of the saved line 7 (world (10, 5, -3), see make_line), along
			## the way its rails leave there (handleOut (2, 6, 12) in world scale), so the
			## fork 7 -> 8 is what the geometry calls for and survives the fork regeneration on save.
		]}, {"num": 8, "name": "Unseen", "type": "750_MM", "points": [{"pos": [9, 5, -9]}, {"pos": [10, 5, -3]}]}]

func make_line(tree: SceneTree) -> EditorInfrLine3D:
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRail(7, "Edited")
	tree.root.add_child(line)
	line.position = Vector3(10, 5, -3)
	line.scale = Vector3(2, 3, 4)
	line.curve = Curve3D.new()
	line.curve.add_point(Vector3.ZERO, Vector3.ZERO, Vector3(1, 2, 3))
	line.curve.add_point(Vector3(4, 1, 0), Vector3(-2, -1, 0))
	return line

## Rail saves regenerate forks from the geometry, and a fork that only lists tracks no longer blocks
## changing a track's point count: it is rebuilt on the new end instead.
func test_rail_forks_on_save(tree: SceneTree) -> bool:
	var directory: String = "/tmp/hinterland-forks-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("tracks.json")
	## Track 1 ends at (10, 0, 0) with a fork to track 2, which continues straight on from there.
	write_text(path, JSON.stringify([
		{"num": 1, "name": "One", "type": "750_MM", "points": [{"pos": [0, 0, 0]},
			{"pos": [10, 0, 0], "fork": {"connectiveTracks": [2]}}]},
		{"num": 2, "name": "Two", "type": "750_MM", "points": [{"pos": [10, 0, 0]}, {"pos": [20, 0, 0]}]},
	]) + "\n")
	var store: InfrJsonStore = InfrJsonStore.new()
	## The editor adds a middle point to track 1: three points now, the fork's old index is a middle point.
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRail(1, "One")
	tree.root.add_child(line)
	line.curve = Curve3D.new()
	for x: float in [0.0, 5.0, 10.0]:
		line.curve.add_point(Vector3(x, 0, 0))
	var lines: Array[EditorInfrLine3D] = [line]
	check(store.save_lines(path, lines, EnumInfrDomain.RAIL).ok, "A generated fork does not block a changed point count")
	var data: Array = InfrJsonStore.read_records(path).records
	check(not data[0].points[1].has("fork"), "The fork does not stay on what is now a middle point")
	check(data[0].points[2].fork.connectiveTracks.map(func(n: Variant) -> int: return int(n)) == [2], "The fork is rebuilt on the new end")
	check(data[1].points[0].fork.connectiveTracks.map(func(n: Variant) -> int: return int(n)) == [1], "The track it meets gets its fork too")
	check(not data[0].points[0].has("fork") and not data[1].points[1].has("fork"), "Open ends get no fork")
	## An end moved 10 cm off its neighbour still saves, but the save says so.
	line.curve.set_point_position(2, Vector3(9.9, 0, 0))
	var near: EditorActionResult = store.save_lines(path, lines, EnumInfrDomain.RAIL)
	check(near.ok and near.notice.contains("track 1 end and track 2 start are 10 cm apart"), "A save warns about track ends that almost meet")
	line.curve.set_point_position(2, Vector3(10, 0, 0))
	near = store.save_lines(path, lines, EnumInfrDomain.RAIL)
	check(near.ok and near.notice.is_empty(), "Joined exactly again, the warning is gone")
	## A fork with more than its track list is hand-made meaning and still blocks.
	var records: Array = InfrJsonStore.read_records(path).records
	records[0].points[2].fork["static"] = true
	write_text(path, JSON.stringify(records) + "\n")
	line.curve.add_point(Vector3(15, 0, 0))
	check(not store.save_lines(path, lines, EnumInfrDomain.RAIL).ok, "A fork with extra keys still blocks a changed point count")
	line.queue_free()
	for file: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
	DirAccess.remove_absolute(directory)
	return true

## Stops name a node by index. Adding a point before them must not make them jump to another node: the
## save moves them back to where they stood, in interchanges.json next to tracks.json.
func test_stops_follow_point_changes(tree: SceneTree) -> bool:
	var directory: String = "/tmp/hinterland-stops-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("tracks.json")
	var catalog_path: String = directory.path_join("interchanges.json")
	## A straight track along +x: curve distance == x.
	write_text(path, JSON.stringify([{"num": 1, "name": "Line", "type": "750_MM",
		"points": [{"pos": [0, 0, 0]}, {"pos": [10, 0, 0]}, {"pos": [20, 0, 0]}]}]) + "\n")
	## Stop 1 stands 4 m past node 1 (x = 14), stop 2 on the last node (x = 20).
	write_text(catalog_path, JSON.stringify([{"num": 1, "name": "Halt", "townNum": 1, "stops": [
		{"num": 1, "domain": "RAIL", "trackNum": 1, "nodeIndex": 1, "nodeOffset": 4},
		{"num": 2, "domain": "RAIL", "trackNum": 1, "nodeIndex": 2}]}], "\t", false) + "\n")
	var store: InfrJsonStore = InfrJsonStore.new()
	## The editor inserts a point at x = 5: every later node index moves up by one.
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRail(1, "Line")
	tree.root.add_child(line)
	line.curve = Curve3D.new()
	for x: float in [0.0, 5.0, 10.0, 20.0]:
		line.curve.add_point(Vector3(x, 0, 0))
	var lines: Array[EditorInfrLine3D] = [line]
	check(store.save_lines(path, lines, EnumInfrDomain.RAIL).ok, "Adding a point to a track with stops saves")
	var text: String = FileAccess.get_file_as_string(catalog_path)
	var stops: Array = JSON.parse_string(text)[0].stops
	check(int(stops[0].nodeIndex) == 2 and absf(float(stops[0].get("nodeOffset", 0.0)) - 4.0) < 0.05,
		"A stop between nodes keeps its place, now counted from the shifted node")
	check(int(stops[1].nodeIndex) == 3 and not stops[1].has("nodeOffset"), "A stop on the last node follows it to its new index")
	check(text.contains('"num": 1,') and text.contains('"trackNum": 1,') and not text.contains("1.0"),
		"interchanges.json keeps integers as integers")
	## Moving points without changing their count leaves the anchors alone: node + offset follows the geometry.
	var before: String = text
	line.curve.set_point_position(3, Vector3(25, 0, 0))
	check(store.save_lines(path, lines, EnumInfrDomain.RAIL).ok and FileAccess.get_file_as_string(catalog_path) == before,
		"Saves that keep the point count do not touch interchanges.json")
	line.queue_free()
	for file: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
	DirAccess.remove_absolute(directory)
	return true

## Removes a test directory and everything in it (backups included).
func remove_directory(directory: String) -> void:
	for file: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
	DirAccess.remove_absolute(directory)

## A straight line of the given domain along +x (curve distance == x), as the editor would save it.
func straight_line(tree: SceneTree, domain: StringName, num: int, xs: Array) -> EditorInfrLine3D:
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRail(num, "Line") if domain == EnumInfrDomain.RAIL \
		else EditorInfrLine3D.ofRoad(num, "Road", false)
	tree.root.add_child(line)
	line.curve = Curve3D.new()
	for x: float in xs:
		line.curve.add_point(Vector3(x, 0, 0))
	return line

## Road saves re-anchor road stops the same way, and leave rail stops alone even when a track has the
## same number as the edited road: the two domains number their lines independently.
func test_stops_on_road_saves(tree: SceneTree) -> bool:
	var directory: String = "/tmp/hinterland-road-stops-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("roads.json")
	var catalog_path: String = directory.path_join("interchanges.json")
	write_text(path, JSON.stringify([{"num": 3, "name": "Road", "type": EnumInfrDomain.default_type(EnumInfrDomain.ROAD),
		"autosmooth": false, "points": [{"pos": [0, 0, 0]}, {"pos": [10, 0, 0]}, {"pos": [20, 0, 0]}, {"pos": [30, 0, 0]}]}]) + "\n")
	## The bus stop stands 2 m past node 2 (x = 22); the rail stop names track 3, not road 3.
	write_text(catalog_path, JSON.stringify([{"num": 1, "name": "Square", "townNum": 1, "stops": [
		{"num": 1, "domain": "ROAD", "roadNum": 3, "nodeIndex": 2, "nodeOffset": 2, "roadStopDirection": "BOTH_DIRECTIONS"},
		{"num": 2, "domain": "RAIL", "trackNum": 3, "nodeIndex": 2}]}], "\t", false) + "\n")
	## The editor removes the point at x = 10: node 2 (x = 20) becomes node 1.
	var line: EditorInfrLine3D = straight_line(tree, EnumInfrDomain.ROAD, 3, [0.0, 20.0, 30.0])
	var lines: Array[EditorInfrLine3D] = [line]
	check(store_save(path, lines, EnumInfrDomain.ROAD), "Removing a point from a road with a stop saves")
	var stops: Array = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))[0].stops
	check(int(stops[0].nodeIndex) == 1 and absf(float(stops[0].get("nodeOffset", 0.0)) - 2.0) < 0.05,
		"The bus stop keeps its place, now counted from the node that moved down")
	check(stops[0].roadStopDirection == "BOTH_DIRECTIONS", "Other stop fields survive the re-anchoring")
	check(int(stops[1].nodeIndex) == 2, "A rail stop on the track with the road's number is not touched")
	line.queue_free()
	remove_directory(directory)
	return true

func store_save(path: String, lines: Array[EditorInfrLine3D], domain: StringName) -> bool:
	return InfrJsonStore.new().save_lines(path, lines, domain).ok

## The stop catalog only matters when a point count changes; then a broken catalog blocks the save, so
## the line file and its stops can never disagree. Without a catalog there is nothing to re-anchor.
func test_stop_catalog_problems(tree: SceneTree) -> bool:
	var directory: String = "/tmp/hinterland-stop-catalog-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("tracks.json")
	var catalog_path: String = directory.path_join("interchanges.json")
	var original: String = JSON.stringify([{"num": 1, "name": "Line", "type": "750_MM",
		"points": [{"pos": [0, 0, 0]}, {"pos": [10, 0, 0]}, {"pos": [20, 0, 0]}]}]) + "\n"
	write_text(path, original)
	var line: EditorInfrLine3D = straight_line(tree, EnumInfrDomain.RAIL, 1, [0.0, 5.0, 10.0, 20.0])
	var lines: Array[EditorInfrLine3D] = [line]
	write_text(catalog_path, "{broken")
	check(not store_save(path, lines, EnumInfrDomain.RAIL) and FileAccess.get_file_as_string(path) == original,
		"A broken stop catalog blocks a save that changes a point count, and the track file stays as it was")
	check(FileAccess.get_file_as_string(catalog_path) == "{broken", "The broken catalog itself is not overwritten")
	## Same point count as the saved track: the catalog is not needed, so it does not block.
	var same_count: EditorInfrLine3D = straight_line(tree, EnumInfrDomain.RAIL, 1, [0.0, 10.0, 25.0])
	var unchanged: Array[EditorInfrLine3D] = [same_count]
	check(store_save(path, unchanged, EnumInfrDomain.RAIL), "A broken catalog does not block saves that keep the point count")
	DirAccess.remove_absolute(catalog_path)
	check(store_save(path, lines, EnumInfrDomain.RAIL) and not FileAccess.file_exists(catalog_path),
		"Without a stop catalog, point count changes save and no catalog is created")
	line.queue_free()
	same_count.queue_free()
	remove_directory(directory)
	return true

## EditorStopAnchors on plain records, without any files: positions for labels and the re-anchoring rules.
func test_stop_anchors(_tree: SceneTree) -> bool:
	var track: Callable = func(num: int, xs: Array) -> Dictionary:
		var points: Array = []
		for x: float in xs:
			points.append({"pos": [x, 0, 0]})
		return {"num": num, "name": "T%d" % num, "type": "750_MM", "points": points}
	var lines := EditorStopAnchors.LineCache.new({EnumInfrDomain.RAIL: {1: track.call(1, [0, 10, 20])}, EnumInfrDomain.ROAD: {}})
	var position: Vector3 = EditorStopAnchors.stop_position(
		{"domain": "RAIL", "trackNum": 1, "nodeIndex": 1, "nodeOffset": -2.0}, lines)
	check(position.distance_to(Vector3(8, 0, 0)) < 0.05, "A label stands at node + offset (2 m before node 1)")
	check(EditorStopAnchors.stop_position({"domain": "RAIL", "trackNum": 1, "nodeIndex": 2}, lines) == Vector3(20, 0, 0),
		"A label on a node stands exactly on it")
	for bad: Dictionary in [{"domain": "RAIL", "trackNum": 1, "nodeIndex": 9}, {"domain": "RAIL", "trackNum": 5, "nodeIndex": 0},
			{"domain": "RAIL", "trackNum": 1}, {"domain": "ROAD", "roadNum": 1, "nodeIndex": 0}]:
		check(EditorStopAnchors.stop_position(bad, lines) == Vector3.INF, "A stop that cannot be placed has no position: %s" % str(bad))
	check(lines.get_line(EnumInfrDomain.RAIL, 1) == lines.get_line(EnumInfrDomain.RAIL, 1), "The cache builds each line once")

	## Track 1 loses its point at x = 10; track 2 keeps its point count but changes its geometry.
	var old_records: Dictionary = {1: track.call(1, [0, 10, 20, 30]), 2: track.call(2, [0, 10])}
	var new_records: Dictionary = {1: track.call(1, [0, 20, 30]), 2: track.call(2, [0, 50])}
	var catalog: Array = [{"num": 1, "stops": [
		{"num": 1, "domain": "RAIL", "trackNum": 1, "nodeIndex": 2, "nodeOffset": 3.0},
		{"num": 2, "domain": "RAIL", "trackNum": 1, "nodeIndex": 1, "nodeOffset": 1.0},
		{"num": 3, "domain": "RAIL", "trackNum": 2, "nodeIndex": 1},
		{"num": 4, "domain": "ROAD", "roadNum": 1, "nodeIndex": 2}]}]
	var report: Array[String] = EditorStopAnchors.reanchor_stops(catalog, EnumInfrDomain.RAIL, old_records, new_records)
	var stops: Array = catalog[0].stops
	## x = 23 on the new curve: 3 m past node 1 (x = 20), nearer than node 2 (x = 30).
	check(int(stops[0].nodeIndex) == 1 and absf(stops[0].nodeOffset - 3.0) < 0.05, "A stop after the removed point keeps its place")
	## x = 11 stood next to the removed node; now node 0 (x = 0) and node 1 (x = 20) are both further away.
	check(int(stops[1].nodeIndex) == 1 and absf(stops[1].nodeOffset + 9.0) < 0.05,
		"A stop at a removed node stays where it was, anchored to the nearest remaining node")
	check(int(stops[2].nodeIndex) == 1 and not stops[2].has("nodeOffset"), "Stops on lines with an unchanged point count are not touched")
	check(int(stops[3].nodeIndex) == 2, "Stops of the other domain are not touched")
	check(report.size() == 2 and report[0].begins_with("Stop 1 on "), "Each moved stop is reported once: %s" % str(report))
	check(EditorStopAnchors.reanchor_stops(catalog, EnumInfrDomain.RAIL, new_records, new_records).is_empty(), "Nothing to do reports nothing")
	return true

## interchanges.json is written through JSON.stringify, which knows no integers once the file was parsed.
func test_interchanges_text(_tree: SceneTree) -> bool:
	var parsed: Array = JSON.parse_string('[{"num": 3, "name": "Halt", "townNum": 2, "stops": [' \
		+ '{"num": 1, "domain": "RAIL", "trackNum": 4, "nodeIndex": 2, "nodeOffset": 4.5}]}]')
	var text: String = InfrJsonFormatter.interchanges_text(parsed)
	check(text.contains('"num": 3,') and text.contains('"townNum": 2,') and text.contains('"nodeIndex": 2,'),
		"Whole numbers read back from JSON are written as integers")
	check(text.contains('"nodeOffset": 4.5'), "Fractions such as offsets stay as they are")
	check(text.find('"num"') < text.find('"name"') and text.find('"name"') < text.find('"townNum"') \
		and text.find('"townNum"') < text.find('"stops"'), "Keys keep their order instead of being sorted")
	check(text.ends_with("}\n]\n") and text.contains('\n\t{\n\t\t"num"'), "Tab indentation and a final newline, like the existing files")
	check(JSON.parse_string(text) == parsed, "The text reads back as the same records")
	return true


func test_save(tree: SceneTree) -> bool:
	var directory: String = "/tmp/hinterland-json-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("tracks.json")
	var original: String = JSON.stringify(fixture()) + "\n"
	write_text(path, original)
	var store: InfrJsonStore = InfrJsonStore.new()
	var line: EditorInfrLine3D = make_line(tree)
	var lines: Array[EditorInfrLine3D] = [line]
	var saved: EditorActionResult = store.save_lines(path, lines, EnumInfrDomain.RAIL)
	check(saved.ok, "Save succeeds")
	check(FileAccess.get_file_as_string(saved.backup) == original, "Backup preserves the exact original bytes")
	var data: Array = InfrJsonStore.read_records(path).records
	check(data.size() == 2 and data[1].num == 8, "Saving a partial editor scene retains unseen JSON records")
	check(data[0].type == "750_MM" and data[0].tag == "keep" and data[0].hideBed and data[0].extension.keep == 4, "Top-level metadata and actual type survive")
	check(data[0].name == "Edited" and data[0].num == 7, "Actual ID and edited name are saved")
	check(int(data[0].points[0].fork.connectiveTracks[0]) == 8 and data[0].points[1].station.name == "keep", "Fork/station metadata survives")
	check(WorldUtils.vec3_from_float_arr(data[0].points[1].pos) == Vector3(18, 8, -3), "Positions are saved in world coordinates")
	check(WorldUtils.vec3_from_float_arr(data[0].points[0].handleOut) == Vector3(2, 6, 12), "Handle offsets include parent scale without translation")
	line.rail_gauge = InfrType.GAUGE_1000_MM
	var again: EditorActionResult = store.save_lines(path, lines, EnumInfrDomain.RAIL)
	check(again.ok and again.backup != saved.backup and FileAccess.file_exists(again.backup), "Each save makes a fresh backup")
	check(not FileAccess.file_exists(saved.backup), "Older backups of the file are removed, keeping only the newest")
	# Switched to the opposite of what a new file gets, so that the save has to carry it over.
	var shared: int = FileAccess.get_unix_permissions(path) ^ FileAccess.UNIX_WRITE_GROUP
	if OS.has_feature("linux") and FileAccess.set_unix_permissions(path, shared) == OK:
		check(InfrJsonStore.write_text_with_backup(path, FileAccess.get_file_as_string(path)).ok and FileAccess.get_unix_permissions(path) == shared, "A save keeps the file's permissions")
	check(InfrJsonStore.read_records(path).records[0].type == InfrType.GAUGE_1000_MM, "A track gauge selected in the editor is saved")
	var before: String = FileAccess.get_file_as_string(path)
	line.curve.add_point(Vector3(9, 0, 0))
	check(not store.save_lines(path, lines, EnumInfrDomain.RAIL).ok and FileAccess.get_file_as_string(path) == before, "Changed point counts cannot silently move station/fork metadata")
	line.curve.remove_point(2)
	lines.append(line)
	check(not store.save_lines(path, lines, EnumInfrDomain.RAIL).ok, "Duplicate editor IDs are rejected")
	lines.pop_back()
	write_text(path, "{broken")
	check(not store.save_lines(path, lines, EnumInfrDomain.RAIL).ok and FileAccess.get_file_as_string(path) == "{broken", "Invalid source JSON is never overwritten")
	var new_path: String = directory.path_join("roads.json")
	check(store.save_lines(new_path, lines, EnumInfrDomain.ROAD).ok, "First save can create a missing JSON file")
	# A directory at the destination forces replacement failure, without touching it.
	var blocked: String = directory.path_join("blocked")
	DirAccess.make_dir_absolute(blocked)
	check(not InfrJsonStore.write_with_backup(blocked, fixture()).ok and DirAccess.dir_exists_absolute(blocked), "Failed replacement leaves the original destination intact")
	DirAccess.remove_absolute(blocked)
	check(not store.save_lines(directory.path_join("missing/roads.json"), lines, EnumInfrDomain.ROAD).ok, "A failed temporary write does not report success")
	line.free()
	for name: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)
	return true

func test_formatting(_tree: SceneTree) -> bool:
	var data: Array = [{"num": 1, "points": [
		{"pos": [2.3934324, 2.4, -0.001], "handleOut": [1.234567890123, 0, 3]},
		{"pos": [-1.236, 100, 3.999]}, {"pos": [-655.125, 1.125, 0.005]}
	], "short": [1, 2, 3], "long": range(60), "note": "literal [1, 2, 3]"}]
	var text: String = InfrJsonStore.format_json(data)
	check(text.contains('"pos": [2.39, 2.40, 0.00]'), "Positions round normally with exactly two decimals")
	check(text.contains('"pos": [-1.24, 100.00, 4.00]'), "Negative values and trailing zeros are formatted correctly")
	check(text.contains('"pos": [-655.13, 1.13, 0.01]'), "Halfway values use normal rounding away from zero")
	check(text.contains('"short": [1, 2, 3]'), "Short numeric arrays stay on one line")
	check(text.contains('"long": [\n'), "Arrays exceeding line width put each value on its own line")
	var parsed: Array = JSON.parse_string(text)
	check(is_equal_approx(parsed[0].points[0].handleOut[0], 1.235), "Handles keep millimetre precision, finer than positions")
	check(text.contains('"handleOut": [1.235, 0.0, 3.0]'), "Handles are written with 3 decimals and no float noise")
	check(parsed[0].note == "literal [1, 2, 3]", "Formatting preserves strings containing array-like text")
	## Track and road number lists as JSON parsing returns them (floats) and as generators build them (ints).
	check(InfrJsonStore.format_json([{"num": 4.0}, {"num": 12}]) == "[\n\t{\n\t\t\"num\": 4\n\t},\n\t{\n\t\t\"num\": 12\n\t}\n]",
		"Line numbers are written as integers, also after JSON made them floats")
	var links: String = InfrJsonStore.format_json({"fork": {"connectiveTracks": [4.0, 92]},
		"cross": {"connectiveRoads": [7.0], "autoConnectiveRoads": [3.0, 5]}})
	check(links.contains('"connectiveTracks": [4, 92]') and links.contains('"connectiveRoads": [7]') \
		and links.contains('"autoConnectiveRoads": [3, 5]'), "Track and road number lists are always written as integers")
	for line: String in text.split("\n"):
		check(line.replace("\t", "    ").length() <= InfrJsonStore.JSON_LINE_WIDTH, "Numeric array layout respects the line width")
	InfrJsonStore.round_positions(data)
	check(is_equal_approx(data[0].points[0].pos[0], 2.39), "Crossing generation uses the rounded saved coordinates")
	return true

## Loaded lines sit in groups of 50 by number, in order, whatever the order in the file. Roads and rails alike.
func test_number_groups(tree: SceneTree) -> bool:
	var world := WorldMapScene.new()
	world.map_key = "__infr_groups_%d" % OS.get_process_id()
	MapPaths.use_test_root()
	var directory: String = MapPaths.json_dir(world.map_key)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	tree.root.add_child(world)
	for domain: StringName in [EnumInfrDomain.ROAD, EnumInfrDomain.RAIL]:
		var records: Array = []
		for num: int in [622, 50, 3, 49, 99]:
			records.append({"num": num, "name": "Saved", "points": [{"pos": [num, 0, 0]}, {"pos": [num, 0, 5]}]})
		write_text(InfrJsonStore.path_for(world, domain), JSON.stringify(records))
		var container: Node3D = GeneratedRoadWays.new() if domain == EnumInfrDomain.ROAD else GeneratedRailLines.new()
		world.add_child(container)
		container.owner = world
		var loaded: EditorActionResult = InfrJsonStore.new().load_world(world, domain)
		check(loaded.ok and loaded.count == 5, "The result counts the lines, not the groups")
		var found: Dictionary = {}
		for group: Node in container.get_children():
			found[str(group.name)] = group.get_children().map(func(line: Node) -> int: return line.num)
			check(group.owner == world and group.get_children().all(func(line: Node) -> bool: return line.owner == world), "Groups and lines are saved with the scene")
		# A group must not shift its lines: the place in the world is what is saved and compared.
		var listed: Array[EditorInfrLine3D] = (container as GeneratedRoadWays).get_roads() if domain == EnumInfrDomain.ROAD \
			else (container as GeneratedRailLines).get_rail_tracks()
		check(listed.map(func(line: EditorInfrLine3D) -> int: return line.num) == [3, 49, 50, 99, 622], "All lines are found through the groups, in order")
		for line: EditorInfrLine3D in listed:
			check(line.to_global(line.curve.get_point_position(1)).is_equal_approx(Vector3(line.num, 0, 5)), "Line %d is where the JSON says" % line.num)
		check(found == {"0__49": [3, 49], "50__99": [50, 99], "600__649": [622]} and found.keys() == ["0__49", "50__99", "600__649"],
			"%s are grouped by number: %s" % [domain, found])
	world.free()
	remove_directory(directory)
	MapPaths.use_default_root()
	return true

func test_load(tree: SceneTree) -> bool:
	var world := WorldMapScene.new()
	world.map_key = "__infr_json_test_%d" % OS.get_process_id()
	# A throwaway map under tmp/, so a crash here never leaves a fake map in world/.
	MapPaths.use_test_root()
	var directory: String = MapPaths.json_dir(world.map_key)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var rail_path: String = directory.path_join("tracks.json")
	var road_path: String = directory.path_join("roads.json")
	write_text(rail_path, JSON.stringify(fixture()))
	write_text(road_path, JSON.stringify([{"num": 51, "name": "Road", "type": "dirt_path", "points": [{"pos": [0, 1, 0]}, {"pos": [7, 2, 3]}]}]))
	tree.root.add_child(world)
	var references := Node3D.new()
	references.name = "EditorObjects"
	world.add_child(references)
	references.owner = world
	var roads := GeneratedRoadWays.new()
	references.add_child(roads)
	roads.owner = references
	var rails := GeneratedRailLines.new()
	references.add_child(rails)
	rails.owner = references
	rails.position = Vector3(10, 5, -3)
	rails.scale = Vector3(2, 3, 4)
	var cache: Node3D = InfrJsonStore.container_for(world, EnumInfrDomain.ROAD)
	cache.show()
	var unsaved: EditorInfrLine3D = EditorInfrLine3D.ofRoad(70, "Unsaved")
	unsaved.curve = Curve3D.new()
	unsaved.curve.add_point(Vector3(100, 1, 0))
	unsaved.curve.add_point(Vector3(110, 2, 3))
	cache.add_child(unsaved)
	unsaved.owner = world
	var store := InfrJsonStore.new()
	var history := History.new()
	var service: Node = RoadEndpointConnection.ensure(world)
	service.edit_history = history
	check(store.load_world(world, EnumInfrDomain.ROAD).ok, "Load generates saved reference roads")
	check(roads.has_node("50__99/RoadWay_51") and not cache.has_node("RoadWay_51"), "Load puts saved roads in EditorObjects, not cache")
	check(unsaved.get_parent() == cache, "Loading preserves unsaved cache contents")
	var source: EditorInfrLine3D = roads.get_node("50__99/RoadWay_51")
	check(source.owner == references, "Generated reference geometry belongs to the source subscene")
	var copy: EditorInfrLine3D = service.edit_in_cache(source)
	check(copy.get_parent() == cache and copy.owner == world and copy.num == source.num, "Edit In Cache creates a map-owned copy with the same ID")
	check(copy.curve != source.curve and not source.visible, "Working copy has its own curve and suppresses the reference")
	copy.curve.set_point_position(1, Vector3(8, 2, 4))
	check(source.curve.get_point_position(1) == Vector3(7, 1, 3), "Editing the working copy does not mutate saved reference geometry")
	check(service.edit_in_cache(source) == copy, "Repeated Edit In Cache selects the existing working copy")
	history.undo.undo()
	check(copy.get_parent() == null and source.visible, "Undo discards the edit copy and restores the reference")
	history.undo.redo()
	check(copy.get_parent() == cache and not source.visible, "Redo restores the working copy")
	check(store.load_world(world, EnumInfrDomain.ROAD).ok and copy.get_parent() == cache, "Reloading references leaves edited copies untouched")
	check(roads.get_roads().size() == 1, "Repeated Load does not duplicate references")
	copy.hide()
	var saved: EditorActionResult = store.save_world(world, EnumInfrDomain.ROAD)
	check(saved.ok and saved.count == 2, "Save merges hidden cached edits and new roads")
	var data: Array = InfrJsonStore.read_records(road_path).records
	check(data[0].type == "dirt_path", "Editing an existing road preserves its saved type")
	check(WorldUtils.vec3_from_float_arr(data[0].points[1].pos) == Vector3(8, 3, 4), "Saved JSON contains working-copy geometry")
	check(store.load_world(world, EnumInfrDomain.ROAD).ok, "Successful Save can refresh the reference view")
	store.flush_saved(world, EnumInfrDomain.ROAD, history)
	check(InfrJsonStore.domain_roots(cache, EnumInfrDomain.ROAD).is_empty(), "Only unsaved working copies are flushed")
	check(roads.get_roads().size() == 2 and roads.get_node("50__99/RoadWay_51").visible, "Saved roads remain visible in EditorObjects after flushing")
	check(store.save_world(world, EnumInfrDomain.ROAD).ok and InfrJsonStore.read_records(road_path).records.size() == 2, "Saving an empty cache preserves saved roads")
	# An external JSON deletion must not be resurrected from stale reference nodes.
	write_text(road_path, JSON.stringify([data[0]]))
	check(store.save_world(world, EnumInfrDomain.ROAD).ok and InfrJsonStore.read_records(road_path).records.size() == 1, "Reference geometry cannot write back an externally deleted road")
	check(store.load_world(world, EnumInfrDomain.ROAD).ok and roads.get_roads().size() == 1, "Load reflects external deletions in EditorObjects")
	check(store.load_world(world, EnumInfrDomain.RAIL).ok and rails.get_rail_tracks().size() == 2, "Rail JSON also loads into EditorObjects")
	var rail: EditorInfrLine3D = rails.get_node("0__49/RailTrack_7")
	var expected: Vector3 = rail.to_global(rail.curve.get_point_position(0))
	check(expected.is_equal_approx(Vector3(1, 2, 3)), "Reference load respects transformed containers")
	var rail_edit: EditorInfrLine3D = service.edit_in_cache(rail)
	check(rail_edit.to_global(rail_edit.curve.get_point_position(0)).is_equal_approx(expected), "Rail editing copy preserves world geometry under nonuniform transforms")
	check(rail_edit.to_global(rail_edit.curve.get_point_position(1)).is_equal_approx(rail.to_global(rail.curve.get_point_position(1))), "Editing copy also preserves the far endpoint under scale")
	check((rail_edit.global_basis * rail_edit.curve.get_point_out(0)).is_equal_approx(rail.global_basis * rail.curve.get_point_out(0)), "Editing copy preserves world-space curve handles")
	write_text(rail_path, "{}")
	check(not store.load_world(world, EnumInfrDomain.RAIL).ok and rail_edit.get_parent() == cache and rails.is_ancestor_of(rail), "Malformed Load preserves both references and unsaved edits")
	check(not store.save_world(world, EnumInfrDomain.RAIL).ok and rail_edit.get_parent() == cache, "Failed Save retains unsaved cache")
	history.undo.clear_history()
	history.undo.free()
	world.free()
	for name: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory.get_base_dir()))
	MapPaths.use_default_root()
	return true

## Regression test for the "Edit In Cache" inspector button, pressed the way the editor does it: on a
## reference line inside the instanced EditorObjects sub-scene of a world map. test_load calls the
## world's connection service directly and uses a plain Node3D as EditorObjects, so it cannot notice
## when the button resolves the wrong map. That happened once: the line stopped at the nested
## WorldEditorObjects, used a service without cache or history, and only warned.
func test_edit_in_cache_button(tree: SceneTree) -> bool:
	var world := WorldMapScene.new()
	world.name = "World"
	tree.root.add_child(world)
	# The real scene layout: World > EditorObjects (instanced WorldEditorObjects) > EditorInfr > EditorRoads.
	var objects := WorldEditorObjects.new()
	objects.name = "EditorObjects"
	world.add_child(objects)
	objects.owner = world
	var infr := Node3D.new()
	infr.name = "EditorInfr"
	objects.add_child(infr)
	infr.owner = objects
	var roads := GeneratedRoadWays.new()
	roads.name = "EditorRoads"
	infr.add_child(roads)
	roads.owner = objects
	var source: EditorInfrLine3D = EditorInfrLine3D.ofRoad(61, "Reference")
	source.curve = Curve3D.new()
	source.curve.add_point(Vector3(0, 1, 0))
	source.curve.add_point(Vector3(9, 2, 4))
	roads.add_child(source)
	source.owner = objects
	# What the HinterlandTools plugin does when a world map becomes the edited scene.
	var history := History.new()
	var service: RoadEndpointConnection = RoadEndpointConnection.ensure(world)
	service.edit_history = history
	check(WorldUtils.owning_map(source) == world, "A reference line in the world's EditorObjects belongs to the world map")
	source.do_edit_in_cache()
	check(source._connection_service == service, "The button uses the world's connection service, not one on the EditorObjects instance")
	check(objects.get_node_or_null(RoadEndpointConnection.SERVICE_NAME) == null, "No second connection service is created on the EditorObjects instance")
	var cache: Node = EditorCache.find(world)
	var copy: EditorInfrLine3D = null
	if cache != null:
		for child: Node in cache.get_children():
			if child is EditorInfrLine3D and child.num == source.num:
				copy = child
	check(copy != null, "Edit In Cache from the inspector button puts a copy into the world's EditorCache")
	if copy != null:
		check(copy.owner == world and copy.curve != source.curve, "The button's copy is map-owned with its own curve")
		check(not source.visible, "The reference line is hidden while its cache copy exists")
		check(copy.to_global(copy.curve.get_point_position(1)).is_equal_approx(source.to_global(source.curve.get_point_position(1))), "The copy keeps the line's world position")
	history.undo.clear_history()
	history.undo.free()
	world.free()
	# Opened on its own, EditorObjects is edited directly: the button refuses and creates no cache.
	var standalone := WorldEditorObjects.new()
	tree.root.add_child(standalone)
	var own_line: EditorInfrLine3D = EditorInfrLine3D.ofRoad(62, "Standalone")
	own_line.curve = Curve3D.new()
	own_line.curve.add_point(Vector3.ZERO)
	own_line.curve.add_point(Vector3(5, 0, 0))
	standalone.add_child(own_line)
	own_line.do_edit_in_cache()
	check(standalone.get_node_or_null(EditorCache.NODE_NAME) == null, "Standalone EditorObjects gets no EditorCache from the button")
	standalone.free()
	return true

func test_standalone_editorobjects(tree: SceneTree) -> bool:
	var source := WorldEditorObjects.new()
	source.name = "EditorObjects"
	source.map_key = "__editorobjects_json_%d" % OS.get_process_id()
	MapPaths.use_test_root()
	var directory: String = MapPaths.json_dir(source.map_key)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var path: String = directory.path_join("roads.json")
	write_text(path, JSON.stringify([{"num": 15, "points": [{"pos": [1, 2, 3]}, {"pos": [4, 5, 6]}]}]))
	tree.root.add_child(source)
	var infr := Node3D.new()
	infr.name = "EditorInfr"
	source.add_child(infr)
	infr.owner = source
	var roads := GeneratedRoadWays.new()
	roads.name = "EditorRoads"
	infr.add_child(roads)
	roads.owner = source
	var old := Node3D.new()
	old.name = "OldView"
	roads.add_child(old)
	old.owner = source
	var store := InfrJsonStore.new()
	var history := History.new()
	check(store.load_world(source, EnumInfrDomain.ROAD, history).ok, "JSON loads with EditorObjects as the edited scene root")
	var loaded: EditorInfrLine3D = roads.get_node("0__49/RoadWay_15")
	check(loaded.owner == source and not source.has_node("EditorCache"), "Standalone load creates source-owned selectable nodes and no cache")
	var packed := PackedScene.new()
	check(packed.pack(source) == OK, "Generated source view can be saved as a scene")
	var paths: Array[String] = []
	for idx: int in range(packed.get_state().get_node_count()):
		paths.append(str(packed.get_state().get_node_path(idx)).trim_prefix("./"))
	check("EditorInfr/EditorRoads/0__49/RoadWay_15" in paths, "Ctrl+S persists the generated line in EditorObjects")
	history.undo.undo()
	check(old.get_parent() == roads and old.owner == source and not loaded.is_inside_tree(), "Undo restores the previous source view with its ownership")
	history.undo.redo()
	check(roads.is_ancestor_of(loaded) and loaded.owner == source, "Redo restores source-owned JSON lines")
	check(store.load_world(source, EnumInfrDomain.ROAD, history).ok and roads.get_roads().size() == 1, "Repeated Inspector loading replaces source lines without duplicates")
	history.undo.undo()
	check(roads.is_ancestor_of(loaded) and loaded.owner == source, "Undo of repeated load restores lines after their renderer children rebuild")
	# The load buttons sit on the two containers, each for its own kind.
	var rails := GeneratedRailLines.new()
	check(roads.get("load_roads_json") is Callable and rails.get("load_rails_json") is Callable, "EditorRoads and EditorRails have their load button")
	var trams: EditorTrams = EditorTrams.ensure(source)
	check(trams.get_parent() == infr and trams.owner == source and EditorTrams.ensure(source) == trams, "EditorTrams is created once, below EditorInfr")
	check(trams.get("load_tram_tracks_json") is Callable and roads.get("load_tram_tracks_json") == null, "Tram tracks load from EditorTrams")
	check(source.get("load_roads_json") == null and source.get("load_rails_json") == null, "The root has them no more")
	rails.free()
	history.undo.clear_history()
	history.undo.free()
	source.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory.get_base_dir()))
	MapPaths.use_default_root()
	return true

func test_cache_upgrade(tree: SceneTree) -> bool:
	var world := WorldMapScene.new()
	tree.root.add_child(world)
	var cache: Node3D = InfrJsonStore.container_for(world, EnumInfrDomain.ROAD)
	var wrapper := GeneratedRoadWays.new()
	wrapper.name = "EditorRoads"
	cache.add_child(wrapper)
	wrapper.position = Vector3(10, 2, 3)
	var group := Node3D.new()
	group.name = "0__49"
	wrapper.add_child(group)
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRoad(1)
	line.curve = Curve3D.new()
	line.curve.add_point(Vector3.ZERO)
	line.curve.add_point(Vector3.ONE)
	group.add_child(line)
	var before: Vector3 = line.global_position
	InfrJsonStore.container_for(world, EnumInfrDomain.ROAD)
	check(line.get_parent() == cache and line.owner == world, "Old grouped caches upgrade to flat map-owned lines")
	check(line.global_position.is_equal_approx(before), "Flattening preserves world transforms")
	check(not cache.has_node("EditorRoads"), "Legacy wrapper and number groups are removed from cache")
	world.free()
	return true

func test_runtime_cache(tree: SceneTree) -> bool:
	var map := WorldMapScene.new()
	var cache := Node3D.new()
	cache.name = "EditorCache"
	map.add_child(cache)
	var legacy := Node3D.new()
	legacy.name = "EditorObjects"
	map.add_child(legacy)
	var spawner := MapSpawner.new()
	tree.root.add_child(spawner)
	spawner.register_scene(map)
	check(not map.has_node("EditorCache") and not map.has_node("EditorObjects"), "Runtime removes both authoring containers")
	spawner.free()
	return true

func test_project_json(_tree: SceneTree) -> bool:
	for map: String in ["franzburger", "mpsb", "sachalin", "harzmountains"]:
		for filename: String in ["roads.json", "tracks.json"]:
			var source: InfrCatalogReadResult = InfrJsonStore.read_records("res://world/%s/jsondata/%s" % [map, filename])
			check(source.ok, "Existing %s/%s validates: %s" % [map, filename, source.error])
	return true

class History extends RefCounted:
	var undo := UndoRedo.new()
	func create_action(title: String, merge: int, _context: Object) -> void:
		undo.create_action(title, merge)
	func add_do_method(object: Object, method: String, first: Variant, second: Variant = null, third: Variant = null) -> void:
		undo.add_do_method(Callable(object, method).bind(first) if second == null else (Callable(object, method).bind(first, second) if third == null else Callable(object, method).bind(first, second, third)))
	func add_undo_method(object: Object, method: String, first: Variant, second: Variant = null, third: Variant = null) -> void:
		undo.add_undo_method(Callable(object, method).bind(first) if second == null else (Callable(object, method).bind(first, second) if third == null else Callable(object, method).bind(first, second, third)))
	func add_do_property(object: Object, property: String, value: Variant) -> void:
		undo.add_do_property(object, property, value)
	func add_undo_property(object: Object, property: String, value: Variant) -> void:
		undo.add_undo_property(object, property, value)
	func add_do_reference(object: Object) -> void:
		undo.add_do_reference(object)
	func add_undo_reference(object: Object) -> void:
		undo.add_undo_reference(object)
	func commit_action() -> void:
		undo.commit_action()
