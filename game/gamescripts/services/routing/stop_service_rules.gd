## What a vehicle loads and unloads at each point of its route, for points the player left on AUTO
## (EnumStopService). The idea: the game already knows what each stop needs, so the player shouldn't
## have to spell it out stop by stop.
## - Unload: the goods that an industry connected to the stop takes as input (wanted_goods()).
## - Load: the goods that some point further along the route unloads, AUTO or CUSTOM. Goods nobody on
##   the route takes stay at the station, so vehicles don't carry them round in circles. Nor does a
##   stop load what it unloads itself.
## - Passengers: automatic passenger service (PassengerTransitManager), as the RoutePoint
##   .serve_passengers checkbox does, wherever the stop belongs to an interchange.
## Everything is filtered by what the vehicle carries: a tanker gets only liquids, a bus only
## passengers.
##
## CUSTOM points use the player's actions unchanged, PASS_THROUGH points serve nothing. Either way
## service_at() gives the executor one answer in the same form (Service), and the transfer itself
## stays with RouteTransferService.
##
## "Further along" is in plan order: up to the end of the plan, and round to the points before this
## one when the route repeats (a vehicle on a loop reaches every other point again).
##
## Pure rules: reads plans, stops and their industry connections, no vehicles or inventories, so
## the route dialog can show what AUTO would do before anything drives.
class_name StopServiceRules extends RefCounted

## What happens at one route point: passengers first, then the actions in order (unload, then load).
class Service extends RefCounted:
	var serve_passengers: bool = false
	var actions: Array[RouteAction] = []

	## Whether the vehicle has to stop and work here at all.
	func is_empty() -> bool:
		return not serve_passengers and actions.is_empty()

## What the vehicle (carrying `capacity`, null if unknown) does at point `index` of `plan`. `stops`
## by number, as everywhere in routing; `catalog` the goods types by key.
static func service_at(plan: RoutePlan, index: int, stops: Dictionary, capacity: GoodsCapacity, catalog: Dictionary = GameTypes.resource_types) -> Service:
	var service := Service.new()
	var point: RoutePoint = plan.points[index]
	match point.service:
		EnumStopService.PASS_THROUGH:
			return service
		EnumStopService.AUTO:
			if point.kind != RoutePoint.Kind.STOP:
				return service
			var unload: Array[StringName] = _carried(unloaded_goods(plan, index, stops, catalog), capacity, catalog)
			var load: Array[StringName] = _carried(loaded_goods(plan, index, stops, catalog), capacity, catalog)
			if not unload.is_empty():
				service.actions.append(_action(RouteAction.Kind.UNLOAD, unload))
			if not load.is_empty():
				service.actions.append(_action(RouteAction.Kind.LOAD, load))
			service.serve_passengers = serves_passengers(point, stops, capacity)
		_:
			service.serve_passengers = serves_passengers(point, stops, capacity)
			service.actions = point.actions.duplicate()
	return service

## Whether passengers board and alight automatically at `point` for a vehicle carrying `capacity`:
## CUSTOM as its checkbox says (validated when the plan starts), AUTO wherever the stop belongs to an
## interchange and the vehicle carries passengers, PASS_THROUGH never. The one answer for the executor
## and for the passengers' route (RouteTransitBuilder), so both always agree on where a vehicle serves.
## An unknown vehicle (null capacity, e.g. a line without vehicles yet) might carry passengers, just
## as _carried() keeps every good for it: otherwise the route dialog would show a line's AUTO stops
## loading cargo but never serving passengers, whatever buses the line gets later.
static func serves_passengers(point: RoutePoint, stops: Dictionary, capacity: GoodsCapacity) -> bool:
	if point == null:
		return false
	match point.service:
		EnumStopService.PASS_THROUGH:
			return false
		EnumStopService.AUTO:
			return (capacity == null or capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER) \
				and RouteTransitBuilder.stop_interchange(point, stops) >= 0
	return point.serve_passengers

## The goods (not passengers) unloaded at point `index`, whatever the vehicle carries: AUTO the
## stop's wanted goods, CUSTOM the goods of its unload actions, PASS_THROUGH none.
static func unloaded_goods(plan: RoutePlan, index: int, stops: Dictionary, catalog: Dictionary = GameTypes.resource_types) -> Array[StringName]:
	var point: RoutePoint = plan.points[index]
	match point.service:
		EnumStopService.PASS_THROUGH:
			return []
		EnumStopService.AUTO:
			var stop: AbstractStation = stops.get(point.target_num) if point.kind == RoutePoint.Kind.STOP else null
			return wanted_goods(stop, catalog)
	return _action_goods(point, RouteAction.Kind.UNLOAD, catalog)

## The goods (not passengers) loaded at point `index`, whatever the vehicle carries: AUTO what a
## point further along unloads, minus what this point unloads itself; CUSTOM the goods of its load
## actions; PASS_THROUGH none.
static func loaded_goods(plan: RoutePlan, index: int, stops: Dictionary, catalog: Dictionary = GameTypes.resource_types) -> Array[StringName]:
	var point: RoutePoint = plan.points[index]
	match point.service:
		EnumStopService.PASS_THROUGH:
			return []
		EnumStopService.AUTO:
			if point.kind != RoutePoint.Kind.STOP:
				return []
			var here: Array[StringName] = unloaded_goods(plan, index, stops, catalog)
			var found: Array[StringName] = []
			for later: int in points_after(plan, index):
				for key: StringName in unloaded_goods(plan, later, stops, catalog):
					if not here.has(key) and not found.has(key):
						found.append(key)
			_sort_keys(found)
			return found
	return _action_goods(point, RouteAction.Kind.LOAD, catalog)

## The indices of the points the vehicle reaches after point `index`, in order: the rest of the plan,
## then, on a repeating route, the points before `index`.
static func points_after(plan: RoutePlan, index: int) -> Array[int]:
	var after: Array[int] = []
	for later: int in range(index + 1, plan.points.size()):
		after.append(later)
	if plan.repeat_route:
		for earlier: int in range(0, index):
			after.append(earlier)
	return after

## The goods (not passengers) that the industries connected to `stop` take as inputs, sorted. A stop
## in an interchange shares the interchange's connections, as the station dialog shows them.
static func wanted_goods(stop: AbstractStation, catalog: Dictionary = GameTypes.resource_types) -> Array[StringName]:
	return _industry_goods(stop, true, catalog)

## The goods (not passengers) that the industries connected to `stop` produce, sorted; connections
## as in wanted_goods(). AUTO doesn't load by them (it loads what someone further along takes), but
## the stop service dialog lists them first, since they are what a vehicle can pick up here.
static func produced_goods(stop: AbstractStation, catalog: Dictionary = GameTypes.resource_types) -> Array[StringName]:
	return _industry_goods(stop, false, catalog)

## The inputs (`inputs`) or outputs of the industries connected to `stop`, sorted, without passengers.
static func _industry_goods(stop: AbstractStation, inputs: bool, catalog: Dictionary) -> Array[StringName]:
	var found: Array[StringName] = []
	if stop == null:
		return found
	var connections: StationConnections = stop.interchange.connections if stop.interchange != null else stop.connections
	if connections == null:
		return found
	for connection: StationIndustryConnection in connections.industries:
		var industry: IndustryData = connection.industry if connection != null else null
		if industry == null or industry.ind_type == null:
			continue
		for transformed: TransformedGood in (industry.ind_type.requires if inputs else industry.ind_type.produces):
			var key := StringName(transformed.res_key)
			var good: BaseGoodsType = catalog.get(key)
			if transformed.res_modifier > 0.0 and good != null and not good.is_passenger() and not found.has(key):
				found.append(key)
	_sort_keys(found)
	return found

## The goods (not passengers) named by `point`'s actions of `kind`, in order of first mention.
static func _action_goods(point: RoutePoint, kind: RouteAction.Kind, catalog: Dictionary) -> Array[StringName]:
	var found: Array[StringName] = []
	for action: RouteAction in point.actions:
		if action == null or action.kind != kind:
			continue
		for key: StringName in action.goods:
			var good: BaseGoodsType = catalog.get(key)
			if good != null and not good.is_passenger() and not found.has(key):
				found.append(key)
	return found

## The goods of `keys` that a vehicle with `capacity` can carry; all of them when it's unknown.
static func _carried(keys: Array[StringName], capacity: GoodsCapacity, catalog: Dictionary) -> Array[StringName]:
	if capacity == null:
		return keys
	var carried: Array[StringName] = []
	for key: StringName in keys:
		var good: BaseGoodsType = catalog.get(key)
		if good != null and good.res_cat == capacity.goods_cat:
			carried.append(key)
	return carried

## Sorts goods keys alphabetically. Array.sort() on StringNames doesn't: it compares them by
## identity, so the order would change from run to run.
static func _sort_keys(keys: Array[StringName]) -> void:
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))

static func _action(kind: RouteAction.Kind, goods: Array[StringName]) -> RouteAction:
	var action := RouteAction.new()
	action.kind = kind
	action.goods = goods
	return action
