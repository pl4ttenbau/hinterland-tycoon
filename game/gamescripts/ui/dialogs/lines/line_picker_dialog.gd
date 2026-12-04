## Chooses the line for the vehicle the player drives (lines plan 6g), from "Set line" in the radial
## menu: the player sets themselves on a line from inside the vehicle, instead of going through the
## Line Manager (which still works too).
##
## Lists the lines the vehicle can run on: of its kind (buses and trucks, or trams) and not its
## current line. "Put on line" assigns it (LineAssignment.assign()): its plan starts, but waits while
## the player drives; they serve the stops with "Open Doors", and when they get out the vehicle
## carries on along the line by itself.
##
## "Take off <line>" (only shown when it runs on one) opens the doors one last time and everybody
## gets out, then the vehicle is the player's own again (HandStopService.leave_line()). Both tell
## the result with a note above the vehicle.
class_name LinePickerDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/line_picker_dialog.tscn"

## The vehicle the player drives.
var vehicle: Node

@onready var _list: LineList = %PickerList
@onready var _leave: Button = %LeaveButton


static func create(target: Node) -> LinePickerDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as LinePickerDialog
	dialog.vehicle = target
	var current: TransitLine = LineAssignment.line_of(target)
	var label: String = StopEraser.vehicle_name(target)
	dialog.title_text = "%s on %s" % [label, current.display_name()] if current != null else "Put %s on a line" % label
	var list: LineList = dialog.get_node("%PickerList")
	list.filter = joinable.bind(LineAssignment.mode_of(target), current.num if current != null else 0)
	(list.get_node("%NoLines") as Label).text = "No other line for this vehicle yet. Make one in the Line Manager (L)."
	return dialog


## Whether a vehicle of `mode`, now on line `current_num` (0: none), can join `line`.
static func joinable(line: TransitLine, mode: StringName, current_num: int) -> bool:
	return line.mode == mode and line.num != current_num


func _ready() -> void:
	_list.line_selected.connect(_on_line_selected)
	_on_line_selected(null)
	var current: TransitLine = LineAssignment.line_of(vehicle)
	# Leftmost, apart from OK and Cancel: it does something else than putting on a line.
	_leave.get_parent().move_child(_leave, 0)
	_leave.visible = current != null
	if current != null:
		_leave.text = "Take off %s" % current.display_name()
	_leave.pressed.connect(_on_leave_pressed)


func _on_line_selected(line: TransitLine) -> void:
	%OkButton.disabled = line == null
	clear_status()


func submit() -> String:
	var line: TransitLine = _list.selected_line()
	if line == null:
		return "Pick a line first."
	var error: String = LineAssignment.assign(vehicle, line)
	if error.is_empty():
		HandStopService.tell(vehicle, "On %s" % line.display_name())
	return error


## Everybody out, then off the line; a refusal (passengers on board, no stop in reach) stays in the
## dialog's status line.
func _on_leave_pressed() -> void:
	var line: TransitLine = LineAssignment.line_of(vehicle)
	var result: PassengerServiceResult = HandStopService.leave_line(vehicle)
	if not result.error.is_empty():
		show_status(result.error, StatusTone.ERROR)
		return
	var off: int = result.completed + result.changing
	var note: String = "Off %s" % line.display_name()
	HandStopService.tell(vehicle, note + (" · %d off" % off if off > 0 else ""))
	close_all()
