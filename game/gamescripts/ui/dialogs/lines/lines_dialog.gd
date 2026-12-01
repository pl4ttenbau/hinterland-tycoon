## Every transit line of the company in one list (LineList). Opened with L, or with "Show lines" in
## the company dialog, on top of it. The Line Manager will grow from here.
##
## "New line…" asks for a name and kind (NewLineDialog), makes the line, selects it and opens the
## route dialog on it, so its stops come next.
##
## For the selected line:
## - "Edit route…" opens the route dialog on the line (RouteDialog.for_line()); saving there hands
##   the new route to the line's vehicles (LineRouteUpdate).
## - "Rename…" asks for a new name in a TextInputDialog; LineStore.rename() checks it.
## - "Remove line" removes it with a confirming second press, like "Scrap vehicle" in the vehicle
##   list. LineAssignment.remove_line() releases its vehicles first: they keep driving the line's
##   route as their own, so nothing stops.
class_name LinesDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/lines_dialog.tscn"
const REMOVE_TEXT := "Remove line"
const CONFIRM_TEXT := "Confirm removal"

## Number of the line the first press of "Remove line" asked about; the next press removes it.
var _confirming_num: int = 0

@onready var _list: LineList = %LineList
@onready var _new_line: Button = %NewLine
@onready var _edit_route: Button = %EditRoute
@onready var _rename: Button = %RenameLine
@onready var _remove: Button = %RemoveLine


static func create() -> LinesDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as LinesDialog


func _ready() -> void:
	_list.line_selected.connect(_on_line_selected)
	_new_line.pressed.connect(_on_new_line_pressed)
	_new_line.disabled = _list.lines == null
	_edit_route.pressed.connect(_on_edit_route_pressed)
	_rename.pressed.connect(_on_rename_pressed)
	_remove.pressed.connect(_on_remove_pressed)
	_on_line_selected(null)
	%CancelButton.grab_focus()


## A new selection (or none) cancels a pending removal.
func _on_line_selected(line: TransitLine) -> void:
	_confirming_num = 0
	_remove.text = REMOVE_TEXT
	_edit_route.disabled = line == null
	_rename.disabled = line == null
	_remove.disabled = line == null
	clear_status()


## Ask for the new line's name and kind on top.
func _on_new_line_pressed() -> NewLineDialog:
	if _list.lines == null:
		return null
	var dialog := NewLineDialog.create(_list.lines, _on_line_created)
	get_tree().root.add_child(dialog)
	return dialog


## A new line was made: select it and go straight on to its stops.
func _on_line_created(line: TransitLine) -> void:
	_list.select_line(line)
	_open_route(line)
	show_status("Made %s. Add its stops, then put vehicles on it from their route dialog." % line.display_name())


## Edit the selected line's route in the route dialog, on top.
func _on_edit_route_pressed() -> RouteDialog:
	var line: TransitLine = _list.selected_line()
	return _open_route(line) if line != null else null


func _open_route(line: TransitLine) -> RouteDialog:
	var dialog := RouteDialog.for_line(line)
	get_tree().root.add_child(dialog)
	return dialog


## Ask for the new name on top; the store checks it, the list redraws on line_changed.
func _on_rename_pressed() -> TextInputDialog:
	var line: TransitLine = _list.selected_line()
	if line == null:
		return null
	var dialog := TextInputDialog.create("Rename %s" % line.display_name(), line.display_name(), "Rename",
		func(text: String) -> String: return _list.lines.rename(line.num, text))
	get_tree().root.add_child(dialog)
	return dialog


## First press: say what happens and ask again. Second press: remove.
func _on_remove_pressed() -> void:
	var line: TransitLine = _list.selected_line()
	if line == null:
		return
	if _confirming_num != line.num:
		_confirming_num = line.num
		_remove.text = CONFIRM_TEXT
		var count: int = LineAssignment.vehicles_of(line).size()
		var vehicles: String = "Its vehicle keeps driving the route on its own." if count == 1 \
			else "Its %d vehicles keep driving the route on their own." % count if count > 1 else ""
		show_status(("Remove %s? %s" % [line.display_name(), vehicles]).strip_edges(), StatusTone.ACCENT)
		return
	var label: String = line.display_name()
	LineAssignment.remove_line(line.num, _list.lines)
	show_status("%s was removed." % label)
