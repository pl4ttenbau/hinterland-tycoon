@icon("uid://r84qkk5fcxhq")
extends Node

# Main menu
@export var in_main_menu: bool = true

@export var main_menu_root: StartmenuRoot = null

@export var main_menu_scene: StartmenuSubscene

@export var movement_blocked: bool = false:
	get: return movement_blocked or not _world_input_owners.is_empty()

## The most recently mounted dialog receives dialog input, including Escape.
var current_diag: GameDialog:
	get: return _open_dialogs.back() if not _open_dialogs.is_empty() else null

@export var ui_mode: Enums.UiMode = Enums.UiMode.WALKING
@export_storage var build_infr_mode: UiModeBuildInfr
## What the player has placed but not built yet, in mode BUILD_STRUCTURE; null if nothing. Set by the plan itself.
var build_plan: BuildPlan

var _open_dialogs: Array[GameDialog] = []
# Each owner suspends the avatar it found when opening. Modal and radial UI can overlap.
var _world_input_owners: Dictionary[Node, PlayerAvatar] = {}
var _resume_mouse_mode: Input.MouseMode

## Canvas layer 20 is reserved for the radial menu in cinematic mode.
const CINEMATIC_CANVAS_LAYER: int = 1 << 19
var cinematic_mode: bool = false
var _normal_canvas_mask: int


func _unhandled_key_input(event: InputEvent) -> void:
	# Screenshots work everywhere: main menu, open dialogs and cinematic mode.
	if event.is_action_pressed(&"screenshot") and not event.is_echo():
		Screenshot.capture(get_viewport())
		get_viewport().set_input_as_handled()
		return
	if in_main_menu or current_diag != null:
		return
	if event.is_action_pressed(&"toggle_cinematic_mode") and not event.is_echo():
		set_cinematic_mode(not cinematic_mode)
		get_viewport().set_input_as_handled()


## Cull the HUD rather than changing visible flags: timers and vehicle/building UI keep
## their current state, and new overlays (including the FPS monitor) stay hidden too.
func set_cinematic_mode(enabled: bool) -> void:
	if cinematic_mode == enabled:
		return
	cinematic_mode = enabled
	var viewport := get_viewport()
	if enabled:
		_normal_canvas_mask = viewport.canvas_cull_mask
		viewport.canvas_cull_mask = CINEMATIC_CANVAS_LAYER
	else:
		viewport.canvas_cull_mask = _normal_canvas_mask
	SignalBus.cinematic_mode_changed.emit(enabled)


## Keep the wheel, its hover text and dynamically created icons on the exempt layer.
func keep_in_cinematic_mode(branch: Node) -> void:
	if branch is CanvasItem:
		(branch as CanvasItem).visibility_layer = CINEMATIC_CANVAS_LAYER
	if not branch.child_entered_tree.is_connected(keep_in_cinematic_mode):
		branch.child_entered_tree.connect(keep_in_cinematic_mode)
	for child: Node in branch.get_children():
		keep_in_cinematic_mode(child)


func register_dialog(dialog: GameDialog) -> void:
	# A wheel action or shortcut may open a modal: reveal it before it captures input.
	set_cinematic_mode(false)
	_open_dialogs.append(dialog)


func unregister_dialog(dialog: GameDialog) -> void:
	_open_dialogs.erase(dialog)


## The open dialog of this class, also when others lie on top of it; null if there is none.
func find_dialog(type: Script) -> GameDialog:
	for dialog: GameDialog in _open_dialogs:
		if is_instance_of(dialog, type):
			return dialog
	return null


func is_world_input_blocked() -> bool:
	return in_main_menu or current_diag != null or movement_blocked


func block_world_input(owner: Node) -> void:
	if _world_input_owners.has(owner):
		return
	if _world_input_owners.is_empty():
		_resume_mouse_mode = Input.mouse_mode
	var player := GlobalState.player
	_world_input_owners[owner] = player
	if is_instance_valid(player):
		player.suspend_walking(owner)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func release_world_input(owner: Node) -> void:
	if not _world_input_owners.has(owner):
		return
	var player: PlayerAvatar = _world_input_owners[owner]
	_world_input_owners.erase(owner)
	if is_instance_valid(player):
		player.resume_walking(owner)
	if _world_input_owners.is_empty():
		Input.mouse_mode = _resume_mouse_mode


## A vehicle handoff during a modal changes the mode to restore on the final release.
func set_gameplay_mouse_mode(mode: Input.MouseMode) -> void:
	if not _world_input_owners.is_empty():
		_resume_mouse_mode = mode
	elif not movement_blocked and current_diag == null:
		Input.mouse_mode = mode
