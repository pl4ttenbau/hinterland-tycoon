## The way ahead of the vehicle the player sits in, to the next point of its route, in the colour of its line. Drawn like a
## road, as one mesh that is made when the vehicle sets off for a new point; the part already driven is hidden by the
## shader (`starts_at`). There is nothing to show for a vehicle without a route or one the player steers.
class_name MinimapRouteLayer extends MinimapLineLayer

## For vehicles that run on a route of their own instead of a line.
const OWN_ROUTE_COLOUR := Color("f0439b")

## What the mesh was made from: the vehicle's Curve3D or RailRoutePath. Vehicles get a new one for every section.
var _way: RefCounted = null


## Show the way of `vehicle` (a RoadVehicle3D or Train3D, or null).
func follow(vehicle: Node3D) -> void:
	var way: RefCounted = way_of(vehicle)
	if way != _way:
		_way = way
		var ribbon: MinimapRibbon = _ribbon_along(way)
		mesh = _mesh_of(ribbon.corners, ribbon.uvs)
	if way == null:
		return
	var drawn := material as ShaderMaterial
	drawn.set_shader_parameter("starts_at", metres_driven(vehicle))
	drawn.set_shader_parameter("colour", colour_of(LineAssignment.line_of(vehicle)))


static func colour_of(line: TransitLine) -> Color:
	return line.color if line != null else OWN_ROUTE_COLOUR


## The way `vehicle` is driving by itself: a Curve3D on roads, a RailRoutePath on rails, null if there is none.
static func way_of(vehicle: Node3D) -> RefCounted:
	if not is_instance_valid(vehicle):
		return null
	if vehicle is RoadVehicle3D:
		var road_vehicle := vehicle as RoadVehicle3D
		return road_vehicle.route.curve if road_vehicle.route.is_valid() else null
	var execution: Variant = vehicle.get("plan_execution")
	return (execution as AbstractRailPlanExecutor).current_way() if execution is AbstractRailPlanExecutor else null


## How far along way_of() the vehicle is.
static func metres_driven(vehicle: Node3D) -> float:
	if vehicle is RoadVehicle3D:
		return (vehicle as RoadVehicle3D).route.progress
	var train := vehicle as Train3D
	return (train.plan_execution as AbstractRailPlanExecutor).metres_driven(train)


static func _ribbon_along(way: RefCounted) -> MinimapRibbon:
	if way is Curve3D:
		return MinimapRibbon.of_curve(way as Curve3D)
	if way is RailRoutePath:
		return MinimapRibbon.of_points(MinimapRibbon.flat((way as RailRoutePath).points()))
	return MinimapRibbon.new()
