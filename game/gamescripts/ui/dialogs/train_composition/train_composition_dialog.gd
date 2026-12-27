## Builds a train composition and submits it to the depot for purchase: on top the train seen from the side, below
## it the catalog, where a click adds a vehicle to the end. The buttons in the train's heading move or remove the
## selected vehicle; the one just added is selected. Those in the catalog's heading show all vehicles, only the
## locomotives or only the wagons. The line below the train says what it will be like when full (TrainFigures). "Buy train" names the price; a refused order keeps the dialog
## open with the reason in the status line.
@warning_ignore("missing_tool")
class_name TrainCompositionDialog extends ConfirmDialog

@export var vehicle_rows: TrainVehicleListDto = TrainVehicleListDto.new()

## Places the order: called with vehicle_rows, returns an error or "" (SpawnAction.spawn_train()).
var purchase: Callable
## The vehicle the heading's buttons act on (null: none).
var _selected: TrainVehicleDto = null


func _ready() -> void:
	%AddableVehiclesList.selection_changed.connect(_add_vehicle)
	_wire_filter(%ShowAll, VehicleListUi.Show.ALL)
	_wire_filter(%ShowLocomotives, VehicleListUi.Show.LOCOMOTIVES)
	_wire_filter(%ShowWagons, VehicleListUi.Show.WAGONS)
	%MoveForward.pressed.connect(func() -> void: vehicle_rows.move_up(_selected_index()))
	%MoveBack.pressed.connect(func() -> void: vehicle_rows.move_down(_selected_index()))
	%RemoveVehicle.pressed.connect(_remove_selected)
	vehicle_rows.updated.connect(_redraw_train)
	_redraw_train()


## The three buttons share a ButtonGroup (in the scene), so one of them is always pressed.
func _wire_filter(button: Button, filter: VehicleListUi.Show) -> void:
	button.pressed.connect(func() -> void: (%AddableVehiclesList as VehicleListUi).shown = filter)


func _add_vehicle(vehicle_type: String) -> void:
	_selected = TrainVehicleDto.of(vehicle_rows.rows.size(), vehicle_type)
	vehicle_rows.append(_selected)


## The next vehicle, or the last one, is selected then: so several can be removed one after the other.
func _remove_selected() -> void:
	var index: int = _selected_index()
	if index < 0:
		return
	var rest: Array[TrainVehicleDto] = vehicle_rows.rows.duplicate()
	rest.remove_at(index)
	_selected = rest[mini(index, rest.size() - 1)] if not rest.is_empty() else null
	vehicle_rows.remove(index)


func _select(train_veh: TrainVehicleDto) -> void:
	_selected = train_veh
	_update_buttons()


func _selected_index() -> int:
	return vehicle_rows.rows.find(_selected) if _selected != null else -1


func _redraw_train() -> void:
	var price: int = vehicle_rows.purchase_price()
	%OkButton.disabled = price < 0
	%OkButton.text = "Buy train · %s" % DecimalStringHelper.money(price) if price >= 0 else "Buy train"
	# An error was about the train as it was before this change.
	clear_status()
	for child: Node in %TrainVehicles.get_children():
		if child is TrainCompositionVehicle:
			%TrainVehicles.remove_child(child)
			child.queue_free()
	# One group: only one vehicle is selected, and a click on it doesn't deselect it.
	var group := ButtonGroup.new()
	for train_veh: TrainVehicleDto in vehicle_rows.rows:
		var vehicle := TrainCompositionVehicle.create(train_veh)
		vehicle.button_group = group
		%TrainVehicles.add_child(vehicle)
		if train_veh == _selected:
			vehicle.set_pressed_no_signal(true)
			_scroll_to(vehicle)
		vehicle.pressed.connect(_select.bind(train_veh))
	%EmptyNote.visible = vehicle_rows.rows.is_empty()
	_show_figures()
	_update_buttons()


## Empty for an empty train, but the line keeps its place, so nothing jumps when the first vehicle is added.
func _show_figures() -> void:
	var vehicles: Array[TrainVehicleDto] = vehicle_rows.purchase_rows()
	%Pulling.visible = not vehicles.is_empty()
	%Figures.text = ""
	if vehicles.is_empty():
		return
	var figures := TrainFigures.of(vehicles)
	%Figures.text = figures.summary()
	%Pulling.text = figures.pulling_text()
	%Pulling.theme_type_variation = STATUS_STYLES[figures.pulling_tone()]


func _update_buttons() -> void:
	var index: int = _selected_index()
	%MoveForward.disabled = index <= 0
	%MoveBack.disabled = index < 0 or index == vehicle_rows.rows.size() - 1
	%RemoveVehicle.disabled = index < 0


## A frame later, when the vehicles have their places.
func _scroll_to(vehicle: TrainCompositionVehicle) -> void:
	await get_tree().process_frame
	if is_instance_valid(vehicle) and vehicle.is_inside_tree():
		(%TrainScroll as ScrollContainer).ensure_control_visible(vehicle)


func submit() -> String:
	if not purchase.is_valid():
		return "Train purchasing is unavailable."
	var error: String = purchase.call(vehicle_rows)
	if error.is_empty():
		close_with(vehicle_rows)
	return error
