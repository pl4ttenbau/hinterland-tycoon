## A kind of bus or tram stop the player can build: only a sign, a shelter, or a place to drop off cargo. Each has its own
## price and reach. Listed in game/jsondata/road_stop_types.json (RoadStopTypeCatalog); a stop keeps the key in
## AbstractStation.station_type.
@icon("res://assets/icons/icon_station_white.png")
class_name RoadStopType extends Resource

@export var key: String
@export var display_name: String
## What building one costs.
@export var cost: int = 0
## How far homes may be away, in metres. Used by StationReach.
@export_range(0.0, 200.0, 1.0, "or_greater", "suffix:m") var passenger_reach: float = 0.0
## The same for industries.
@export_range(0.0, 200.0, 1.0, "or_greater", "suffix:m") var cargo_reach: float = 0.0


## How far it reaches, in metres: industries with `cargo`, else homes.
func reach(cargo: bool) -> float:
	return cargo_reach if cargo else passenger_reach


## The reach in words: "Reaches homes and industries within 60 m".
func describe_reach() -> String:
	var homes: String = InventoryPresentationHelper.quantity(passenger_reach)
	if passenger_reach == cargo_reach:
		return "Reaches homes and industries within %s m" % homes
	return "Reaches homes within %s m, industries within %s m" % [homes, InventoryPresentationHelper.quantity(cargo_reach)]
