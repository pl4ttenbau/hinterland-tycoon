## Every town of the map in one list (TownList: name, stations, waiting passengers), redrawn every few
## seconds while open so the player can watch passengers gather and leave. Opened with T (lines plan
## 7d-1b).
##
## Only shows for now. Selecting a town will open the town screen (7d-2a).
class_name TownsDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/towns/towns_dialog.tscn"


static func create() -> TownsDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as TownsDialog


func _ready() -> void:
	%CancelButton.grab_focus()
