## How much of the world the minimap shows: the faster the player travels, the sooner they get somewhere, so the farther the
## map has to look ahead.
class_name MinimapZoom extends RefCounted

## Metres from edge to edge on foot.
const METRES_ON_FOOT: float = 300.0
## And at full speed in a vehicle.
const METRES_FAST: float = 1500.0
## Up to this speed (km/h) a vehicle sees as much as someone on foot, so shunting and crawling don't move the zoom.
const SLOW_KMH: float = 10.0
## From this speed on the map doesn't zoom out any further.
const FAST_KMH: float = 80.0
## How quickly the zoom follows the speed, per second: about two thirds of the way in 1 / PACE seconds. Slow enough that a
## stop at a station is a calm movement and not a jump.
const PACE: float = 0.8

var metres_across: float = METRES_ON_FOOT


## Zoom towards what fits `speed_kmh`, as far as it goes in `delta` seconds. exp() makes it equally quick at any frame rate.
func follow(speed_kmh: float, delta: float) -> void:
	metres_across = lerpf(metres_across, metres_at(speed_kmh), 1.0 - exp(-PACE * delta))


## How many metres the map is across at a steady `speed_kmh`.
static func metres_at(speed_kmh: float) -> float:
	return remap(clampf(speed_kmh, SLOW_KMH, FAST_KMH), SLOW_KMH, FAST_KMH, METRES_ON_FOOT, METRES_FAST)


## Speed of the vehicle the player sits in, driving or riding along, forwards or backwards; 0 on foot.
static func player_speed_kmh() -> float:
	var player := GlobalState.player
	if not is_instance_valid(player) or player.control == null:
		return 0.0
	return speed_kmh_of(player.control.current_route_vehicle())


## Speed of `vehicle` (a RoadVehicle3D or Train3D, or null).
static func speed_kmh_of(vehicle: Node3D) -> float:
	if vehicle is RoadVehicle3D:
		return (vehicle as RoadVehicle3D).current_velocity().length() * GameConstants.KMH_PER_MPS
	if vehicle is Train3D and is_instance_valid((vehicle as Train3D).movement):
		return absf((vehicle as Train3D).movement.get_speed_mps()) * GameConstants.KMH_PER_MPS
	return 0.0
