## Industry dialog panel: where the industry trades. A connected interchange
## shares one stock across its stops; otherwise a single stop, or the industry's
## own stock when nothing is connected. Set industry to fill it.
class_name IndustryStationList extends MarginContainer

@export var industry: IndustryData:
	set(value):
		industry = value
		_refresh()

func _refresh() -> void:
	var list: ItemList = %StationsTable
	list.clear()
	var connection: StationIndustryConnection = industry.station_connection if industry != null else null
	if connection != null and connection.interchange != null:
		list.add_item("%s · shared stock" % connection.interchange.display_name(), null, false)
	elif connection != null and connection.station != null:
		list.add_item(connection.station.get_display_name(), null, false)
	else:
		list.add_item("Industry stock", null, false)
