@icon("res://assets/icons/icon_station_white.png")
class_name RoadStationData extends AbstractStation

## See reach(). Less than a platform: people walk further to a train, and buses can stop more often.
const REACH: float = 60.0

## The road the stop stands on: AbstractStation.line_num under its road name. Not stored twice.
## The stopping point is independent of building access links.
var road_num: int:
	get(): return self.line_num
	set(value): self.line_num = value
@export var direction: Enums.RoadStopDirection = Enums.RoadStopDirection.ROAD_NODES_INCREASE

func _init(_num: int = -1, _name: String = "", _town_num: int = -1) -> void:
	super()
	self.num = _num
	self.station_name = _name
	self.town_num = _town_num

func domain() -> StringName:
	return EnumInfrDomain.ROAD

func reach(_cargo: bool) -> float:
	return REACH

func get_inventory_view() -> InventoryEntity3D:
	return Managers.road_stops.containers_by_num.get(self.num) if is_instance_valid(Managers.road_stops) else null

## Where vehicles route to. A two-way stop exactly on its node can use the node itself (routing has no
## direction to enforce there); every other stop gets a temporary RoadRouteAnchor at its curve distance.
func route_anchor(roads: RoadStore) -> RoadNode:
	var road: RoadData = roads.find(road_num)
	if road == null or not self.anchor.is_valid_on(road):
		return null
	if direction == Enums.RoadStopDirection.BOTH_DIRECTIONS and self.anchor.offset == 0.0:
		return road.nodes[self.anchor.node_index]
	var result := RoadRouteAnchor.at(road, self.anchor.curve_offset(road))
	match direction:
		Enums.RoadStopDirection.ROAD_NODES_INCREASE:
			result.arrival_direction = 1
		Enums.RoadStopDirection.ROAD_NODES_DECREASE:
			result.arrival_direction = -1
	return result

