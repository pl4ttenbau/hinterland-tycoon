## A table of every transit line: its name, the vehicles it is for, how many stops it serves, how
## many vehicles run on it and how often one comes (lines plan 6h, TransitHeadway.label()).
## Shown by the LinesDialog, which renames and removes the selected line (selected_line()).
##
## Reads Managers.lines and LineAssignment, nothing else, and redraws when a line is added or
## removed while it is shown. Vehicle counts are taken when the table is drawn: a vehicle can't
## join a line from another dialog while the modal LinesDialog is open.
class_name LineList extends DataTable

## Another line was selected, or the selection was lost (null). Not emitted by a redraw that keeps
## the same line selected.
signal line_selected(line: TransitLine)

enum Column { NAME, KIND, STOPS, VEHICLES, FREQUENCY }

const TITLES: Array[String] = ["Line", "Kind", "Stops", "Running", "Comes"]

## The store this page shows (Managers.lines unless a test gives another).
var lines: LineStore
## Which lines to show: called with each line, true keeps it. Unset shows all (the Lines dialog);
## the LinePickerDialog shows only lines the vehicle can join.
var filter: Callable


func _ready() -> void:
	if lines == null:
		lines = Managers.lines
	super()
	if lines != null:
		lines.line_added.connect(refresh.unbind(1))
		lines.line_removed.connect(refresh.unbind(1))
		lines.line_changed.connect(refresh.unbind(1))


## The selected line, or null.
func selected_line() -> TransitLine:
	return selected_entry()


## Select the row of `line` (e.g. in a test); emits line_selected like a click.
func select_line(line: TransitLine) -> void:
	select_entry(line)


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	match column:
		Column.NAME: return 160
		Column.FREQUENCY: return 130
		_: return 90


func _entries() -> Array:
	var all: Array[TransitLine] = lines.get_all() if lines != null else ([] as Array[TransitLine])
	return all.filter(filter) if filter.is_valid() else all


func _cells(line: Variant) -> PackedStringArray:
	return row(line, LineAssignment.vehicles_of(line).size(), frequency_of(line))


## "every 90 s" and "every 3 min" sort by the seconds behind them. No vehicle at all counts as the longest
## wait, so those lines come first: they are the ones that need the player.
func _sort_value(line: Variant, column: int, text: String) -> Variant:
	if column != Column.FREQUENCY:
		return super(line, column, text)
	var route: TransitRoute = _route_of(line)
	return route.headway if route != null else INF


func _decorate(item: TreeItem, line: Variant) -> void:
	item.set_icon(Column.NAME, LineColors.swatch(line.color))


## By number, so a line that was removed from the store counts as gone.
func _key_of(line: Variant) -> Variant:
	return line.num


func _entry_of(num: Variant) -> Variant:
	return lines.get_by_num(num) if lines != null else null


func _on_entry_selected(line: Variant) -> void:
	line_selected.emit(line)


## How often a vehicle of `line` comes, from the passenger network's route for it: "every 3 min",
## "≈" while no lap is measured yet, "no vehicles", or "—" when the line has no passenger route (fewer
## than two passenger stops) or there is no passenger network (tests, tools). Read when the table is
## drawn; the modal dialog doesn't follow later laps.
static func frequency_of(line: TransitLine) -> String:
	var route: TransitRoute = _route_of(line)
	return TransitHeadway.label(route.headway, line.lap_seconds > 0.0) if route != null else "—"


## The passenger network's route for `line`, or null.
static func _route_of(line: TransitLine) -> TransitRoute:
	var transit: PassengerTransitManager = Managers.passenger_transit
	return transit.line_route(line.num) if is_instance_valid(transit) else null


## The cells of `line`'s row: "Ring", "Road" (or "Tram", "Rail"), "8", "3", "every 3 min".
static func row(line: TransitLine, vehicle_count: int, frequency: String = "—") -> PackedStringArray:
	var stops: int = 0
	for point: RoutePoint in line.plan.points:
		if point != null and point.kind == RoutePoint.Kind.STOP:
			stops += 1
	return PackedStringArray([line.display_name(), EnumInfrDomain.title(line.mode), str(stops), str(vehicle_count), frequency])
