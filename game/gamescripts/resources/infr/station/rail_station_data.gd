@icon("res://assets/icons/icon_station_white.png")
class_name RailStationData extends AbstractStation

## Looking from the track start toward its end.
enum PlatformSide { RIGHT, LEFT }

## See reach(). From a station at the edge of a town, such as Friedland's, it covers only the nearest houses.
## The station's buildings extend it (InterchangeData.extra_reach()).
const REACH: float = 90.0

@export var platform_side: PlatformSide = PlatformSide.RIGHT

## The track the platform stands on: AbstractStation.line_num under its rail name. Not stored twice.
var track_num: int:
	get(): return self.line_num
	set(value): self.line_num = value

## The platform in the scene (rail_stop_3d.tscn), set when it is spawned. A scene node, so not
## reference-counted: no cycle with the view, which holds this stop as its entity.
var platform_view: RailStop3D

#region Initialization
func _init(_num: int = -1, _name: String = "", _town_num: int = -1):
	super()
	self.num = _num
	self.station_name = _name
	self.town_num = _town_num
#endregion

func domain() -> StringName:
	return EnumInfrDomain.RAIL

func reach(cargo: bool) -> float:
	return REACH + (interchange.extra_reach(cargo) if interchange != null else 0.0)

func get_inventory_view() -> InventoryEntity3D:
	return Managers.stations.get_station_3d_with_num(self.num) if is_instance_valid(Managers.stations) else null

static func get_by_num(station_num: int) -> RailStationData:
	var found = Managers.stations.find(station_num)
	if ! found: Loggie.error("Cannot find RailStation with num %d" % station_num)
	return found
