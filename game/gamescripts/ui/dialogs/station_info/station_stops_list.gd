## Every physical stop of the interchange, the current one first ("This stop").
## Clicking another row picks that stop (stop_picked); StationInfoDialog then makes it the current stop,
## and the list is drawn again with it on top.
class_name StationStopsList extends ItemList

## Another stop of the interchange was clicked.
signal stop_picked(stop: AbstractStation)

const RAIL_ICON := preload("res://assets/icons/icon_rail_track_white.png")
const ROAD_ICON := preload("res://assets/icons/icon_road_white.png")

func _ready() -> void:
	item_selected.connect(_on_item_selected)


func show_stops(stop: AbstractStation) -> void:
	clear()
	_add_stop_row(stop, true)
	if stop.interchange != null:
		for other: AbstractStation in stop.interchange.stops:
			if other != stop:
				_add_stop_row(other, false)

func _add_stop_row(connection: AbstractStation, opened_here: bool) -> void:
	var caption: String = describe(connection)
	if opened_here:
		caption = "This stop · " + caption
	## Only the other stops can be picked; the current one already is.
	var row: int = add_item(caption, icon_of(connection), not opened_here)
	set_item_metadata(row, connection)
	var reference: String = "Stop #%d" % connection.num
	var line_id: String = _line_id(connection)
	if not line_id.is_empty():
		reference += " · " + line_id
	set_item_tooltip(row, "%s\n%s" % [caption, reference])
	if opened_here:
		set_item_custom_fg_color(row, get_theme_color("caret_color"))


## A stop in one line: its kind, side or direction, and its track or road, e.g.
## "Passenger rail · Left side · Track #12". Also used by the ResidenceDialog.
static func describe(stop: AbstractStation) -> String:
	var parts := PackedStringArray()
	if stop is RailStationData:
		var track: RailTrackData
		if is_instance_valid(Managers.rails):
			track = Managers.rails.track_storage.find(stop.track_num)
		parts.append("Cargo rail" if stop.station_type == "STATION_GOODS" else "Passenger rail")
		if stop.hide_building:
			parts.append("Hidden platform")
		else:
			parts.append("Left side" if stop.platform_side == RailStationData.PlatformSide.LEFT else "Right side")
		parts.append(_line_label(track, _line_id(stop)))
	elif stop is RoadStationData:
		var road: RoadData
		if is_instance_valid(Managers.roads):
			road = Managers.roads.storage.find(stop.road_num)
		parts.append("Road stop")
		parts.append((stop as RoadStationData).stop_type().display_name)
		match stop.direction:
			Enums.RoadStopDirection.ROAD_NODES_INCREASE: parts.append("Toward road end")
			Enums.RoadStopDirection.ROAD_NODES_DECREASE: parts.append("Toward road start")
			Enums.RoadStopDirection.BOTH_DIRECTIONS: parts.append("Both directions")
		if stop.hide_building:
			parts.append("Hidden shelter")
		parts.append(_line_label(road, _line_id(stop)))
	else:
		parts.append("Stop")
	return " · ".join(parts)


## The rail or road icon for `stop`; null for any other kind.
static func icon_of(stop: AbstractStation) -> Texture2D:
	if stop is RailStationData:
		return RAIL_ICON
	return ROAD_ICON if stop is RoadStationData else null


## "Track #12" or "Road #7"; empty for any other kind of stop.
static func _line_id(stop: AbstractStation) -> String:
	if stop is RailStationData:
		return "Track #%d" % stop.track_num
	return "Road #%d" % stop.road_num if stop is RoadStationData else ""


static func _line_label(line: AbstractInfrLine, fallback: String) -> String:
	if line != null and not line.line_name.strip_edges().is_empty():
		return line.line_name
	return fallback


func _on_item_selected(index: int) -> void:
	var picked: AbstractStation = get_item_metadata(index)
	if picked != null:
		stop_picked.emit(picked)
