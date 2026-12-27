## One town on its own screen (lines plan 7d-2), opened from the town list (TownsTab) on top of it;
## closing it returns to the list.
##
## Headed with the town's name (7d-2a). First its figures: population, passengers picked up and given
## up, supply with goods, happiness (TownFigures, 7d-2c), next to them its money (TownBudgetTable), and the supply good by good. Below, its stations with the kinds of stops and the passengers
## waiting at each (TownStationList, 7d-2b). Both redraw every few seconds on the station list's tick.
## A double-click or Enter on a station opens its StationInfoDialog on top; closing it returns here.
##
## "Unserved trips…" closes this window and shows the WorldDialog's Passengers tab, filtered to this town.
class_name TownDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/towns/town_dialog.tscn"

## The town shown. Set by create(), before _ready().
var town: TownData

@onready var _figures: TownFigures = %Figures
@onready var _budget: TownBudgetTable = %Budget
@onready var _stations: TownStationList = %Stations


static func create(shown: TownData) -> TownDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as TownDialog
	dialog.town = shown
	return dialog


func _ready() -> void:
	# The headline is the town's name: the screen is about this one town.
	title_text = town.town_name if town != null else "Town"
	# They drew themselves empty in their own _ready(), before the town was known. The station list's
	# refresh also refreshes the figures and the money, now and on every tick.
	_figures.town = town
	_budget.town = town
	_stations.town = town
	_stations.refreshed.connect(_refresh_figures)
	_stations.station_activated.connect(show_station)
	_stations.refresh()
	%UnservedTrips.disabled = town == null
	%UnservedTrips.pressed.connect(show_unserved_trips)
	%CancelButton.grab_focus()


func _refresh_figures() -> void:
	_figures.refresh()
	_budget.refresh()
	%SupplyByGood.text = TownFigures.supply_text(town)
	%SupplyByGood.visible = not %SupplyByGood.text.is_empty()


func show_unserved_trips() -> void:
	close_all()
	WorldDialog.show_unserved_trips(town)


## Open `station`'s dialog on top of the town screen, at its first stop; returns it (null without a
## station or without stops: the dialog is about one stop and the station around it).
func show_station(station: InterchangeData) -> StationInfoDialog:
	if station == null:
		return null
	for stop: AbstractStation in station.stops:
		if stop != null:
			var dialog := StationInfoDialog.create(stop)
			get_tree().root.add_child(dialog)
			return dialog
	return null
