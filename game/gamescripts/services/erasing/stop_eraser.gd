## Erases a stop (a bus stop or a rail platform) during play. When it was its station's last stop,
## the station (interchange) goes with it.
##
## A stop hangs in several places, and erasing undoes each of them:
## - the catalog, its interchange and its town (InterchangesLoader.unregister_stop(), which also drops
##   an interchange left without stops);
## - its domain's stop loader and 3D view (AbstractStopLoader.remove_stop());
## - the houses and industries it served, which are handed out again among the remaining stations,
##   as after building a stop (StationCreator.create_stop());
## - the buildings the player added to the station (StationFacility3D), which go when the station goes.
##
## Refused while a route plan visits the stop, the vehicle's own plan or the copy it is driving, or
## while a line's route visits it (removal_error()), like a road that a route uses can't be erased: a
## route must never lose a stop under it. No refund: building a stop is an investment.
##
## Goods and passengers waiting at an erased station are lost; at a stop whose station keeps other
## stops they stay, since the stops of a station share one stock. Passengers elsewhere heading for an
## erased station can't get there any more and keep waiting.
class_name StopEraser extends RefCounted

## Why `stop` can't be erased now, or "" when it can.
static func removal_error(stop: AbstractStation) -> String:
	if stop == null:
		return "The stop is no longer available."
	var lines: PackedStringArray = []
	if Managers.lines != null:
		for line: TransitLine in Managers.lines.users_of_stop(stop.num):
			lines.append(line.display_name())
	if not lines.is_empty():
		return "Used by %s. Take the stop out of %s first." % [", ".join(lines), "that line" if lines.size() == 1 else "those lines"]
	var names: PackedStringArray = []
	for vehicle: Node in users(stop):
		names.append(vehicle_name(vehicle))
	if names.is_empty():
		return ""
	return "Used by the route%s of %s. Take the stop out of %s first." % [
		"" if names.size() == 1 else "s", ", ".join(names), "that route" if names.size() == 1 else "those routes"]

## The vehicles whose route plan visits `stop`: buses and trucks (Managers.vehicles) and trains on
## automatic routes, i.e. trams (GlobalState.trains). Counts the plan being driven too.
static func users(stop: AbstractStation) -> Array[Node]:
	var found: Array[Node] = []
	for vehicle: Node in LineAssignment.route_vehicles():
		var plan: RoutePlan = vehicle.get("route_plan")
		var execution: AbstractRoutePlanExecutor = vehicle.get("plan_execution")
		if (plan != null and plan.references_stop(stop.num)) or (execution != null and execution.references_stop(stop.num)):
			found.append(vehicle)
	return found

## Whether erasing `stop` erases its station too (it is the station's last stop, or has none).
static func takes_station(stop: AbstractStation) -> bool:
	return stop.interchange == null or stop.interchange.stops.size() <= 1

## What erasing `stop` throws away, for the confirmation: "Station house, 14 passengers, 6 grains", the
## buildings of a station that goes with this stop and what waits there, or "" when nothing is lost (the station keeps other stops and
## with them its shared stock, or it is empty).
static func loss_summary(stop: AbstractStation) -> String:
	if stop == null or not takes_station(stop):
		return ""
	var stock: GoodsInventory = stop.get_interchange_inventory()
	if stock == null:
		var view: InventoryEntity3D = stop.get_inventory_view()
		stock = view.get_inventory() if is_instance_valid(view) else null
	var parts: PackedStringArray = []
	for facility: StationFacility3D in StationFacilityBuilder.facilities_of(stop.interchange):
		parts.append(facility.type.display_name)
	if stock == null:
		return ", ".join(parts)
	var passengers: float = 0.0
	for row: InventoryStack in stock.stacks(true):
		passengers += row.amount
	if passengers > 0.0:
		parts.append("%d passenger%s" % [roundi(passengers), "" if roundi(passengers) == 1 else "s"])
	var goods: Dictionary[StringName, float] = {}
	for row: InventoryStack in stock.stacks(false):
		goods[row.good_key] = goods.get(row.good_key, 0.0) + row.amount
	for key: StringName in goods:
		var good: BaseGoodsType = GameTypes.resource_types.get(key)
		parts.append("%s %s" % [String.num(goods[key], 1).trim_suffix(".0"), good.get_display_text().to_lower() if good != null else String(key)])
	return ", ".join(parts)

## Erase `stop`. Returns why it couldn't, or "" when it is gone.
static func erase(stop: AbstractStation) -> String:
	var error: String = removal_error(stop)
	if not error.is_empty():
		return error
	var loader: AbstractStopLoader = _loader(stop)
	if not is_instance_valid(Managers.interchanges) or loader == null:
		return "Station services are no longer available."
	# Asked before the stop lets go of its station.
	var facilities: Array[StationFacility3D] = []
	if takes_station(stop):
		facilities = StationFacilityBuilder.facilities_of(stop.interchange)
	Managers.interchanges.unregister_stop(stop)
	for facility: StationFacility3D in facilities:
		StationFacilityBuilder.remove(facility)
	loader.remove_stop(stop)
	# Hand the houses and industries out again among the stations that are left.
	if is_instance_valid(Managers.world_services):
		Managers.world_services.residence_connector.reassign_all_buildings_to_stations()
		Managers.world_services.industry_connector.has_connected = false
		Managers.world_services.industry_connector.connect_industries()
	return ""

## A vehicle as the player knows it: its type's name ("IFA W50"), else its node name.
static func vehicle_name(vehicle: Node) -> String:
	var type: VehicleTypeData = null
	if vehicle is RoadVehicle3D and vehicle.vehicle_obj != null:
		type = vehicle.vehicle_obj.veh_type
	elif vehicle is Train3D and is_instance_valid(vehicle.locomotive) and vehicle.locomotive.vehicle_obj != null:
		type = vehicle.locomotive.vehicle_obj.veh_type
	return type.display_name if type != null and not type.display_name.is_empty() else String(vehicle.name)

static func _loader(stop: AbstractStation) -> AbstractStopLoader:
	match stop.domain():
		EnumInfrDomain.ROAD:
			return Managers.road_stops if is_instance_valid(Managers.road_stops) else null
		EnumInfrDomain.RAIL:
			return Managers.stations if is_instance_valid(Managers.stations) else null
	return null
