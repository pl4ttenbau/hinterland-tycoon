## A table of every vehicle of the company: what it is and what it is doing, which line it runs on and what it has
## loaded. Two lines a row, so the long texts don't make the table wide.
## Shown by the VehiclesDialog, which scraps the selected vehicle (selected_vehicle()); later rows
## may offer to open a vehicle's route or to follow it.
##
## Lists LineAssignment.route_vehicles(): road vehicles and trains. Statuses change all the time, so
## this DataTable refreshes every REFRESH_SECONDS while it is shown.
class_name VehicleList extends DataTable

## Another vehicle was selected, or the selection was lost (null). Not emitted by the refresh,
## which keeps the same vehicle selected.
signal vehicle_selected(vehicle: Node)

enum Column { NAME, LINE, LOAD }

const TITLES: Array[String] = ["Vehicle", "Line", "Load"]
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


## The name takes the spare width; the status below it is the longest text.
func _wide_column() -> int:
	return Column.NAME


func _column_width(column: int) -> int:
	match column:
		Column.NAME:
			return 280
		Column.LOAD:
			return 180
	return 140


func _cuts_off(_column: int) -> bool:
	return true


## The load sorts by how much is on board, not by the name of the good.
func _sort_value(vehicle: Variant, column: int, text: String) -> Variant:
	if column == Column.LOAD:
		return on_board(vehicle.get_inventory())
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


## The cells of `vehicle`'s row: "IFA H6B" above "Bus · Driving to Knieper", "Ring", "12 / 40" above "12 Passengers".
static func row(vehicle: Node) -> PackedStringArray:
	return PackedStringArray([two_lines(StopEraser.vehicle_name(vehicle), activity(vehicle)), line_label(vehicle),
		load_label(vehicle.get_inventory())])


## "Bus · Driving to Knieper", or only "Bus" when there is nothing to say about what it does.
static func activity(vehicle: Node) -> String:
	var doing: String = status(vehicle)
	return "%s · %s" % [kind(vehicle), doing] if not doing.is_empty() else kind(vehicle)


## How full it is, above what that is: "12 / 40" and "12 Passengers". Empty: "0 / 40". "–" if it can't carry anything.
static func load_label(inventory: GoodsInventory) -> String:
	if inventory == null or inventory.capacity() <= 0.0:
		return "–"
	var amounts: String = "%s / %s" % [InventoryPresentationHelper.quantity(on_board(inventory)),
		InventoryPresentationHelper.quantity(inventory.capacity())]
	return two_lines(amounts, InventoryPresentationHelper.load_text(inventory, ""))


## Passengers and cargo together.
static func on_board(inventory: GoodsInventory) -> float:
	return inventory.used_capacity(true) + inventory.used_capacity(false) if inventory != null else 0.0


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
