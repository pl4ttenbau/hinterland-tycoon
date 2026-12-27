@tool
## Owns the editor toolbar, viewport input, scene changes and JSON actions.
class_name HinterlandEditorPlugin extends EditorPlugin

const TOOLS_PANEL_SCENE = preload("res://addons/hinterland_tools/editor_tools_panel.tscn")
const ROAD_AXLE_GIZMO = preload("res://addons/hinterland_tools/vehicles/road_vehicle_axle_gizmo.gd")

var editor_signals: HinterlandEditorSignals
var map_panel: VBoxContainer
var tool_buttons: Dictionary[Enums.EnumEditorTool, Button] = {}
var tool_status: Label
var active_world: WorldMapScene
var json_store = InfrJsonStore.new()
## Select Object: roads, rails and houses.
var object_selection := ObjectSelectedTool.new()
## Add Stop and Create Interchange pick roads and rails only, so a house beside the line is never in the way.
var line_selection := ObjectSelectedTool.new()
var file_status: Label
var residence_road_preview: EditorResidenceRoadPreview
var line_node_markers: InfrLineNodeMarkers
var road_axle_gizmo: EditorNode3DGizmoPlugin

var drawing = InfrDrawingTool.new()
var path_deco_drawing := PathDecoDrawingTool.new()
var interchange_authoring := preload("res://addons/hinterland_tools/infr/interchange_authoring.gd").new()
var station_dialog: ConfirmationDialog

func _enter_tree() -> void:
	# Initialization of the plugin goes here.
	print("HinterlandTycoon plugin activated!")
	object_selection.register_picker(ResidencePicker.new())
	road_axle_gizmo = ROAD_AXLE_GIZMO.new()
	add_node_3d_gizmo_plugin(road_axle_gizmo)
	# Keep editor events on the plugin, whose lifetime spans edited scenes.
	self.editor_signals = HinterlandEditorSignals.new()
	self.editor_signals.name = "EditorSignals"
	self.add_child(self.editor_signals)
	self.residence_road_preview = EditorResidenceRoadPreview.new()
	self.add_child(self.residence_road_preview)
	self.line_node_markers = InfrLineNodeMarkers.new()
	self.add_child(self.line_node_markers)
	self.map_panel = TOOLS_PANEL_SCENE.instantiate()
	# Unique scene names keep the plugin independent of the panel's container layout.
	# add tool buttons
	self.add_tool_buttons()
	# add bottom panel
	self.editor_signals.terrain_clicked.connect(self.drawing.add_point)
	self.editor_signals.terrain_clicked.connect(self.path_deco_drawing.add_point)
	self.add_control_to_bottom_panel(self.map_panel, "HinterlandTycoon")
	_connect_editor_events()
	# The plugin may be enabled after a map is already open.
	self._on_scene_changed(EditorInterface.get_edited_scene_root())

func _connect_editor_events() -> void:
	# wire scene change and history
	self.scene_changed.connect(self._on_scene_changed)
	self.get_undo_redo().version_changed.connect(self._on_history_version_changed, CONNECT_DEFERRED)
	# Receive viewport input even when no node handled by this plugin is selected.
	self.set_input_event_forwarding_always_enabled()


## Build a toolbar lookup and give this panel one shared, independent group.
## Nested button scenes otherwise duplicate local-to-scene ButtonGroups per button.
static func create_tool_buttons(panel: Control) -> Dictionary[Enums.EnumEditorTool, Button]:
	var buttons: Dictionary[Enums.EnumEditorTool, Button] = {
		Enums.EnumEditorTool.NONE: panel.get_node("%FreeTool"),
		Enums.EnumEditorTool.BUILD_TOWN: panel.get_node("%BuildTown"),
		Enums.EnumEditorTool.CREATE_ROAD: panel.get_node("%CreateRoad"),
		Enums.EnumEditorTool.CREATE_RAIL: panel.get_node("%CreateRail"),
		Enums.EnumEditorTool.SELECT_OBJECT: panel.get_node("%SelectObject"),
		Enums.EnumEditorTool.CREATE_INTERCHANGE: panel.get_node("%CreateInterchange"),
		Enums.EnumEditorTool.ADD_STOP: panel.get_node("%AddStop"),
		Enums.EnumEditorTool.CREATE_PATH_DECO: panel.get_node("%CreatePathDeco"),
	}
	var group := ButtonGroup.new()
	group.allow_unpress = true
	for tool: Enums.EnumEditorTool in buttons:
		if tool != Enums.EnumEditorTool.NONE:
			buttons[tool].button_group = group
	return buttons

func add_tool_buttons() -> void:
	tool_buttons = create_tool_buttons(map_panel)
	tool_status = map_panel.get_node("%ToolStatus")
	file_status = map_panel.get_node("%FileStatus")
	tool_buttons[Enums.EnumEditorTool.NONE].pressed.connect(_on_free_tool_pressed)
	editor_signals.infrastructure_save_requested.connect(_on_cache_save_requested)
	editor_signals.infrastructure_line_save_requested.connect(_on_line_save_requested)
	editor_signals.tram_track_change_requested.connect(_on_tram_track_change_requested)
	editor_signals.residences_save_requested.connect(_on_residences_save_requested)
	editor_signals.residence_edit_requested.connect(_on_residence_edit_requested)
	editor_signals.residence_town_requested.connect(_on_residence_town_requested)
	editor_signals.residence_ground_requested.connect(_on_residence_ground_requested)
	tool_buttons[Enums.EnumEditorTool.CREATE_ROAD].toggled.connect(_on_draw_toggled.bind(EnumInfrDomain.ROAD))
	tool_buttons[Enums.EnumEditorTool.CREATE_RAIL].toggled.connect(_on_draw_toggled.bind(EnumInfrDomain.RAIL))
	tool_buttons[Enums.EnumEditorTool.CREATE_PATH_DECO].toggled.connect(_on_path_deco_toggled)
	for tool: Enums.EnumEditorTool in tool_buttons:
		if tool != Enums.EnumEditorTool.NONE:
			# Defer until the shared ButtonGroup has released the previous tool.
			tool_buttons[tool].toggled.connect(_update_tool_status.unbind(1), CONNECT_DEFERRED)

func is_tool_active(tool: Enums.EnumEditorTool) -> bool:
	var button: Button = tool_buttons.get(tool)
	return is_instance_valid(button) and button.button_pressed

## The drawing tool that gets clicks and keys now: InfrDrawingTool for roads and rails, PathDecoDrawingTool
## for fences. Both have the same methods for that. Null while no drawing tool is selected.
func _active_drawing() -> RefCounted:
	if is_tool_active(Enums.EnumEditorTool.CREATE_ROAD) or is_tool_active(Enums.EnumEditorTool.CREATE_RAIL):
		return self.drawing
	if is_tool_active(Enums.EnumEditorTool.CREATE_PATH_DECO):
		return self.path_deco_drawing
	return null

func _exit_tree() -> void:
	print("Deactivating HinterlandTycoon plugin")
	remove_node_3d_gizmo_plugin(road_axle_gizmo)
	road_axle_gizmo = null
	self._disconnect_world()
	if is_instance_valid(self.residence_road_preview):
		self.residence_road_preview.queue_free()
	if is_instance_valid(self.line_node_markers):
		self.line_node_markers.clear()
		self.line_node_markers.queue_free()
	self.scene_changed.disconnect(self._on_scene_changed)
	self.get_undo_redo().version_changed.disconnect(self._on_history_version_changed)
	self.remove_control_from_bottom_panel(self.map_panel)
	self.map_panel.queue_free()

#region Callables
func _handles(object: Object) -> bool:
	return object is EditorInfrLine3D

func _edit(object: Object) -> void:
	if is_instance_valid(self.line_node_markers):
		self.line_node_markers.show_line(object as EditorInfrLine3D)

func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> AfterGUIInput:
	if is_instance_valid(self.line_node_markers):
		self.line_node_markers.set_process(true)
		self.line_node_markers.update_view(camera)
	if is_instance_valid(self.active_world) and _station_tool_active():
		return _forward_station_input(camera, event)
	# Leave selection and camera navigation to Godot when the tool is inactive.
	var active_drawing: RefCounted = _active_drawing()
	if not is_instance_valid(self.active_world) or not (is_tool_active(Enums.EnumEditorTool.BUILD_TOWN) or active_drawing != null or self._selection_active()):
		return AFTER_GUI_INPUT_PASS
	if self._selection_active():
		return self._forward_selection_input(camera, event)
	if active_drawing != null and _handle_drawing_key(event, active_drawing):
		return AFTER_GUI_INPUT_STOP
	return _forward_terrain_input(camera, event, active_drawing)

func _handle_drawing_key(event: InputEvent, active_drawing: RefCounted) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			active_drawing.finish(self.get_undo_redo())
			return true
		if event.keycode == KEY_BACKSPACE:
			active_drawing.remove_last()
			return true
		if event.keycode == KEY_ESCAPE:
			active_drawing.restart()
			return true
	return false

func _forward_terrain_input(camera: Camera3D, event: InputEvent, active_drawing: RefCounted) -> AfterGUIInput:
	var terrain: Terrain3D = self.active_world.terrain
	if not is_instance_valid(terrain):
		return AFTER_GUI_INPUT_PASS
	if not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return AFTER_GUI_INPUT_PASS
	var mouse_event: InputEventMouse = event as InputEventMouse
	if mouse_event.alt_pressed or mouse_event.ctrl_pressed or mouse_event.shift_pressed or mouse_event.meta_pressed or (event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)):
		if active_drawing != null:
			active_drawing.hide_pointer()
		return AFTER_GUI_INPUT_PASS
	terrain.set_camera(camera)
	# Terrain3D's intersection can be one frame behind, so update on motion too.
	var point: Vector3 = terrain.get_intersection(camera.project_ray_origin(mouse_event.position), camera.project_ray_normal(mouse_event.position), true)
	var terrain_valid: bool = point.is_finite() and point.z < 3.4e38
	if active_drawing != null:
		active_drawing.update_pointer(camera, mouse_event.position, point, terrain_valid)
	if event is InputEventMouseButton:
		return _accept_terrain_click(event, point, terrain_valid, active_drawing)
	return AFTER_GUI_INPUT_PASS

func _accept_terrain_click(event: InputEventMouseButton, point: Vector3, terrain_valid: bool, active_drawing: RefCounted) -> AfterGUIInput:
	# Modifier clicks are reserved for editor selection and navigation.
	if event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not (event.alt_pressed or event.ctrl_pressed or event.shift_pressed or event.meta_pressed):
		# Terrain3D uses an extreme Z value or NaN when the ray misses.
		if terrain_valid or (active_drawing != null and active_drawing.placement_valid):
			self.editor_signals.terrain_clicked.emit(point if terrain_valid else active_drawing.placement)
			# Prevent this placement click from also selecting an editor object.
			return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS

func _on_scene_changed(root: Node) -> void:
	# Clear the old subscription and placement mode before tracking the new map.
	self._disconnect_world()
	for tool: Enums.EnumEditorTool in tool_buttons:
		if tool != Enums.EnumEditorTool.NONE:
			tool_buttons[tool].set_pressed_no_signal(false)
	self.active_world = root as WorldMapScene
	if root is WorldEditorObjects:
		root.json_history = self.get_undo_redo()

	for tool: Enums.EnumEditorTool in tool_buttons:
		if tool != Enums.EnumEditorTool.NONE:
			tool_buttons[tool].disabled = self.active_world == null
	self._update_tool_status()
	self.file_status.text = "Save JSON from the EditorCache Inspector. Load it with EditorRails or EditorRoads in the EditorObjects scene."
	if self.active_world:
		var connections: Node = RoadEndpointConnection.ensure(self.active_world)
		connections.edit_history = self.get_undo_redo()
		self.editor_signals.terrain_clicked.connect(self._on_terrain_clicked)

func _disconnect_world() -> void:
	if is_instance_valid(station_dialog):
		station_dialog.hide()
		station_dialog.queue_free()
		station_dialog = null
	self.drawing.clear()
	self.path_deco_drawing.clear()
	if is_instance_valid(self.line_node_markers):
		self.line_node_markers.clear()
	if self.editor_signals.terrain_clicked.is_connected(self._on_terrain_clicked):
		self.editor_signals.terrain_clicked.disconnect(self._on_terrain_clicked)
	self.active_world = null

func _on_terrain_clicked(position: Vector3) -> void:
	if not is_tool_active(Enums.EnumEditorTool.BUILD_TOWN):
		return
	# Town placement will be implemented by the map-editing tool.
	print("HinterlandTycoon terrain click: ", position)

#endregion

func _on_draw_toggled(enabled: bool, domain: StringName) -> void:
	if enabled and is_instance_valid(self.active_world):
		self.drawing.begin(self.active_world, domain)
	elif self.drawing.domain == domain:
		self.drawing.clear()

func _on_path_deco_toggled(enabled: bool) -> void:
	if enabled and is_instance_valid(self.active_world):
		self.path_deco_drawing.begin(self.active_world)
	else:
		self.path_deco_drawing.clear()

## The Free Tool button, and Esc in the selecting tools: leave the tool and let go of what it had selected.
func _on_free_tool_pressed() -> void:
	_leave_tool()
	EditorInterface.get_selection().clear()
	# A picked saved house or line is only shown in the Inspector, not selected, so empty that as well. This
	# also removes a line's node markers.
	EditorInterface.inspect_object(null)

func _leave_tool() -> void:
	for tool: Enums.EnumEditorTool in tool_buttons:
		if tool != Enums.EnumEditorTool.NONE:
			tool_buttons[tool].set_pressed_no_signal(false)
	self.drawing.clear()
	self.path_deco_drawing.clear()
	self._update_tool_status()

func _update_tool_status() -> void:
	if not is_instance_valid(self.active_world):
		self.tool_status.text = "No tool selected · Open a world map to use the editor tools."
	elif _station_tool_active():
		var action: String = "Add Stop" if is_tool_active(Enums.EnumEditorTool.ADD_STOP) else "Create Interchange"
		self.tool_status.text = action + " · Select a saved road or rail, then click one of its node markers · Esc to exit"
	elif self._selection_active():
		self.tool_status.text = "Select Object · Click a road, rail or house to inspect it; double-click a house to move it · Esc or Free Tool: leave selection mode"
	elif is_tool_active(Enums.EnumEditorTool.CREATE_ROAD) or is_tool_active(Enums.EnumEditorTool.CREATE_RAIL):
		var selected: String = "Create Road" if is_tool_active(Enums.EnumEditorTool.CREATE_ROAD) else "Create Rail"
		self.tool_status.text = selected + " · Click terrain to add points; green sphere snaps to an endpoint · Enter: finish · Backspace: remove last point · Esc: cancel draft"
	elif is_tool_active(Enums.EnumEditorTool.CREATE_PATH_DECO):
		self.tool_status.text = "Create Path Deco · Click terrain to add points · Enter: finish · Backspace: remove last point · Esc: cancel draft · Choose the type afterwards in the Inspector"
	elif is_tool_active(Enums.EnumEditorTool.BUILD_TOWN):
		self.tool_status.text = "Build Town · Click terrain to pick a position (placement is not implemented yet) · Click Build Town again to leave the tool."
	else:
		self.tool_status.text = "No tool selected · Select Create Road, Create Rail or Create Path Deco to start drawing."

func _on_cache_save_requested(cache: Node3D, domain: StringName) -> void:
	if not is_instance_valid(cache) or not is_instance_valid(self.active_world) or cache.get_parent() != self.active_world or cache != EditorCache.find(self.active_world):
		push_warning("Open the cache's world map before saving its JSON.")
		return
	if domain not in [EnumInfrDomain.ROAD, EnumInfrDomain.RAIL]:
		return
	_on_json_save(domain)

## "Save Single" on one line: write only that line's record into its map's JSON, replacing the saved
## record with the same num or adding it. Unlike the full save this also accepts reference lines under
## EditorInfr (loaded from JSON), and it leaves the cache as it is: nothing else is flushed or reloaded.
## Adds or removes the tram track on a saved road in tram_tracks.json, then refreshes an open tram preview.
func _on_tram_track_change_requested(line: Node3D, add: bool) -> void:
	if not line is EditorInfrLine3D or not is_instance_valid(line) or not line.is_inside_tree():
		return
	var road: EditorInfrLine3D = line
	if road.infr_domain != EnumInfrDomain.ROAD:
		return
	var world: Node = WorldUtils.owning_map(road)
	if world == null or InfrJsonStore.path_for(world, EnumInfrDomain.ROAD).is_empty():
		_report_file_status("Tram track: the road is not inside a world map or EditorObjects scene with a map key.")
		return
	if road.num < 0:
		_report_file_status("Tram track: save the road first, it has no number yet.")
		return
	var result: EditorActionResult = EditorTramTracksStore.add_on_road(world.map_key, road.num) if add \
		else EditorTramTracksStore.remove_from_road(world.map_key, road.num)
	if not result.ok:
		_report_file_status("Tram track: " + result.error)
		return
	var message: String = "%s tram track %d on road %d in tram_tracks.json." % ["Added" if add else "Removed", result.count, road.num]
	message += " Backup: " + result.backup if not result.backup.is_empty() else " New JSON file created."
	_report_file_status(message, false)
	EditorInterface.get_resource_filesystem().scan()
	# Keep an already loaded preview in step with the file.
	if world is WorldEditorObjects and world.has_node(EditorTramTracksStore.CONTAINER_NAME):
		var preview: EditorActionResult = EditorTramTracksStore.new().load_world(world)
		if not preview.ok:
			push_warning(preview.error)

func _on_line_save_requested(line: Node3D) -> void:
	if not line is EditorInfrLine3D or not is_instance_valid(line) or not line.is_inside_tree():
		return
	var infr_line: EditorInfrLine3D = line
	if infr_line.infr_domain not in [EnumInfrDomain.ROAD, EnumInfrDomain.RAIL]:
		return
	## A half-drawn draft would be missing from the file, and its endpoints may already snap to this line.
	if not self.drawing.points.is_empty():
		_report_file_status("Finish the current draft with Enter or cancel it with Esc before saving.")
		return
	var world: Node = WorldUtils.owning_map(infr_line)
	var path: String = InfrJsonStore.path_for(world, infr_line.infr_domain) if world != null else ""
	if path.is_empty():
		_report_file_status("Save Single: the line is not inside a world map or EditorObjects scene with a map key.")
		return
	var existed: bool = _record_exists(path, infr_line.num)
	var lines: Array[EditorInfrLine3D] = [infr_line]
	var result: EditorActionResult = self.json_store.save_lines(path, lines, infr_line.infr_domain, world)
	if not result.ok:
		_report_file_status("Save Single: " + result.error)
		return
	var kind: String = EnumInfrDomain.singular(infr_line.infr_domain)
	var message: String = "%s %s %d (%s) in %s." % ["Overwrote" if existed else "Added", kind, infr_line.num, infr_line.infr_name, path.get_file()]
	message += " Backup: " + result.backup if not result.backup.is_empty() else " New JSON file created."
	if not result.notice.is_empty():
		message += " " + result.notice
	_report_file_status(message, false)
	EditorInterface.get_resource_filesystem().scan()
	if is_instance_valid(self.drawing.world):
		self.drawing.refresh_endpoints()

## The cache's "Save Residences" button.
func _on_residences_save_requested(cache: Node3D) -> void:
	if not is_instance_valid(cache) or not is_instance_valid(self.active_world) or cache != EditorCache.find(self.active_world):
		_report_file_status("Open the cache's world map before saving its residences.")
		return
	# A second tab with the same scene would write its old houses back on its next save.
	var path: String = ResidenceSceneStore.path_for(self.active_world.map_key)
	if path in EditorInterface.get_open_scenes():
		_report_file_status("Residences: close the tab of %s first, then save again." % path.get_file())
		return
	var result: EditorActionResult = ResidenceSceneStore.save_world(self.active_world)
	if not result.ok:
		_report_file_status(result.error)
		return
	# The emptied cache is part of the world scene, which still has to be saved with Ctrl+S.
	EditorInterface.mark_scene_as_unsaved()
	_report_file_status("Saved %d residences in %s. Now save the world scene too (Ctrl+S). Backup: %s" % [result.count, path.get_file(), result.backup], false)
	EditorInterface.get_resource_filesystem().scan()

## A house's "Edit In Cache" button: afterwards the copy is selected, ready to be moved.
func _on_residence_edit_requested(house: Node3D) -> void:
	if not house is EditorResidence3D or not is_instance_valid(self.active_world) or not self.active_world.is_ancestor_of(house):
		_report_file_status("Open the world map of this house to edit it in the cache.")
		return
	var copy: EditorResidence3D = ResidenceSceneStore.move_to_cache(self.active_world, house)
	if copy == null:
		_report_file_status("%s cannot be edited in the cache, see the Output dock." % house.name)
		return
	EditorInterface.mark_scene_as_unsaved()
	# Select Object would swallow every click, also those on the arrows that move the house.
	_leave_tool()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(copy)
	EditorInterface.edit_node(copy)
	_report_file_status("%s is in the EditorCache. Move it, then press Save Residences on the EditorCache." % copy.name, false)

## Whether a house may be changed from its Inspector buttons; if not, the panel says why. Only houses in the
## cache may: the world scene does not save changes to houses inside the Residences instance.
func _is_editable_residence(house: Node3D) -> bool:
	if not house is EditorResidence3D or not is_instance_valid(self.active_world) or not self.active_world.is_ancestor_of(house):
		_report_file_status("Open the world map of this house to change it.")
		return false
	var cache: Node3D = EditorCache.find(self.active_world)
	if cache == null or not cache.is_ancestor_of(house):
		_report_file_status("%s is a saved house. Press Edit In Cache first, then change the copy." % house.name)
		return false
	return true

## A house's "Place On Ground" button.
func _on_residence_ground_requested(house: Node3D) -> void:
	if not _is_editable_residence(house):
		return
	if not ResidenceSceneStore.place_on_ground(self.active_world, house):
		_report_file_status("%s stays where it is: there is no terrain at this position." % house.name)
		return
	EditorInterface.mark_scene_as_unsaved()
	_report_file_status("%s stands on the ground." % house.name, false)

## A house's "Assign Nearest Town" button.
func _on_residence_town_requested(house: Node3D) -> void:
	if not _is_editable_residence(house):
		return
	var town: TownData = ResidenceSceneStore.nearest_town(self.active_world, house)
	if town == null:
		_report_file_status("%s: this map has no towns." % house.name)
		return
	house.placed_town_num = town.num
	house.notify_property_list_changed()
	EditorInterface.mark_scene_as_unsaved()
	_report_file_status("%s now belongs to %s (town %d)." % [house.name, town.town_name, town.num], false)

static func _record_exists(path: String, num: int) -> bool:
	var source: InfrCatalogReadResult = InfrJsonStore.read_records(path)
	if not source.ok:
		return false
	for record: Dictionary in source.records:
		if int(record.num) == num:
			return true
	return false

## Show a save outcome in the panel; failures also go to the Output dock.
func _report_file_status(message: String, failure: bool = true) -> void:
	if is_instance_valid(self.file_status):
		self.file_status.text = message
	if failure:
		push_warning(message)
	else:
		print(message)

func _selection_active() -> bool:
	# A live pre-update panel may not have the new button until plugin restart.
	return is_tool_active(Enums.EnumEditorTool.SELECT_OBJECT)

func _forward_selection_input(camera: Camera3D, event: InputEvent) -> AfterGUIInput:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_on_free_tool_pressed()
		return AFTER_GUI_INPUT_STOP
	if event is InputEventMouseMotion:
		# Terrain3D's GPU intersection can lag by one frame. Prime it on pointer
		# movement so click occlusion uses the current pointer, just as drawing does.
		if not (event.alt_pressed or event.ctrl_pressed or event.shift_pressed or event.meta_pressed or event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)):
			_selection_depth(camera, event.position)
		return AFTER_GUI_INPUT_PASS
	if not event is InputEventMouseButton:
		return AFTER_GUI_INPUT_PASS
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed or event.alt_pressed or event.ctrl_pressed or event.shift_pressed or event.meta_pressed:
		return AFTER_GUI_INPUT_PASS
	var max_depth: float = _selection_depth(camera, event.position)
	var hit: EditorPickHit = self.object_selection.pick(self.active_world, camera, event.position, max_depth)
	if hit == null:
		self.tool_status.text = "Select Object · No road, rail or house at this position"
		return AFTER_GUI_INPUT_PASS
	if event.double_click and hit.target is EditorResidence3D:
		_on_residence_edit_requested(hit.target)
		return AFTER_GUI_INPUT_STOP
	_inspect_selection_hit(hit)
	return AFTER_GUI_INPUT_STOP

func _inspect_selection_hit(hit: EditorPickHit) -> void:
	var target: Node = hit.target
	# Inspect the actual line even when native selection would stop at the
	# enclosing subscene. This does not enable Editable Children or move it.
	EditorInterface.get_selection().clear()
	# Native scene selection can redirect a locked child back to its instance
	# root. Use it only for map-owned nodes; inspect source children directly.
	if target.owner == self.active_world:
		EditorInterface.get_selection().add_node(target)
	EditorInterface.inspect_object(target, "", true)
	self.tool_status.text = "Select Object · " + (hit.label if not hit.label.is_empty() else str(target.name))


func _selection_depth(camera: Camera3D, mouse: Vector2) -> float:
	if is_instance_valid(self.active_world.terrain):
		var terrain: Terrain3D = self.active_world.terrain
		terrain.set_camera(camera)
		var origin: Vector3 = camera.project_ray_origin(mouse)
		var direction: Vector3 = camera.project_ray_normal(mouse)
		var point: Vector3 = terrain.get_intersection(origin, direction, true)
		if point.is_finite() and point.z < 3.4e38:
			return (point - origin).dot(direction)
	return INF

func _on_json_save(domain: StringName) -> void:
	if not is_instance_valid(self.active_world):
		return
	if not self.drawing.points.is_empty():
		self.file_status.text = "Finish the current draft with Enter or cancel it with Esc before saving."
		return
	var result: EditorActionResult = self.json_store.save_world(self.active_world, domain)
	if not result.ok:
		self.file_status.text = result.error
		push_warning(result.error)
		return
	var kind: String = EnumInfrDomain.plural(domain)
	self.json_store.flush_saved(self.active_world, domain, self.get_undo_redo())
	self.file_status.text = "Saved %d edited %s (%d total in JSON). Cache cleared; load JSON with EditorRails or EditorRoads in the EditorObjects scene." % [result.saved_ids.size(), kind, result.count]
	self.file_status.text += " Backup: " + result.backup if not result.backup.is_empty() else " New JSON file created."
	if not result.notice.is_empty():
		self.file_status.text += " " + result.notice
	EditorInterface.get_resource_filesystem().scan()
	if is_instance_valid(self.drawing.world):
		self.drawing.refresh_endpoints()
		self.drawing.hide_pointer()

func _on_history_version_changed() -> void:
	# Loading replaces whole subtrees. Undo can bring back older endpoint nodes,
	# so rebuild snap targets instead of retaining references to detached lines.
	if is_instance_valid(self.drawing.world):
		self.drawing.refresh_endpoints()
		self.drawing.hide_pointer()

func _station_tool_active() -> bool:
	return is_tool_active(Enums.EnumEditorTool.CREATE_INTERCHANGE) or is_tool_active(Enums.EnumEditorTool.ADD_STOP)

func _forward_station_input(camera: Camera3D, event: InputEvent) -> AfterGUIInput:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_on_free_tool_pressed()
		return AFTER_GUI_INPUT_STOP
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return AFTER_GUI_INPUT_PASS
	if event.alt_pressed or event.ctrl_pressed or event.shift_pressed or event.meta_pressed:
		return AFTER_GUI_INPUT_PASS
	var line: EditorInfrLine3D = line_node_markers.get_marked_line()
	if is_instance_valid(line) and active_world.is_ancestor_of(line) and line.is_visible_in_tree() and line.curve != null:
		var index: int = _pick_station_node(line, camera, event.position)
		if index >= 0:
			var adding_stop: bool = is_tool_active(Enums.EnumEditorTool.ADD_STOP)
			var draft: Dictionary = interchange_authoring.prepare(active_world, line, index, adding_stop)
			if draft.has("error"):
				file_status.text = draft.error
			else:
				_open_station_dialog(draft, adding_stop)
			return AFTER_GUI_INPUT_STOP
	# Let the same tool select a different line before picking one of its nodes.
	var hit: EditorPickHit = line_selection.pick(active_world, camera, event.position, _selection_depth(camera, event.position))
	if hit != null:
		_inspect_selection_hit(hit)
		_update_tool_status()
		return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS

func _pick_station_node(line: EditorInfrLine3D, camera: Camera3D, mouse: Vector2) -> int:
	var best_index: int = -1
	var best_distance: float = 9.0
	var best_depth: float = INF
	for index: int in line.curve.point_count:
		var position: Vector3 = line.to_global(line.curve.get_point_position(index))
		var depth: float = -camera.to_local(position).z
		if depth < camera.near or depth > camera.far:
			continue
		var distance: float = mouse.distance_to(camera.unproject_position(position))
		if distance < best_distance or (distance == best_distance and depth < best_depth):
			best_distance = distance
			best_depth = depth
			best_index = index
	return best_index

func _open_station_dialog(draft: Dictionary, adding_stop: bool) -> void:
	if is_instance_valid(station_dialog):
		return
	var towns: Array[TownData] = []
	if not adding_stop:
		var town_root := active_world.get_node_or_null("Towns") as WorldTowns
		if town_root != null:
			towns = town_root.get_town_objs()
		if towns.is_empty():
			file_status.text = "Add a town to this map before creating an interchange."
			return
	var dialog := ConfirmationDialog.new()
	station_dialog = dialog
	dialog.title = "Add Stop" if adding_stop else "Create Interchange"
	dialog.ok_button_text = "Add Stop" if adding_stop else "Create Interchange"
	dialog.dialog_hide_on_ok = false
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 340
	dialog.add_child(form)
	var location := Label.new()
	location.text = "%s node %d" % [EnumInfrDomain.title(draft.anchor.domain), draft.anchor.nodeIndex]
	form.add_child(location)
	var title_input: LineEdit
	var parent_choice := OptionButton.new()
	if adding_stop:
		parent_choice.tooltip_text = "Choose the interchange for this stop."
		for candidate: Dictionary in draft.candidates:
			parent_choice.add_item("%s (%.1f m)" % [candidate.record.name, candidate.distance])
	else:
		title_input = LineEdit.new()
		title_input.placeholder_text = "Interchange name"
		parent_choice.tooltip_text = "Choose the town for this interchange."
		form.add_child(title_input)
		for town: TownData in towns:
			parent_choice.add_item(town.town_name)
	form.add_child(parent_choice)
	var stop_choice: OptionButton
	if adding_stop:
		stop_choice = OptionButton.new()
		if draft.anchor.domain == EnumInfrDomain.ROAD:
			stop_choice.tooltip_text = "Choose the direction of travel served by this stop."
			stop_choice.add_item("Increasing node order", Enums.RoadStopDirection.ROAD_NODES_INCREASE)
			stop_choice.add_item("Decreasing node order", Enums.RoadStopDirection.ROAD_NODES_DECREASE)
			stop_choice.add_item("Both directions", Enums.RoadStopDirection.BOTH_DIRECTIONS)
		else:
			stop_choice.add_item("Passenger")
			stop_choice.add_item("Goods")
		form.add_child(stop_choice)
	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(status)
	dialog.canceled.connect(dialog.queue_free)
	dialog.close_requested.connect(dialog.queue_free)
	dialog.confirmed.connect(func() -> void:
		var records: Array = draft.records.duplicate(true)
		var draft_to_save: Dictionary = draft.duplicate()
		draft_to_save.records = records
		if adding_stop:
			var parent_num: int = int(draft.candidates[parent_choice.selected].record.num)
			var stop: Dictionary = draft.anchor.duplicate()
			stop.num = draft.next_stop
			if stop.domain == EnumInfrDomain.ROAD:
				stop.roadStopDirection = Enums.RoadStopDirection.find_key(stop_choice.get_selected_id())
			else:
				stop.type = "STATION_PASS" if stop_choice.selected == 0 else "STATION_GOODS"
			for record: Dictionary in records:
				if int(record.num) == parent_num:
					record.stops.append(stop)
					break
		else:
			var title: String = title_input.text.strip_edges()
			if title.is_empty():
				status.text = "Enter an interchange name."
				return
			var town: TownData = towns[parent_choice.selected]
			records.append({"num": draft.next_interchange, "name": title, "townNum": town.num,
				"townName": town.town_name, "editorPosition": InfrJsonStore.vec_array(draft.position), "stops": []})
		var result: EditorActionResult = interchange_authoring.save(draft_to_save)
		if not result.ok:
			status.text = result.error
			return
		file_status.text = "Saved stop to interchanges.json." if adding_stop else "Saved interchange to interchanges.json."
		dialog.hide()
		dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
	if not adding_stop:
		title_input.grab_focus()
