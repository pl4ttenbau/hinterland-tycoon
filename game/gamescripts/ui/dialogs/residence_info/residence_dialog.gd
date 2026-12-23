## Opened by clicking a house: what kind of house it is, its town, how many people live there, and the
## station they use with every stop of it in walking reach, nearest first.
##
## A house belongs to one station (interchange) only: the one with the nearest stop
## (StationResidencesConnector). Several stops of that station can be in reach, e.g. the platform and
## the bus stop in front of it. Without a station nobody in the house can travel; the dialog says so,
## as that is what the player can change by building a stop.
class_name ResidenceDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/residence_info/residence_dialog.tscn"

## The house shown. Set by create(), before _ready().
var residence: ResidenceBuildingData

@onready var _town: Label = %TownValue
@onready var _residents: Label = %ResidentsValue
@onready var _stops: ItemList = %ReachableStops
@onready var _station: Label = %StationName


## The dialog for `shown`, ready to add to the tree (BaseEntityClickHandler).
static func create(shown: ResidenceBuildingData) -> ResidenceDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as ResidenceDialog
	dialog.residence = shown
	return dialog


func _ready() -> void:
	if residence == null:
		close_all()
		return
	# Houses have no name of their own, so the headline is the kind of house ("Village House").
	title_text = residence.res_bld_type.name if residence.res_bld_type != null else "House"
	_town.text = town_name_of(residence)
	_residents.text = str(residence.population())
	_show_station()
	%CancelButton.grab_focus()


## The station's name and its stops in reach, or the note that there is none.
func _show_station() -> void:
	var station: InterchangeData = residence.connected_interchange
	_stops.clear()
	if station != null:
		_station.text = station.display_name()
		# Already sorted, nearest first (InterchangeData.reachable_stops()).
		for stop: AbstractStation in residence.reachable_stops:
			if stop != null:
				_stops.add_item(StationStopsList.describe(stop), StationStopsList.icon_of(stop), false)
	_station.visible = station != null
	_stops.visible = station != null
	%NoStation.visible = station == null


## The name of the town the house belongs to; "—" when the town is not on the map.
static func town_name_of(house: ResidenceBuildingData) -> String:
	for town: TownData in GlobalState.towns:
		if town != null and town.num == house.town_num:
			return town.town_name
	return "—"
