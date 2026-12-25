## A table of the passenger trips that failed in the last days (UnservedTrips): from which town to which, how many
## passengers and why. Most passengers first, as that is where a new line is worth the most. The PassengersTab of the
## WorldDialog shows it.
##
## With `town` set it only shows trips from or to that town. A click on a town's name asks for its screen
## (town_opened). It redraws itself like the TownList, so the player can watch a gap close.
class_name UnservedTripList extends DataTable

signal town_opened(town: TownData)

enum Column { FROM, TO, PASSENGERS, REASON }

const TITLES: Array[String] = ["From", "To", "Passengers", "Why"]
const WIDTHS: Array[int] = [220, 220, 120, 260]
## Said the way the player can act on it: each needs another remedy.
const REASONS: Dictionary[UnservedTrip.Reason, String] = {
	UnservedTrip.Reason.WAITED: "Waited too long",
	UnservedTrip.Reason.NO_LINE: "No line goes there",
	UnservedTrip.Reason.NO_STATION_FROM: "No station near home",
	UnservedTrip.Reason.NO_STATION_TO: "No station near the destination",
	UnservedTrip.Reason.NO_STATION: "No station at either end",
	UnservedTrip.Reason.STOP_FULL: "No room at the stop",
}

## Only trips from or to this town (null: all).
var town: TownData = null:
	set(value):
		town = value
		if is_node_ready():
			refresh()


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	return WIDTHS[column]


func _wide_column() -> int:
	return Column.REASON


func _entries() -> Array:
	_empty.text = _empty_note()
	# Without a session (the dialog alone in a test) nobody counts.
	return Managers.unserved_trips.get_all(town) if Managers.unserved_trips != null else []


func _cells(trip: Variant) -> PackedStringArray:
	return row(trip)


func _is_link(_trip: Variant, column: int) -> bool:
	return column == Column.FROM or column == Column.TO


func _on_link_clicked(trip: Variant, column: int) -> void:
	town_opened.emit(trip.from if column == Column.FROM else trip.to)


func _empty_note() -> String:
	var where: String = " from or to %s" % town.town_name if town != null else ""
	return "No unserved trips%s in the last %d days." % [where, UnservedTrips.KEEP_DAYS]


## The cells of a row: "Barth", "Velgast", "12", "No line goes there".
static func row(trip: UnservedTrip) -> PackedStringArray:
	return PackedStringArray([
		trip.from.town_name,
		trip.to.town_name,
		str(trip.amount()),
		REASONS.get(trip.reason, "—"),
	])
