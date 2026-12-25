## A rented truck on its way for an industry: puts it on the road at the sender, lets it drive to the target and takes it
## away again when it gets there, or when it can't go on.
##
## Hangs on the truck as a child and goes with it. The driving is that of the player's vehicles (RoadPlanExecutor), on a
## plan of just two road nodes; no stops are needed.
class_name IndustryTruckRun extends Node

## The drive is over, the truck is about to disappear. `arrived` is false when it couldn't go on; why is in
## vehicle.plan_execution.status.
signal finished(arrived: bool)

var trip: IndustryTruckTrip
var vehicle: RoadVehicle3D


## Send the truck of `for_trip` off. Null when it can't leave now: the place at the exit is taken, or the road has changed
## since the trip was planned.
static func start(for_trip: IndustryTruckTrip) -> IndustryTruckRun:
	if for_trip == null or not is_instance_valid(Managers.vehicles):
		return null
	var leg: Array[RoadNode] = _first_leg(for_trip.road)
	if leg.is_empty():
		return null
	var truck: RoadVehicle3D = Managers.vehicles.spawn_hired_truck(for_trip.truck.key, leg[0], leg[1])
	if truck == null:
		return null
	var plan := RoutePlan.new()
	plan.points = [_point_at(for_trip.road.front()), _point_at(for_trip.road.back())]
	truck.route_plan = plan
	# It stands at the first point already, so head for the second. Driving to the first could mean turning round, as a
	# truck at the end of a road is placed a few metres into it.
	if not truck.plan_execution.start(truck, 1):
		truck.free()
		return null
	var run := IndustryTruckRun.new()
	run.name = "IndustryTruckRun"
	run.trip = for_trip
	run.vehicle = truck
	truck.add_child(run)
	return run


func _physics_process(_delta: float) -> void:
	var execution: AbstractRoutePlanExecutor = vehicle.plan_execution
	if execution.running:
		return
	set_physics_process(false)
	# Past the last point only when the plan was driven to its end; a plan that failed stays at the point it was heading for.
	finished.emit(execution.current_point >= execution.plan_size())
	vehicle.queue_free()


## The first two nodes of the way that lie apart on one road: where the truck stands and which way it faces. An exit at a
## junction can start with several nodes at the same place, one per road.
static func _first_leg(road: Array[RoadNode]) -> Array[RoadNode]:
	for index: int in range(1, road.size()):
		var from: RoadNode = road[index - 1]
		var to: RoadNode = road[index]
		if from.parent_line == to.parent_line and absf(to.offset() - from.offset()) > RoadPathfinder.JOIN_TOLERANCE:
			return [from, to]
	return []


static func _point_at(node: RoadNode) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.NODE
	point.road_num = node.parent_line.num
	point.node_index = node.index
	return point
