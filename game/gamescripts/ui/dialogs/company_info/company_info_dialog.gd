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
		CompanyData.format_cash(PassengerFares.BASE_FARE),
		CompanyData.format_cash(PassengerFares.FARE_PER_KM),
	]
	%Totals.visible = _company != null
	if _company != null:
		_company.changed.connect(_update_totals)
		_update_totals()


func _update_totals() -> void:
	%Cash.text = CompanyData.format_cash(_company.cash)
	%PassengerTotal.text = str(_company.passengers_delivered)
	%CargoTotal.text = String.num(_company.cargo_delivered, 2)
	%Income.text = CompanyData.format_cash(_company.transport_income)
	%Spending.text = CompanyData.format_cash(_company.spending)


## The line list opens on top; closing it returns to the company dialog.
func _show_lines() -> void:
	get_tree().root.add_child(LinesDialog.create())


func _show_vehicles() -> void:
	get_tree().root.add_child(VehiclesDialog.create())
