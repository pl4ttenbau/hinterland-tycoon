## A table of every transit line: its name, below it the vehicles it is for and where it stops, then how
## many vehicles run on it and how often one comes (lines plan 6h, TransitHeadway.label()). Two lines a row
## like the VehicleList, so the stations fit in without making the table wide.
## Shown by the LinesDialog, which renames and removes the selected line (selected_line()).
##
## The Line Manager also shows what each line brings in (show_money): the profit of the last 7 days and in total, and below
## it how much was carried, as a feeder line is worth something without earning much.
##
## Reads Managers.lines and LineAssignment, nothing else. Redraws at once when a line is added, removed or
## changed, and every few seconds, as its vehicles go on earning.
class_name LineList extends DataTable

## Another line was selected, or the selection was lost (null). Not emitted by a redraw that keeps
## the same line selected.
signal line_selected(line: TransitLine)

## WEEK and TOTAL only with show_money.
enum Column { NAME, VEHICLES, FREQUENCY, WEEK, TOTAL }

const TITLES: Array[String] = ["Line", "Running", "Comes"]
const MONEY_TITLES: Array[String] = ["Last 7 days", "Total"]

## Whether to show what the lines bring in. Not where the player only wants to know which line goes where: at a station,
## and when choosing one for a vehicle.
@export var show_money: bool = false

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
	var titles: Array[String] = TITLES.duplicate()
	if show_money:
		titles.append_array(MONEY_TITLES)
	return titles


func _column_width(column: int) -> int:
	match column:
		Column.NAME: return 240
		Column.FREQUENCY: return 130
		Column.WEEK, Column.TOTAL: return 150
		_: return 90


## The stations of a long line don't fit; the mouse over the cell shows all of them.
func _cuts_off(column: int) -> bool:
	return column in [Column.NAME, Column.WEEK, Column.TOTAL]


func _entries() -> Array:
	var all: Array[TransitLine] = lines.get_all() if lines != null else ([] as Array[TransitLine])
	return all.filter(filter) if filter.is_valid() else all


func _cells(line: Variant) -> PackedStringArray:
	var cells: PackedStringArray = row(line, LineAssignment.vehicles_of(line).size(), frequency_of(line))
	if show_money:
		cells.append(money_text(line.account.week(GoodsWaiting.now_minutes())))
		cells.append(money_text(line.account.total))
	return cells


## "every 90 s" and "every 3 min" sort by the seconds behind them. No vehicle at all counts as the longest
## wait, so those lines come first: they are the ones that need the player.
func _sort_value(line: Variant, column: int, text: String) -> Variant:
	if column == Column.WEEK:
		return line.account.week(GoodsWaiting.now_minutes()).profit()
	if column == Column.TOTAL:
		return line.account.total.profit()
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


## The cells of `line`'s row: "Ring" above "Road · 3 stops · Barth, Velgast, Franzburg", "3", "every 3 min".
static func row(line: TransitLine, vehicle_count: int, frequency: String = "—") -> PackedStringArray:
	var stops: Dictionary = Managers.interchanges.stops_by_num if is_instance_valid(Managers.interchanges) else {}
	return PackedStringArray([two_lines(line.display_name(), route_text(line, stops)), str(vehicle_count), frequency])


## The profit above what was carried: "340 DM" and "212 passengers", "35 cargo units", or both for a mixed train.
static func money_text(sums: TransportSums) -> String:
	var carried: PackedStringArray = []
	if sums.passengers() > 0:
		carried.append("%s %s" % [DecimalStringHelper.fixed(sums.passengers(), 0), "passenger" if sums.passengers() == 1 else "passengers"])
	if sums.cargo > 0.0:
		carried.append("%s cargo units" % InventoryPresentationHelper.quantity(sums.cargo))
	return two_lines(DecimalStringHelper.money(sums.profit()), ", ".join(carried))


## "Road · 3 stops · Barth, Velgast, Franzburg": the kind of line (or "Tram", "Rail") and where it stops, in the order of
## the route. A stop the line comes past twice, there and back, counts once; one it only drives through doesn't count.
## `stops` are the stations' stops by number; those missing in it are counted but not named.
static func route_text(line: TransitLine, stops: Dictionary) -> String:
	var served: Array[int] = []
	var names: PackedStringArray = []
	for point: RoutePoint in line.plan.points:
		if point == null or point.kind != RoutePoint.Kind.STOP or point.service == EnumStopService.PASS_THROUGH or served.has(point.target_num):
			continue
		served.append(point.target_num)
		var stop: AbstractStation = stops.get(point.target_num)
		# Two stops of the same station: its name once is enough.
		if stop != null and not names.has(stop.get_display_name()):
			names.append(stop.get_display_name())
	var count: String = "no stops" if served.is_empty() else ("1 stop" if served.size() == 1 else "%d stops" % served.size())
	var parts: PackedStringArray = [EnumInfrDomain.title(line.mode), count]
	if not names.is_empty():
		parts.append(", ".join(names))
	return " · ".join(parts)
