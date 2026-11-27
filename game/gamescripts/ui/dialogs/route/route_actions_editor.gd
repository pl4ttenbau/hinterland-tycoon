## Load and unload tab of the route dialog (buses and trams): what the vehicle does when it
## stops at the route point selected on the Route points tab. Each action loads
## or unloads a set of goods; passenger actions also name the destination
## interchanges whose passengers it moves. Actions run in this order at the
## stop. Edits go straight into the dialog's draft; nothing is transferred
## until the vehicle actually drives the plan.
class_name RouteActionsEditor extends VBoxContainer

## Rejected inputs, or "" once an action was added. The dialog shows these in
## the accent tone.
signal status_changed(message: String)

## The bus (RoadVehicle3D) or tram (Train3D) whose plan is edited.
var _vehicle: Node
var _stops: Dictionary
## The route point being edited, a point of the draft plan; null when none is
## selected. Only stop points can carry actions.
var _point: RoutePoint

## Actions at the current point, in execution order.
@onready var _actions: ItemList = %Actions
## Load or unload, for the next action to add.
@onready var _kind: OptionButton = %ActionKind
## Multi-select: every good the next action applies to (item metadata: good key).
@onready var _goods: ItemList = %Goods
## Summary of the destination interchanges chosen for the next passenger action. The choosing
## itself happens in a StationPickerDialog (search + checkboxes), opened by %ChooseTargets: a long
## station list did not fit into this tab.
@onready var _passenger_targets: Label = %PassengerTargets
## Interchange number -> label, every destination reachable through a known stop.
var _destinations: Dictionary[int, String] = {}
## Destination interchanges chosen for the next passenger action, in _destinations order.
var _chosen_targets: Array[int] = []
## Automatic passenger service at the current point (RoutePoint.serve_passengers).
@onready var _serve_passengers: CheckBox = %ServePassengers


func _ready() -> void:
	%AddAction.pressed.connect(_add_action)
	%RemoveAction.pressed.connect(_remove_action)
	%MoveUp.pressed.connect(_move_action.bind(-1))
	%MoveDown.pressed.connect(_move_action.bind(1))
	_serve_passengers.toggled.connect(_set_serve_passengers)
	%ChooseTargets.pressed.connect(_choose_targets)


## Fills the choices once per dialog: every good in the catalog, and every
## interchange reachable through a known stop. The vehicle is needed to check
## new actions against its cargo category.
func edit(vehicle: Node, stops: Dictionary) -> void:
	_vehicle = vehicle
	_stops = stops
	_goods.clear()
	for key: String in GameTypes.resource_types:
		var index: int = _goods.add_item(key.capitalize())
		_goods.set_item_metadata(index, StringName(key))
	_destinations.clear()
	var destinations: Dictionary[int, InterchangeData] = RouteAction.available_destinations(_stops)
	for id: int in destinations:
		_destinations[id] = InventoryPresentation.interchange_label(destinations[id])
	_chosen_targets.clear()
	_refresh_targets()


## Open the station picker on top of the route dialog; its result replaces the choice.
func _choose_targets() -> void:
	var picker := StationPickerDialog.create(_destinations, _chosen_targets, "Passenger destinations")
	picker.closed.connect(_on_targets_chosen)
	get_tree().root.add_child(picker)


## The picker's result: the chosen numbers, or null when it was cancelled.
func _on_targets_chosen(result: Variant) -> void:
	if result is Array:
		_chosen_targets.assign(result)
		_refresh_targets()


## "None chosen", or the chosen names (the label cuts long lists off after three lines).
func _refresh_targets() -> void:
	var names: PackedStringArray = []
	for id: int in _chosen_targets:
		names.append(_destinations.get(id, "Interchange %d" % id))
	_passenger_targets.text = "None chosen" if names.is_empty() else "%d: %s" % [names.size(), ", ".join(names)]


## Switches to another route point (null clears the tab). label is the point's
## readable name from the points editor.
func show_point(point: RoutePoint, label: String = "") -> void:
	_point = point
	%ActionContext.text = "Actions at " + label if _point != null else "Select a physical stop on the Route points tab."
	_serve_passengers.disabled = _point == null or _point.kind != RoutePoint.Kind.STOP
	_serve_passengers.set_pressed_no_signal(_point != null and _point.serve_passengers)
	_refresh_actions()


## Switches automatic passenger service at the current stop on or off. Switching on is refused
## right away (instead of only when the plan starts) for the same reasons RoutePlan.validate()
## refuses it on start: see RoutePoint.passenger_service_error().
func _set_serve_passengers(enabled: bool) -> void:
	if _point == null:
		return
	if enabled:
		var capacity: GoodsCapacity = RouteTransferService.capacity_of(_vehicle) if is_instance_valid(_vehicle) else null
		var error: String = _point.passenger_service_error(_stops, capacity)
		if not error.is_empty():
			_serve_passengers.set_pressed_no_signal(false)
			_reject_action(error)
			return
	_point.serve_passengers = enabled
	status_changed.emit("")


func _refresh_actions() -> void:
	_actions.clear()
	if _point != null:
		for action: RouteAction in _point.actions:
			_actions.add_item(action.describe())


## Builds an action from the current choices and appends it to the selected
## stop, after RouteAction.validate() accepts it (goods exist, fit the
## vehicle's capacity, passengers have a destination).
func _add_action() -> void:
	if not is_instance_valid(_vehicle):
		_reject_action("This vehicle is no longer available.")
		return
	if _point == null or _point.kind != RoutePoint.Kind.STOP:
		_reject_action("Select a physical stop before adding a transfer action.")
		return
	var action := RouteAction.new()
	action.kind = _kind.get_selected_id() as RouteAction.Kind
	for item: int in _goods.get_selected_items():
		action.goods.append(_goods.get_item_metadata(item))
	action.passenger_interchange_targets.assign(_chosen_targets)

	var error: String = action.validate(GameTypes.resource_types, _stops, RouteTransferService.capacity_of(_vehicle))
	if not error.is_empty():
		_reject_action(error)
		return
	_point.actions.append(action)
	_refresh_actions()
	_actions.select(_actions.item_count - 1)
	_actions.ensure_current_is_visible()
	status_changed.emit("")


func _reject_action(message: String) -> void:
	Loggie.warn("Could not add route action: %s" % message)
	status_changed.emit(message)


func _remove_action() -> void:
	var selected: PackedInt32Array = _actions.get_selected_items()
	if _point != null and not selected.is_empty():
		_point.actions.remove_at(selected[0])
		_refresh_actions()


## Moves the selected action one place up (-1) or down (+1), which changes the
## order it runs in at the stop.
func _move_action(direction: int) -> void:
	var selected: PackedInt32Array = _actions.get_selected_items()
	if _point == null or selected.is_empty():
		return
	var index: int = selected[0]
	var target: int = index + direction
	if target < 0 or target >= _point.actions.size():
		return
	var action: RouteAction = _point.actions.pop_at(index)
	_point.actions.insert(target, action)
	_refresh_actions()
	_actions.select(target)
