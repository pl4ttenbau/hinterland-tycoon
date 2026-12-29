## Which piece of the world the minimap shows, and the calculation between the world and the map: everything that is drawn
## on the map asks to_map() where it belongs. Pure numbers, no nodes, so it is easy to test and could serve a large map too.
##
## Places are Vector2(world x, world z), in metres. North is -Z on every map (row 0 of a heightmap is its northern edge, see
## WorldUtils). Headings are in radians: 0 looks north, PI/2 west, -PI/2 east.
class_name MinimapView extends RefCounted

## The place in the middle of the map.
var centre: Vector2 = Vector2.ZERO
## Where the player looks: this direction is at the top.
var heading: float = 0.0
## How much of the world is seen from edge to edge, in metres.
var metres_across: float = MinimapZoom.METRES_ON_FOOT
## How wide that is on the screen, in pixels.
var pixels_across: float = 1.0


## The view of someone looking through `camera`.
func look_from(camera: Camera3D) -> void:
	centre = Vector2(camera.global_position.x, camera.global_position.z)
	heading = heading_of(camera.global_basis)


## Where `place` lies on the map, in pixels from the map's middle: x to the right, y down.
func to_map(place: Vector2) -> Vector2:
	return turned(place - centre, heading) * pixels_across / metres_across


## to_map() for something that is drawn in world metres as a whole.
func world_to_map() -> Transform2D:
	return Transform2D(heading, Vector2.ONE * pixels_across / metres_across, 0.0, to_map(Vector2.ZERO))


## From the middle of the map to its edge, in pixels. What to_map() puts farther away is not on the map.
func radius() -> float:
	return pixels_across / 2.0


## A position in the world as a place on the map: x and z.
static func seen_from_above(world_position: Vector3) -> Vector2:
	return Vector2(world_position.x, world_position.z)


## A distance in the world (x, z) as seen on a map with `towards` at the top: x to the right, y down, still in metres.
## minimap_ground.gdshader does the same the other way round.
static func turned(offset: Vector2, towards: float) -> Vector2:
	var ahead := Vector2(-sin(towards), -cos(towards))
	var right := Vector2(cos(towards), -sin(towards))
	return Vector2(offset.dot(right), -offset.dot(ahead))


## Rotation of a camera around the vertical axis. It is read from the camera's right-hand side, not from its view
## direction: the right-hand side stays level when the camera pitches, so the heading is sound even when looking straight
## down.
static func heading_of(camera_basis: Basis) -> float:
	return atan2(-camera_basis.x.z, camera_basis.x.x)
