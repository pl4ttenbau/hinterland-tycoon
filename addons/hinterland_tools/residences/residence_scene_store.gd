@tool
## Moves houses between a map's residences scene and its EditorCache.
##
## The saved houses of a map live in their own scene, world/<map>/mapscenes/residences_<map>.tscn, which the
## world scene instances as "Residences". That scene has no terrain, so a house cannot be snapped to the
## ground there. Houses are therefore placed and moved in the world scene's EditorCache, next to the terrain:
##   move_to_cache()  puts an editable copy of a saved house into the cache and hides the saved one
##   save_world()     writes every cached house into the residences scene and empties the cache
## Until the save nothing is lost: deleting the cached copy brings the saved house back unchanged.
## Not undoable, like the other editor tools: the map's history is in git.
class_name ResidenceSceneStore extends RefCounted

## Name of the residences scene's instance below the world scene; the game looks it up by this name too.
const NODE_NAME: String = "Residences"
## On a cached house: path of the saved house it replaces, relative to the Residences node. A newly placed
## house has none. It is saved with the world scene, so an unfinished move survives an editor restart.
const SOURCE_META: StringName = &"source_residence"
## On a saved house: this script hid it because its copy is in the cache. Houses hidden by hand lack it.
const HIDDEN_META: StringName = &"_cache_hidden_duplicate"

#region Lookup
static func path_for(map_key: String) -> String:
	return MapPaths.mapscene(map_key, "residences_%s.tscn" % map_key)

## The residences scene's instance in the open world, or null if the map still keeps its houses in the
## world scene itself. Those must be moved out before the cache can save anything.
static func find_instance(world: WorldMapScene) -> WorldResidences:
	var residences: WorldResidences = world.get_node_or_null(NODE_NAME) as WorldResidences
	if residences == null or residences.scene_file_path != path_for(world.map_key):
		return null
	return residences

static func houses_below(parent: Node) -> Array[EditorResidence3D]:
	var houses: Array[EditorResidence3D] = []
	if parent != null:
		for node: Node in parent.find_children("*", "", true, false):
			if node is EditorResidence3D:
				houses.append(node)
	return houses

## The town of the nearest other house, or null if the map has no towns. Neighbouring houses tell more than
## the town centres: at the edge of a large town, the centre of a small neighbour is often closer.
## Only while no other house has a valid town does the nearest centre decide.
static func nearest_town(world: WorldMapScene, house: EditorResidence3D) -> TownData:
	var towns: WorldTowns = world.get_node_or_null("Towns") as WorldTowns
	if towns == null:
		return null
	var towns_by_num: Dictionary[int, TownData] = {}
	for town: TownData in towns.get_town_objs():
		towns_by_num[town.num] = town
	var best: TownData = null
	var best_distance: float = INF
	for other: EditorResidence3D in houses_below(world):
		# A house hidden for its cached copy still stands at its old place, so it does not count.
		if other == house or other.has_meta(HIDDEN_META) or not towns_by_num.has(other.placed_town_num):
			continue
		var distance: float = _flat_distance(house, other)
		if distance < best_distance:
			best_distance = distance
			best = towns_by_num[other.placed_town_num]
	if best != null:
		return best
	for town3d: Town3D in towns.get_town3ds():
		var distance: float = _flat_distance(house, town3d)
		if town3d.town != null and distance < best_distance:
			best_distance = distance
			best = town3d.town
	return best
#endregion

#region Move To Cache
## Returns the editable copy in the cache, or null (with a warning) if the house cannot be moved there.
## Moving a house twice returns the copy that is already there.
static func move_to_cache(world: WorldMapScene, house: EditorResidence3D) -> EditorResidence3D:
	var cache: Node3D = EditorCache.find(world)
	if cache != null and cache.is_ancestor_of(house):
		return house
	var residences: WorldResidences = find_instance(world)
	if residences == null or not residences.is_ancestor_of(house):
		push_warning("Cannot move %s to the EditorCache: it is not part of %s" % [house.name, path_for(world.map_key)])
		return null
	var source: NodePath = residences.get_path_to(house)
	for cached: EditorResidence3D in houses_below(cache):
		if _source_of(cached) == source:
			return cached
	var copy: EditorResidence3D = _copy_of(house)
	if copy == null:
		push_warning("Cannot move %s to the EditorCache: it is not an instance of a house scene" % house.name)
		return null
	if cache == null:
		cache = EditorCache.new()
		cache.name = EditorCache.NODE_NAME
		world.add_child(cache)
		cache.owner = world
	copy.set_meta(SOURCE_META, source)
	cache.add_child(copy, true)
	copy.owner = world
	copy.global_transform = house.global_transform
	refresh_source_visibility(world)
	return copy

## Hide the saved houses that have a copy in the cache, and show those again whose copy is gone.
## The world scene never stores this: it does not save changes inside the Residences instance.
static func refresh_source_visibility(world: WorldMapScene) -> void:
	var residences: WorldResidences = find_instance(world)
	if residences == null:
		return
	var cached_sources: Dictionary[NodePath, bool] = {}
	for cached: EditorResidence3D in houses_below(EditorCache.find(world)):
		cached_sources[_source_of(cached)] = true
	for house: EditorResidence3D in houses_below(residences):
		var has_copy: bool = cached_sources.has(residences.get_path_to(house))
		if has_copy and house.visible:
			house.set_meta(HIDDEN_META, true)
			house.hide()
		elif not has_copy and house.has_meta(HIDDEN_META):
			house.remove_meta(HIDDEN_META)
			house.show()
#endregion

#region Place On Ground
## Moves the house's origin onto the terrain straight below or above it. Off the terrain, or over a hole,
## there is no height; the house then stays where it is and this returns false.
static func place_on_ground(world: WorldMapScene, house: EditorResidence3D) -> bool:
	if not is_instance_valid(world.terrain) or world.terrain.data == null:
		return false
	var height: float = world.get_height_at(house.global_position)
	if not is_finite(height):
		return false
	house.global_position.y = height
	return true
#endregion

#region Save
## Writes all cached houses into the residences scene, each into the folder of its town. Everything is
## checked first, so a problem with one house leaves the file and the cache as they were.
static func save_world(world: WorldMapScene) -> EditorActionResult:
	var path: String = path_for(world.map_key)
	var residences: WorldResidences = find_instance(world)
	if residences == null:
		return EditorActionResult.failure("Residences: this map does not use %s yet." % path.get_file())
	var houses: Array[EditorResidence3D] = houses_below(EditorCache.find(world))
	if houses.is_empty():
		return EditorActionResult.failure("Residences: there are no houses in the EditorCache.")
	# Read past the resource cache: the file counts, not what the open world was loaded with.
	var packed: PackedScene = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		return EditorActionResult.failure("Residences: cannot read %s." % path)
	# The edit state keeps the houses as instances of their scenes when the file is packed again.
	var file_root: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	var town_names: Dictionary[int, String] = _town_names(world)
	var problem: String = _find_problem(houses, file_root, town_names)
	if not problem.is_empty():
		file_root.free()
		return EditorActionResult.failure("Residences: " + problem)
	_apply(file_root, houses, town_names)
	var written: EditorActionResult = _write(file_root, path)
	file_root.free()
	if not written.ok:
		return written
	# Godot does not refresh the instance in the open world, so make the same change there.
	_apply(residences, houses, town_names)
	for house: EditorResidence3D in houses:
		house.get_parent().remove_child(house)
		house.queue_free()
	refresh_source_visibility(world)
	written.count = houses.size()
	return written

static func _find_problem(houses: Array[EditorResidence3D], file_root: Node, town_names: Dictionary[int, String]) -> String:
	for house: EditorResidence3D in houses:
		if house.scene_file_path.is_empty():
			return "%s is not an instance of a house scene." % house.name
		if not town_names.has(house.placed_town_num):
			return "%s has no valid town (now %d), press Assign Nearest Town on it or set Placed Town Num." % [house.name, house.placed_town_num]
		var source: NodePath = _source_of(house)
		# Saving it as a new house instead could leave the renamed original standing as a double.
		if not source.is_empty() and not file_root.has_node(source):
			return "%s was moved from %s, which is no longer in the file." % [house.name, source]
	return ""

## Used on the file's own nodes and on the instance in the open world, so both end up the same.
static func _apply(root: Node, houses: Array[EditorResidence3D], town_names: Dictionary[int, String]) -> void:
	# Remove all old versions first, so that the moved houses can keep their names. Two cached houses can
	# name the same source, when a moved house was duplicated: the second one is then simply a new house.
	for house: EditorResidence3D in houses:
		var source: NodePath = _source_of(house)
		var old: Node = root.get_node_or_null(source) if not source.is_empty() else null
		if old != null:
			old.get_parent().remove_child(old)
			old.queue_free()
	for house: EditorResidence3D in houses:
		var copy: EditorResidence3D = _copy_of(house)
		# The folders are plain Nodes without a transform: the local position is the position in the world.
		copy.transform = house.global_transform
		_town_folder(root, house.placed_town_num, town_names).add_child(copy, true)
		copy.owner = root

static func _write(file_root: Node, path: String) -> EditorActionResult:
	var packed := PackedScene.new()
	if packed.pack(file_root) != OK:
		return EditorActionResult.failure("Residences: the houses could not be packed into a scene.")
	var absolute: String = ProjectSettings.globalize_path(path)
	var backup: String = "%s.bak-%s" % [absolute, Time.get_datetime_string_from_system().replace(":", "-")]
	if DirAccess.copy_absolute(absolute, backup) != OK:
		return EditorActionResult.failure("Residences: backup failed, %s left unchanged." % path.get_file())
	if ResourceSaver.save(packed, path) != OK:
		return EditorActionResult.failure("Residences: %s could not be written. Backup: %s" % [path, backup])
	# Later loads in this editor session must get the new houses, not the version read at startup.
	packed.take_over_path(path)
	return EditorActionResult.success(0, backup)
#endregion

#region Town Folders
## Adds the missing town folders to an open residences scene; existing ones stay as they are. The scene has
## no towns of its own, so they are read from the towns scene saved next to it.
static func generate_town_folders(residences: WorldResidences) -> EditorActionResult:
	var file: String = residences.scene_file_path.get_file()
	if not file.begins_with("residences_"):
		return EditorActionResult.failure("Town folders: save this scene as residences_<map>.tscn first.")
	var towns_path: String = residences.scene_file_path.get_base_dir().path_join("towns_" + file.trim_prefix("residences_"))
	# Read past the resource cache, so that towns saved a moment ago are included.
	var packed: PackedScene = ResourceLoader.load(towns_path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene if ResourceLoader.exists(towns_path) else null
	if packed == null:
		return EditorActionResult.failure("Town folders: cannot read %s." % towns_path)
	var towns: Node = packed.instantiate()
	var town_names: Dictionary[int, String] = _names_of(towns as WorldTowns)
	towns.free()
	var before: int = residences.get_child_count()
	for town_num: int in town_names:
		_town_folder(residences, town_num, town_names)
	return EditorActionResult.success(residences.get_child_count() - before)
#endregion

#region Helper-Methods
## Distance on the map. Heights are left out: a new house may still float above the terrain.
static func _flat_distance(a: Node3D, b: Node3D) -> float:
	var offset: Vector3 = a.global_position - b.global_position
	return Vector2(offset.x, offset.z).length()

static func _source_of(house: EditorResidence3D) -> NodePath:
	return house.get_meta(SOURCE_META, NodePath())

## A fresh instance of the same house scene with the authored values. Changes to nodes inside the house are
## not carried over. Neither is road_connection: the game works it out again whenever a map starts.
static func _copy_of(house: EditorResidence3D) -> EditorResidence3D:
	if house.scene_file_path.is_empty():
		return null
	var scene: PackedScene = load(house.scene_file_path) as PackedScene
	var copy: EditorResidence3D = scene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as EditorResidence3D if scene != null else null
	if copy == null:
		return null
	copy.name = house.name
	copy.transform = house.transform
	copy.visible = house.visible
	copy.placed_res_bld_type = house.placed_res_bld_type
	copy.placed_town_num = house.placed_town_num
	return copy

static func _town_names(world: WorldMapScene) -> Dictionary[int, String]:
	return _names_of(world.get_node_or_null("Towns") as WorldTowns)

static func _names_of(towns: WorldTowns) -> Dictionary[int, String]:
	var names: Dictionary[int, String] = {}
	if towns != null:
		for town: TownData in towns.get_town_objs():
			names[town.num] = town.town_name
	return names

## The town's folder ("1_Braunlage"), found by its number and created if the town has none yet.
static func _town_folder(root: Node, town_num: int, town_names: Dictionary[int, String]) -> Node:
	for child: Node in root.get_children():
		if child.name.begins_with("%d_" % town_num):
			return child
	var folder := Node.new()
	folder.name = "%d_%s" % [town_num, town_names[town_num]]
	root.add_child(folder)
	folder.owner = root
	return folder
#endregion
