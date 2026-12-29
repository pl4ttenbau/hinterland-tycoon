## What the selected vehicle earned and carried, below the table of the VehiclesDialog: the last 7 days beside the total
## (TransportAccount). Rows that say nothing about this vehicle are left out, such as passengers for a truck.
##
## Low numbers are no warning: a feeder bus earns little, but its passengers go on by train. So the passengers row says how
## many changed, and nothing is coloured (user 2026-12-29).
class_name VehicleDetails extends VBoxContainer

const NOTHING_SELECTED: String = "Select a vehicle to see what it earned and carried."

@onready var _title: Label = %VehicleTitle
@onready var _rows: GridContainer = %VehicleRows


## Show `vehicle` (null: none). Called again whenever the table redraws, so the numbers stay up to date.
func show_vehicle(vehicle: Node) -> void:
	var account: TransportAccount = vehicle.get(&"account") as TransportAccount if is_instance_valid(vehicle) else null
	_rows.visible = account != null
	if account == null:
		_title.text = NOTHING_SELECTED
		return
	_title.text = StopEraser.vehicle_name(vehicle)
	var week: TransportSums = account.week(GoodsWaiting.now_minutes())
	var total: TransportSums = account.total
	_show_money(%IncomeWeek, week.income)
	_show_money(%IncomeTotal, total.income)
	_show_money(%CostWeek, week.cost)
	_show_money(%CostTotal, total.cost)
	_show_money(%ProfitWeek, week.profit())
	_show_money(%ProfitTotal, total.profit())
	%PassengersWeek.text = passengers_text(week)
	%PassengersTotal.text = passengers_text(total)
	%CargoWeek.text = InventoryPresentationHelper.quantity(week.cargo)
	%CargoTotal.text = InventoryPresentationHelper.quantity(total.cargo)
	# Without bought cargo the profit is what was earned: no need to say it twice.
	_show_row([%CostLabel, %CostWeek, %CostTotal], total.cost > 0.0)
	_show_row([%ProfitLabel, %ProfitWeek, %ProfitTotal], total.cost > 0.0)
	var for_people: bool = takes_passengers(vehicle)
	_show_row([%PassengersLabel, %PassengersWeek, %PassengersTotal], for_people or total.passengers() > 0)
	_show_row([%CargoLabel, %CargoWeek, %CargoTotal], not for_people or total.cargo > 0.0)


## "212 (180 changed)", or "212" if all of them arrived with this vehicle.
static func passengers_text(sums: TransportSums) -> String:
	var all: String = DecimalStringHelper.fixed(sums.passengers(), 0)
	if sums.passengers_changed == 0:
		return all
	return "%s (%s changed)" % [all, DecimalStringHelper.fixed(sums.passengers_changed, 0)]


static func takes_passengers(vehicle: Node) -> bool:
	var component: InventoryContainer = InventoryContainer.find_on(vehicle)
	return component != null and component.accepts(&"passenger")


## Big sums are shortened; the exact one shows when the mouse is over it.
func _show_money(label: Label, amount: float) -> void:
	label.text = DecimalStringHelper.money(amount)
	label.tooltip_text = DecimalStringHelper.money_exact(amount)


## A GridContainer closes the gap when all cells of a row are hidden.
func _show_row(cells: Array, shown: bool) -> void:
	for cell: Label in cells:
		cell.visible = shown
