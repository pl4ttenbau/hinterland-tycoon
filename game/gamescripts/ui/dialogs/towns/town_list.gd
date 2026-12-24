## A table of every town: its name, how many stations it has and how many passengers wait at them
## (lines plan 7d-1a). The TownsTab of the WorldDialog shows it; activating a row opens the town screen (7d-2a).
##
## Unlike the LineList, this DataTable redraws itself every REFRESH_SECONDS while it is shown. Waiting
## passengers change all the time (new ones spawn, vehicles pick them up, others give up), and watching
## the numbers move tells the player where service is missing. Nothing signals those changes in one
## place, so a timer is simpler than following every stock.
##
## Stations are interchanges, not stops (see TownStationsFinder). Towns are sorted by name.
class_name TownList extends DataTable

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


func _ready() -> void:
	if not use_given:
		towns = GlobalState.towns
		interchanges = TownStationsFinder.all_interchanges()
	super()


## The selected town, or null.
func selected_town() -> TownData:
	return selected_entry()


## Select the row of `town` (e.g. in a test); emits town_selected like a click.
func select_town(town: TownData) -> void:
	select_entry(town)


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	return 200 if column == Column.NAME else 90


func _refresh_seconds() -> float:
	return REFRESH_SECONDS


func _entries() -> Array:
	return sorted(towns)


func _cells(town: Variant) -> PackedStringArray:
	return row(town, interchanges)


func _on_entry_selected(town: Variant) -> void:
	town_selected.emit(town)


func _on_entry_activated(town: Variant) -> void:
	town_activated.emit(town)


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
