## Puts vehicles on transit lines and takes them off again: the link between the lines (LineStore,
## data) and the vehicles that drive them (RoadVehicle3D / Train3D with their plan executors).
##
## A vehicle on a line keeps working like any vehicle on an automatic route: it drives its own
## route_plan with its own executor. Assigning just makes that plan a copy of the line's plan and
## marks the vehicle with the line's number (`line_num`), so:
## - the executors need no change, and a vehicle the player takes over by hand resumes as usual;
## - editing the line later (Line Manager) changes nothing under a running vehicle until the line
##   hands its vehicles the new plan;
## - releasing a vehicle leaves it driving that copy as its own route, nothing jumps or stops.
##
## Which vehicles a line has is read from the vehicles (vehicles_of()), not kept in the store, so a
## sold or freed vehicle drops out by itself and there is no second list to keep in sync.
##
## Spacing the vehicles out along the line comes later (lines plan step 4).
class_name LineAssignment extends RefCounted


## Why `vehicle` can't run on `line` now, or "" when it can: the vehicle kind must match the line's
## mode, and the line's plan must be drivable by this vehicle (its executor's own check).
static func assign_error(vehicle: Node, line: TransitLine) -> String:
	if not is_instance_valid(vehicle):
		return "The vehicle is no longer available."
	if line == null:
		return "The line is no longer available."
	var mode: StringName = mode_of(vehicle)
	if mode.is_empty():
		return "Only buses, trucks, trams and trains can run on lines."
	if mode != line.mode:
		return "%s is for %s." % [line.display_name(), LineAssignment.mode_vehicles(line.mode)]
	return vehicle.plan_execution.validate(vehicle, line.plan)


## Put `vehicle` on `line` and start it: its plan becomes a copy of the line's, its old plan and any
## running drive are dropped. Returns "" on success, else why not (nothing is changed then).
static func assign(vehicle: Node, line: TransitLine) -> String:
	var error: String = assign_error(vehicle, line)
	if not error.is_empty():
		return error
	var previous_plan: RoutePlan = vehicle.route_plan
	var previous_line: int = vehicle.line_num
	vehicle.plan_execution.stop(vehicle)
	vehicle.route_plan = line.plan.duplicate(true)
	vehicle.line_num = line.num
	if not vehicle.plan_execution.start(vehicle):
		# The check above is the executor's own, so this only happens when the world changed in
		# between; leave the vehicle as it was rather than half on the line.
		error = vehicle.plan_execution.status
		vehicle.route_plan = previous_plan
		vehicle.line_num = previous_line
	return error


## Take `vehicle` off its line. It keeps driving its copy of the line's plan as its own route; the
## player can stop or change it like any route.
static func release(vehicle: Node) -> void:
	if is_instance_valid(vehicle):
		vehicle.line_num = 0
		# Its route stops counting as the line's and counts as its own again, and the line has one
		# vehicle less (headway): the passenger network can't see line_num change, so tell it.
		if is_instance_valid(Managers.passenger_transit):
			Managers.passenger_transit.invalidate()


## The line `vehicle` runs on, or null (own route, or its line was removed).
static func line_of(vehicle: Node, lines: LineStore = Managers.lines) -> TransitLine:
	if not is_instance_valid(vehicle) or lines == null or vehicle.get("line_num") == null or vehicle.line_num == 0:
		return null
	return lines.get_by_num(vehicle.line_num)


## The vehicles running on `line`, in the order route_vehicles() lists them.
static func vehicles_of(line: TransitLine) -> Array[Node]:
	var found: Array[Node] = []
	if line == null:
		return found
	for vehicle: Node in route_vehicles():
		if vehicle.line_num == line.num:
			found.append(vehicle)
	return found


## Remove line `num` from `lines`, releasing its vehicles first (they keep driving their copies as
## own routes). Returns whether there was such a line. Use this rather than LineStore.remove(), which
## only drops the data.
static func remove_line(num: int, lines: LineStore = Managers.lines) -> bool:
	if lines == null:
		return false
	var line: TransitLine = lines.get_by_num(num)
	if line == null:
		return false
	for vehicle: Node in vehicles_of(line):
		release(vehicle)
	return lines.remove(num)


## The line mode `vehicle` fits: ROAD for buses and trucks, TRAM for trams, RAIL for railway trains
## (train routing step 6), &"" for anything else.
static func mode_of(vehicle: Node) -> StringName:
	if vehicle is RoadVehicle3D:
		return EnumInfrDomain.ROAD
	if vehicle is Train3D:
		return EnumInfrDomain.TRAM if vehicle.locomotive is TramVehicle3D else EnumInfrDomain.RAIL
	return &""


## Who runs on lines of `mode`, for messages: "buses and trucks", "trams", "trains".
static func mode_vehicles(mode: StringName) -> String:
	match mode:
		EnumInfrDomain.TRAM:
			return "trams"
		EnumInfrDomain.RAIL:
			return "trains"
	return "buses and trucks"


## Every live vehicle that can drive a route plan: road vehicles (Managers.vehicles) and trains
## (GlobalState.trains: trams and railway trains). Shared with StopEraser.
static func route_vehicles() -> Array[Node]:
	var found: Array[Node] = []
	var candidates: Array[Node] = []
	if is_instance_valid(Managers.vehicles):
		candidates.append_array(Managers.vehicles.road_vehicles)
	candidates.append_array(GlobalState.trains)
	for vehicle: Node in candidates:
		if is_instance_valid(vehicle) and not found.has(vehicle):
			found.append(vehicle)
	return found
