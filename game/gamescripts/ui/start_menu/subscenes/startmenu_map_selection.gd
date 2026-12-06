class_name StartMenuMapSelection extends StartmenuSubscene

const CHILD_SCENE_PATH = "res://scenes/ui/startmenu/other_controls/map_selection_button.tscn"

@export var buttons_shown: bool = false
## Width of the "cannot start" dialog in pixels; its text wraps to fit.
const DIALOG_WIDTH: int = 520
## A map is being started: further clicks on the map buttons are ignored (they are disabled too).
var _starting: bool = false

#region Initialization
func _enter_tree() -> void:
	SignalBus.map_list_loaded.connect(Callable(self, "_on_map_list_loaded"))
	
func _ready() -> void:
	if ! self.buttons_shown:
		self.show_map_buttons()
#endregion
	
#region Map Button Spawning
func show_map_buttons():
	if ! GlobalState.game_maps || GlobalState.game_maps.size() <= 0:
		Loggie.error("Cannot show map list; no maps loaded")
	for map_data: MapData in GlobalState.game_maps:
		self.add_map_button(map_data)
	self.buttons_shown = true
		
func add_map_button(map_data: MapData):
	var map_btn: MapSelectionButton = load(CHILD_SCENE_PATH).instantiate()
	map_btn.map_data = map_data
	# connect signal
	map_btn.pressed.connect(Callable(self, "_on_map_selected"))
	# add as child
	%VLayout.add_child(map_btn)
#endregion
	
func start_selected_map(map_key: String):
	if self._starting:
		return
	if not GameTypes.is_initialized or not Managers.are_world_services_initialized():
		self._show_start_error(map_key)
		return
	self._starting = true
	self._set_map_buttons_enabled(false)
	GlobalState.selected_map_name = map_key
	GlobalState.loaded_map = self._get_map_obj_by_key(map_key)
	# close menu
	UiState.main_menu_root.unload_current()
	UiState.main_menu_root.close()
	# start map
	SignalBus.map_selected.emit(GlobalState.loaded_map)
	
func _get_map_obj_by_key(map_key: String) -> MapData:
	for map_data: MapData in GlobalState.game_maps:
		if map_data.key == map_key: return map_data
	Loggie.error("Map \"%s\" could not be found" % map_key)
	return null
	
## Tell the player why `map_key` can't start: the reason the game data failed to load if it did, else
## that loading is still going on. In the log and in a dialog, so it can't be missed.
func _show_start_error(map_key: String) -> void:
	var reason: String = GameTypes.failure_reason
	if reason.is_empty():
		reason = "The game data is still loading. Try again in a moment." if GameTypes.is_initializing or GameTypes.is_initialized \
			else "The game data could not be loaded; see the log for details."
	Loggie.error("Cannot start map %s: %s" % [map_key, reason])
	var dialog := AcceptDialog.new()
	dialog.title = "Cannot start the map"
	dialog.dialog_text = reason
	# Wrap at word boundaries (breaking even a long file path if it must) instead of growing as wide
	# as the longest line; DIALOG_WIDTH sets the width, the height follows the text.
	dialog.dialog_autowrap = true
	# Freed once closed, so repeated clicks don't pile up dialogs.
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	self.add_child(dialog)
	dialog.popup_centered(Vector2i(DIALOG_WIDTH, 0))

## Enable or disable every map button, so a map can't be started twice while it loads. The buttons
## are containers reacting to clicks themselves (MapSelectionButton._gui_input()), not BaseButtons:
## disabled ones ignore the mouse and are dimmed.
func _set_map_buttons_enabled(enabled: bool) -> void:
	for child: Node in %VLayout.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
			(child as Control).modulate.a = 1.0 if enabled else 0.5

#region Callbacks
func _on_map_selected(map_key: String):
	Loggie.info("Selected Map: %s" % map_key)
	self.start_selected_map(map_key)
	
func _on_map_list_loaded(_maps: Array[MapData]):
	self.show_map_buttons()
#endregion
