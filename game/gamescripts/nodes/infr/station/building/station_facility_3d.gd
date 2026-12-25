## A building the player added to a station. While it stands, the station has its benefit (StationBenefit); when it is
## removed, the benefit goes with it.
@icon("res://assets/icons/nodes_3d/icon_house.svg")
class_name StationFacility3D extends Node3D

var type: StationFacilityType
var station: InterchangeData


## Start serving `_station`. Called once, by StationFacilityBuilder.
func open(_type: StationFacilityType, _station: InterchangeData) -> void:
	type = _type
	station = _station
	station.add_benefit(type.benefit)


func _exit_tree() -> void:
	if station != null:
		station.remove_benefit(type.benefit)
		station = null
