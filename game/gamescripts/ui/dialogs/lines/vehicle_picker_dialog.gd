## Picks a vehicle to put on a line (Line Manager step 4), from "Add vehicle…" in the Lines dialog.
## Lists every vehicle of the line's kind that isn't on it yet, own routes and other lines alike;
## the Line column shows where each runs now. "Put on line" assigns the selected one
## (LineAssignment.assign(), which starts it); an assignment the vehicle can't take (the line has
## no route yet, a truck that may not use the roads) keeps the dialog open with the reason.
class_name VehiclePickerDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/vehicle_picker_dialog.tscn"

## The line the picked vehicle goes on.
var line: TransitLine
## Called with the vehicle once it is on the line.
var on_assigned: Callable

@onready var _list: VehicleList = %PickerList


static func create(target: TransitLine, handler: Callable = Callable()) -> VehiclePickerDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as VehiclePickerDialog
	dialog.line = target
	dialog.on_assigned = handler
	dialog.title_text = "Add a vehicle to %s" % target.display_name()
	dialog.get_node("%PickerList").source = candidates.bind(target)
	return dialog


func _ready() -> void:
	_list.vehicle_selected.connect(_on_vehicle_selected)
	_on_vehicle_selected(null)


## The vehicles that may join `target`: of its kind and not on it already.
static func candidates(target: TransitLine) -> Array[Node]:
	var found: Array[Node] = []
	for vehicle: Node in LineAssignment.route_vehicles():
		if LineAssignment.mode_of(vehicle) == target.mode and vehicle.line_num != target.num:
			found.append(vehicle)
	return found


func _on_vehicle_selected(vehicle: Node) -> void:
	%OkButton.disabled = vehicle == null
	clear_status()


func submit() -> String:
	var vehicle: Node = _list.selected_vehicle()
	if vehicle == null:
		return "Pick a vehicle first."
	var error: String = LineAssignment.assign(vehicle, line)
	if error.is_empty() and on_assigned.is_valid():
		on_assigned.call(vehicle)
	return error
