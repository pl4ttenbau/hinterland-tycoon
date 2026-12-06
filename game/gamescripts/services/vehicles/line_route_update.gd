## Changes a line's route (Line Manager step 1) and hands the new route to the vehicles running on
## it (step 2), so editing a line in the Lines dialog takes effect at once.
##
## Checked first, like a vehicle's Save: against every vehicle on the line with its own executor's
## check (a truck may only use the roads its type allows), or, with no vehicles yet, against the
## whole network of the line's kind.
##
## A vehicle mid-route carries on where it was heading: to the same place if the new route still
## visits it, else to the next of its old places that is still on the route, else from the start.
## So editing a line doesn't send all its vehicles back to the first stop in one bunch. A vehicle
## whose plan wasn't running just gets the new copy to start later.
##
## The line's spacing log goes, as it counts by point index, which the edit may have shifted.
class_name LineRouteUpdate extends RefCounted


## Why `plan` can't be `line`'s route now, or "" when it can.
static func validate(line: TransitLine, plan: RoutePlan) -> String:
	if line == null:
		return "The line is no longer available."
	if plan == null:
		return "No route plan."
	var vehicles: Array[Node] = LineAssignment.vehicles_of(line)
	for vehicle: Node in vehicles:
		var error: String = vehicle.plan_execution.validate(vehicle, plan)
		if not error.is_empty():
			return "%s: %s" % [StopEraser.vehicle_name(vehicle), error]
	if not vehicles.is_empty():
		return ""
	return _validate_without_vehicles(line.mode, plan)


## Make `plan` (a copy of it) `line`'s route and hand it to the line's vehicles. Returns "" on
## success, else why not; nothing changes then.
static func apply(line: TransitLine, plan: RoutePlan) -> String:
	var error: String = validate(line, plan)
	if not error.is_empty():
		return error
	line.plan = plan.duplicate(true)
	line.departures.clear()
	line.lap_marks.clear()
	line.lap_seconds = 0.0
	for vehicle: Node in LineAssignment.vehicles_of(line):
		hand_over(vehicle, line.plan)
	# Lists showing the line (stop counts) redraw.
	if Managers.lines != null and Managers.lines.get_by_num(line.num) == line:
		Managers.lines.line_changed.emit(line)
	return ""


## Give `vehicle` a copy of `plan` and, if it was driving, restart it at resume_index().
static func hand_over(vehicle: Node, plan: RoutePlan) -> void:
	var execution: AbstractRoutePlanExecutor = vehicle.plan_execution
	var was_running: bool = execution.running
	var index: int = resume_index(execution, plan) if was_running else 0
	execution.stop(vehicle)
	vehicle.route_plan = plan.duplicate(true)
	if was_running:
		execution.start(vehicle, index)


## Where a vehicle driving `execution` should carry on in `plan`: the place it was heading to, else
## the next of its old places that `plan` still visits, else 0.
static func resume_index(execution: AbstractRoutePlanExecutor, plan: RoutePlan) -> int:
	var count: int = execution.plan_size()
	for step: int in range(count):
		var old_point: RoutePoint = execution.plan_point((execution.current_point + step) % count)
		for index: int in range(plan.points.size()):
			if RoutePoint.same_place(old_point, plan.points[index]):
				return index
	return 0


## With nobody on the line yet, check against the whole network of its kind.
static func _validate_without_vehicles(mode: StringName, plan: RoutePlan) -> String:
	var stops: Dictionary = Managers.interchanges.stops_by_num if is_instance_valid(Managers.interchanges) else {}
	if mode == EnumInfrDomain.TRAM:
		var network: TramTrackNetwork = Managers.tram_tracks.network if is_instance_valid(Managers.tram_tracks) else null
		if network == null:
			return "Tram network is unavailable."
		return TramPlanExecutor.validate_plan(plan, network, stops, null)
	if mode == EnumInfrDomain.RAIL:
		var rails: RailsLoader = Managers.rails if is_instance_valid(Managers.rails) else null
		if rails == null:
			return "Railway network is unavailable."
		return RailRouteSection.validate_plan(plan, rails.get_network_graph(), stops, rails.track_storage, rails.markers, null)
	if not is_instance_valid(Managers.roads):
		return "Road network is unavailable."
	# Every road, whatever its type: the vehicles that join later are checked again then.
	var network := RoadPathfinder.new()
	network.build(Managers.roads.storage.get_all())
	return plan.validate(network, Managers.roads.storage, stops, GlobalState.road_depots, GameTypes.resource_types, null, Managers.roads.markers)
