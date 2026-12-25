## One building on one spot: what the placement rules (SiteRules) look at.
##
## It knows where the building would stand and which ground it covers, so a rule only has to compare. The building can
## stay outside the scene tree; `transform` places its root in the world.
##
## The covered ground comes from the building's placement shape (Constructable), turned and scaled with the building.
## It is treated as a box: exact for the box shapes all our buildings use, slightly generous for anything else.
class_name BuildingSite extends RefCounted

## Distance between the points at which the ground is measured, in metres.
const GROUND_STEP: float = 3.0

var world: WorldMapScene
## Its settings for construction: placement shape and how uneven the ground may be.
var constructable: Constructable
## Where the building's root would be.
var transform: Transform3D
## The placement shape and where it would be.
var shape: Shape3D
var shape_transform: Transform3D
## The covered ground seen from above (x, z), as a closed line: the first point comes again at the end.
var outline: PackedVector2Array
## World height of the placement shape.
var bottom: float
var top: float
## Why this is no usable site at all ("" if it is one). Everything above is only set without a problem.
var problem: String = ""

## The shape's box in its own coordinates.
var _box: AABB


static func of(_world: WorldMapScene, building: Node3D, proposed: Transform3D) -> BuildingSite:
	var site := BuildingSite.new()
	site.problem = site._set_up(_world, building, proposed)
	return site


func _set_up(_world: WorldMapScene, building: Node3D, proposed: Transform3D) -> String:
	if not is_instance_valid(_world) or _world != GlobalState.world_container or not is_instance_valid(_world.terrain):
		return "The selected site is unavailable."
	if not has_ground(_world.terrain.data, proposed.origin):
		return "Select a site on the terrain."
	if not is_instance_valid(building):
		return "The building is unavailable."
	constructable = Constructable.find_on(building)
	var footprint: CollisionShape3D = constructable.placement_collision_shape if constructable != null else null
	if footprint == null or footprint.shape == null:
		return "The building is missing its placement shape."

	# Compose local transforms up to the root. Global transforms require a live scene.
	var local := Transform3D.IDENTITY
	var part: Node = footprint
	while part != building and part is Node3D and not part.top_level:
		local = part.transform * local
		part = part.get_parent()
	if part != building:
		return "The placement shape must follow the building's transform."

	world = _world
	transform = proposed
	shape = footprint.shape
	shape_transform = proposed * local
	_measure()
	return ""


func _measure() -> void:
	var as_box := shape as BoxShape3D
	_box = AABB(-as_box.size * 0.5, as_box.size) if as_box != null else shape.get_debug_mesh().get_aabb()
	var corners: PackedVector2Array = []
	bottom = INF
	top = -INF
	for index: int in 8:
		var corner: Vector3 = shape_transform * _box.get_endpoint(index)
		corners.append(Vector2(corner.x, corner.z))
		bottom = minf(bottom, corner.y)
		top = maxf(top, corner.y)
	outline = Geometry2D.convex_hull(corners)


## Middle of the building.
func centre() -> Vector3:
	return shape_transform * _box.get_center()


## Seen from above, no part of the building is further from its centre than this.
func radius() -> float:
	var middle: Vector3 = centre()
	var result: float = 0.0
	for corner: Vector2 in outline:
		result = maxf(result, corner.distance_to(Vector2(middle.x, middle.z)))
	return result


## How far `point` is from the building's walls, seen from above; 0 inside.
func distance_to(point: Vector3) -> float:
	var flat := Vector2(point.x, point.z)
	if Geometry2D.is_point_in_polygon(flat, outline):
		return 0.0
	var nearest: float = INF
	for index: int in outline.size() - 1:
		nearest = minf(nearest, flat.distance_to(Geometry2D.get_closest_point_to_segment(flat, outline[index], outline[index + 1])))
	return nearest


## Points spread evenly over the covered ground, corners and edges included, about GROUND_STEP apart. Only x and z
## count; ask the terrain for the height.
func ground_points() -> PackedVector3Array:
	var size: Vector3 = _box.size * shape_transform.basis.get_scale()
	# The small subtraction keeps rounding errors of a turned building from adding a row.
	var columns: int = maxi(1, ceili(size.x / GROUND_STEP - 0.001))
	var rows: int = maxi(1, ceili(size.z / GROUND_STEP - 0.001))
	var result: PackedVector3Array = []
	for column: int in columns + 1:
		for row: int in rows + 1:
			var share := Vector3(float(column) / columns, 0.0, float(row) / rows)
			result.append(shape_transform * (_box.position + _box.size * share))
	return result


## Whether there is terrain at `position` (and no hole cut into it).
static func has_ground(data: Terrain3DData, position: Vector3) -> bool:
	return data != null and position.is_finite() and data.has_regionp(position) \
		and not data.get_control_hole(position)
