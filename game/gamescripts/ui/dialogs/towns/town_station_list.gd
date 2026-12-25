## The stations of one town in a table (lines plan 7d-2b): name, the kinds of stops there and how many
## passengers wait. Shown on the town screen (TownDialog).
##
## Like the TownList it redraws itself every REFRESH_SECONDS while shown: the waiting numbers are what the
## player watches here, to see which station gets too little service. The town screen refreshes its figures
## on the same tick (`refreshed`). A double-click or Enter on a row opens that station (station_activated;
## TownDialog opens the StationInfoDialog). The selected row stays selected across redraws.
##
## Stations are interchanges (TownStationsFinder): a bus stop with a shelter on each side of the
## street is one station. The name is the interchange's own, without the town: the screen is about
## that town already, so "HBF" says enough. Sorted by name, so rows don't swap places while the
## numbers change.
class_name TownStationList extends DataTable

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


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	return 180 if column == Column.NAME else 90


func _refresh_seconds() -> float:
	return REFRESH_SECONDS


func _entries() -> Array:
	return sorted(TownStationsFinder.of(town, _interchanges()))


func _cells(station: Variant) -> PackedStringArray:
	return row(station)


func _on_entry_activated(station: Variant) -> void:
	station_activated.emit(station)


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
