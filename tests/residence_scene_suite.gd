extends RefCounted
## ResidenceSceneStore: houses go from the residences scene into the EditorCache and back into the file.
## Works on a throwaway map in tmp/. The real map scenes are only read, by test_project_maps.

const HOUSE_SCENE: String = "res://assets/meshes/structures/wooden_shack/editor_wooden_shack.tscn"

var failures: int = 0
var root: Window
var world: WorldMapScene

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

## Loaded by residence_scene_test.gd once autoloads exist; returns the exit code.
func run(scene_tree: SceneTree) -> int:
	root = scene_tree.root
	MapPaths.use_test_root()
	for test: Callable in [test_move_and_save, test_deleted_copy, test_new_and_duplicated_houses, test_rejected_saves, test_old_map_layout, test_town_folders, test_nearest_town, test_place_on_ground, test_picking]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
		if is_instance_valid(world):
			world.free()
	MapPaths.use_default_root()
	check(test_project_maps() == true, "test_project_maps completed without runtime errors")
	print("Residence scene tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
## A map with the towns 1 (Alpha) and 2 (Beta), and one saved house "Shack" in Alpha.
func build_world(map_key: String, parent: Node = root) -> void:
	var path: String = ResidenceSceneStore.path_for(map_key)
	var folder_path: String = ProjectSettings.globalize_path(path.get_base_dir())
	DirAccess.make_dir_recursive_absolute(folder_path)
	# Running selected tests keeps tmp/, so files of an earlier run would still be here.
	for file: String in DirAccess.get_files_at(folder_path):
		DirAccess.remove_absolute(folder_path.path_join(file))
	var residences := WorldResidences.new()
	residences.name = "Residences"
	var folder := Node.new()
	folder.name = "1_Alpha"
	residences.add_child(folder)
	folder.owner = residences
	var house: EditorResidence3D = new_house("Shack", 1, Vector3(10, 2, 30))
	folder.add_child(house)
	house.owner = residences
	var packed := PackedScene.new()
	check(packed.pack(residences) == OK and ResourceSaver.save(packed, path) == OK, "The fixture scene is written")
	residences.free()

	world = WorldMapScene.new()
	world.map_key = map_key
	parent.add_child(world)
	var towns := WorldTowns.new()
	towns.name = "Towns"
	world.add_child(towns)
	add_town(towns, 1, "Alpha")
	add_town(towns, 2, "Beta")
	world.add_child(load(path).instantiate())
	world.add_child(new_cache())

func add_town(towns: WorldTowns, num: int, town_name: String) -> void:
	var town3d: Town3D = load(WorldTowns.TOWN_ROOT_SCENE_PATH).instantiate()
	towns.add_child(town3d)
	var town := TownData.with_num(num)
	town.town_name = town_name
	town3d.town = town

func new_cache() -> Node3D:
	var cache := EditorCache.new()
	cache.name = EditorCache.NODE_NAME
	return cache

func new_house(house_name: String, town_num: int, position: Vector3) -> EditorResidence3D:
	var house: EditorResidence3D = load(HOUSE_SCENE).instantiate()
	house.name = house_name
	house.placed_town_num = town_num
	house.position = position
	return house

## What a restarted editor or the game would load.
func read_file() -> Node:
	var packed: PackedScene = ResourceLoader.load(ResidenceSceneStore.path_for(world.map_key), "", ResourceLoader.CACHE_MODE_IGNORE)
	return packed.instantiate()

func file_text() -> String:
	return FileAccess.get_file_as_string(ResidenceSceneStore.path_for(world.map_key))

func saved_house(path: String) -> EditorResidence3D:
	return world.get_node_or_null("Residences/" + path) as EditorResidence3D
#endregion

func test_move_and_save() -> bool:
	build_world("__residences_move")
	var source: EditorResidence3D = saved_house("1_Alpha/Shack")
	var copy: EditorResidence3D = ResidenceSceneStore.move_to_cache(world, source)
	check(copy != null and copy != source and copy.get_parent() == EditorCache.find(world), "The copy is in the cache")
	check(copy.owner == world, "The world scene saves the copy, so an unfinished move survives a restart")
	check(copy.global_position.is_equal_approx(Vector3(10, 2, 30)) and copy.placed_town_num == 1, "The copy stands where the house stood")
	check(not source.visible, "The saved house is hidden while its copy is in the cache")
	check(ResidenceSceneStore.move_to_cache(world, source) == copy, "Moving it again gives the same copy")

	copy.global_position = Vector3(50, 7, 60)
	var result: EditorActionResult = ResidenceSceneStore.save_world(world)
	check(result.ok and result.count == 1, "The move is saved: " + result.error)
	check(FileAccess.file_exists(result.backup), "The old file is kept as a backup")
	check(ResidenceSceneStore.houses_below(EditorCache.find(world)).is_empty(), "The cache is empty after saving")
	var file_root: Node = read_file()
	for residences: Node in [file_root, world.get_node("Residences")]:
		check(ResidenceSceneStore.houses_below(residences).size() == 1, "The moved house replaces the old one")
		var moved: EditorResidence3D = residences.get_node_or_null("1_Alpha/Shack") as EditorResidence3D
		check(moved != null and moved.visible and moved.position.is_equal_approx(Vector3(50, 7, 60)), "It keeps its name and has the new position")
		check(moved != null and moved.scene_file_path == HOUSE_SCENE, "It is still an instance of its house scene")
		check(moved != null and not moved.has_meta(ResidenceSceneStore.SOURCE_META), "The cache's bookkeeping is not saved")
	file_root.free()
	check(not file_text().contains("houses = "), "The file holds no second copy of the houses")
	return true

func test_deleted_copy() -> bool:
	build_world("__residences_delete")
	var source: EditorResidence3D = saved_house("1_Alpha/Shack")
	ResidenceSceneStore.move_to_cache(world, source).free()
	ResidenceSceneStore.refresh_source_visibility(world)
	check(source.visible, "Deleting the cached copy brings the saved house back")
	source.hide()
	ResidenceSceneStore.refresh_source_visibility(world)
	check(not source.visible, "A house hidden by hand stays hidden")
	return true

func test_new_and_duplicated_houses() -> bool:
	build_world("__residences_new")
	var cache: Node3D = EditorCache.find(world)
	cache.add_child(new_house("NewShack", 2, Vector3(1, 0, 1)))
	var copy: EditorResidence3D = ResidenceSceneStore.move_to_cache(world, saved_house("1_Alpha/Shack"))
	# Ctrl+D in the editor copies the metadata as well, so both houses name the same source.
	var twin: EditorResidence3D = new_house("Shack2", 1, Vector3(20, 0, 20))
	twin.set_meta(ResidenceSceneStore.SOURCE_META, copy.get_meta(ResidenceSceneStore.SOURCE_META))
	cache.add_child(twin)
	var result: EditorActionResult = ResidenceSceneStore.save_world(world)
	check(result.ok and result.count == 3, "All three houses are saved: " + result.error)
	var file_root: Node = read_file()
	check(file_root.has_node("2_Beta/NewShack"), "A town without houses gets its folder")
	check(file_root.has_node("1_Alpha/Shack") and file_root.has_node("1_Alpha/Shack2"), "A duplicated house is added next to the original")
	check(ResidenceSceneStore.houses_below(file_root).size() == 3, "No house is lost or doubled")
	file_root.free()
	return true

func test_rejected_saves() -> bool:
	build_world("__residences_reject")
	var cache: Node3D = EditorCache.find(world)
	var before: String = file_text()
	check(not ResidenceSceneStore.save_world(world).ok, "An empty cache has nothing to save")
	cache.add_child(new_house("Homeless", 0, Vector3.ZERO))
	var result: EditorActionResult = ResidenceSceneStore.save_world(world)
	check(not result.ok and result.error.contains("Homeless"), "A house without a town is refused by name")
	cache.get_node("Homeless").free()
	var orphan: EditorResidence3D = new_house("Orphan", 1, Vector3.ZERO)
	orphan.set_meta(ResidenceSceneStore.SOURCE_META, NodePath("1_Alpha/Gone"))
	cache.add_child(orphan)
	check(not ResidenceSceneStore.save_world(world).ok, "A house whose original is gone is refused")
	check(file_text() == before and cache.has_node("Orphan"), "A refused save changes neither the file nor the cache")
	return true

## "Generate Town Folders" in the residences scene opened on its own, without the world and its towns.
func test_town_folders() -> bool:
	build_world("__residences_folders")
	var path: String = ResidenceSceneStore.path_for(world.map_key)
	var residences: WorldResidences = load(path).instantiate()
	check(not ResidenceSceneStore.generate_town_folders(residences).ok, "Without a towns scene it says so")

	var towns := WorldTowns.new()
	towns.name = "Towns"
	root.add_child(towns)
	add_town(towns, 1, "Alpha")
	add_town(towns, 2, "Beta")
	for town3d: Node in towns.get_children():
		town3d.owner = towns
	var packed := PackedScene.new()
	var towns_path: String = MapPaths.mapscene(world.map_key, "towns_%s.tscn" % world.map_key)
	check(packed.pack(towns) == OK and ResourceSaver.save(packed, towns_path) == OK, "The towns scene is written")
	towns.free()

	var result: EditorActionResult = ResidenceSceneStore.generate_town_folders(residences)
	check(result.ok and result.count == 1, "Only the missing folder is added: " + result.error)
	check(residences.has_node("1_Alpha/Shack") and residences.get_child_count() == 2, "The existing folder keeps its houses")
	var added: Node = residences.get_node_or_null("2_Beta")
	check(added != null and added.owner == residences, "The new folder is saved with the residences scene")
	check(ResidenceSceneStore.generate_town_folders(residences).count == 0, "A second press adds nothing")
	residences.free()
	return true

## "Assign Nearest Town" on a house in the cache.
func test_nearest_town() -> bool:
	build_world("__residences_nearest")
	var towns: WorldTowns = world.get_node("Towns")
	towns.get_town3ds()[0].position = Vector3(500, 0, 0)
	towns.get_town3ds()[1].position = Vector3(20, 0, 30)
	var cache: Node3D = EditorCache.find(world)
	# High above the ground, as a house is right after it was dragged in.
	var house: EditorResidence3D = new_house("New", 0, Vector3(15, 300, 30))
	cache.add_child(house)
	var homeless: EditorResidence3D = new_house("Homeless", 0, Vector3(15, 0, 31))
	cache.add_child(homeless)
	check(ResidenceSceneStore.nearest_town(world, house).num == 1, "The nearest house with a town decides, not the nearest centre")
	cache.add_child(new_house("Neighbour", 2, Vector3(16, 0, 30)))
	check(ResidenceSceneStore.nearest_town(world, house).num == 2, "Houses in the cache count as well")
	cache.get_node("Neighbour").free()
	var copy: EditorResidence3D = ResidenceSceneStore.move_to_cache(world, saved_house("1_Alpha/Shack"))
	check(ResidenceSceneStore.nearest_town(world, copy).num == 2, "A moved house ignores its own hidden original; without other houses the nearest centre decides")
	check(house.placed_town_num == 0, "Searching changes no house")
	return true

## "Place On Ground" on a house in the cache.
func test_place_on_ground() -> bool:
	build_world("__residences_ground")
	var house: EditorResidence3D = new_house("New", 1, Vector3(30, 50, 40))
	house.rotation.y = 1.0
	EditorCache.find(world).add_child(house)
	check(not ResidenceSceneStore.place_on_ground(world, house), "A map without terrain is reported")
	var terrain := Terrain3D.new()
	world.add_child(terrain)
	world.terrain = terrain
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	image.fill(Color(2.25, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)
	check(ResidenceSceneStore.place_on_ground(world, house), "The house finds the ground")
	check(house.global_position.is_equal_approx(Vector3(30, 2.25, 40)), "It drops straight down onto the terrain")
	check(is_equal_approx(house.rotation.y, 1.0), "It keeps its rotation")
	house.global_position.y = -20.0
	check(ResidenceSceneStore.place_on_ground(world, house) and is_equal_approx(house.global_position.y, 2.25), "A sunken house is lifted")
	house.global_position = Vector3(50000, 7, 50000)
	check(not ResidenceSceneStore.place_on_ground(world, house) and house.global_position.y == 7.0, "Without terrain below, it keeps its height")
	return true

## Select Object: a click on a house gives the house, whether it is saved or in the cache.
func test_picking() -> bool:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	root.add_child(viewport)
	build_world("__residences_pick", viewport)
	var source: EditorResidence3D = saved_house("1_Alpha/Shack")
	# A box of known size, turned and scaled: 4 wide, 2 high, 2 deep, seen from the front.
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.scale = Vector3(2, 2, 4)
	box.rotation.y = PI / 2.0
	for child: Node in source.get_children():
		child.free()
	source.add_child(box)
	source.position = Vector3.ZERO
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(0, 0, 20)
	camera.current = true

	var lines_only := ObjectSelectedTool.new()
	var selector := ObjectSelectedTool.new()
	selector.register_picker(ResidencePicker.new())
	var mouse: Vector2 = camera.unproject_position(Vector3(1.5, 0, 1))
	var hit: EditorPickHit = selector.pick(world, camera, mouse)
	check(hit != null and hit.target == source, "A click on a saved house gives the house, not its mesh")
	check(hit != null and absf(hit.world_position.z - 1.0) < 0.01, "The hit is on the front wall")
	check(hit != null and hit.label.contains("Shack"), "The label names the house")
	check(selector.pick(world, camera, camera.unproject_position(Vector3(3, 0, 1))) == null, "A click beside the house misses")
	check(selector.pick(world, camera, mouse, 10.0) == null, "Terrain in front hides the house")
	check(lines_only.pick(world, camera, mouse) == null, "The stop tools do not pick houses")

	var copy: EditorResidence3D = ResidenceSceneStore.move_to_cache(world, source)
	for child: Node in copy.get_children():
		child.free()
	copy.add_child(box.duplicate())
	# Outside the editor the cache hides itself.
	EditorCache.find(world).show()
	hit = selector.pick(world, camera, mouse)
	check(hit != null and hit.target == copy, "While it is being moved, the copy is picked instead of the hidden house")
	viewport.free()
	return true

## Before the migration the houses are part of the world scene itself.
func test_old_map_layout() -> bool:
	world = WorldMapScene.new()
	world.map_key = "__residences_old"
	root.add_child(world)
	var residences := WorldResidences.new()
	residences.name = "Residences"
	world.add_child(residences)
	world.add_child(new_cache())
	EditorCache.find(world).add_child(new_house("Shack", 1, Vector3.ZERO))
	var result: EditorActionResult = ResidenceSceneStore.save_world(world)
	check(not result.ok and result.error.contains("residences___residences_old.tscn"), "An old map says which scene is missing")
	return true

## The real maps, read only: every map keeps its houses in the residences scene, and each house can be used
## by the game. A house without a valid town is visible there, but nobody lives in it.
func test_project_maps() -> bool:
	GameTypes.ensure_initialized()
	for map_key: String in ["harzmountains", "mpsb", "sachalin", "franzburger", "gdansk", "tumauzd"]:
		var path: String = ResidenceSceneStore.path_for(map_key)
		var used: bool = false
		for dependency: String in ResourceLoader.get_dependencies(MapPaths.mapscene(map_key, "world_%s.tscn" % map_key)):
			used = used or dependency.ends_with(path)
		check(used, "%s: the world scene instances its residences scene" % map_key)
		var towns: Node = load(MapPaths.mapscene(map_key, "towns_%s.tscn" % map_key)).instantiate()
		var town_nums: Array[int] = []
		if towns is WorldTowns:
			for town: TownData in towns.get_town_objs():
				town_nums.append(town.num)
				check(town.pos_xz != Vector2.ZERO, "%s: %s has a position" % [map_key, town.town_name])
		var residences: Node = load(path).instantiate()
		check(residences is WorldResidences, "%s: the scene's root is a WorldResidences" % map_key)
		# A house pasted onto itself cannot be seen, but its residents would count twice.
		var positions: Dictionary[Vector3, String] = {}
		for house: EditorResidence3D in ResidenceSceneStore.houses_below(residences):
			var place: String = "%s: %s" % [map_key, residences.get_path_to(house)]
			check(town_nums.has(house.placed_town_num), "%s has a town" % place)
			var spot: Vector3 = house.position.snappedf(0.01)
			check(not positions.has(spot), "%s stands in the same place as %s" % [place, positions.get(spot, "")])
			positions[spot] = place
			check(String(house.get_parent().name).begins_with("%d_" % house.placed_town_num), "%s is in its town's folder" % place)
			check(GameTypes.get_res_bld_type(house.placed_res_bld_type) != null, "%s has a known house type" % place)
		residences.free()
		towns.free()
	return true
