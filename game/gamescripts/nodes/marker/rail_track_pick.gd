## Finds the spot on a rail track where a walking player stands, for tools that place things on tracks
## (RailSignalTool, RailMarkerTool), and converts between a track's curve coordinates and the world.
##
## Track curves live in the coordinates of their spawned RailTrack3D path. Without one (tests, or a
## track not spawned yet), curve coordinates are taken as world coordinates.
class_name RailTrackPick extends RefCounted

## Two tracks crossing on a bridge are told apart by height: a centreline more than this far above or
## below the player is not picked.
const MAX_HEIGHT_DIFFERENCE: float = 3.0

## The nearest track centreline within `max_distance` (measured horizontally) of `position`, or {}.
## Keys: "track" (RailTrackData), "offset" (metres along its curve), "point" (world position on the
## centreline) and "tangent" (horizontal world direction of increasing node order, normalized).
static func nearest(rails: RailsLoader, position: Vector3, max_distance: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance: float = max_distance
	for line: AbstractInfrLine in rails.track_storage.near(position, max_distance):
		var track := line as RailTrackData
		if track.curve == null or track.curve.point_count < 2:
			continue
		var local: Vector3 = to_track_local(rails, track, position)
		var offset: float = track.curve.get_closest_offset(local)
		var closest: Vector3 = track.curve.sample_baked(offset)
		var distance: float = Vector2(local.x - closest.x, local.z - closest.z).length()
		if distance > best_distance or absf(local.y - closest.y) > MAX_HEIGHT_DIFFERENCE:
			continue
		best_distance = distance
		best = {"track": track, "offset": offset, "point": to_world(rails, track, closest), "tangent": tangent(rails, track, offset)}
	return best

## The horizontal world direction of increasing node order at `offset`, normalized.
static func tangent(rails: RailsLoader, track: RailTrackData, offset: float) -> Vector3:
	var length: float = track.curve.get_baked_length()
	# Sampled 0.1 m either side (clamped at the ends), so the direction is right at track ends too.
	var ahead: Vector3 = to_world(rails, track, track.curve.sample_baked(minf(offset + 0.1, length)))
	var behind: Vector3 = to_world(rails, track, track.curve.sample_baked(maxf(offset - 0.1, 0.0)))
	var direction: Vector3 = ahead - behind
	direction.y = 0.0
	return direction.normalized()

static func to_world(rails: RailsLoader, track: RailTrackData, local: Vector3) -> Vector3:
	var path: Path3D = track_path(rails, track)
	return path.to_global(local) if path != null and path.is_inside_tree() else local

static func to_track_local(rails: RailsLoader, track: RailTrackData, world: Vector3) -> Vector3:
	var path: Path3D = track_path(rails, track)
	return path.to_local(world) if path != null and path.is_inside_tree() else world

## The spawned track's Path3D, or null when the track has no view.
static func track_path(rails: RailsLoader, track: RailTrackData) -> Path3D:
	var view: Node = rails.track_storage.find_container(track.num)
	if not is_instance_valid(view) or view.get_child_count() == 0:
		return null
	return view.get_child(0) as Path3D
