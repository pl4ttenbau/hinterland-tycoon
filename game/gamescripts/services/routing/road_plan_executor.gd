## Drives a bus (RoadVehicle3D) along its RoutePlan over the road network. The visit order, servicing
## and passenger registration are shared with trams (AbstractRoutePlanExecutor); this class finds road
## paths, hands them to the vehicle's driver and turns round at road ends.
class_name RoadPlanExecutor extends AbstractRoutePlanExecutor

var _network := RoadPathfinder.new()
var _network_revision: int = -1
## Temporary navigation substep, never a visit: current_point stays unchanged.
## Keeping the approach until completion also lets manual interruption replan.
var _turn_approach: RoadUTurnPlanner.Approach
var _turn_started: bool = false

#region Status and queries
## Keep the endpoint detour visible instead of reporting the pending stop as the
## immediate driving target. The movement controller need not inspect plan state.
func driving_status() -> String:
	return "Driving to road end for a U-turn" if _turn_approach != null else "Driving to point %d" % (current_point + 1)

func references_road_nodes(road_num: int) -> bool:
	return running and _plan != null and _plan.references_road_nodes(road_num)
#endregion

#region Driving hooks
func _plan_of(vehicle: Node) -> RoutePlan:
	return (vehicle as RoadVehicle3D).route_plan

## The plan must have road paths between all its points, from the network the vehicle may use.
func _validate_start(vehicle: Node, plan: RoutePlan) -> String:
	if not is_instance_valid(Managers.roads):
		return "Road network is unavailable."
	var bus: RoadVehicle3D = vehicle
	_rebuild_network(bus)
	return plan.validate(_network, Managers.roads.storage, _stops(), GlobalState.road_depots, GameTypes.resource_types, bus.vehicle_obj.veh_type.capacity, Managers.roads.markers)

func _reset_driving(vehicle: Node) -> void:
	_turn_approach = null
	_turn_started = false
	(vehicle as RoadVehicle3D).clear_route()

func _reach_point(vehicle: Node, point: RoutePoint) -> Reach:
	var bus: RoadVehicle3D = vehicle
	var node: RoadNode = point.resolve(Managers.roads.storage, _stops(), GlobalState.road_depots, Managers.roads.markers)
	if node == null:
		stop(bus, "Route point no longer exists.")
		return Reach.FAILED
	# A starting depot is usually ten metres behind its parked vehicle.
	# Vehicles keep to the right-hand lane, so they stop beside the node, not on it: allow for that.
	var radius: float = (12.5 if point.kind == RoutePoint.Kind.DEPOT else 3.0) + RoadVehicleRoute.MAX_LANE_OFFSET
	if _at_visit(bus, node, radius):
		return Reach.AT_POINT
	return Reach.DRIVING if _assign_visit_path(bus, point, node) else Reach.FAILED

func _tick_navigation(vehicle: Node) -> bool:
	return _tick_uturn(vehicle as RoadVehicle3D)

func _is_drive_valid(vehicle: Node) -> bool:
	return (vehicle as RoadVehicle3D).route.is_valid()

func _has_arrived(vehicle: Node) -> bool:
	return (vehicle as RoadVehicle3D).has_arrived()

## Park rather than clear: a fixed-path vehicle stays held through servicing.
## Clearing the driving curve would apply the parking brake too, but drop the hold.
func _park(vehicle: Node) -> void:
	(vehicle as RoadVehicle3D).park()

func _transit_mode() -> StringName:
	return EnumInfrDomain.ROAD
#endregion

#region Road driving
## A single-side marker is served only when facing its permitted approach direction.
func _at_visit(vehicle: RoadVehicle3D, node: RoadNode, radius: float) -> bool:
	if vehicle.global_position.distance_to(node.position) > radius:
		return false
	if node is RoadRouteAnchor and node.arrival_direction != 0:
		var curve: Curve3D = node.parent_line.curve
		var tangent: Vector3 = curve.sample_baked(minf(node.curve_offset + 0.1, curve.get_baked_length())) - curve.sample_baked(maxf(0, node.curve_offset - 0.1))
		return vehicle.global_basis.z.dot(tangent.normalized()) * node.arrival_direction > 0.5
	return true

## The physical driver stops before the end of its curve. Compensate for that
## stop margin so depot arrivals still remain ten metres from the building.
func _assign_visit_path(vehicle: RoadVehicle3D, point: RoutePoint, node: RoadNode) -> bool:
	var segments: Array[Dictionary] = _segments_to(vehicle, node)
	var turn: RoadUTurnPlanner.Approach = RoadUTurnPlanner.prepare(segments, vehicle.global_basis.z)
	if turn != null:
		return _assign_turn_approach(vehicle, turn)
	var trim: float = maxf(0.0, 10.0 - vehicle.dimensions_metres.z * 0.55) if point.kind == RoutePoint.Kind.DEPOT else 0.0
	if segments.is_empty() or not vehicle.assign_path_segments(segments, trim):
		stop(vehicle, "No drivable path from the current position. Move back onto a connected road.")
		return false
	status = _driving_status()
	return true

## A reversal first drives to the road end with the normal driver (wheel physics,
## or the fixed path when that switch is on). Only the short turnaround is a
## special manoeuvre; the target visit and its actions remain pending.
func _assign_turn_approach(vehicle: RoadVehicle3D, turn: RoadUTurnPlanner.Approach) -> bool:
	_turn_approach = turn
	_turn_started = false
	var margin: float = vehicle.dimensions_metres.z * 0.55
	# Assigning resets the vehicle's arrival latch, so the approach is driven.
	var assigned: bool = vehicle.assign_path_segments(turn.segments)
	var endpoint: Vector3 = turn.path.to_global(turn.path.curve.sample_baked(turn.offset))
	if (assigned and vehicle.route.remaining() <= margin + 0.4) or (not assigned and vehicle.global_position.distance_to(endpoint) <= margin + 1):
		# Already at the road end: nothing to drive. Park (keeping a fixed-path
		# hold) and report arrival so _tick_uturn() starts the turn once stopped.
		vehicle.park()
		vehicle.mark_arrived()
	elif not assigned:
		stop(vehicle, "No drivable approach to the road end for a U-turn.")
		return false
	status = "Driving to road end for a U-turn"
	return true

## The movement controller owns curve advancement. Replan from the actual exit
## pose after completion or manual interruption, without advancing the visit.
func _tick_uturn(vehicle: RoadVehicle3D) -> bool:
	if _turn_approach == null:
		return false
	if _turn_started:
		# Active curves are advanced by RoadVehicle3D before this executor ticks.
		# Inactive here means completed or manually interrupted: resolve afresh.
		if not vehicle.is_automatic_uturning():
			_turn_approach = null
			_turn_started = false
			_begin_visit(vehicle)
		return true
	if not vehicle.has_arrived():
		return false
	if vehicle.current_velocity().length() > 0.2:
		return true
	if vehicle.begin_automatic_uturn(_turn_approach.path, _turn_approach.offset):
		_turn_started = true
	else:
		stop(vehicle, "Could not create the automatic road-end U-turn.")
	return true
#endregion

#region Passengers
## World position of a non-stop plan point, for the route's section lengths (Vector3.INF if gone).
func _point_position(point: RoutePoint) -> Vector3:
	return point_position(point, _stops())

## The same without a vehicle, so a line nobody drives yet still gets its section lengths
## (PassengerTransitManager builds line routes with it). `stops` is stops_by_num.
static func point_position(point: RoutePoint, stops: Dictionary) -> Vector3:
	if point == null or not is_instance_valid(Managers.roads):
		return Vector3.INF
	var node: RoadNode = point.resolve(Managers.roads.storage, stops, GlobalState.road_depots, Managers.roads.markers)
	return node.position if node != null else Vector3.INF
#endregion

#region Driving-path construction
## Attach the current road offset to the graph, choosing the lowest total arc cost.
func _rebuild_network(vehicle: RoadVehicle3D) -> void:
	_network.build(Managers.roads.storage.get_all(), vehicle.vehicle_obj.veh_type.usable_infr.subtype)
	_network_revision = Managers.roads.network_revision


func _segments_to(vehicle: RoadVehicle3D, destination: RoadNode) -> Array[Dictionary]:
	if _network_revision != Managers.roads.network_revision:
		_rebuild_network(vehicle)
	var start: Dictionary = _nearest_road_position(vehicle)
	var nearest: RoadWay3D = start.road
	if nearest == null or float(start.distance) > vehicle.route_recovery_distance:
		return []
	var offset: float = start.offset
	var anchor: RoadRouteAnchor = RoadRouteAnchor.at(nearest.road, offset)
	var heading: int = _heading_along(nearest.get_path_3d(), offset, vehicle.global_basis.z)
	return _make_segments(nearest.get_path_3d(), offset, _network.find_path(anchor, destination, heading))

## Which way the vehicle faces along its road: +1 towards increasing offsets, -1 towards
## decreasing, 0 when it stands across the road. With a heading the pathfinder plans any
## turn-round itself, at a road end, instead of starting the route behind the vehicle.
## Across the road both directions stay open and RoadUTurnPlanner handles a target behind.
func _heading_along(path: Path3D, offset: float, forward: Vector3) -> int:
	var curve: Curve3D = path.curve
	var ahead: Vector3 = path.to_global(curve.sample_baked(minf(offset + 0.5, curve.get_baked_length())))
	var behind: Vector3 = path.to_global(curve.sample_baked(maxf(offset - 0.5, 0.0)))
	var alignment: float = forward.normalized().dot((ahead - behind).normalized())
	if alignment > 0.5:
		return 1
	if alignment < -0.5:
		return -1
	return 0

## Project onto rendered road curves; do not teleport or attach a far-off car. Only looks at the roads around the
## vehicle: one further away than it may recover from is no use anyway. "road" is null if there is none.
func _nearest_road_position(vehicle: RoadVehicle3D) -> Dictionary:
	var nearest: RoadWay3D
	var offset: float = 0.0
	var distance: float = INF
	var roads: RoadStore = Managers.roads.storage
	for line: AbstractInfrLine in roads.near(vehicle.global_position, vehicle.route_recovery_distance):
		var road := roads.find_container(line.num) as RoadWay3D
		if road == null:
			continue
		var path: Path3D = road.get_path_3d()
		var candidate: float = path.curve.get_closest_offset(path.to_local(vehicle.global_position))
		var error: float = vehicle.global_position.distance_to(path.to_global(path.curve.sample_baked(candidate)))
		if error < distance:
			nearest = road
			offset = candidate
			distance = error
	return {"road": nearest, "offset": offset, "distance": distance}

## Preserve curved geometry within roads; crossing edges only join coincident anchors.
func _make_segments(start: Path3D, offset: float, nodes: Array[RoadNode]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if nodes.is_empty():
		return result
	result.append({"path": start, "from": offset, "to": _offset(nodes[0])})
	for index: int in range(1, nodes.size()):
		var from: RoadNode = nodes[index - 1]
		var to: RoadNode = nodes[index]
		if from.parent_line == to.parent_line:
			var road: RoadWay3D = Managers.roads.storage.get_container_by_num(from.parent_line.num)
			if road == null:
				return []
			result.append({"path": road.get_path_3d(), "from": _offset(from), "to": _offset(to)})
	return result

func _offset(node: RoadNode) -> float:
	return node.offset()

#endregion
