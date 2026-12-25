## A table of every possible delivery on the map (IndustryConnectionFinder.all_between()): the good, who makes it, who
## needs it, how far that is and how much waits at the producer. The most waiting comes first: there a line earns money
## at once. The GoodsTab of the WorldDialog shows it.
##
## What waits belongs to the producer: if several others need the good, the same pile is in each of their rows.
##
## With `good` set it only shows that good. A click on an industry's name asks for its window (industry_opened). It
## redraws itself like the IndustryList, and works the pairs out anew each time.
class_name GoodsList extends DataTable

signal industry_opened(industry: IndustryData)

enum Column { GOOD, FROM, TO, DISTANCE, WAITING }

const TITLES: Array[String] = ["Good", "From", "To", "Distance", "Waiting"]
const WIDTHS: Array[int] = [210, 230, 230, 110, 100]

## Only this good (empty: all).
var good: StringName = &"":
	set(value):
		good = value
		if is_node_ready():
			refresh()
## What is shown now, by row key: connections are new objects on every redraw.
var _shown: Dictionary[String, PossibleIndustryConnection] = {}


## Every good that could be delivered somewhere on this map, by name.
static func goods_on_map() -> Array[StringName]:
	var goods: Array[StringName] = []
	for connection: PossibleIndustryConnection in IndustryConnectionFinder.all_between(IndustryList.placed_industries()):
		if not goods.has(connection.good):
			goods.append(connection.good)
	goods.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return goods


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	return WIDTHS[column]


func _wide_column() -> int:
	return Column.TO


func _entries() -> Array:
	var connections: Array[PossibleIndustryConnection] = []
	_shown.clear()
	for connection: PossibleIndustryConnection in IndustryConnectionFinder.all_between(IndustryList.placed_industries()):
		if good.is_empty() or connection.good == good:
			connections.append(connection)
			_shown[_key_of(connection)] = connection
	return connections


func _cells(connection: Variant) -> PackedStringArray:
	return row(connection)


func _sort_value(connection: Variant, column: int, text: String) -> Variant:
	match column:
		Column.DISTANCE: return connection.distance_km
		Column.WAITING: return connection.waiting
		_: return super(connection, column, text)


## Nearest first when sorted by distance.
func _starts_descending(column: int) -> bool:
	return column != Column.DISTANCE and super(column)


func _key_of(connection: Variant) -> Variant:
	return "%s %d %d" % [connection.good, connection.industry.num, connection.partner.num]


func _entry_of(key: Variant) -> Variant:
	return _shown.get(key)


func _is_link(_connection: Variant, column: int) -> bool:
	return column == Column.FROM or column == Column.TO


func _on_link_clicked(connection: Variant, column: int) -> void:
	industry_opened.emit(connection.industry if column == Column.FROM else connection.partner)


## The cells of a row: "Lumber (optional)", "Forest", "Kiosk", "1.0 km", "40".
static func row(connection: PossibleIndustryConnection) -> PackedStringArray:
	return PackedStringArray([
		ConnectionList.good_text(connection),
		IndustryList.name_of(connection.industry),
		IndustryList.name_of(connection.partner),
		MapDistance.text(connection.distance_km),
		str(roundi(connection.waiting)),
	])
