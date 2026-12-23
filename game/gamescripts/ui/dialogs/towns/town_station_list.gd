## The stations of one town in a table (lines plan 7d-2b): name, the kinds of stops there and how many
## passengers wait. Shown on the town screen (TownDialog).
##
## Like the TownList it redraws itself every REFRESH_SECONDS while shown: the waiting numbers are what
## the player watches here, to see which station gets too little service. A double-click or Enter on a
## row opens that station (station_activated; TownDialog opens the StationInfoDialog). The selected row
## stays selected across redraws.
##
## Stations are interchanges (TownStationsFinder): a bus stop with a shelter on each side of the
## street is one station. The name is the interchange's own, without the town: the screen is about
## that town already, so "HBF" says enough. Sorted by name, so rows don't swap places while the
## numbers change.
class_name TownStationList extends VBoxContainer

## Every redraw, after the rows are drawn: the town screen refreshes its figures on the same tick.
signal refreshed
## A row was double-clicked or confirmed with Enter.
signal station_activated(station: InterchangeData)

enum Column { NAME, STOPS, WAITING }

const TITLES: Array[String] = ["Station", "Stops", "Waiting"]
## How often the table redraws while shown, in real seconds; the same pace as the town list.
const REFRESH_SECONDS: float = TownList.REFRESH_SECONDS
## Which kinds of stops come first in the Stops column, whatever order they were built in.
const KIND_ORDER: Array[StringName] = [EnumInfrDomain.RAIL, EnumInfrDomain.TRAM, EnumInfrDomain.ROAD]

## The town whose stations are shown (null: none). Call refresh() after setting it.
var town: TownData = null
## Where to look for its stations (every interchange of the session unless a test gives others).
var interchanges: Array[InterchangeData] = []
## Set to use `interchanges` as given, even when empty.
var use_given: bool = false
## The selected station (null: none), reselected after each redraw.
var _selected: InterchangeData = null

@onready var _table: Tree = %StationsTable
@onready var _empty: Label = %NoStations
@onready var _timer: Timer = %RefreshTimer


func _ready() -> void:
	_table.columns = TITLES.size()
	_table.column_titles_visible = true
	_table.hide_root = true
	_table.select_mode = Tree.SELECT_ROW
	for column: int in range(TITLES.size()):
		_table.set_column_title(column, TITLES[column])
		_table.set_column_title_alignment(column, HORIZONTAL_ALIGNMENT_LEFT)
		_table.set_column_expand(column, column == Column.NAME)
		_table.set_column_custom_minimum_width(column, 180 if column == Column.NAME else 90)
	_table.item_selected.connect(_on_item_selected)
	_table.item_activated.connect(_on_item_activated)
	_timer.wait_time = REFRESH_SECONDS
	_timer.timeout.connect(refresh)
	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()


func _on_item_selected() -> void:
	var item: TreeItem = _table.get_selected()
	_selected = item.get_metadata(Column.NAME) if item != null else null


func _on_item_activated() -> void:
	var item: TreeItem = _table.get_selected()
	if item != null:
		station_activated.emit(item.get_metadata(Column.NAME))


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		refresh()
		_timer.start()
	else:
		_timer.stop()


## Redraw every row with the current numbers.
func refresh() -> void:
	_table.clear()
	var root: TreeItem = _table.create_item()
	var stations: Array[InterchangeData] = sorted(TownStationsFinder.of(town, _interchanges()))
	for station: InterchangeData in stations:
		var item: TreeItem = _table.create_item(root)
		var cells: PackedStringArray = row(station)
		for column: int in range(cells.size()):
			item.set_text(column, cells[column])
		item.set_metadata(Column.NAME, station)
		if station == _selected:
			item.select(Column.NAME)
	_empty.visible = stations.is_empty()
	_table.visible = not stations.is_empty()
	refreshed.emit()


func _interchanges() -> Array[InterchangeData]:
	return interchanges if use_given else TownStationsFinder.all_interchanges()


## The cells of `station`'s row: "HBF", "Rail, Road", "12".
static func row(station: InterchangeData) -> PackedStringArray:
	return PackedStringArray([name_of(station), stop_kinds(station), str(TownStationsFinder.waiting(station))])


## The station's own name, without its town; "Station" when it has none.
static func name_of(station: InterchangeData) -> String:
	return StationNames.full("", station.interchange_name)


## The kinds of stops at `station`, each once, rail first: "Rail, Road". "—" without stops.
static func stop_kinds(station: InterchangeData) -> String:
	var found: Array[StringName] = []
	for stop: AbstractStation in station.stops:
		if stop != null and not found.has(stop.domain()):
			found.append(stop.domain())
	var titles: PackedStringArray = []
	for kind: StringName in KIND_ORDER:
		if found.has(kind):
			titles.append(EnumInfrDomain.title(kind))
	return ", ".join(titles) if not titles.is_empty() else "—"


## `stations` sorted by name the way people read them ("Halt 2" before "Halt 10").
static func sorted(stations: Array[InterchangeData]) -> Array[InterchangeData]:
	var result: Array[InterchangeData] = stations.duplicate()
	result.sort_custom(func(a: InterchangeData, b: InterchangeData) -> bool:
		return name_of(a).naturalnocasecmp_to(name_of(b)) < 0)
	return result
