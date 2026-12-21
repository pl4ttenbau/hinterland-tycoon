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
	var parts := PackedStringArray()
	var icon: Texture2D
	var line_id: String
	if opened_here:
		parts.append("This stop")
	if connection is RailStationData:
		icon = RAIL_ICON
		line_id = "Track #%d" % connection.track_num
		var track: RailTrackData
		if is_instance_valid(Managers.rails):
			track = Managers.rails.track_storage.find(connection.track_num)
		parts.append("Cargo rail" if connection.station_type == "STATION_GOODS" else "Passenger rail")
		if connection.hide_building:
			parts.append("Hidden platform")
		else:
			parts.append("Left side" if connection.platform_side == RailStationData.PlatformSide.LEFT else "Right side")
		parts.append(_line_label(track, line_id))
	elif connection is RoadStationData:
		icon = ROAD_ICON
		line_id = "Road #%d" % connection.road_num
		var road: RoadData
		if is_instance_valid(Managers.roads):
			road = Managers.roads.storage.find(connection.road_num)
		parts.append("Road stop")
		match connection.direction:
			Enums.RoadStopDirection.ROAD_NODES_INCREASE: parts.append("Toward road end")
			Enums.RoadStopDirection.ROAD_NODES_DECREASE: parts.append("Toward road start")
			Enums.RoadStopDirection.BOTH_DIRECTIONS: parts.append("Both directions")
		if connection.hide_building:
			parts.append("Hidden shelter")
		parts.append(_line_label(road, line_id))
	else:
		parts.append("Stop")
	var caption: String = " · ".join(parts)
	## Only the other stops can be picked; the current one already is.
	var row: int = add_item(caption, icon, not opened_here)
	set_item_metadata(row, connection)
	var reference: String = "Stop #%d" % connection.num
	if not line_id.is_empty():
		reference += " · " + line_id
	set_item_tooltip(row, "%s\n%s" % [caption, reference])
	if opened_here:
		set_item_custom_fg_color(row, get_theme_color("caret_color"))

func _line_label(line: AbstractInfrLine, fallback: String) -> String:
	if line != null and not line.line_name.strip_edges().is_empty():
		return line.line_name
	return fallback


func _on_item_selected(index: int) -> void:
	var picked: AbstractStation = get_item_metadata(index)
	if picked != null:
		stop_picked.emit(picked)
