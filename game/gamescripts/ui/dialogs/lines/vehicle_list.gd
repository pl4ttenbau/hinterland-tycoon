## A table of every vehicle of the company: what it is, which line it runs on and what it is doing.
## Shown by the VehiclesDialog. Read-only for now (ledger plan); later rows may offer to open a
## vehicle's route or to follow it.
##
## Lists LineAssignment.route_vehicles(): road vehicles and trains. Statuses change all the time, so
## the table refreshes every REFRESH_SECONDS while it is shown. Rows are rebuilt as a whole; with a
## few dozen vehicles that is cheaper than tracking each row.
class_name VehicleList extends VBoxContainer

enum Column { NAME, KIND, LINE, STATUS }

const TITLES: Array[String] = ["Vehicle", "Kind", "Line", "Status"]
const REFRESH_SECONDS: float = 1.0

## The vehicles this table shows; by default every route vehicle. Tests pass their own.
var source: Callable = LineAssignment.route_vehicles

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
	var timer := Timer.new()
	timer.wait_time = REFRESH_SECONDS
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)
	refresh()


## Redraw every row, keeping the selected vehicle selected.
func refresh() -> void:
	var selected: TreeItem = _table.get_selected()
	var selected_id: int = selected.get_metadata(Column.NAME) if selected != null else 0
	_table.clear()
	var root: TreeItem = _table.create_item()
	var vehicles: Array[Node] = source.call()
	for vehicle: Node in vehicles:
		var item: TreeItem = _table.create_item(root)
		var cells: PackedStringArray = row(vehicle)
		for column: int in range(cells.size()):
			item.set_text(column, cells[column])
		item.set_metadata(Column.NAME, vehicle.get_instance_id())
		if vehicle.get_instance_id() == selected_id:
			item.select(Column.NAME)
	_empty.visible = vehicles.is_empty()
	_table.visible = not vehicles.is_empty()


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
