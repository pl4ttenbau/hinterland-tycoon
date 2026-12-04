## Serving a line's stop by hand (lines plan step 6e): the player drives a bus or tram that runs on a
## line, stops at one of the line's stops and picks "Open Doors" in the radial menu (step 6f).
## Passengers then get off and on exactly as for the line's automatic vehicles
## (PassengerTransitManager.serve_stop(), same rules, payment and reach check).
##
## Why by hand at all: a line counts in the passenger network even while nothing runs on it, so the
## player can promise a connection and drive it themselves ("I go on this line now"). The user chose an
## explicit action over serving automatically whenever the vehicle stands at a stop, so stopping at a
## stop to look around, or to load cargo by hand, never moves passengers by surprise.
##
## While the player drives, the vehicle's plan keeps running in the background without driving
## (AbstractRoutePlanExecutor.tick() pauses). Serving a stop by hand also moves the plan on: it
## restarts from the point after the served stop, from where the vehicle stands, so when the player
## gets out the vehicle carries on along the line from here (user's choice) instead of driving back to
## where it was when the player took over.
##
## One static class per multi-step operation, like LineAssignment and VehicleScrapper.
class_name HandStopService extends RefCounted


## The line stop `vehicle` can serve right now: {"stop": AbstractStation, "point": plan point index,
## "visit": visit of its passenger route}, or {"error": why not}. Of several stops in reach (one place
## served on the way out and back), the one the plan reaches next counts.
static func find(vehicle: Node) -> Dictionary:
	if not is_instance_valid(vehicle):
		return {"error": "The vehicle is no longer available."}
	var line: TransitLine = LineAssignment.line_of(vehicle)
	if line == null:
		return {"error": "This vehicle runs on no line."}
	var execution: AbstractRoutePlanExecutor = vehicle.plan_execution
	if not execution.running:
		return {"error": "%s is not running on this vehicle: start it again first." % line.display_name()}
	var transit: PassengerTransitManager = Managers.passenger_transit
	var route: TransitRoute = transit.route_of(vehicle) if is_instance_valid(transit) else null
	if route == null:
		return {"error": "%s has no stops where passengers get on and off." % line.display_name()}
	if RouteTransferService.speed_of(vehicle) > RouteTransferService.MAX_SERVICE_SPEED:
		return {"error": "Stop the vehicle first."}
	var at: Vector3 = InventoryEndpoint.of_vehicle(vehicle).position()
	var stops: Dictionary = Managers.interchanges.stops_by_num if is_instance_valid(Managers.interchanges) else {}
	var size: int = execution.plan_size()
	var best: Dictionary = {}
	var best_ahead: int = size
	for index: int in route.point_visits:
		var point: RoutePoint = execution.plan_point(index)
		var stop: AbstractStation = stops.get(point.target_num) if point != null else null
		if stop == null or not _in_reach(at, stop):
			continue
		# How many points ahead of the plan's progress this stop lies, so the next one wins.
		var ahead: int = posmod(index - execution.current_point, size)
		if ahead < best_ahead:
			best_ahead = ahead
			best = {"stop": stop, "point": index, "visit": route.visit_of_point(index)}
	if best.is_empty():
		return {"error": "No stop of %s within %d m." % [line.display_name(), roundi(InventoryTransferService.REACH_METRES)]}
	return best


## Let passengers off and on at the line stop `vehicle` stands at, then move its plan on past that
## stop. The result's error says why nothing happened (no line, moving, no stop in reach, ...).
static func serve(vehicle: Node) -> PassengerServiceResult:
	var found: Dictionary = find(vehicle)
	if found.has("error"):
		var refused := PassengerServiceResult.new()
		refused.error = found.error
		return refused
	var transit: PassengerTransitManager = Managers.passenger_transit
	var result: PassengerServiceResult = transit.serve_stop(vehicle, found.stop, transit.route_of(vehicle), found.visit)
	if result.error.is_empty():
		_move_on(vehicle, found.point)
	return result


## Take `vehicle`, which the player drives, off its line (lines plan 6g, "Take off line"): the doors
## open one last time and everybody gets out at the line stop in reach (those at their target
## arrive and pay, the rest wait there for another way), then the vehicle leaves the line and its
## plan stops, so it is the player's own vehicle again and does not drive off on the line's route
## when they get out. A vehicle with nobody on board can leave anywhere; with passengers on board
## it must stand at one of the line's stops, else this refuses and changes nothing. Passengers
## who find no room at the stop stay on board, as cargo the player now unloads by hand.
static func leave_line(vehicle: Node) -> PassengerServiceResult:
	var result := PassengerServiceResult.new()
	var line: TransitLine = LineAssignment.line_of(vehicle) if is_instance_valid(vehicle) else null
	if line == null:
		result.error = "This vehicle runs on no line."
		return result
	var vehicle_end: InventoryEndpoint = InventoryEndpoint.of_vehicle(vehicle)
	if vehicle_end.available() and vehicle_end.inventory().storage.total_passengers > 0:
		var found: Dictionary = find(vehicle)
		if found.has("error"):
			var moving: bool = found.error == "Stop the vehicle first."
			result.error = found.error if moving else "Stop at a stop of %s first, so your passengers can get out." % line.display_name()
			return result
		result = _everybody_out(vehicle_end, found.stop)
		if not result.error.is_empty():
			return result
	LineAssignment.release(vehicle)
	vehicle.plan_execution.stop(vehicle, "Taken off %s" % line.display_name())
	return result


## Move every passenger from the vehicle to `stop`, as many as fit there.
static func _everybody_out(vehicle_end: InventoryEndpoint, stop: AbstractStation) -> PassengerServiceResult:
	var result := PassengerServiceResult.new()
	var stop_end: InventoryEndpoint = InventoryEndpoint.from_node(stop.get_inventory_view())
	for stack: InventoryStack in vehicle_end.inventory().stacks(true):
		var off: InventoryTransferOutcome = InventoryTransferService.transfer_maximum(vehicle_end, stop_end, stack)
		if off.completes_trip:
			result.completed += roundi(off.moved)
		else:
			result.changing += roundi(off.moved)
		result.error = off.error
		if not result.error.is_empty():
			return result
	return result


## Show `note` floating up above `vehicle` (over a tram's locomotive, the part the player sits in);
## `refused` for a reason why something could not be done.
static func tell(vehicle: Node, note: String, refused: bool = false) -> void:
	if not is_instance_valid(vehicle):
		return
	var site: Node3D = InventoryEndpoint.access_point_of(vehicle)
	SignalBus.place_note.emit(note, site if site != null else vehicle as Node3D, refused)


## What the player is told after opening the doors: why nothing happened, else who got off and on
## ("3 off · 5 on"; those changing to another line count as off).
static func summary(result: PassengerServiceResult) -> String:
	if not result.error.is_empty():
		return result.error
	var off: int = result.completed + result.changing
	if off == 0 and result.boarded == 0:
		return "Nobody gets on or off"
	return "%d off · %d on" % [off, result.boarded]


## The plan carries on from the point after `served`: restarted there, so the way to it is planned
## from where the vehicle stands now. Past the end, a repeating plan starts over; any other plan is
## done, as it would be for an automatic vehicle.
static func _move_on(vehicle: Node, served: int) -> void:
	var execution: AbstractRoutePlanExecutor = vehicle.plan_execution
	var next: int = served + 1
	if next >= execution.plan_size():
		if not vehicle.route_plan.repeat_route:
			execution.stop(vehicle, "Plan complete")
			return
		next = 0
	execution.start(vehicle, next)


## Whether the stop's passenger stock is within the reach of a transfer from `at`.
static func _in_reach(at: Vector3, stop: AbstractStation) -> bool:
	var stop_end: InventoryEndpoint = InventoryEndpoint.from_node(stop.get_inventory_view())
	return stop_end.available() and stop_end.position().is_finite() \
		and at.distance_to(stop_end.position()) <= InventoryTransferService.REACH_METRES
