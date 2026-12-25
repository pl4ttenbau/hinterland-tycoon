## The possible connections of one industry (IndustryConnectionFinder): where its goods could go ("to"), then who
## makes what it needs ("from"), each nearest first. The IndustriesTab shows it below the list of all industries.
##
## A click on a partner's name asks for that industry (partner_picked), whose connections are then shown instead: so
## the player can follow a chain from the forest to the shop. Connections are worked out anew on every redraw;
## it has no timer of its own, the tab redraws it together with the industries.
class_name ConnectionList extends DataTable

signal partner_picked(industry: IndustryData)

enum Column { GOOD, DIRECTION, PARTNER, DISTANCE }

const TITLES: Array[String] = ["Good", "", "Industry", "Distance"]
const WIDTHS: Array[int] = [230, 70, 240, 120]
const NOTHING_SELECTED: String = "Select an industry to see where its goods could go and who makes what it needs."
const NO_CONNECTIONS: String = "Nobody on this map makes or needs the same goods."

## The industry whose connections are shown (null: none selected).
var _industry: IndustryData = null
## What is shown now, by row key: connections are new objects on every redraw.
var _shown: Dictionary[String, PossibleIndustryConnection] = {}


func show_industry(industry: IndustryData) -> void:
	_industry = industry
	_empty.text = NOTHING_SELECTED if industry == null else NO_CONNECTIONS
	refresh()


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	return WIDTHS[column]


func _wide_column() -> int:
	return Column.PARTNER


func _entries() -> Array:
	var all: Array[IndustryData] = []
	for view: Industry3D in IndustryList.placed_industries():
		if is_instance_valid(view) and view.industry != null:
			all.append(view.industry)
	var connections: Array[PossibleIndustryConnection] = IndustryConnectionFinder.targets_of(_industry, all)
	connections.append_array(IndustryConnectionFinder.sources_of(_industry, all))
	_shown.clear()
	for connection: PossibleIndustryConnection in connections:
		_shown[_key_of(connection)] = connection
	return connections


func _cells(connection: Variant) -> PackedStringArray:
	return row(connection)


func _sort_value(connection: Variant, column: int, text: String) -> Variant:
	return connection.distance_km if column == Column.DISTANCE else super(connection, column, text)


## Nearest first: a short way is what the player looks for.
func _starts_descending(column: int) -> bool:
	return column != Column.DISTANCE and super(column)


func _key_of(connection: Variant) -> Variant:
	return "%d %s %d" % [connection.direction, connection.good, connection.partner.num]


func _entry_of(key: Variant) -> Variant:
	return _shown.get(key)


func _is_link(_connection: Variant, column: int) -> bool:
	return column == Column.PARTNER


func _on_link_clicked(connection: Variant, _column: int) -> void:
	partner_picked.emit(connection.partner)


func _on_entry_activated(connection: Variant) -> void:
	if connection != null:
		partner_picked.emit(connection.partner)


## "Tools", or "Tools (optional)" if the one who gets them can do without.
static func good_text(connection: PossibleIndustryConnection) -> String:
	var good: String = String(connection.good).capitalize()
	return "%s (optional)" % good if connection.optional else good


## The cells of a row: "Tools (optional)", "from", "VEB Landmaschinen", "2.8 km".
static func row(connection: PossibleIndustryConnection) -> PackedStringArray:
	return PackedStringArray([
		good_text(connection),
		"to" if connection.direction == PossibleIndustryConnection.Direction.TO else "from",
		IndustryList.name_of(connection.partner),
		MapDistance.text(connection.distance_km),
	])
