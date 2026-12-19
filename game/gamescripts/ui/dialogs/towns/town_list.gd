## A table of every town: its name, how many stations it has and how many passengers wait at them
## (lines plan 7d-1a). The TownsDialog (7d-1b) shows it; activating a row opens the town screen (7d-2a).
##
## Unlike the LineList, this table redraws itself every REFRESH_SECONDS while it is shown. Waiting
## passengers change all the time (new ones spawn, vehicles pick them up, others give up), and watching
## the numbers move tells the player where service is missing. Nothing signals those changes in one
## place, so a timer is simpler than following every stock.
##
## Stations are interchanges, not stops (see TownStationsFinder). Towns are sorted by name.
class_name TownList extends VBoxContainer

## Another town was selected, or the selection was lost (null). Not emitted by a redraw that keeps
## the same town selected.
signal town_selected(town: TownData)
## A row was double-clicked or confirmed with Enter: the player wants to see that town (7d-2a).
signal town_activated(town: TownData)

enum Column { NAME, STATIONS, WAITING }

const TITLES: Array[String] = ["Town", "Stations", "Waiting"]
## How often the table redraws while shown, in real seconds. Short enough to watch passengers come and
## go, long enough that a row can still be clicked without it jumping under the cursor.
const REFRESH_SECONDS: float = 3.0

## The towns to show (GlobalState.towns unless a test gives others).
var towns: Array[TownData] = []
## Where to look for their stations (every interchange of the session unless a test gives others).
var interchanges: Array[InterchangeData] = []
## Set before _ready() to show `towns` and `interchanges` as given, even when empty.
var use_given: bool = false
## The selected town (null: none), kept across redraws.
var _selected: TownData = null
## A redraw reselects the same town; that is no new selection.
var _refreshing: bool = false

@onready var _table: Tree = %TownsTable
@onready var _empty: Label = %NoTowns
@onready var _timer: Timer = %RefreshTimer


func _ready() -> void:
	_table.columns = TITLES.size()
	_table.column_titles_visible = true
	_table.hide_root = true
	_table.select_mode = Tree.SELECT_ROW
	for column: int in range(TITLES.size()):
		_table.set_column_title(column, TITLES[column])
		_table.set_column_title_alignment(column, HORIZONTAL_ALIGNMENT_LEFT)
		# The name takes the spare width; the numbers stay narrow.
		_table.set_column_expand(column, column == Column.NAME)
		_table.set_column_custom_minimum_width(column, 200 if column == Column.NAME else 90)
	if not use_given:
		towns = GlobalState.towns
		interchanges = TownStationsFinder.all_interchanges()
	_table.item_selected.connect(_on_item_selected)
	_table.item_activated.connect(_on_item_activated)
	_timer.wait_time = REFRESH_SECONDS
	_timer.timeout.connect(refresh)
	# Count only while the table can be seen: a hidden list (closed dialog) has nothing to show.
	# Also draws the table now if the list starts out shown.
	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()


## The selected town, or null.
func selected_town() -> TownData:
	return _selected


## Select the row of `town` (e.g. in a test); emits town_selected like a click.
func select_town(town: TownData) -> void:
	for item: TreeItem in _table.get_root().get_children():
		if item.get_metadata(Column.NAME) == town:
			item.select(Column.NAME)
			_on_item_selected()
			return


func _on_item_selected() -> void:
	if _refreshing:
		return
	var item: TreeItem = _table.get_selected()
	var town: TownData = item.get_metadata(Column.NAME) if item != null else null
	if town != _selected:
		_selected = town
		town_selected.emit(town)


func _on_item_activated() -> void:
	var item: TreeItem = _table.get_selected()
	if item != null:
		town_activated.emit(item.get_metadata(Column.NAME))


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		# Catch up at once: the numbers may be minutes old after the list was hidden.
		refresh()
		_timer.start()
	else:
		_timer.stop()


## Redraw every row with the current numbers, keeping the selected town selected.
func refresh() -> void:
	var had_selection: bool = _selected != null
	_refreshing = true
	_table.clear()
	var root: TreeItem = _table.create_item()
	var shown: Array[TownData] = sorted(towns)
	for town: TownData in shown:
		var item: TreeItem = _table.create_item(root)
		var cells: PackedStringArray = row(town, interchanges)
		for column: int in range(cells.size()):
			item.set_text(column, cells[column])
		item.set_metadata(Column.NAME, town)
		if town == _selected:
			item.select(Column.NAME)
	_refreshing = false
	_empty.visible = shown.is_empty()
	_table.visible = not shown.is_empty()
	# The selected town is gone (map changed): report the lost selection.
	if had_selection and _table.get_selected() == null:
		_selected = null
		town_selected.emit(null)


## `towns` without empty entries, sorted by name the way people read them ("Town 2" before "Town 10").
static func sorted(towns: Array[TownData]) -> Array[TownData]:
	var result: Array[TownData] = []
	result.assign(towns.filter(func(town: TownData) -> bool: return town != null))
	result.sort_custom(func(a: TownData, b: TownData) -> bool:
		return a.town_name.naturalnocasecmp_to(b.town_name) < 0)
	return result


## The cells of `town`'s row: "Jushno-Sachalinsk", "3", "41".
static func row(town: TownData, interchanges: Array[InterchangeData]) -> PackedStringArray:
	return PackedStringArray([
		town.town_name,
		str(TownStationsFinder.of(town, interchanges).size()),
		str(TownStationsFinder.waiting_in(town, interchanges)),
	])
