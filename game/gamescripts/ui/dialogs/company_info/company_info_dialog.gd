## The company's cash, deliveries, income and spending. Totals update live while
## the dialog is open, since deliveries keep happening.
##
## "Show lines" and "Show vehicles" open the LinesDialog and the VehiclesDialog on top. Opened with C
## (ActionHandler) or from the radial menu.
class_name CompanyInfoDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/company_info/company_info_dialog.tscn"

var _company: CompanyData


func _ready() -> void:
	%ShowLines.pressed.connect(_show_lines)
	%ShowVehicles.pressed.connect(_show_vehicles)
	%CancelButton.grab_focus()
	_company = CompanyData.current()
	%DeliveryRates.text = "%s per passenger at their destination plus %s per km travelled. Cargo is bought from its producer and sold where it is needed: the station window shows the prices." % [
		DecimalStringHelper.money(PassengerFares.BASE_FARE),
		DecimalStringHelper.money(PassengerFares.FARE_PER_KM),
	]
	%Totals.visible = _company != null
	if _company != null:
		_company.changed.connect(_update_totals)
		_update_totals()


func _update_totals() -> void:
	_show_money(%Cash, _company.cash)
	%PassengerTotal.text = str(_company.passengers_delivered)
	%CargoTotal.text = DecimalStringHelper.trimmed(_company.cargo_delivered, 2)
	_show_money(%Income, _company.transport_income)
	_show_money(%Spending, _company.spending)


## Big sums are shortened; the exact one shows when the mouse is over it.
func _show_money(label: Label, amount: float) -> void:
	label.text = DecimalStringHelper.money(amount)
	label.tooltip_text = DecimalStringHelper.money_exact(amount)
	# Labels ignore the mouse by default, and then show no tooltip.
	label.mouse_filter = Control.MOUSE_FILTER_STOP


## The line list opens on top; closing it returns to the company dialog.
func _show_lines() -> void:
	get_tree().root.add_child(LinesDialog.create())


func _show_vehicles() -> void:
	get_tree().root.add_child(VehiclesDialog.create())
