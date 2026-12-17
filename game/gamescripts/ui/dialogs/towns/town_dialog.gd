## One town on its own screen (lines plan 7d-2), opened from the town list (TownsDialog) on top of it;
## closing it returns to the list.
##
## Headed with the town's name (7d-2a). Below, its stations with the kinds of stops and the passengers
## waiting at each (TownStationList, 7d-2b), redrawn every few seconds like the town list. Next: the
## town's figures: population, picked up, gave up, satisfaction (7d-2c).
class_name TownDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/towns/town_dialog.tscn"

## The town shown. Set by create(), before _ready().
var town: TownData

@onready var _stations: TownStationList = %Stations


static func create(shown: TownData) -> TownDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as TownDialog
	dialog.town = shown
	return dialog


func _ready() -> void:
	# The headline is the town's name: the screen is about this one town.
	title_text = town.town_name if town != null else "Town"
	# The station list drew itself empty in its own _ready(), before the town was known.
	_stations.town = town
	_stations.refresh()
	%CancelButton.grab_focus()
