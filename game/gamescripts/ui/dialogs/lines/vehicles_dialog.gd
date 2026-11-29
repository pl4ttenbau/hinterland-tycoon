## Every vehicle of the company in one list (VehicleList). Opened with V, or with "Show vehicles" in
## the company dialog, on top of it. Read-only for now (ledger plan).
class_name VehiclesDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/vehicles_dialog.tscn"


static func create() -> VehiclesDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as VehiclesDialog


func _ready() -> void:
	%CancelButton.grab_focus()
