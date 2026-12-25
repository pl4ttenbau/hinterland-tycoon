@tool
@icon("res://assets/icons/icon_dialog_ui.svg")
## Shared registration, Escape handling and result delivery for gameplay dialogs.
class_name GameDialog extends Control

## Both signals carry the result while the dialog is still in the tree.
signal before_closed(result: Variant)
signal closed(result: Variant)

## How the frame's status line reads. Each tone is a label style in the theme.
enum StatusTone { HINT, ERROR, SUCCESS, ACCENT }

const STATUS_STYLES: Dictionary = {
	StatusTone.HINT: &"MutedLabel",
	StatusTone.ERROR: &"ErrorLabel",
	StatusTone.SUCCESS: &"SuccessLabel",
	StatusTone.ACCENT: &"AccentLabel",
}

## Leave this null when canceling. Set it before closing to return a selection.
@export var diag_result: Variant
@export var dialog_key: String
## The height the panel would like to have, in pixels (0: as high as its content needs). On a screen too small
## for it the panel gets lower, so title and buttons stay visible; the lists inside then show fewer rows. Use this
## instead of a minimum height on the Panel, which would stick out of a small screen.
@export var preferred_height: float = 0.0

@export var title_text: String = "Dialog":
	set(value):
		title_text = value
		var heading := get_node_or_null("%Headline") as Label
		if heading != null:
			heading.text = value

@export var success_btn_text: String = "OK":
	set(value):
		success_btn_text = value
		var button := get_node_or_null("%OkButton") as Button
		if button != null:
			button.text = value

## Free space kept above and below a dialog, together, and the same beside it.
const SCREEN_MARGIN: float = 40.0

var _closing := false
## The size the panel asks for in its scene, before a small screen limits it.
var _wanted_size := Vector2(-1, -1)


## Show `dialog` for something clicked in the world, unless another dialog is open already: a click must
## not stack a second one on top. Returns whether it was shown; if not, the dialog is thrown away.
## Dialogs that open from inside another one (a station from the town screen) are added to the tree
## directly instead.
static func open(dialog: GameDialog) -> bool:
	if UiState.current_diag != null:
		dialog.free()
		return false
	(Engine.get_main_loop() as SceneTree).root.add_child(dialog)
	return true


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		UiState.register_dialog(self)
		_wire_cancel_button()
		_fit_to_screen()
		if not get_viewport().size_changed.is_connected(_fit_to_screen):
			get_viewport().size_changed.connect(_fit_to_screen)


## The shared frames carry a %CancelButton that closes without a result. Wired
## here, not in _ready, because many dialogs override _ready without super().
## The guard covers re-entry after a reparent.
func _wire_cancel_button() -> void:
	var cancel := get_node_or_null("%CancelButton") as Button
	if cancel != null and not cancel.pressed.is_connected(close_all):
		cancel.pressed.connect(close_all)


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		UiState.unregister_dialog(self)
		if get_viewport().size_changed.is_connected(_fit_to_screen):
			get_viewport().size_changed.disconnect(_fit_to_screen)


## Give the panel the size its scene asks for (its minimum size, or preferred_height), or what the screen has room
## for. Again whenever the window changes size. Content that can't get smaller still sticks out, so lists should
## scroll and texts wrap or end in "…".
func _fit_to_screen() -> void:
	var panel := get_node_or_null("Panel") as Control
	if panel == null:
		return
	if _wanted_size.x < 0.0:
		_wanted_size = Vector2(panel.custom_minimum_size.x, maxf(panel.custom_minimum_size.y, preferred_height))
	var room: Vector2 = get_viewport_rect().size - Vector2(SCREEN_MARGIN, SCREEN_MARGIN)
	panel.custom_minimum_size = _wanted_size.min(room).max(Vector2.ZERO)


## Shows a message in the dialog's %Status line: errors, results, the current
## state or a hint. An empty message hides the line.
func show_status(message: String, tone: StatusTone = StatusTone.HINT) -> void:
	var status := get_node_or_null("%Status") as Label
	if status == null:
		push_warning("%s has no %%Status label for: %s" % [name, message])
		return
	status.text = message
	status.theme_type_variation = STATUS_STYLES[tone]
	status.visible = not message.is_empty()


func clear_status() -> void:
	show_status("")


## Closes and hands the result to the before_closed and closed listeners.
func close_with(result: Variant) -> void:
	diag_result = result
	close_all()


## Guard before notifying listeners so a second close in the same frame is harmless.
func close_all() -> void:
	if _closing:
		return
	_closing = true
	before_closed.emit(diag_result)
	closed.emit(diag_result)
	queue_free()


func _input(event: InputEvent) -> void:
	if UiState.current_diag == self and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_all()
