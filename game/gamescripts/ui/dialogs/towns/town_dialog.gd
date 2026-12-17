## One town on its own screen (lines plan 7d-2), opened from the town list (TownsDialog) on top of it;
## closing it returns to the list.
##
## Headed with the town's name (7d-2a). First its figures: population, passengers picked up and given
## up, satisfaction (TownFigures, 7d-2c). Below, its stations with the kinds of stops and the passengers
## waiting at each (TownStationList, 7d-2b). Both redraw every few seconds on the station list's tick.
class_name TownDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/towns/town_dialog.tscn"

## The town shown. Set by create(), before _ready().
var town: TownData

@onready var _figures: TownFigures = %Figures
@onready var _stations: TownStationList = %Stations


static func create(shown: TownData) -> TownDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as TownDialog
	dialog.town = shown
	return dialog


func _ready() -> void:
	# The headline is the town's name: the screen is about this one town.
	title_text = town.town_name if town != null else "Town"
	# Both drew themselves empty in their own _ready(), before the town was known. The station list's
	# refresh also refreshes the figures, now and on every tick.
	_figures.town = town
	_stations.town = town
	_stations.refreshed.connect(_figures.refresh)
	_stations.refresh()
	%CancelButton.grab_focus()
