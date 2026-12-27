## Every transit line of the company in one list (LineList). Opened with L, or with "Show lines" in
## the Company tab of the WorldDialog, on top of it. The Line Manager will grow from here.
##
## Layout: two sections, each a SectionHeader with its actions on the heading's row, so a button
## sits next to what it acts on. "Lines" carries New line…, Edit route…, the colour and a "⋯" menu
## with the rarely used Rename… and Remove line; "Vehicles on <line>" carries Add vehicle… and Take
## off line. The footer only closes the dialog.
##
## "New line…" asks for a name and kind (NewLineDialog), makes the line, selects it and opens the
## route dialog on it, so its stops come next.
##
## For the selected line:
## - "Edit route…" opens the route dialog on the line (RouteDialog.for_line()); saving there hands
##   the new route to the line's vehicles (LineRouteUpdate).
## - The colour button shows its colour and opens a picker (LineStore.set_color()). The generated
##   line colours (LineColors) are its presets, so a readable one is a click away.
## - "⋯ > Rename…" asks for a new name in a TextInputDialog; LineStore.rename() checks it.
## - Its vehicles are listed below (a VehicleList on LineAssignment.vehicles_of()), with their status.
##   "Add vehicle…" picks another one to put on the line (VehiclePickerDialog); "Take off line" takes
##   the selected one off (LineAssignment.release()): it keeps driving the route as its own.
## - "⋯ > Remove line" removes it with a confirming second pick: the first turns the entry into
##   "Confirm removal" and says what happens in the status line (the menu closes after each pick). LineAssignment.remove_line() releases its vehicles first: they keep driving the line's
##   route as their own, so nothing stops.
class_name LinesDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/lines_dialog.tscn"
const REMOVE_TEXT := "Remove line"
const CONFIRM_TEXT := "Confirm removal"
## How many generated line colours the colour picker offers as presets.
const PRESET_COUNT: int = 12
## The "⋯" menu's entries, by id.
const MENU_RENAME: int = 0
const MENU_REMOVE: int = 1

## Number of the line the first press of "Remove line" asked about; the next press removes it.
var _confirming_num: int = 0

@onready var _list: LineList = %LineList
@onready var _new_line: Button = %NewLine
@onready var _edit_route: Button = %EditRoute
@onready var _color: ColorPickerButton = %LineColor
@onready var _menu: MenuButton = %LineMenu
@onready var _vehicles_header: SectionHeader = %VehiclesHeader
@onready var _vehicles: VehicleList = %LineVehicles
@onready var _add_vehicle: Button = %AddVehicle
@onready var _take_off: Button = %TakeOff


static func create() -> LinesDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as LinesDialog


func _ready() -> void:
	_list.line_selected.connect(_on_line_selected)
	_new_line.pressed.connect(_on_new_line_pressed)
	_new_line.disabled = _list.lines == null
	_edit_route.pressed.connect(_on_edit_route_pressed)
	_setup_menu()
	_setup_color_picker()
	_vehicles.source = _line_vehicles
	_vehicles.vehicle_selected.connect(_on_vehicle_selected)
	_add_vehicle.pressed.connect(_on_add_vehicle_pressed)
	_take_off.pressed.connect(_on_take_off_pressed)
	_on_line_selected(null)
	%CancelButton.grab_focus()


## A new selection (or none) cancels a pending removal.
func _on_line_selected(line: TransitLine) -> void:
	_set_confirming(0)
	_edit_route.disabled = line == null
	_menu.disabled = line == null
	_color.disabled = line == null
	# Setting the colour directly doesn't emit color_changed, so this is no edit.
	_color.color = line.color if line != null else Color(0.5, 0.5, 0.5)
	_add_vehicle.disabled = line == null
	_vehicles_header.title = "Vehicles on %s" % line.display_name() if line != null else "Vehicles"
	_vehicles.refresh()
	_on_vehicle_selected(_vehicles.selected_vehicle())
	clear_status()


#region Vehicles of the line
## The selected line's vehicles, for the panel; none without a selection.
func _line_vehicles() -> Array[Node]:
	return LineAssignment.vehicles_of(_list.selected_line())


func _on_vehicle_selected(vehicle: Node) -> void:
	_take_off.disabled = vehicle == null


## Pick a vehicle to put on the selected line, on top.
func _on_add_vehicle_pressed() -> VehiclePickerDialog:
	var line: TransitLine = _list.selected_line()
	if line == null:
		return null
	var dialog := VehiclePickerDialog.create(line, _on_vehicle_assigned)
	get_tree().root.add_child(dialog)
	return dialog


func _on_vehicle_assigned(vehicle: Node) -> void:
	_vehicles.refresh()
	_list.refresh()
	show_status("%s now runs on %s." % [StopEraser.vehicle_name(vehicle), _list.selected_line().display_name()])


## Take the selected vehicle off the line; it carries on with the route as its own.
func _on_take_off_pressed() -> void:
	var vehicle: Node = _vehicles.selected_vehicle()
	if vehicle == null:
		return
	LineAssignment.release(vehicle)
	_vehicles.refresh()
	_list.refresh()
	show_status("%s left the line and keeps driving the route on its own." % StopEraser.vehicle_name(vehicle))
#endregion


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
	show_status("Made %s. Add its stops, then its vehicles with \"Add vehicle…\"." % line.display_name())


## Edit the selected line's route in the route dialog, on top.
func _on_edit_route_pressed() -> RouteDialog:
	var line: TransitLine = _list.selected_line()
	return _open_route(line) if line != null else null


func _open_route(line: TransitLine) -> RouteDialog:
	var dialog := RouteDialog.for_line(line)
	get_tree().root.add_child(dialog)
	return dialog


## Opaque colours only, with the generated line colours as presets.
func _setup_color_picker() -> void:
	_color.edit_alpha = false
	var picker: ColorPicker = _color.get_picker()
	picker.edit_alpha = false
	for num: int in range(1, PRESET_COUNT + 1):
		var preset: Color = LineColors.for_number(num)
		if not picker.get_presets().has(preset):
			picker.add_preset(preset)
	_color.color_changed.connect(_on_color_changed)


## The picker changed the colour: store it for the selected line; the list redraws on line_changed.
func _on_color_changed(colour: Color) -> void:
	var line: TransitLine = _list.selected_line()
	if line != null:
		_list.lines.set_color(line.num, colour)


## The "⋯" menu: Rename… and Remove line, both for the selected line.
func _setup_menu() -> void:
	var popup: PopupMenu = _menu.get_popup()
	popup.add_item("Rename…", MENU_RENAME)
	popup.set_item_tooltip(popup.get_item_index(MENU_RENAME), "Give the selected line another name.")
	popup.add_item(REMOVE_TEXT, MENU_REMOVE)
	popup.set_item_tooltip(popup.get_item_index(MENU_REMOVE), "Remove the selected line. Its vehicles keep driving its route on their own.")
	popup.id_pressed.connect(choose_menu)


## Pick entry `id` of the "⋯" menu, as a click would.
func choose_menu(id: int) -> void:
	match id:
		MENU_RENAME:
			_on_rename_pressed()
		MENU_REMOVE:
			_on_remove_pressed()


## The "⋯" menu's text for entry `id`.
func menu_text(id: int) -> String:
	var popup: PopupMenu = _menu.get_popup()
	return popup.get_item_text(popup.get_item_index(id))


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
		_set_confirming(line.num)
		var count: int = LineAssignment.vehicles_of(line).size()
		var vehicles: String = "Its vehicle keeps driving the route on its own." if count == 1 \
			else "Its %d vehicles keep driving the route on their own." % count if count > 1 else ""
		show_status(("Remove %s? %s" % [line.display_name(), vehicles]).strip_edges(), StatusTone.ACCENT)
		return
	var label: String = line.display_name()
	_set_confirming(0)
	LineAssignment.remove_line(line.num, _list.lines)
	show_status("%s was removed." % label)


## Remember which line a first "Remove line" asked about (0: none) and name the menu entry to match.
func _set_confirming(num: int) -> void:
	_confirming_num = num
	var popup: PopupMenu = _menu.get_popup()
	popup.set_item_text(popup.get_item_index(MENU_REMOVE), CONFIRM_TEXT if num != 0 else REMOVE_TEXT)
