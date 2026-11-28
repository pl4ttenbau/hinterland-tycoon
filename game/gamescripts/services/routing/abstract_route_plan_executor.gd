## Drives a vehicle along its RoutePlan: visit the points in order and, after coming to rest at a
## point, serve passengers and run its load/unload actions once.
##
## What to do at a point is not decided here: StopServiceRules.service_at() answers it for every mode
## (AUTO works it out, CUSTOM is the player's actions, PASS_THROUGH is nothing), and the executor just
## carries that out. A point with nothing to do is driven through without stopping.
##
## What every vehicle on an automatic route shares lives here: the lifecycle (start, stop, tick), the
## order of visits, servicing a point (passengers first, then actions in authored order), repeating a
## plan and registering it for passengers. How a vehicle gets to a point is the subclass's business:
##   - RoadPlanExecutor: buses on the road network, with road-end U-turns;
##   - TramPlanExecutor: trams on their rails, setting switches on the way.
##
## Subclasses override the hooks in the "Driving hooks" region. The vehicle is passed in on every call
## (typed Node, since RoadVehicle3D and Train3D share no base class); the executor only stores progress.
## Split out of RoadPlanExecutor in tram routes step 4 (2026-11-27).
class_name AbstractRoutePlanExecutor extends RefCounted

## What _reach_point() did about the current point.
enum Reach {
	## The vehicle already stands at the point: service it (or skip it) now.
	AT_POINT,
	## A way to the point is assigned; tick() notices the arrival.
	DRIVING,
	## No way to the point: the plan has been stopped with a reason in `status`.
	FAILED,
}

## Lifecycle state is separate from the vehicle's manual/automatic input source.
var running: bool = false
## Index of the plan point being driven to or serviced.
var current_point: int = 0
## One line for the player: what the vehicle does now, or why its plan stopped.
var status: String = "Not started"
## Frozen copy of the plan made at start(), so editing the vehicle's plan cannot change a segment
## that is already being driven.
var _plan: RoutePlan
## Standing at the current point, waiting to come to rest before servicing it.
var _servicing_visit: bool = false
## The last AUTO transfer that could not run and was skipped ("" when none), for the player to look
## up: AUTO is the game's guess, so a failure there must not stop the vehicle the way a failing
## CUSTOM action does.
var last_skipped: String = ""

#region Execution lifecycle
## Validate the vehicle's plan, freeze a copy and start driving to its first point. False (with the
## reason in `status`) when the plan cannot run.
func start(vehicle: Node) -> bool:
	var plan: RoutePlan = _plan_of(vehicle)
	status = "No route plan." if plan == null else _validate_start(vehicle, plan)
	if not status.is_empty():
		return false
	_plan = plan.duplicate(true)
	_reset_driving(vehicle)
	current_point = 0
	_servicing_visit = false
	last_skipped = ""
	running = true
	_register_transit(vehicle)
	return _begin_visit(vehicle)

## Why `plan` cannot run on `vehicle`, or "" when it can: the same check start() makes, for the route
## dialog's Save, against the network as it is now.
func validate(vehicle: Node, plan: RoutePlan) -> String:
	return "No route plan." if plan == null else _validate_start(vehicle, plan)

## Whether the plan being driven (the frozen copy) visits stop `stop_num`.
func references_stop(stop_num: int) -> bool:
	return running and _plan != null and _plan.references_stop(stop_num)

## Stop the plan (finished, failed or stopped by the player). `message` becomes the status.
func stop(vehicle: Node, message: String = "Stopped") -> void:
	if running:
		_unregister_transit(vehicle)
	running = false
	_servicing_visit = false
	status = message
	_reset_driving(vehicle)

## Called every physics tick by the vehicle. Does nothing while the player drives by hand: manual
## takeover keeps the plan's progress, and automatic driving resumes from where the vehicle is.
func tick(vehicle: Node) -> void:
	if not running or RouteTransferService.is_player_driving(vehicle):
		return
	if _tick_navigation(vehicle):
		return
	if _servicing_visit:
		if RouteTransferService.speed_of(vehicle) <= RouteTransferService.MAX_SERVICE_SPEED:
			if _finish_visit(vehicle):
				_begin_visit(vehicle)
	elif not _is_drive_valid(vehicle):
		stop(vehicle, _drive_invalid_message())
	elif _has_arrived(vehicle):
		if _has_service(vehicle, current_point):
			_hold_for_actions(vehicle)
		elif _finish_visit(vehicle):
			_begin_visit(vehicle)
#endregion

#region Visit advancement
## Automatic passenger service runs first, then the actions in order (see StopServiceRules). A
## failure at a CUSTOM point stops the plan at this visit; what was already moved stays moved and is
## never retried automatically. A failure at an AUTO point is skipped (last_skipped) and the vehicle
## carries on.
func _finish_visit(vehicle: Node) -> bool:
	var point: RoutePoint = _plan.points[current_point]
	var service: StopServiceRules.Service = _service(vehicle, current_point)
	var tolerant: bool = point.service == EnumStopService.AUTO
	if service.serve_passengers:
		var error: String = _serve_passengers(vehicle, point)
		if not error.is_empty() and not _skip_or_stop(vehicle, tolerant, "Point %d, passengers: %s" % [current_point + 1, error]):
			return false
	for index: int in range(service.actions.size()):
		var result: RouteTransferResult = RouteTransferService.execute(vehicle, point, service.actions[index], _stops())
		if not result.error.is_empty() and not _skip_or_stop(vehicle, tolerant, "Point %d, action %d: %s" % [current_point + 1, index + 1, result.error]):
			return false
	current_point += 1
	if current_point >= _plan.points.size():
		if _plan.repeat_route:
			# Keep the validated execution snapshot. The first visit is resolved
			# from the vehicle's actual position, like any other.
			current_point = 0
			return true
		stop(vehicle, "Plan complete")
		return false
	return true

## What the vehicle does at point `index` of the frozen plan. Asked afresh at every visit, so AUTO
## follows industries connected or disconnected while the vehicle drives.
func _service(vehicle: Node, index: int) -> StopServiceRules.Service:
	return StopServiceRules.service_at(_plan, index, _stops(), RouteTransferService.capacity_of(vehicle))

## Whether the vehicle has to stop and work at point `index`.
func _has_service(vehicle: Node, index: int) -> bool:
	return not _service(vehicle, index).is_empty()

## A transfer failed with `message`: remember it and carry on (true) when `tolerant`, else stop the
## plan with it (false).
func _skip_or_stop(vehicle: Node, tolerant: bool, message: String) -> bool:
	if tolerant:
		last_skipped = message
		return true
	stop(vehicle, message)
	return false

## Head for the current point: service it right away when already there, skip it when there is
## nothing to do, otherwise let the subclass assign a way to it.
func _begin_visit(vehicle: Node) -> bool:
	_servicing_visit = false
	# Skip at most one lap of nearby, actionless visits per tick. A repeating
	# plan with coincident points must yield instead of locking the game here.
	for _visit: int in range(_plan.points.size()):
		if not running:
			return false
		var point: RoutePoint = _plan.points[current_point]
		match _reach_point(vehicle, point):
			Reach.FAILED:
				return false
			Reach.DRIVING:
				return true
		# Reach.AT_POINT
		if _has_service(vehicle, current_point):
			_hold_for_actions(vehicle)
			return true
		if not _finish_visit(vehicle):
			return status == "Plan complete"

	# All visits were already within reach. Park and resume on the next tick,
	# using the ordinary stationary-service phase to advance the pending visit.
	_hold_for_actions(vehicle)
	return true

## Starting a plan near its first stop must still wait for automatic control and
## a stationary vehicle before anything is serviced.
func _hold_for_actions(vehicle: Node) -> void:
	_servicing_visit = true
	_park(vehicle)
	status = "Servicing point %d of %d" % [current_point + 1, _plan.points.size()]

## The usual status while driving to the current point.
func _driving_status() -> String:
	return "Driving to point %d of %d" % [current_point + 1, _plan.points.size()]
#endregion

#region Passengers
## Tell PassengerTransitManager about the frozen plan, so waiting passengers can count on it. Only
## stops serving passengers automatically are visits; other points just add distance.
func _register_transit(vehicle: Node) -> void:
	if is_instance_valid(Managers.passenger_transit):
		Managers.passenger_transit.register_plan(vehicle, _plan, _stops(), _point_position, _transit_mode(),
			RouteTransferService.capacity_of(vehicle))

## The plan stopped (finished, failed, or stopped by the player): passengers stop counting on it.
## Those still on board get off at the next stop this vehicle serves, or stay until unloaded by hand.
func _unregister_transit(vehicle: Node) -> void:
	if is_instance_valid(Managers.passenger_transit):
		Managers.passenger_transit.unregister_route(vehicle)

## Board and alight passengers at the current stop. Returns an error message or "".
func _serve_passengers(vehicle: Node, point: RoutePoint) -> String:
	if not is_instance_valid(Managers.passenger_transit):
		return "Passenger transit is unavailable."
	var stop: AbstractStation = _stops().get(point.target_num)
	return Managers.passenger_transit.serve_plan_point(vehicle, current_point, stop).error

func _stops() -> Dictionary:
	return Managers.interchanges.stops_by_num if is_instance_valid(Managers.interchanges) else {}
#endregion

#region Driving hooks (override in subclasses)
## The plan the vehicle should drive (its own, editable one; start() freezes a copy).
func _plan_of(_vehicle: Node) -> RoutePlan:
	return null

## Why the plan cannot start on this vehicle, or "" when it can.
func _validate_start(_vehicle: Node, _plan_to_check: RoutePlan) -> String:
	return "This vehicle cannot drive route plans."

## Forget any assigned way and navigation substep, leaving the vehicle stopped or free to stop.
func _reset_driving(_vehicle: Node) -> void:
	pass

## Head for `point`: AT_POINT when already there, DRIVING when a way is assigned, FAILED after
## calling stop() with the reason.
func _reach_point(vehicle: Node, _point: RoutePoint) -> Reach:
	stop(vehicle, "This vehicle cannot drive route plans.")
	return Reach.FAILED

## Run a navigation substep that is not a visit (a bus's road-end U-turn, a tram waiting for a
## switch). True when it handled this tick, so visit handling waits.
func _tick_navigation(_vehicle: Node) -> bool:
	return false

## Whether the assigned way can still be driven.
func _is_drive_valid(_vehicle: Node) -> bool:
	return true

func _drive_invalid_message() -> String:
	return "Driving path is no longer available."

## Whether the vehicle has arrived at the current point (and stands, or is about to stand, there).
func _has_arrived(_vehicle: Node) -> bool:
	return false

## Bring the vehicle to a stand where it is and keep it there while servicing.
func _park(_vehicle: Node) -> void:
	pass

## Infrastructure domain the plan's passengers ride on (EnumInfrDomain), for transit costs.
func _transit_mode() -> StringName:
	return EnumInfrDomain.ROAD

## World position of a non-stop plan point, for the passenger route's leg lengths (Vector3.INF if
## unknown).
func _point_position(_point: RoutePoint) -> Vector3:
	return Vector3.INF
#endregion
