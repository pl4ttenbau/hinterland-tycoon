extends RefCounted
## Shared editor helpers: the EnumInfrDomain table, EditorCache.find, WorldUtils.owning_map, and which
## EditorInfrLine3D properties are kept out of saved scenes.

var failures: int = 0
var root: Window

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

## Loaded by editor_helpers_test.gd once autoloads exist; returns the exit code.
func run(scene_tree: SceneTree) -> int:
	root = scene_tree.root
	for test: Callable in [test_infr_domains, test_map_paths, test_cache_lookup, test_cache_warnings, test_owning_map, test_line_storage]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Editor helper tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## Every loader builds its paths from MapPaths, so tests can move all of them to tmp/ at once.
func test_map_paths() -> bool:
	check(MapPaths.json("mpsb", "tracks") == "res://world/mpsb/jsondata/tracks.json", "Map JSON paths keep the authored layout")
	check(MapData.build_scene_file_path("mpsb") == "res://world/mpsb/mapscenes/world_mpsb.tscn", "Map scenes resolve through the same root")
	MapPaths.use_test_root()
	var moved: String = MapPaths.json("x", "roads")
	MapPaths.use_default_root()
	check(moved == "res://tmp/test_worlds/x/jsondata/roads.json" and MapPaths.root == MapPaths.DEFAULT_ROOT,
		"The test root moves every map path into tmp/ and switches back")
	var world := WorldMapScene.new()
	world.map_key = "mpsb"
	check(InfrJsonStore.path_for(world, EnumInfrDomain.ROAD) == MapPaths.json("mpsb", "roads"), "The editor JSON store uses MapPaths")
	world.free()
	return true

func test_infr_domains() -> bool:
	var rail: StringName = EnumInfrDomain.RAIL
	var road: StringName = EnumInfrDomain.ROAD
	## File names are what the loaders and the JSON store read; changing them would orphan every map.
	check(EnumInfrDomain.json_stem(rail) == "tracks" and EnumInfrDomain.json_stem(road) == "roads", "Catalog file stems match the map JSON files")
	## The values are the JSON keys: interchanges.json, vehicle catalogs and stop labels store them as text.
	check(String(rail) == "RAIL" and String(road) == "ROAD", "Domain values equal their JSON keys")
	check(EnumInfrDomain.from_key("RAIL") == rail and EnumInfrDomain.from_key("ROAD") == road
		and EnumInfrDomain.from_key("MONORAIL") == &"" and EnumInfrDomain.from_key(3) == &"", "JSON keys read back as domains; unknown values are rejected")
	check(EnumInfrDomain.num_key(rail) == "trackNum" and EnumInfrDomain.num_key(road) == "roadNum", "Stop anchors use the interchange field names")
	check(EnumInfrDomain.default_type(rail) == "NORMAL_GAUGE" and EnumInfrDomain.default_type(road) == "rural_road", "New lines get the default rail gauge and road type")
	check(EnumInfrDomain.singular(road) == "road" and EnumInfrDomain.plural(rail) == "rails" and EnumInfrDomain.title(rail) == "Rail", "Labels read naturally")
	## Node names must match the runtime nodes (RoadWay.get_node_name / RailTrack), which pickers rely on.
	check(EnumInfrDomain.node_name(rail, 7) == "RailTrack_7" and EnumInfrDomain.node_name(road, 12) == "RoadWay_12", "Line node names follow the runtime naming")
	check(EnumInfrDomain.editor_color(rail) != EnumInfrDomain.editor_color(road), "Rails and roads are told apart by colour")
	check(EnumInfrDomain.preview_color(road) != EnumInfrDomain.editor_color(road), "A line being drawn stands out from saved lines")
	check(EnumInfrDomain.line_material(rail) != null and EnumInfrDomain.line_material(road) != null
		and EnumInfrDomain.line_material(rail) != EnumInfrDomain.line_material(road), "Each domain has its own line material")
	var rails := GeneratedRailLines.new()
	var roads := GeneratedRoadWays.new()
	var plain := Node3D.new()
	check(EnumInfrDomain.is_reference_container(rails, rail) and not EnumInfrDomain.is_reference_container(rails, road),
		"Rail reference lines live in GeneratedRailLines only")
	check(EnumInfrDomain.is_reference_container(roads, road) and not EnumInfrDomain.is_reference_container(plain, road),
		"Road reference lines live in GeneratedRoadWays only")
	for node: Node in [rails, roads, plain]:
		node.free()
	return true

func test_cache_lookup() -> bool:
	var world := WorldMapScene.new()
	root.add_child(world)
	check(EditorCache.find(world) == null, "A map without a cache has none to find")
	var cache: Node3D = EditorCache.ensure_container(world, EnumInfrDomain.ROAD)
	check(cache.name == EditorCache.NODE_NAME and EditorCache.find(world) == cache, "The created cache is found by its name")
	check(EditorCache.ensure_container(world, EnumInfrDomain.RAIL) == cache, "Both domains share one cache per map")
	check(cache.has_meta("initialized_roads") and cache.has_meta("initialized_rails"), "Cache upgrade keys keep their names per domain")
	world.free()
	return true

## A map without a cache warns, and so does a cache that is moved or not directly below the map.
func test_cache_warnings() -> bool:
	var world := WorldMapScene.new()
	root.add_child(world)
	var missing := "EditorCache child node missing"
	check(world._get_configuration_warnings().has(missing), "A map without a cache warns")
	var cache: Node3D = EditorCache.ensure_container(world, EnumInfrDomain.ROAD)
	check(not world._get_configuration_warnings().has(missing), "With a cache it doesn't")
	check(cache._get_configuration_warnings().is_empty(), "A cache below the map is fine")

	cache.position = Vector3(10, 0, 0)
	var warnings: PackedStringArray = cache._get_configuration_warnings()
	check(warnings.size() == 1 and warnings[0].contains("moved"), "A moved cache warns")
	cache.position = Vector3.ZERO

	var folder := Node3D.new()
	world.add_child(folder)
	cache.reparent(folder)
	warnings = cache._get_configuration_warnings()
	check(warnings.size() == 1 and warnings[0].contains("directly below"), "A cache in a folder of the map warns")
	check(world._get_configuration_warnings().has(missing), "and the map misses it")
	world.free()
	return true

func test_owning_map() -> bool:
	var world := WorldMapScene.new()
	var middle := Node3D.new()
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRail(5, "Nested")
	middle.add_child(line)
	world.add_child(middle)
	check(WorldUtils.owning_map(line) == world, "A nested line finds its map scene")
	check(WorldUtils.owning_map(world) == null, "A map scene is not its own owner")
	## An EditorObjects instance inside the world is not a map of its own: its lines belong to the world.
	var objects := WorldEditorObjects.new()
	var reference: EditorInfrLine3D = EditorInfrLine3D.ofRoad(7, "Reference")
	objects.add_child(reference)
	world.add_child(objects)
	check(WorldUtils.owning_map(reference) == world, "A reference line in an EditorObjects instance belongs to the world map")
	var loose: EditorInfrLine3D = EditorInfrLine3D.ofRoad(6, "Loose")
	check(WorldUtils.owning_map(loose) == null, "A line outside any map has no owner")
	loose.free()
	world.free()
	return true

func test_line_storage() -> bool:
	var line: EditorInfrLine3D = EditorInfrLine3D.ofRail(8, "Stored")
	var usage: Dictionary = {}
	for property: Dictionary in line.get_property_list():
		usage[property.name] = property.usage
	## Derived values stay visible but are never written into map scenes.
	for name: String in ["color", "abs_aabb"]:
		check(usage.has(name) and usage[name] & PROPERTY_USAGE_EDITOR and not usage[name] & PROPERTY_USAGE_STORAGE,
			"%s is shown in the inspector but not saved" % name)
	check(usage.has("material") and not usage["material"] & PROPERTY_USAGE_STORAGE, "The line material is not saved")
	## The authored data still is.
	for name: String in ["num", "infr_name", "infr_domain", "curve"]:
		check(usage.has(name) and usage[name] & PROPERTY_USAGE_STORAGE, "%s is still saved" % name)
	## A saved and reloaded line comes back without the derived values but with its own material.
	var scene := PackedScene.new()
	check(scene.pack(line) == OK, "The line packs into a scene")
	var state: SceneState = scene.get_state()
	var stored: Array[String] = []
	for index: int in range(state.get_node_property_count(0)):
		stored.append(state.get_node_property_name(0, index))
	check(not stored.has("color") and not stored.has("abs_aabb") and not stored.has("material"), "A saved line holds no derived values")
	line.free()
	return true
