@tool
@icon("res://assets/icons/nodes_3d/icon_editor_cache.svg")
class_name EditorCache extends Node3D

## Name of the cache node under a map scene. A map holds at most one, found with find().
const NODE_NAME: String = "EditorCache"

## Local map-owned authoring lines. JSON saving/loading is handled by InfrJsonStore.
## This deliberately does not use the legacy EditorObjects container classes.
@export_group("Save JSON")
@export_tool_button("Save Roads JSON")
var save_roads_json = Callable(self, "do_save_roads_json")
@export_tool_button("Save Rails JSON")
var save_rails_json = Callable(self, "do_save_rails_json")

@export_group("Save Scene")
## Writes the houses in this cache into world/<map>/mapscenes/residences_<map>.tscn (backed up first) and
## removes them from the cache. See ResidenceSceneStore.
@export_tool_button("Save Residences")
var save_residences = Callable(self, "do_save_residences")

func do_save_residences() -> void:
	var bus: Node = HinterlandEditorSignals.instance
	if not is_instance_valid(bus):
		push_warning("Enable HinterlandTools to save residences.")
		return
	bus.residences_save_requested.emit(self)

func do_save_roads_json() -> void:
	request_save(EnumInfrDomain.ROAD)

func do_save_rails_json() -> void:
	request_save(EnumInfrDomain.RAIL)

func request_save(domain: StringName) -> void:
	# No file-writing code in this node. Include the requesting cache so the
	# receiver can reject requests from an inactive map instead of saving another.
	var bus: Node = HinterlandEditorSignals.instance
	if not is_instance_valid(bus):
		push_warning("Enable HinterlandTools to save infrastructure JSON.")
		return
	bus.infrastructure_save_requested.emit(self, domain)

func _ready() -> void:
	if not Engine.is_editor_hint():
		visible = false
		return
	# Tells _notification() when the node is dragged, for the warning about it.
	set_notify_local_transform(true)
	_prepare_existing.call_deferred()
	# Deleting a cached house gives up its move, so the saved house has to show up again.
	child_exiting_tree.connect(_refresh_residences.unbind(1), CONNECT_DEFERRED)
	_refresh_residences.call_deferred()

func _notification(what: int) -> void:
	if Engine.is_editor_hint() and (what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED):
		update_configuration_warnings()

## The cache belongs directly below the map (find()), otherwise nothing in it is saved. A moved cache still saves
## correctly, as lines are saved with their place in the world, but it's an accident and confusing in the Inspector.
func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray = []
	if not get_parent() is WorldMapScene:
		warnings.append("The EditorCache must be directly below the world node (WorldMapScene). Here its roads, rails and houses can't be saved.")
	if not transform.is_equal_approx(Transform3D.IDENTITY):
		warnings.append("The EditorCache was moved. Reset its transform while it is empty.")
	return warnings

## Not while the whole map scene is being closed or switched away from.
func _refresh_residences() -> void:
	if is_inside_tree() and get_parent() is WorldMapScene:
		ResidenceSceneStore.refresh_source_visibility(get_parent())

func _prepare_existing() -> void:
	if not is_inside_tree() or not get_parent() is WorldMapScene:
		return
	for domain: StringName in [EnumInfrDomain.ROAD, EnumInfrDomain.RAIL]:
		var present: bool = has_meta(_domain_key(domain))
		for node: Node in find_children("*", "", true, false):
			if node is EditorInfrLine3D and node.infr_domain == domain:
				present = true
		if present:
			_prepare_domain(get_parent(), self, domain)

static func _domain_key(domain: StringName) -> String:
	return "initialized_" + EnumInfrDomain.plural(domain)

## The cache of a map scene, or null if it has none yet.
static func find(world: Node) -> Node3D:
	return world.get_node_or_null(NODE_NAME) as Node3D

static func ensure_container(world: WorldMapScene, domain: StringName) -> Node3D:
	var cache: Node3D = find(world)
	if cache == null:
		cache = EditorCache.new()
		cache.name = NODE_NAME
		world.add_child(cache)
		cache.owner = world
	_prepare_domain(world, cache, domain)
	return cache

static func _prepare_domain(world: WorldMapScene, cache: Node3D, domain: StringName) -> void:
	## The map's reference container (EditorRoads/EditorRails), whose lines the cache edits copies of.
	var reference: Node3D = InfrJsonStore.reference_container_for(world, domain)
	var key: String = _domain_key(domain)
	var was_initialized: bool = cache.has_meta(key)
	_flatten_cached_lines(world, cache, domain)
	cache.set_meta(key, true)
	_remove_empty_wrappers(cache)
	# Older cache versions hid the entire source container. Undo that once on
	# upgrade; subsequent user visibility changes are left alone.
	var visibility_key: String = key + "_visible_sources"
	if reference != null and was_initialized and not cache.has_meta(visibility_key):
		reference.show()
	cache.set_meta(visibility_key, true)
	refresh_source_visibility(world, domain)

static func _flatten_cached_lines(world: WorldMapScene, cache: Node3D, domain: StringName) -> void:
	# Only cache geometry is flattened; source-scene objects stay in place.
	var cached_lines: Array[Node] = []
	for node: Node in cache.find_children("*", "", true, false):
		if node is EditorInfrLine3D and node.infr_domain == domain:
			cached_lines.append(node)
	for line: Node3D in cached_lines:
		if line.get_parent() != cache:
			line.reparent(cache, true)
		line.owner = world

static func _remove_empty_wrappers(cache: Node3D) -> void:
	var wrappers: Array[Node] = cache.find_children("*", "", true, false)
	wrappers.reverse()
	for node: Node in wrappers:
		if node.get_parent() != null and node.get_child_count() == 0 and (node is GeneratedRoadWays or node is GeneratedRailLines or (node.get_script() == null and node.name.contains("__"))):
			node.get_parent().remove_child(node)
			node.queue_free()

static func refresh_source_visibility(world: Node, domain: StringName) -> void:
	var cache: Node = find(world)
	if cache == null:
		return
	var ids: Dictionary = {}
	for line: Node in cache.get_children():
		if line is EditorInfrLine3D and line.infr_domain == domain:
			ids[line.num] = true
	for line: Node in world.find_children("*", "", true, false):
		if not line is EditorInfrLine3D or cache.is_ancestor_of(line) or line.infr_domain != domain:
			continue
		# Hide only duplicate source IDs while their editable cached copy exists.
		# Remember our own hides, so flushing restores them without unhiding roads
		# the user deliberately hid. Other source roads remain visible throughout.
		if ids.has(line.num) and line.visible:
			line.set_meta("_cache_hidden_duplicate", true)
			line.hide()
		elif not ids.has(line.num) and line.get_meta("_cache_hidden_duplicate", false):
			line.remove_meta("_cache_hidden_duplicate")
			line.show()
