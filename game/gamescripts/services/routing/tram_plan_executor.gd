## Drives a tram (a Train3D on tram track) along its RoutePlan. The visit order, servicing and
## passenger registration are shared with buses (AbstractRoutePlanExecutor); this class finds the way
## over the tram network, sets switches on the way and stops the tram at each road stop.
##
## How one section is driven:
##   1. Where the tram's leading vehicle is now (TrainMovement.front_point()) and where it may stand at
##      the next stop (TramTrackNetwork.stop_points(): one place per direction the stop serves) give
##      the shortest RailRoutePath. A stop behind the tram is reached through a U-turn, like any way.
##   2. The tram drives at full speed with the stop as its stop target; TrainMovement brakes it to a
##      stand there on the normal service curve.
##   3. Switches are set one by one as the tram comes near them, not all at departure: another tram may
##      need a switch the other way in between, and setting a switch with a tram standing on it would
##      derail that tram (ActiveRailVehiclePath._on_fork_changed()). A switch that is occupied when the
##      tram needs it makes the tram wait in front of it until it is free.
##   4. If the tram ran past a switch that was set wrong anyway (it came too fast to wait), the section is
##      planned afresh from where the tram is now.
##
## Trams visit STOP points only (road stops, see TramTrackNetwork.stop_points()); depots and markers
## are road things. Added in tram routes step 4 (2026-11-27).
class_name TramPlanExecutor extends AbstractRoutePlanExecutor

## Set a switch once it is this far beyond the tram's stopping distance: early enough to wait in front
## of it when it is occupied, late enough not to block it for other trams long before.
const SWITCH_LOOKAHEAD_METRES: float = 30.0
## While waiting for a switch the tram's nose stays this far short of it.
const SWITCH_CLEARANCE_METRES: float = 2.0
## A tram whose centre is this close to a stop place (same track, same direction) is at the stop.
const AT_STOP_METRES: float = 1.0

## The way being driven to the current point, or null.
var _route: RailRoutePath = null
## Where the tram is to stand at the current point.
var _target: TrackStopPoint = null
## The movement's front distance when _route was planned, to measure how far along it the tram is.
var _route_origin: float = 0.0
## Switches of _route the tram has not passed yet, in route order.
var _pending: Array[RailRoutePath.SwitchSetting] = []
## The tram stands (or brakes) in front of an occupied switch instead of driving to _target.
var _waiting_for_switch: bool = false
## The tram passed a switch set the wrong way: plan the section again from where it is.
var _needs_replan: bool = false
## Why the drive became impossible, for _drive_invalid_message().
var _invalid_reason: String = ""

#region Plan validation
## Why `plan` cannot run on the tram `network`, or "" when it can: every point a stop on tram track,
## a tram path from each to the next (and back to the first when repeating), valid service at each.
static func validate_plan(plan: RoutePlan, network: TramTrackNetwork, stops: Dictionary, capacity: GoodsCapacity) -> String:
	if plan.points.size() < 2:
		return "Add at least two route points."
	var graph: RailNetworkGraph = network.graph()
	var first: Array[TrackStopPoint] = []
	var previous: Array[TrackStopPoint] = []
	for index: int in range(plan.points.size()):
		var point: RoutePoint = plan.points[index]
		if point == null:
			return "Point %d is missing." % (index + 1)
		if point.kind != RoutePoint.Kind.STOP:
			return "Point %d: trams can only visit stops." % (index + 1)
		var stop: RoadStationData = stops.get(point.target_num) as RoadStationData
		if stop == null:
			return "Point %d: the stop no longer exists." % (index + 1)
		var places: Array[TrackStopPoint] = network.stop_points(stop)
		if places.is_empty():
			return "Point %d: stop %s is not on tram track." % [index + 1, stop.get_display_name()]
		if index == 0:
			first = places
		elif not TramPlanExecutor._connected(graph, previous, places):
			return "No tram path from point %d to point %d." % [index, index + 1]
		var error: String = RoutePlan.validate_point_service(point, stops, GameTypes.resource_types, capacity)
		if not error.is_empty():
			return "Point %d: %s" % [index + 1, error]
		previous = places
	if plan.repeat_route and not TramPlanExecutor._connected(graph, previous, first):
		return "No tram path from point %d back to point 1." % plan.points.size()
	return ""

## Whether a tram standing at any of `from` can reach any of `to`.
static func _connected(graph: RailNetworkGraph, from: Array[TrackStopPoint], to: Array[TrackStopPoint]) -> bool:
	for a: TrackStopPoint in from:
		for b: TrackStopPoint in to:
			if RailRoutePath.find(graph, a, b) != null:
				return true
	return false
#endregion

#region Driving hooks
func _plan_of(vehicle: Node) -> RoutePlan:
	return (vehicle as Train3D).route_plan

func _validate_start(vehicle: Node, plan: RoutePlan) -> String:
	var network: TramTrackNetwork = _network()
	if network == null:
		return "Tram network is unavailable."
	var tram: Train3D = vehicle
	var front: TrackStopPoint = tram.movement.front_point() if tram.movement != null else null
	if front == null or front.track == null:
		return "The tram is not on track."
	if front.track.infr_domain != EnumInfrDomain.TRAM:
		return "Only trams on tram track can drive route plans."
	return TramPlanExecutor.validate_plan(plan, network, _stops(), RouteTransferService.capacity_of(tram))

## Forget the section and let the tram brake to a stand, unless the player drives it.
func _reset_driving(vehicle: Node) -> void:
	_route = null
	_target = null
	_pending.clear()
	_waiting_for_switch = false
	_needs_replan = false
	_invalid_reason = ""
	var tram: Train3D = vehicle
	if not is_instance_valid(tram) or tram.movement == null:
		return
	tram.movement.clear_stop_target()
	if not tram.player_driving:
		tram.movement.speed.target = 0.0

func _reach_point(vehicle: Node, point: RoutePoint) -> Reach:
	var tram: Train3D = vehicle
	var network: TramTrackNetwork = _network()
	var station: RoadStationData = _stops().get(point.target_num) as RoadStationData
	if network == null or station == null:
		stop(tram, "Route point no longer exists.")
		return Reach.FAILED
	var front: TrackStopPoint = tram.movement.front_point()
	if front == null:
		stop(tram, "The tram is not on track.")
		return Reach.FAILED
	var best: RailRoutePath = null
	var best_place: TrackStopPoint = null
	for place: TrackStopPoint in network.stop_points(station):
		if TramPlanExecutor._is_at(front, place):
			_route = null
			_target = place
			return Reach.AT_POINT
		var route: RailRoutePath = RailRoutePath.find(network.graph(), front, place)
		if route != null and (best == null or route.length < best.length):
			best = route
			best_place = place
	if best == null:
		stop(tram, "No tram path to point %d." % (current_point + 1))
		return Reach.FAILED
	_assign_route(tram, best, best_place)
	status = _driving_status()
	return Reach.DRIVING

## Pending switches first: set those coming near, wait for occupied ones, replan after a wrong one.
## Never takes over the whole tick (returns false), except to replan.
func _tick_navigation(vehicle: Node) -> bool:
	var tram: Train3D = vehicle
	if _route == null or _servicing_visit:
		return false
	_update_switches(tram)
	if _needs_replan:
		_needs_replan = false
		_begin_visit(tram)
		return true
	return false

func _is_drive_valid(vehicle: Node) -> bool:
	var tram: Train3D = vehicle
	if tram.movement == null or tram.movement.derailed:
		_invalid_reason = "The tram derailed."
		return false
	if not tram.movement.is_started:
		_invalid_reason = "The tram stopped at the end of its track."
		return false
	return true

func _drive_invalid_message() -> String:
	return _invalid_reason if not _invalid_reason.is_empty() else super()

## At the stop: standing at the stop target, not at a switch it waits for.
func _has_arrived(vehicle: Node) -> bool:
	var tram: Train3D = vehicle
	return _route != null and not _waiting_for_switch and tram.movement.is_at_stop_target()

## Hold the tram where it is: no traction. The stop target (when there is one) keeps braking it.
func _park(vehicle: Node) -> void:
	var tram: Train3D = vehicle
	tram.movement.speed.target = 0.0

func _transit_mode() -> StringName:
	return EnumInfrDomain.TRAM
#endregion

#region Tram driving
static func _network() -> TramTrackNetwork:
	return Managers.tram_tracks.network if is_instance_valid(Managers.tram_tracks) else null

## Whether a tram with its centre at `front` stands at `place`: same track and direction, and close.
static func _is_at(front: TrackStopPoint, place: TrackStopPoint) -> bool:
	return front.track == place.track and front.direction == place.direction \
		and absf(front.offset - place.offset) <= AT_STOP_METRES

## Start driving `route` to `place`: stop target there, full speed, brakes off.
func _assign_route(tram: Train3D, route: RailRoutePath, place: TrackStopPoint) -> void:
	_route = route
	_target = place
	_route_origin = tram.movement.get_front_distance()
	_pending = route.switch_settings.duplicate()
	_waiting_for_switch = false
	tram.movement.set_stop_target(place)
	_update_switches(tram)
	tram.movement.speed.brake_applied = false
	tram.movement.speed.target = 1.0
	if not tram.movement.is_started:
		tram.movement.start()

## Walk the pending switches in route order: drop those passed, set those within reach, and wait in
## front of the first one that is wrong and occupied (the switches behind it can wait too).
func _update_switches(tram: Train3D) -> void:
	var travelled: float = tram.movement.get_front_distance() - _route_origin
	var reach: float = tram.movement.get_stopping_distance() + SWITCH_LOOKAHEAD_METRES
	while not _pending.is_empty() and _pending[0].metres_from_start < travelled:
		if not _pending[0].is_set():
			_needs_replan = true
		_pending.pop_front()
	var blocked: RailRoutePath.SwitchSetting = null
	for setting: RailRoutePath.SwitchSetting in _pending:
		if setting.metres_from_start - travelled > reach:
			break
		if setting.is_set():
			continue
		if TramPlanExecutor.is_fork_free(setting.junction, tram):
			setting.junction.set_connected_track(setting.movable_track_num)
		else:
			blocked = setting
			break
	if blocked != null:
		var clearance: float = SWITCH_CLEARANCE_METRES + RailSignalBlocks.half_length(tram.locomotive)
		tram.movement.set_stop_target(blocked.waiting_point(clearance))
		if not _waiting_for_switch:
			_waiting_for_switch = true
			status = "Waiting for a switch on the way to point %d" % (current_point + 1)
	elif _waiting_for_switch:
		_waiting_for_switch = false
		tram.movement.set_stop_target(_target)
		status = _driving_status()

## Whether `junction` can be switched now without derailing anyone: no train or tram (including
## `own`, which may not be registered in GlobalState.trains, e.g. in tests) has a body on it.
static func is_fork_free(junction: RailJunctionData, own: Train3D = null) -> bool:
	var trains: Array = GlobalState.trains.duplicate()
	if own != null and not trains.has(own):
		trains.append(own)
	for train: Variant in trains:
		if not is_instance_valid(train) or train.movement == null:
			continue
		var path: ActiveRailVehiclePath = train.movement.get_active_path()
		if is_instance_valid(path) and path.occupies_fork(junction):
			return false
	return true
#endregion
