## The Passengers tab of the WorldDialog: the trips that failed in the last days (UnservedTripList), with a choice of
## one town to see only those from or to it. A click on a town's name opens its TownDialog on top; closing it
## returns here.
class_name PassengersTab extends VBoxContainer

@onready var _header: SectionHeader = %TripsHeader
@onready var _filter: OptionButton = %TownFilter
@onready var _list: UnservedTripList = %UnservedTripList


func _ready() -> void:
	_header.title = "Unserved trips of the last %d days" % UnservedTrips.KEEP_DAYS
	_fill_filter()
	_filter.item_selected.connect(func(index: int) -> void: _list.town = _filter.get_item_metadata(index))
	_list.town_opened.connect(open_town)


## Show only the trips from or to `town` (null: all), as if the player had chosen it in the filter.
func filter_by(town: TownData) -> void:
	for index: int in range(_filter.item_count):
		if _filter.get_item_metadata(index) == town:
			_filter.select(index)
			_list.town = town
			return


## Open `town`'s screen on top of the dialog.
func open_town(town: TownData) -> TownDialog:
	var dialog := TownDialog.create(town)
	get_tree().root.add_child(dialog)
	return dialog


## "All towns" (no metadata, so null), then every town by name.
func _fill_filter() -> void:
	_filter.clear()
	_filter.add_item("All towns")
	for town: TownData in TownList.sorted(GlobalState.towns):
		_filter.add_item(town.town_name)
		_filter.set_item_metadata(_filter.item_count - 1, town)
	_filter.select(0)
