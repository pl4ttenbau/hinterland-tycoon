@abstract 
@icon("res://assets/icons/icon_station_white.png")
class_name AbstractStation extends GameEntityData

@warning_ignore("unused_signal")
signal positioned(pos_vec3: Vector3)

## Physical stops share their interchange's identity metadata. Legacy standalone
## objects retain their own fields, which keeps factories and editor tools usable.
## Held weakly: the interchange owns its stops (InterchangeData.stops).
var interchange: InterchangeData:
	set(value): _interchange = weakref(value) if value != null else null
	get(): return _interchange.get_ref() if _interchange != null else null
var _interchange: WeakRef = null
## Held weakly: the town store owns towns, and TownData.stations links back.
var connected_town: TownData:
	set(value): _connected_town = weakref(value) if value != null else null
	get(): return _connected_town.get_ref() if _connected_town != null else null
var _connected_town: WeakRef = null

var interchange_num: int:
	get(): return self.interchange.num if self.interchange != null else -1

@export var station_name: String:
	get(): return self.interchange.interchange_name if self.interchange != null else station_name

@export var town_num: int:
	get(): return self.interchange.town_num if self.interchange != null else town_num
	set(value):
		town_num = value

@export var station_type: String

## optional
@export var town_name: String:
	get(): return self.interchange.town_name if self.interchange != null else town_name

@export var hide_building: bool = false

@export var connections: StationConnections = StationConnections.new(self)

## The line (track or road, see domain()) the stop stands on, and where on it (node + offset, see
## LineAnchor). Since 2026-11-23 the stop itself holds its place; lines no longer know about stops.
## Subclasses offer a domain-named alias (RailStationData.track_num, RoadStationData.road_num).
@export var line_num: int = -1
@export var anchor: LineAnchor = LineAnchor.new()

## World position of the stop, resolved from line_num + anchor when the stop is registered.
## Views follow it through the `positioned` signal.
@export var position: Vector3:
	set(value):
		position = value
		self.positioned.emit(value)

func _init():
	super(EnumEntityType.STATION)

## Which kind of line line_num refers to: EnumInfrDomain.RAIL or ROAD.
@abstract func domain() -> StringName

## Include the city when a station name such as HBF is ambiguous on its own.
func get_display_name() -> String:
	var station_title: String = station_name.strip_edges()
	var city: String = town_name.strip_edges()
	if station_title.is_empty():
		station_title = "Station"
	if city.is_empty() or city.nocasecmp_to(station_title) == 0:
		return station_title
	return "%s · %s" % [city, station_title]

func get_interchange_inventory() -> GoodsInventory:
	return interchange.inventory if interchange != null else null

## Resolve the physical access point used for positioning and transfer reach, or null when the
## stop has no view (yet). Each domain asks its own loader.
func get_inventory_view() -> InventoryEntity3D:
	return null

## Whether this stop stands on `line` (same domain and number).
func is_on_line(line_domain: StringName, num: int) -> bool:
	return self.domain() == line_domain and self.line_num == num
