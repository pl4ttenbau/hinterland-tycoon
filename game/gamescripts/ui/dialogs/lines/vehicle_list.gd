## A table of every vehicle of the company: what it is, which line it runs on, what it has
## loaded and what it is doing.
## Shown by the VehiclesDialog, which scraps the selected vehicle (selected_vehicle()); later rows
## may offer to open a vehicle's route or to follow it.
##
## Lists LineAssignment.route_vehicles(): road vehicles and trains. Statuses change all the time, so
## this DataTable refreshes every REFRESH_SECONDS while it is shown.
class_name VehicleList extends DataTable

## Another vehicle was selected, or the selection was lost (null). Not emitted by the refresh,
## which keeps the same vehicle selected.
signal vehicle_selected(vehicle: Node)

enum Column { NAME, KIND, LINE, LOAD, STATUS }

const TITLES: Array[String] = ["Vehicle", "Kind", "Line", "Load", "Status"]
const REFRESH_SECONDS: float = 1.0

## The vehicles this table shows; by default every route vehicle. The Lines dialog passes a line's
## vehicles, the vehicle picker the ones that may join a line; tests pass their own.
var source: Callable = LineAssignment.route_vehicles
## What the table says when it has no rows.
@export var empty_text: String = "No vehicles yet. Buy one at a depot."
## Least height of the table in pixels: tall on its own, shorter as a panel under the line list.
@export var table_height: float = 300.0


func _ready() -> void:
	super()
	_table.custom_minimum_size.y = table_height
	_empty.text = empty_text


## The selected vehicle, or null.
func selected_vehicle() -> Node:
	return selected_entry()


## Select the row of `vehicle` (e.g. in a test); emits vehicle_selected like a click.
func select_vehicle(vehicle: Node) -> void:
	select_entry(vehicle)


func _titles() -> Array[String]:
	return TITLES


## The status takes the spare width; it is the longest text.
func _wide_column() -> int:
	return Column.STATUS


func _column_width(column: int) -> int:
	match column:
		Column.STATUS:
			return 220
		Column.LOAD:
			return 170
		Column.KIND:
			return 70
	return 120


## The load sorts by how much is on board, not by the name of the good.
func _sort_value(vehicle: Variant, column: int, text: String) -> Variant:
	if column == Column.LOAD:
		var inventory: GoodsInventory = vehicle.get_inventory()
		return inventory.used_capacity(true) + inventory.used_capacity(false) if inventory != null else 0.0
	return super(vehicle, column, text)


func _refresh_seconds() -> float:
	return REFRESH_SECONDS


func _entries() -> Array:
	return source.call()


func _cells(vehicle: Variant) -> PackedStringArray:
	return row(vehicle)


## A vehicle on a line shows the line's name in its colour.
func _decorate(item: TreeItem, vehicle: Variant) -> void:
	var line: TransitLine = LineAssignment.line_of(vehicle)
	if line != null:
		item.set_custom_color(Column.LINE, line.color)


## By id: a vehicle can be scrapped or leave the game between two redraws.
func _key_of(vehicle: Variant) -> Variant:
	return vehicle.get_instance_id()


func _entry_of(id: Variant) -> Variant:
	return instance_from_id(id) if is_instance_id_valid(id) else null


func _on_entry_selected(vehicle: Variant) -> void:
	vehicle_selected.emit(vehicle)


## The cells of `vehicle`'s row: "IFA H6B", "Bus", "Ring", "12 Passengers", "Driving to Knieper".
static func row(vehicle: Node) -> PackedStringArray:
	return PackedStringArray([StopEraser.vehicle_name(vehicle), kind(vehicle), line_label(vehicle),
		InventoryPresentationHelper.load_text(vehicle.get_inventory(), "–"), status(vehicle)])


## Bus or Truck by what a road vehicle carries; Tram or Train by the locomotive.
static func kind(vehicle: Node) -> String:
	if vehicle is RoadVehicle3D:
		var capacity: GoodsCapacity = RouteTransferService.capacity_of(vehicle)
		return "Bus" if capacity != null and capacity.goods_cat == GoodsType.ResourceCategory.PASSENGER else "Truck"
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
