## Drives a Train3D (a tram or a railway train) along its RoutePlan on rails: what both have in common,
## split out of TramPlanExecutor in train routing step 4a (2026-12-06). The visit order, servicing and
## passenger registration come from AbstractRoutePlanExecutor; finding the way to a point is the
## subclass's business (TramPlanExecutor on the tram network, TrainPlanExecutor on railway track).
##
## How one section is driven, once the subclass has found its RailRoutePath (_assign_route()):
##   1. The train drives at full speed. When it is to stand at the point, the point is its stop target
##      and TrainMovement brakes its leading vehicle's centre to a stand there on the normal service
##      curve. When it is only to pass the point (a railway marker), there is no stop target and the
##      point counts as reached once the train's front has run the whole route.
##   2. Switches are set one by one as the train comes near them, not all at departure: another train
##      may need a switch the other way in between, and setting a switch with a train standing on it
##      would derail that train (ActiveRailVehiclePath._on_fork_changed()). A switch that is occupied
##      when the train needs it makes the train wait in front of it until it is free.
##   3. If the train ran past a switch that was set wrong anyway (it came too fast to wait), the section
##      is planned afresh from where the train is now.
## Red signals need nothing here: TrainMovement stops in front of them by itself (RailSignalBlocks).
@abstract
class_name AbstractRailPlanExecutor extends AbstractRoutePlanExecutor

## Set a switch once it is this far beyond the train's stopping distance: early enough to wait in front
## of it when it is occupied, late enough not to block it for other trains long before.
const SWITCH_LOOKAHEAD_METRES: float = 30.0
## While waiting for a switch the train's nose stays this far short of it.
const SWITCH_CLEARANCE_METRES: float = 2.0
## A train whose centre is this close to a place (same track, same direction) is at it.
const AT_STOP_METRES: float = 1.0

## The way being driven to the current point, or null.
var _route: RailRoutePath = null
## Where the train is to stand at (or pass) the current point.
var _target: TrackStopPoint = null
## Whether the train stands at _target (a stop target) or only passes it.
var _stop_at_target: bool = true
## The movement's front distance when _route was planned, to measure how far along it the train is.
var _route_origin: float = 0.0
## Switches of _route the train has not passed yet, in route order.
var _pending: Array[RailRoutePath.SwitchSetting] = []
## The train stands (or brakes) in front of an occupied switch instead of driving to _target.
var _waiting_for_switch: bool = false
## The train passed a switch set the wrong way: plan the section again from where it is.
var _needs_replan: bool = false
## Why the drive became impossible, for _drive_invalid_message().
var _invalid_reason: String = ""

#region Hooks for rail subclasses
## The word for the vehicle in messages: "tram", "train".
@abstract func _vehicle_noun() -> String
#endregion

#region Driving hooks
func _plan_of(vehicle: Node) -> RoutePlan:
	return (vehicle as Train3D).route_plan

## Forget the section and let the train brake to a stand, unless the player drives it.
func _reset_driving(vehicle: Node) -> void:
	_route = null
	_target = null
	_stop_at_target = true
	_pending.clear()
	_waiting_for_switch = false
	_needs_replan = false
	_invalid_reason = ""
	var train: Train3D = vehicle
	if not is_instance_valid(train) or train.movement == null:
		return
	train.movement.clear_stop_target()
	if not train.player_driving:
		train.movement.speed.target = 0.0

## Pending switches first: set those coming near, wait for occupied ones, replan after a wrong one.
## Never takes over the whole tick (returns false), except to replan.
func _tick_navigation(vehicle: Node) -> bool:
	var train: Train3D = vehicle
	if _route == null or _servicing_visit:
		return false
	_update_switches(train)
	if _needs_replan:
		_needs_replan = false
		_begin_visit(train)
		return true
	return false

func _is_drive_valid(vehicle: Node) -> bool:
	var train: Train3D = vehicle
	if train.movement == null or train.movement.derailed:
		_invalid_reason = "The %s derailed." % _vehicle_noun()
		return false
	if not train.movement.is_started:
		_invalid_reason = "The %s stopped at the end of its track." % _vehicle_noun()
		return false
	return true

func _drive_invalid_message() -> String:
	return _invalid_reason if not _invalid_reason.is_empty() else super()

## At the point: standing at the stop target, not at a switch it waits for; or, when only passing,
## the front has run the whole route.
func _has_arrived(vehicle: Node) -> bool:
	var train: Train3D = vehicle
	if _route == null or _waiting_for_switch:
		return false
	if not _stop_at_target:
		return train.movement.get_front_distance() - _route_origin >= _route.length - AT_STOP_METRES
	return train.movement.is_at_stop_target()

## Hold the train where it is: no traction. The stop target (when there is one) keeps braking it.
func _park(vehicle: Node) -> void:
	var train: Train3D = vehicle
	train.movement.speed.target = 0.0
#endregion

#region Way being driven
## The way to the current point, or null while there is none (standing at a point, not running).
func current_way() -> RailRoutePath:
	return _route

## Metres `train` has gone along current_way().
func metres_driven(train: Train3D) -> float:
	return clampf(train.movement.get_front_distance() - _route_origin, 0.0, _route.length) if _route != null else 0.0
#endregion

#region Rail driving
## Whether a train with its centre at `front` stands at `place`: same track and direction, and close.
static func _is_at(front: TrackStopPoint, place: TrackStopPoint) -> bool:
	return front.track == place.track and front.direction == place.direction \
		and absf(front.offset - place.offset) <= AT_STOP_METRES

## Start driving `route` to `place`: full speed, brakes off, with `place` as the stop target when the
## train is to stand there (`stop_there`), else none. Only switches short of `until_metres` along the
## route are set (a train that turns on the way drives only to the turn, TrainPlanExecutor).
func _assign_route(train: Train3D, route: RailRoutePath, place: TrackStopPoint, stop_there: bool = true,
		until_metres: float = INF) -> void:
	_route = route
	_target = place
	_stop_at_target = stop_there
	_route_origin = train.movement.get_front_distance()
	_pending.clear()
	for setting: RailRoutePath.SwitchSetting in route.switch_settings:
		if setting.metres_from_start < until_metres:
			_pending.append(setting)
	_waiting_for_switch = false
	# A vehicle just bought may still be rolling out of its depot. The end of the rollout would set the
	# speed target to zero and leave it standing there with its plan "running", so the plan takes over.
	train.movement.cancel_rollout()
	_aim(train)
	_update_switches(train)
	train.movement.speed.brake_applied = false
	train.movement.speed.target = 1.0
	if not train.movement.is_started:
		train.movement.start()

## Point the movement at the current target: the stop target when standing there, none when passing.
func _aim(train: Train3D) -> void:
	if _stop_at_target:
		train.movement.set_stop_target(_target)
	else:
		train.movement.clear_stop_target()

## Walk the pending switches in route order: drop those passed, set those within reach, and wait in
## front of the first one that is wrong and occupied (the switches behind it can wait too).
## A switch already under the train's own nose can neither be set (that would derail it) nor waited for
## (the train itself occupies it, so it would wait forever). This happens at depots right in front of a
## switch. The train then runs over it the way it is set, and the section is planned afresh behind it.
func _update_switches(train: Train3D) -> void:
	var travelled: float = train.movement.get_front_distance() - _route_origin
	var reach: float = train.movement.get_stopping_distance() + SWITCH_LOOKAHEAD_METRES
	while not _pending.is_empty() and _pending[0].metres_from_start < travelled:
		if not _pending[0].is_set():
			_needs_replan = true
		_pending.pop_front()
	var half_length: float = RailSignalBlocks.half_length(train.locomotive)
	var blocked: RailRoutePath.SwitchSetting = null
	for setting: RailRoutePath.SwitchSetting in _pending:
		if setting.metres_from_start - travelled > reach:
			break
		if setting.is_set():
			continue
		if AbstractRailPlanExecutor.is_fork_free(setting.junction, train):
			setting.junction.set_connected_track(setting.movable_track_num)
		else:
			# The same margin as TrainMovement.occupies_path_distance().
			if setting.metres_from_start - travelled > half_length + 0.01:
				blocked = setting
			break
	if blocked != null:
		train.movement.set_stop_target(blocked.waiting_point(SWITCH_CLEARANCE_METRES + half_length))
		if not _waiting_for_switch:
			_waiting_for_switch = true
			status = "Waiting for a switch on the way to point %d" % (current_point + 1)
	elif _waiting_for_switch:
		_waiting_for_switch = false
		_aim(train)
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
