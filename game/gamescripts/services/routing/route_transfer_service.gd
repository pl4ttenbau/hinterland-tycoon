## Execute one stop action through shared inventory transactions. Route driving,
## action ordering and UI editing remain separate from stock-transfer policy.
##
## Shared by buses (RoadVehicle3D), trams and railway trains (Train3D): all carry one inventory on the
## vehicle node itself, so the transfer is the same. Buses and trams serve road stops, trains rail stops
## (train routing step 7). Only "is it standing still under automatic
## control" and "what can it carry" are read differently; service_block_reason() and capacity_of()
## hide that. Was RoadRouteTransferService until tram routes step 4 (2026-11-27).
class_name RouteTransferService extends RefCounted

## Metres per second: slower than this counts as standing at the stop.
const MAX_SERVICE_SPEED: float = 0.5

static func execute(vehicle: Node, point: RoutePoint,
		action: RouteAction, stops: Dictionary) -> RouteTransferResult:
	var result := RouteTransferResult.new()
	result.error = _validate_action(vehicle, point, action, stops)
	if not result.error.is_empty():
		return result
	var stop: AbstractStation = stops[point.target_num]
	var vehicle_end: InventoryEndpoint = InventoryEndpoint.of_vehicle(vehicle)
	var stop_end: InventoryEndpoint = InventoryEndpoint.from_node(stop.get_inventory_view())
	result.error = InventoryTransferService.validate_access(vehicle_end, stop_end)
	if not result.error.is_empty():
		return result
	var source: InventoryEndpoint = stop_end if action.kind == RouteAction.Kind.LOAD else vehicle_end
	var target: InventoryEndpoint = vehicle_end if action.kind == RouteAction.Kind.LOAD else stop_end
	_execute_stacks(source, target, action, action.destination_ids(stops), result)
	return result

## Validate live references as well as the frozen plan: infrastructure or a
## passenger destination may have been removed since the vehicle departed.
static func _validate_action(vehicle: Node, point: RoutePoint,
		action: RouteAction, stops: Dictionary) -> String:
	var blocked: String = RouteTransferService.service_block_reason(vehicle)
	if not blocked.is_empty():
		return blocked
	if point == null or point.kind != RoutePoint.Kind.STOP or not stops.get(point.target_num) is AbstractStation:
		return "The transfer stop is no longer available."
	if action == null:
		return "Missing transfer action."
	return action.validate(GameTypes.resource_types, stops, RouteTransferService.capacity_of(vehicle))

## Why `vehicle` cannot be serviced automatically right now, or "" when it can: it must still exist,
## stand still and not be driven by the player.
static func service_block_reason(vehicle: Node) -> String:
	if not is_instance_valid(vehicle) or not vehicle.is_inside_tree():
		return "Vehicle is no longer available."
	if RouteTransferService.is_player_driving(vehicle) or RouteTransferService.speed_of(vehicle) > MAX_SERVICE_SPEED:
		return "Stop the vehicle and release manual control before servicing."
	return ""

## Whether the player drives `vehicle` by hand (sits in it).
static func is_player_driving(vehicle: Node) -> bool:
	if vehicle is RoadVehicle3D:
		return vehicle.player_driving
	if vehicle is Train3D:
		return vehicle.player_driving
	return false

## Current speed in metres per second.
static func speed_of(vehicle: Node) -> float:
	if vehicle is RoadVehicle3D:
		return vehicle.current_velocity().length()
	if vehicle is Train3D:
		return vehicle.movement.speed_mps if vehicle.movement != null else 0.0
	return 0.0

## What `vehicle` carries, from its catalog type: a road vehicle's own capacity, a train's (tram's)
## leading vehicle's. A consist's capacity amounts add up in its inventory (Train3D.refresh_capacity()),
## but the goods category, which route validation checks, is the leading vehicle's. Null if unknown.
static func capacity_of(vehicle: Node) -> GoodsCapacity:
	if vehicle is RoadVehicle3D:
		return vehicle.vehicle_obj.veh_type.capacity if vehicle.vehicle_obj != null and vehicle.vehicle_obj.veh_type != null else null
	if vehicle is Train3D:
		for car: RailVehicle3D in vehicle.vehicles:
			if is_instance_valid(car) and car.vehicle_obj != null and car.vehicle_obj.veh_type != null and car.vehicle_obj.veh_type.capacity != null:
				return car.vehicle_obj.veh_type.capacity
	return null

## Snapshot rows in stable resource/destination order. Read available quantities
## again for each transfer; change signals may update inventory between rows.
static func _execute_stacks(source: InventoryEndpoint, target: InventoryEndpoint,
		action: RouteAction, destinations: Array[int], result: RouteTransferResult) -> void:
	var rows: Array[InventoryStack] = source.inventory().stacks(false)
	rows.append_array(source.inventory().stacks(true))
	for stack: InventoryStack in rows:
		var good: BaseGoodsType = GameTypes.resource_types.get(stack.good_key)
		if not action.matches(good, stack.destination_interchange, destinations):
			continue
		result.error = _move_stack(source, target, stack, result)
		if not result.error.is_empty():
			return

## Service the selected batch once. The shared transfer service handles both
## arrivals and intermediate unloads, including their different capacity rules.
static func _move_stack(source: InventoryEndpoint, target: InventoryEndpoint,
		stack: InventoryStack, result: RouteTransferResult) -> String:
	var outcome: InventoryTransferOutcome = InventoryTransferService.transfer_maximum(source, target, stack)
	result.moved += outcome.moved
	if outcome.completes_trip:
		result.completed_passengers += outcome.moved
	return outcome.error
