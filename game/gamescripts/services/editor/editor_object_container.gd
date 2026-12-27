@tool
@icon("res://assets/icons/nodes_3d/icon_editor.svg")
class_name WorldEditorObjects extends Node3D

@export var map_key: String

var json_history: Object
var _json_store: InfrJsonStore
var _stop_labels_store: EditorStopLabelsStore
var _tram_tracks_store: EditorTramTracksStore

@export_group("Infrastructure JSON")
@export_tool_button("Load Stop Labels JSON")
var load_stop_labels_json = Callable(self, "do_load_stop_labels_json")

## For the "Load … JSON" buttons on EditorRails and EditorRoads: load the lines of `domain` into `container`, one of
## those two. The work is done by the root they belong to, which knows the map and the undo history.
static func load_lines_into(container: Node, domain: StringName) -> void:
	# Inside a world map the owner is the WorldMapScene, and this is only a locked instance.
	var objects := WorldUtils.owning_map(container) as WorldEditorObjects
	if objects == null:
		push_warning("Open the EditorObjects scene separately to load %s from JSON." % EnumInfrDomain.plural(domain))
		return
	objects._load_json(domain)

## For the "Load Tram Tracks JSON" button on EditorRoads, as tram tracks lie on roads.
static func load_tram_tracks_from(container: Node) -> void:
	var objects := WorldUtils.owning_map(container) as WorldEditorObjects
	if objects == null:
		push_warning("Open the EditorObjects scene separately to load tram tracks from JSON.")
		return
	objects._load_tram_tracks_json()

func do_load_stop_labels_json() -> void:
	if not Engine.is_editor_hint() or EditorInterface.get_edited_scene_root() != self:
		push_warning("Open the EditorObjects scene separately and select its root to load stop labels.")
		return
	if _stop_labels_store == null:
		_stop_labels_store = EditorStopLabelsStore.new()
	var result: EditorActionResult = _stop_labels_store.load_world(self, json_history)
	if not result.ok:
		push_warning(result.error)
		return
	EditorInterface.mark_scene_as_unsaved()
	print("Loaded %d stop labels from JSON. Save this EditorObjects scene with Ctrl+S." % result.count)

## Tram tracks are shown as a preview (two thin lines per track); they are authored in tram_tracks.json.
func _load_tram_tracks_json() -> void:
	if not Engine.is_editor_hint() or EditorInterface.get_edited_scene_root() != self:
		push_warning("Open the EditorObjects scene separately to load tram tracks from JSON.")
		return
	if _tram_tracks_store == null:
		_tram_tracks_store = EditorTramTracksStore.new()
	var result: EditorActionResult = _tram_tracks_store.load_world(self, json_history)
	if not result.ok:
		push_warning(result.error)
		return
	EditorInterface.mark_scene_as_unsaved()
	print("Loaded %d tram tracks from JSON. Save this EditorObjects scene with Ctrl+S." % result.count)

func _load_json(domain: StringName) -> void:
	# Load the actual source scene, never the locked instance inside a world.
	# Keeping this action explicit avoids silently overwriting scene-side edits.
	if not Engine.is_editor_hint() or EditorInterface.get_edited_scene_root() != self:
		push_warning("Open the EditorObjects scene separately to load infrastructure JSON.")
		return
	if _json_store == null:
		_json_store = InfrJsonStore.new()
	var result: EditorActionResult = _json_store.load_world(self, domain, json_history)
	if not result.ok:
		push_warning(result.error)
		return
	EditorInterface.mark_scene_as_unsaved()
	print("Loaded %d %s from JSON. Save this EditorObjects scene with Ctrl+S." % [result.count, EnumInfrDomain.plural(domain)])


#region Initializaion
func _ready():
	if ! Engine.is_editor_hint(): 
		self._ingame_ready()
	else: 
		self._editor_ready()

func _editor_ready():
	pass
	
func _ingame_ready():
	self.visible = false
	# Saved label and tram track previews are authoring-only. Runtime stops and tram tracks create
	# their own views after the simulation data has been loaded.
	for preview_name: String in ["EditorStops", EditorTramTracksStore.CONTAINER_NAME]:
		var preview: Node = self.get_node_or_null(preview_name)
		if preview != null:
			self.remove_child(preview)
			preview.queue_free()
#endregion
