## Builds a train composition and submits it to the depot for purchase: the train on the left, the
## catalog to add vehicles from on the right. "Buy train" names the price; a refused order keeps the
## dialog open with the reason in the status line.
@warning_ignore("missing_tool")
class_name TrainCompositionDialog extends ConfirmDialog

const VEHICLE_ROW_SCENE_PATH = "res://scenes/ui/dialogs/train_composition/vehicle_row.tscn"

@export var vehicle_rows: TrainVehicleListDto = TrainVehicleListDto.new()

## Places the order: called with vehicle_rows, returns an error or "" (SpawnAction.spawn_train()).
var purchase: Callable
var _selected_vehicle_type: String


func _ready() -> void:
	%AddVehicleButton.pressed.connect(_on_add_vehicle_pressed)
	%AddableVehiclesList.selection_changed.connect(_on_vehicle_selected)
	vehicle_rows.updated.connect(_rebuild_rows)
	_rebuild_rows()


## The heading is part of the scene. Only the rows are generated from the draft.
func _rebuild_rows() -> void:
	var price: int = vehicle_rows.purchase_price()
	%OkButton.disabled = price < 0
	%OkButton.text = "Buy train · %s" % CompanyData.format_cash(price) if price >= 0 else "Buy train"
	# An error was about the train as it was before this change.
	clear_status()
	for child: Node in %TrainVehicleList.get_children():
		if child is TrainCompositionVehicleRow:
			child.queue_free()
	var row_scene := load(VEHICLE_ROW_SCENE_PATH) as PackedScene
	for train_veh: TrainVehicleDto in vehicle_rows.rows:
		var row := row_scene.instantiate() as TrainCompositionVehicleRow
		row.train_veh = train_veh
		row.parent_list = vehicle_rows
		%TrainVehicleList.add_child(row)


func _on_vehicle_selected(vehicle_type: String) -> void:
	_selected_vehicle_type = vehicle_type


func _on_add_vehicle_pressed() -> void:
	if not _selected_vehicle_type.is_empty():
		vehicle_rows.append(TrainVehicleDto.of(vehicle_rows.rows.size(), _selected_vehicle_type))


func submit() -> String:
	if not purchase.is_valid():
		return "Train purchasing is unavailable."
	var error: String = purchase.call(vehicle_rows)
	if error.is_empty():
		close_with(vehicle_rows)
	return error
