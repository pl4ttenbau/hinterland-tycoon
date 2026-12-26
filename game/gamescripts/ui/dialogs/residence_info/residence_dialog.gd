## Opened by clicking a house: what kind of house it is, its town, how many people live there, and the
## station they use with every stop of it in walking reach, nearest first. Also the store and the restaurant they
## go to (ShopFinder), or that there is none nearby.
##
## A house belongs to one station (interchange) only: the one with the nearest stop
## (StationResidencesConnector). Several stops of that station can be in reach, e.g. the platform and
## the bus stop in front of it. Without a station nobody in the house can travel; the dialog says so,
## as that is what the player can change by building a stop.
##
## A double-click or Enter on a stop opens the station's StationInfoDialog on top, at that stop. "Show
## station…" does the same for the selected stop, or the nearest one when none is selected. Closing it
## returns here.
class_name ResidenceDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/residence_info/residence_dialog.tscn"

## The house shown. Set by create(), before _ready().
var residence: ResidenceBuildingData
## Where the house stands, which its data doesn't know. Vector3.INF when unknown: then no shop is found.
var place: Vector3 = Vector3.INF

@onready var _town: Label = %TownValue
@onready var _residents: Label = %ResidentsValue
@onready var _stops: ItemList = %ReachableStops
@onready var _station: Label = %StationName
@onready var _show_station_button: Button = %ShowStation


## The dialog for `shown`, standing at `at`, ready to open (Residence3D.on_click()).
static func create(shown: ResidenceBuildingData, at: Vector3 = Vector3.INF) -> ResidenceDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as ResidenceDialog
	dialog.residence = shown
	dialog.place = at
	return dialog


func _ready() -> void:
	if residence == null:
		close_all()
		return
	# Houses have no name of their own, so the headline is the kind of house ("Village House").
	title_text = residence.res_bld_type.name if residence.res_bld_type != null else "House"
	_town.text = town_name_of(residence)
	_residents.text = str(residence.population())
	%StoreValue.text = shop_text(EnumShopKind.STORE)
	%RestaurantValue.text = shop_text(EnumShopKind.RESTAURANT)
	_stops.item_activated.connect(func(index: int) -> void: open_station(_stops.get_item_metadata(index)))
	_show_station_button.pressed.connect(func() -> void: open_station(chosen_stop()))
	refresh_station()
	%CancelButton.grab_focus()


## The shop of this kind the residents go to, with the distance: "Wernigerode Konsum, 120 m".
func shop_text(kind: StringName) -> String:
	var shop: IndustryData = ShopFinder.nearest(place, kind, GlobalState.industries)
	if shop == null:
		return "None nearby"
	return "%s, %d m" % [shop.ind_name, roundi(ShopFinder.metres_between(place, shop.pos))]


## The stop "Show station…" opens: the selected one, else the nearest; null without a station in reach.
func chosen_stop() -> AbstractStation:
	if _stops.item_count == 0:
		return null
	var selected: PackedInt32Array = _stops.get_selected_items()
	return _stops.get_item_metadata(selected[0] if not selected.is_empty() else 0)


## Open the station dialog at `stop`, on top of this one; returns it (null without a stop).
func open_station(stop: AbstractStation) -> StationInfoDialog:
	if stop == null:
		return null
	var dialog := StationInfoDialog.create(stop)
	# The player can remove a stop there, which hands the houses out again (StopEraser): this house may
	# have lost the stop, or use another station now.
	dialog.closed.connect(func(_result: Variant) -> void: refresh_station())
	get_tree().root.add_child(dialog)
	return dialog


## The station's name and its stops in reach, or the note that there is none.
func refresh_station() -> void:
	var station: InterchangeData = residence.connected_interchange
	_stops.clear()
	if station != null:
		_station.text = station.display_name()
		# Already sorted, nearest first (InterchangeData.reachable_stops()).
		for stop: AbstractStation in residence.reachable_stops:
			if stop != null:
				var row: int = _stops.add_item(StationStopsList.describe(stop), StationStopsList.icon_of(stop))
				_stops.set_item_metadata(row, stop)
	_station.visible = station != null
	_stops.visible = station != null
	%NoStation.visible = station == null
	_show_station_button.disabled = _stops.item_count == 0


## The name of the town the house belongs to; "—" when the town is not on the map.
static func town_name_of(house: ResidenceBuildingData) -> String:
	for town: TownData in GlobalState.towns:
		if town != null and town.num == house.town_num:
			return town.town_name
	return "—"
