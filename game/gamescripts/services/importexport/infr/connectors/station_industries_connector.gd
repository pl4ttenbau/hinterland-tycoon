@icon("res://assets/icons/icon_connect_white.png")
class_name StationIndustriesConnector extends Node

@export var has_connected: bool = false

func connect_industries() -> void:
	if has_connected or not is_instance_valid(Managers.interchanges) or not Managers.interchanges.is_loaded:
		return
	if GlobalState.industries.is_empty():
		return
	for interchange: InterchangeData in Managers.interchanges.interchanges:
		interchange.connections.clear_industries()
	for industry: IndustryData in GlobalState.industries:
		industry.station_connection = null
		connect_industry(industry)
	has_connected = true

## Runtime builds join the same catchment without rebuilding existing connections.
static func connect_industry(industry: IndustryData) -> void:
	if not is_instance_valid(Managers.interchanges) or not Managers.interchanges.is_loaded:
		return
	var stops: Array[AbstractStation] = StationReach.stops_for(Managers.interchanges.interchanges, industry.pos, true)
	if not stops.is_empty():
		stops[0].interchange.connections.connect_industry(industry, stops)

func _on_rail_stops_spawned() -> void:
	connect_industries()

func _on_stops_linked() -> void:
	connect_industries()

func _on_industries_spawned() -> void:
	connect_industries()
