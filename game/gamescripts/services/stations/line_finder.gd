## Finds the road or track at a place in the world, e.g. under the player's feet or where they look.
##
## Goes by distance to the lines themselves. Asking the physics what lies there instead fails at junctions and corners:
## they are drawn as patches of their own (RoadCrossing3D, RoadCorner3D) on top of the roads, and a patch belongs to no
## road. In towns that is a good part of the street.
class_name LineFinder extends RefCounted

## How far above or below a line still counts. Less than a bridge is high, so the road under one isn't taken for the one on it.
const MAX_HEIGHT: float = 2.5
## Half the width of a track's bedding, in metres.
const TRACK_HALF_WIDTH: float = 1.8


## The road or track nearest to `position`, at most `margin` metres beside its edge. null if there is none.
static func nearest(position: Vector3, margin: float) -> AbstractInfrLine:
	return nearest_of(all_lines(), position, margin)


## The same among `lines` only. For asking often: get the lines around once with lines_around() and keep them.
static func nearest_of(lines: Array[AbstractInfrLine], position: Vector3, margin: float) -> AbstractInfrLine:
	var best: AbstractInfrLine = null
	var best_distance: float = margin
	for line: AbstractInfrLine in lines:
		var half_width: float = RoadJoints.half_width(line) if line is RoadData else TRACK_HALF_WIDTH
		# The bounds rule out nearly all lines cheaply.
		if not line.is_near(position, maxf(margin + half_width, MAX_HEIGHT)):
			continue
		var away: Vector3 = position - line.ensure_curve().get_closest_point(position)
		if absf(away.y) > MAX_HEIGHT:
			continue
		var distance: float = Vector2(away.x, away.z).length() - half_width
		if distance < best_distance:
			best = line
			best_distance = distance
	return best


## All roads and tracks that may come within `distance` of `position`.
static func lines_around(position: Vector3, distance: float) -> Array[AbstractInfrLine]:
	return all_lines().filter(func(line: AbstractInfrLine) -> bool: return line.is_near(position, distance))


static func all_lines() -> Array[AbstractInfrLine]:
	var lines: Array[AbstractInfrLine] = []
	if is_instance_valid(Managers.roads):
		lines.append_array(Managers.roads.storage.get_all())
	if is_instance_valid(Managers.rails):
		lines.append_array(Managers.rails.track_storage.get_all())
	return lines
