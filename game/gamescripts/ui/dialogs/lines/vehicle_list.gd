## A table of every vehicle of the company: what it is, which line it runs on and what it is doing.
## Shown by the VehiclesDialog, which scraps the selected vehicle (selected_vehicle()); later rows
## may offer to open a vehicle's route or to follow it.
##
## Lists LineAssignment.route_vehicles(): road vehicles and trains. Statuses change all the time, so
## the table refreshes every REFRESH_SECONDS while it is shown. Rows are rebuilt as a whole; with a
## few dozen vehicles that is cheaper than tracking each row.
class_name VehicleList extends VBoxContainer

## Another vehicle was selected, or the selection was lost (null). Not emitted by the refresh,
## which keeps the same vehicle selected.
signal vehicle_selected(vehicle: Node)

enum Column { NAME, KIND, LINE, STATUS }

const TITLES: Array[String] = ["Vehicle", "Kind", "Line", "Status"]
const REFRESH_SECONDS: float = 1.0

## The vehicles this table shows; by default every route vehicle. The Lines dialog passes a line's
## vehicles, the vehicle picker the ones that may join a line; tests pass their own.
var source: Callable = LineAssignment.route_vehicles
## What the table says when it has no rows.
@export var empty_text: String = "No vehicles yet. Buy one at a depot."
## Least height of the table in pixels: tall on its own, shorter as a panel under the line list.
@export var table_height: float = 300.0
## Instance id of the selected vehicle (0: none). Rows are rebuilt every second, so the selection is
## remembered by vehicle, not by row.
var _selected_id: int = 0
## Rebuilding rows reselects the same vehicle; that is no new selection.
var _refreshing: bool = false

@onready var _table: Tree = %VehiclesTable
@onready var _empty: Label = %NoVehicles


func _ready() -> void:
	_table.columns = TITLES.size()
	_table.column_titles_visible = true
	_table.hide_root = true
	_table.select_mode = Tree.SELECT_ROW
	for column: int in range(TITLES.size()):
		_table.set_column_title(column, TITLES[column])
		_table.set_column_title_alignment(column, HORIZONTAL_ALIGNMENT_LEFT)
		# The status takes the spare width; it is the longest text.
		_table.set_column_expand(column, column == Column.STATUS)
		_table.set_column_custom_minimum_width(column, 220 if column == Column.STATUS else 120)
	_table.item_selected.connect(_on_item_selected)
	_table.custom_minimum_size.y = table_height
	_empty.text = empty_text
	var timer := Timer.new()
	timer.wait_time = REFRESH_SECONDS
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)
	refresh()


## The vehicle of the selected row, or null.
func selected_vehicle() -> Node:
	var item: TreeItem = _table.get_selected()
	if item == null:
		return null
	var vehicle: Object = instance_from_id(item.get_metadata(Column.NAME))
	return vehicle as Node if is_instance_valid(vehicle) else null


## Select the row of `vehicle` (e.g. in a test); emits vehicle_selected like a click.
func select_vehicle(vehicle: Node) -> void:
	for item: TreeItem in _table.get_root().get_children():
		if item.get_metadata(Column.NAME) == vehicle.get_instance_id():
			item.select(Column.NAME)
			_on_item_selected()
			return


## Redraw every row, keeping the selected vehicle selected.
func refresh() -> void:
	var selected_id: int = _selected_id
	var had_selection: bool = selected_id != 0
	_refreshing = true
	_table.clear()
	var root: TreeItem = _table.create_item()
	var vehicles: Array[Node] = source.call()
	for vehicle: Node in vehicles:
		var item: TreeItem = _table.create_item(root)
		var cells: PackedStringArray = row(vehicle)
		for column: int in range(cells.size()):
			item.set_text(column, cells[column])
		item.set_metadata(Column.NAME, vehicle.get_instance_id())
		# A vehicle on a line shows the line's name in its colour.
		var line: TransitLine = LineAssignment.line_of(vehicle)
		if line != null:
			item.set_custom_color(Column.LINE, line.color)
		if vehicle.get_instance_id() == selected_id:
			item.select(Column.NAME)
	_refreshing = false
	_empty.visible = vehicles.is_empty()
	_table.visible = not vehicles.is_empty()
	# The selected vehicle is gone (scrapped, or left the game): report the lost selection.
	if had_selection and _table.get_selected() == null:
		_selected_id = 0
		vehicle_selected.emit(null)


func _on_item_selected() -> void:
	if _refreshing:
		return
	var vehicle: Node = selected_vehicle()
	var id: int = vehicle.get_instance_id() if vehicle != null else 0
	if id != _selected_id:
		_selected_id = id
		vehicle_selected.emit(vehicle)


## The cells of `vehicle`'s row: "IFA H6B", "Bus", "Ring", "Driving to Knieper".
static func row(vehicle: Node) -> PackedStringArray:
	return PackedStringArray([StopEraser.vehicle_name(vehicle), kind(vehicle), line_label(vehicle), status(vehicle)])


## Bus or Truck by what a road vehicle carries; Tram or Train by the locomotive.
static func kind(vehicle: Node) -> String:
	if vehicle is RoadVehicle3D:
		var capacity: GoodsCapacity = RouteTransferService.capacity_of(vehicle)
		return "Bus" if capacity != null and capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER else "Truck"
	if vehicle is Train3D:
		return "Tram" if vehicle.locomotive is TramVehicle3D else "Train"
	return "Vehicle"


## The line's name, "Own route", or "–" for vehicles that can't drive routes (railway trains).
static func line_label(vehicle: Node) -> String:
	if LineAssignment.mode_of(vehicle).is_empty():
		return "–"
	var line: TransitLine = LineAssignment.line_of(vehicle)
	return line.display_name() if line != null else "Own route"


## What the vehicle is doing: driven by the player, or its route executor's status line.
static func status(vehicle: Node) -> String:
	if vehicle.get("player_driving") == true:
		return "Driven by you"
	if LineAssignment.mode_of(vehicle).is_empty():
		return "Manual driving only"
	var execution: AbstractRoutePlanExecutor = vehicle.get("plan_execution")
	return execution.status if execution != null else ""
