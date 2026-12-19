## A table of every transit line: its name, the vehicles it is for, how many stops it serves, how
## many vehicles run on it and how often one comes (lines plan 6h, TransitHeadway.label()). Shown by the LinesDialog, which renames and removes the selected
## line (selected_line()).
##
## Reads Managers.lines and LineAssignment, nothing else, and redraws when a line is added or
## removed while it is shown. Vehicle counts are taken when the table is drawn: a vehicle can't
## join a line from another dialog while the modal LinesDialog is open.
class_name LineList extends VBoxContainer

## Another line was selected, or the selection was lost (null). Not emitted by a redraw that keeps
## the same line selected.
signal line_selected(line: TransitLine)

enum Column { NAME, KIND, STOPS, VEHICLES, FREQUENCY }

const TITLES: Array[String] = ["Line", "Vehicles for", "Stops", "Running", "Comes"]

## The store this page shows (Managers.lines unless a test gives another).
var lines: LineStore
## Which lines to show: called with each line, true keeps it. Unset shows all (the Lines dialog);
## the LinePickerDialog shows only lines the vehicle can join.
var filter: Callable
## Number of the selected line (0: none), kept across redraws.
var _selected_num: int = 0
## A redraw reselects the same line; that is no new selection.
var _refreshing: bool = false

@onready var _table: Tree = %LinesTable
@onready var _empty: Label = %NoLines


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
		_table.set_column_custom_minimum_width(column, 160 if column == Column.NAME else (130 if column == Column.FREQUENCY else 90))
	if lines == null:
		lines = Managers.lines
	_table.item_selected.connect(_on_item_selected)
	if lines != null:
		lines.line_added.connect(refresh.unbind(1))
		lines.line_removed.connect(refresh.unbind(1))
		lines.line_changed.connect(refresh.unbind(1))
	refresh()


## The selected line, or null.
func selected_line() -> TransitLine:
	return lines.get_by_num(_selected_num) if lines != null and _selected_num != 0 else null


## Select the row of `line` (e.g. in a test); emits line_selected like a click.
func select_line(line: TransitLine) -> void:
	for item: TreeItem in _table.get_root().get_children():
		if item.get_metadata(Column.NAME) == line.num:
			item.select(Column.NAME)
			_on_item_selected()
			return


func _on_item_selected() -> void:
	if _refreshing:
		return
	var item: TreeItem = _table.get_selected()
	var num: int = item.get_metadata(Column.NAME) if item != null else 0
	if num != _selected_num:
		_selected_num = num
		line_selected.emit(selected_line())


## Redraw every row from the store, keeping the selected line selected.
func refresh() -> void:
	var had_selection: bool = _selected_num != 0
	_refreshing = true
	_table.clear()
	var root: TreeItem = _table.create_item()
	var all: Array[TransitLine] = lines.get_all() if lines != null else ([] as Array[TransitLine])
	if filter.is_valid():
		all = all.filter(filter)
	for line: TransitLine in all:
		var item: TreeItem = _table.create_item(root)
		var cells: PackedStringArray = row(line, LineAssignment.vehicles_of(line).size(), frequency_of(line))
		for column: int in range(cells.size()):
			item.set_text(column, cells[column])
		item.set_metadata(Column.NAME, line.num)
		item.set_icon(Column.NAME, LineColors.swatch(line.color))
		if line.num == _selected_num:
			item.select(Column.NAME)
	_refreshing = false
	_empty.visible = all.is_empty()
	_table.visible = not all.is_empty()
	# The selected line is gone: report the lost selection.
	if had_selection and _table.get_selected() == null:
		_selected_num = 0
		line_selected.emit(null)


## How often a vehicle of `line` comes, from the passenger network's route for it: "every 3 min",
## "≈" while no lap is measured yet, "no vehicles", or "—" when the line has no passenger route (fewer
## than two passenger stops) or there is no passenger network (tests, tools). Read when the table is
## drawn; the modal dialog doesn't follow later laps.
static func frequency_of(line: TransitLine) -> String:
	var transit: PassengerTransitManager = Managers.passenger_transit
	var route: TransitRoute = transit.line_route(line.num) if is_instance_valid(transit) else null
	return TransitHeadway.label(route.headway, line.lap_seconds > 0.0) if route != null else "—"


## The cells of `line`'s row: "Ring", "Buses and trucks" (or "Trams", "Trains"), "8", "3", "every 3 min".
static func row(line: TransitLine, vehicle_count: int, frequency: String = "—") -> PackedStringArray:
	var stops: int = 0
	for point: RoutePoint in line.plan.points:
		if point != null and point.kind == RoutePoint.Kind.STOP:
			stops += 1
	var vehicles: String = LineAssignment.mode_vehicles(line.mode)
	var kind: String = vehicles.left(1).to_upper() + vehicles.substr(1)
	return PackedStringArray([line.display_name(), kind, str(stops), str(vehicle_count), frequency])
