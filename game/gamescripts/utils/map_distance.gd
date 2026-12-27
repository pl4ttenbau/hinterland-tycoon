## Distances as the lists show them: a straight line on the map, in kilometres of the game world ("4.2 km"). 1000
## world metres are 1 km, deliberately without GameConstants.MAP_DISTANCE_SCALE: the player reads the size of the
## map they drive on. Passenger fares do convert to real kilometres (PassengerFares), so theirs are longer.
class_name MapDistance extends RefCounted

## Shown when there is no distance, because there is no player.
const NONE: String = "—"


## Between two places in the world. Height is left out, as on a paper map.
static func km_between(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)) / 1000.0


## From where the player is now, on foot or in a vehicle; -1 without a player (in tests).
static func km_from_player(place: Vector3) -> float:
	var player: PlayerAvatar = GlobalState.player
	return km_between(player.current_position(), place) if is_instance_valid(player) else -1.0


## "4.2 km", or a dash for a negative distance.
static func text(km: float) -> String:
	return DecimalStringHelper.fixed(km, 1) + " km" if km >= 0.0 else NONE
