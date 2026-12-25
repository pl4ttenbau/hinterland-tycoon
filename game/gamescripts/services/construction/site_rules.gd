## The rules for where a building may stand. ConstructionManager.site_error() asks them one after the other.
##
## A rule is a function that takes the BuildingSite and returns what is wrong there, as a sentence for the player, or
## "" if nothing is. To add one:
## - for every building: write it here and add it to standard();
## - for one kind of building only ("near a station"): write it wherever it belongs and pass it to site_error() as an
##   extra rule.
## BuildingSite has the measurements: distance_to(), ground_points(), bottom, top ...
class_name SiteRules extends RefCounted

## Smallest distance between a wall and the middle of a track, in metres. Trains are up to about 3.2 m wide, so this
## leaves almost a metre beside them.
const TRACK_DISTANCE: float = 2.5
## Room a train needs above the rails: a track this far below the building runs under it (a tunnel).
const TRAIN_HEIGHT: float = 5.0
## How finely tracks beside the building are followed, in metres.
const TRACK_STEP: float = 1.0


## The rules every building follows. The first problem found is the one shown, so the most helpful come first.
static func standard() -> Array[Callable]:
	return [on_even_ground, clear_of_tracks, clear_of_structures]


#region Rules
## All of it stands on terrain, and the ground below is even enough: on a slope one side would float and the other sink
## in. How much a building bears is its own setting (Constructable.max_height_difference).
static func on_even_ground(site: BuildingSite) -> String:
	var lowest: float = INF
	var highest: float = -INF
	for point: Vector3 in site.ground_points():
		if not BuildingSite.has_ground(site.world.terrain.data, point):
			return "Part of the building would stand off the terrain."
		var height: float = site.world.get_height_at(point)
		lowest = minf(lowest, height)
		highest = maxf(highest, height)
	if highest - lowest > site.constructable.max_height_difference:
		return "The ground is too steep here."
	return ""


## Trains and trams pass without brushing the walls. The tracks' own collision is not enough for that: it is only as
## wide as the track bed.
static func clear_of_tracks(site: BuildingSite) -> String:
	var tracks: Array[AbstractInfrLine] = []
	if is_instance_valid(Managers.rails):
		tracks.append_array(Managers.rails.track_storage.get_all())
	if is_instance_valid(Managers.tram_tracks):
		tracks.append_array(Managers.tram_tracks.storage.get_all())
	for track: AbstractInfrLine in tracks:
		if _passes_too_close(track, site):
			return "The building would be too close to a track."
	return ""


## Nothing solid is in the way: houses, industries, roads, platforms ... Whatever has a StaticBody3D counts, unless it
## is in ConstructionManager.NON_BLOCKING_GROUP.
static func clear_of_structures(site: BuildingSite) -> String:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = site.shape
	query.transform = site.shape_transform
	# Terrain can fill the query's result limit with heightfield contacts.
	var terrain_collision := site.world.terrain.get_collision()
	if terrain_collision != null:
		query.exclude = [terrain_collision.get_rid()]
	var space: PhysicsDirectSpaceState3D = site.world.terrain.get_world_3d().direct_space_state
	for hit: Dictionary in space.intersect_shape(query):
		var collider: Object = hit.collider
		if collider is StaticBody3D and not collider.is_in_group(ConstructionManager.NON_BLOCKING_GROUP):
			return "The building would overlap an existing structure."
	return ""
#endregion


## Whether `track` comes closer to the walls than TRACK_DISTANCE. Tracks can be kilometres long, so it is walked in
## leaps: with 300 m still to go to the building, the next 300 m of track cannot reach it. Bridges above the roof and
## tunnels deep below do not count.
static func _passes_too_close(track: AbstractInfrLine, site: BuildingSite) -> bool:
	var middle: Vector3 = site.centre()
	var reach: float = site.radius() + TRACK_DISTANCE
	if not track.is_near(middle, reach + site.top - site.bottom + TRAIN_HEIGHT):
		return false
	var length: float = track.length()
	var offset: float = 0.0
	while true:
		var point: Vector3 = track.position_at(offset)
		var still_away: float = Vector2(point.x - middle.x, point.z - middle.z).length() - reach
		if still_away <= 0.0 and point.y > site.bottom - TRAIN_HEIGHT and point.y < site.top \
				and site.distance_to(point) < TRACK_DISTANCE:
			return true
		if offset >= length:
			break
		offset = minf(offset + maxf(still_away, TRACK_STEP), length)
	return false
