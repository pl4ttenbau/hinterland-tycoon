## Every vehicle of the company in one list (VehicleList). Opened with V, or with "Show vehicles" in
## the Company tab of the WorldDialog, on top of it. Below the list: what the selected vehicle earned and carried
## (VehicleDetails).
##
## "Scrap vehicle" scraps the selected vehicle (VehicleScrapper) with a confirming second press, like
## "Remove this stop" in the station dialog: the first press says what is lost and asks again.
class_name VehiclesDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/vehicles_dialog.tscn"
const SCRAP_TEXT := "Scrap vehicle"
const CONFIRM_TEXT := "Confirm scrapping"

## The vehicle the first press of "Scrap vehicle" asked about; the next press scraps it. 0: none.
var _confirming_id: int = 0

@onready var _list: VehicleList = %VehicleList
@onready var _details: VehicleDetails = %VehicleDetails
@onready var _scrap: Button = %ScrapVehicle


static func create() -> VehiclesDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as VehiclesDialog


func _ready() -> void:
	_list.vehicle_selected.connect(_on_vehicle_selected)
	_list.refreshed.connect(func() -> void: _details.show_vehicle(_list.selected_vehicle()))
	_scrap.pressed.connect(_on_scrap_pressed)
	_on_vehicle_selected(null)
	%CancelButton.grab_focus()


## A new selection (or none) cancels a pending confirmation.
func _on_vehicle_selected(vehicle: Node) -> void:
	_confirming_id = 0
	_scrap.text = SCRAP_TEXT
	_scrap.disabled = vehicle == null
	_details.show_vehicle(vehicle)
	clear_status()


## First press: say what goes and ask again. Second press: scrap.
func _on_scrap_pressed() -> void:
	var vehicle: Node = _list.selected_vehicle()
	var error: String = VehicleScrapper.scrap_error(vehicle)
	if not error.is_empty():
		show_status(error, StatusTone.ERROR)
		return
	var label: String = StopEraser.vehicle_name(vehicle)
	if _confirming_id != vehicle.get_instance_id():
		_confirming_id = vehicle.get_instance_id()
		_scrap.text = CONFIRM_TEXT
		show_status("Scrap %s? No money back; cargo and passengers on board are lost." % label, StatusTone.ACCENT)
		return
	error = VehicleScrapper.scrap(vehicle)
	if not error.is_empty():
		show_status(error, StatusTone.ERROR)
		return
	_list.refresh()
	show_status("%s was scrapped." % label)
