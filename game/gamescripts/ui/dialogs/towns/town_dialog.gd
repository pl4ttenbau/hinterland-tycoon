## One town on its own screen (lines plan 7d-2), opened from the town list (TownsDialog) on top of it;
## closing it returns to the list.
##
## 7d-2a: only the frame, headed with the town's name. Next: its stations with the passengers waiting
## at each (7d-2b), then its figures: population, picked up, gave up, satisfaction (7d-2c).
##
## Shows the town as it is when opened; the town list underneath keeps refreshing on its own.
class_name TownDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/towns/town_dialog.tscn"

## The town shown. Set by create(), before _ready().
var town: TownData


static func create(shown: TownData) -> TownDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as TownDialog
	dialog.town = shown
	return dialog


func _ready() -> void:
	# The headline is the town's name: the screen is about this one town.
	title_text = town.town_name if town != null else "Town"
	%CancelButton.grab_focus()
