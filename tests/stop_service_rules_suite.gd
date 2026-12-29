extends RefCounted
## StopServiceRules: what a vehicle loads and unloads at AUTO points, and that CUSTOM and
## PASS_THROUGH points behave as told.
##
## Fixture: three stops without views. Stop 1 has a farm (no inputs), stop 2 a bakery taking grains
## and milk, stop 3 a sawmill taking lumber. Only stop 2 belongs to an interchange, so only there can
## passengers be served automatically.

var failures: int = 0
var passed: int = 0
var stops: Dictionary = {}
var industries: Array[IndustryData] = []
var old_industries: IndustrySpawner
var spawner: IndustrySpawner
## Stops hold their interchange weakly, so the suite keeps it alive.
var interchange: InterchangeData
var tree: SceneTree

const GRAINS := &"grains"
const MILK := &"milk"
const LUMBER := &"lumber"

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	_setup()
	for test: Callable in [test_wanted_goods, test_produced_goods, test_freight_route, test_route_without_repeat,
			test_capacity_filter, test_passengers, test_custom_points, test_pass_through,
			test_no_load_of_own_goods, test_points_after, test_mode_keys, test_serves_passengers,
			test_transit_route, test_station_names, test_point_labels]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	_teardown()
	print("Stop service rules tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _setup() -> void:
	# IndustryData registers itself with Managers.industries; give it a store of its own.
	old_industries = Managers.industries
	spawner = IndustrySpawner.new()
	tree.root.add_child(spawner)
	Managers.industries = spawner
	_stop(1, _industry("test_farm", RecipeItem.of_dict({}), RecipeItem.of_dict({"grains": 1})))
	var bakery_stop: RoadStationData = _stop(2, _industry("test_bakery", RecipeItem.of_dict({"grains": 2, "milk": 1}), RecipeItem.of_dict({"bread": 1})))
	interchange = InterchangeData.new()
	interchange.num = 20
	interchange.interchange_name = "Bakery station"
	# The stop shares the interchange's connections once it belongs to one.
	interchange.connections.connect_industry(bakery_stop.connections.industries[0].industry)
	bakery_stop.interchange = interchange
	interchange.stops.append(bakery_stop)
	_stop(3, _industry("test_sawmill", RecipeItem.of_dict({"lumber": 1}), RecipeItem.of_dict({"boards": 1})))

func _teardown() -> void:
	for industry: IndustryData in industries:
		GlobalState.industries.erase(industry)
	Managers.industries = old_industries
	spawner.free()

func _industry(key: String, requires: Array[RecipeItem], produces: Array[RecipeItem]) -> IndustryData:
	var recipe := IndustryType.new(key, key, null, 0, requires, produces)
	var industry := IndustryData.new(key, Vector3.ZERO, recipe)
	industries.append(industry)
	return industry

func _stop(id: int, industry: IndustryData) -> RoadStationData:
	var stop := RoadStationData.new(id, "Stop %d" % id)
	stop.connections.connect_industry(industry)
	stops[id] = stop
	return stop

func _point(id: int, service: StringName = EnumStopService.AUTO, actions: Array[RouteAction] = []) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.STOP
	point.target_num = id
	point.service = service
	point.actions = actions
	return point

func _plan(points: Array[RoutePoint], repeat: bool = true) -> RoutePlan:
	var plan := RoutePlan.new()
	plan.points = points
	plan.repeat_route = repeat
	return plan

func _action(kind: RouteAction.Kind, goods: Array[StringName]) -> RouteAction:
	var action := RouteAction.new()
	action.kind = kind
	action.goods = goods
	return action

## The goods of the service's action of `kind`, or [] when it has none.
func _goods(service: StopServiceRules.Service, kind: RouteAction.Kind) -> Array[StringName]:
	for action: RouteAction in service.actions:
		if action.kind == kind:
			return action.goods
	return []

static func freight(category: GoodsType.ResourceCategory) -> GoodsCapacity:
	return GoodsCapacity.of(10, category)
#endregion

func test_wanted_goods() -> bool:
	check(StopServiceRules.wanted_goods(stops[1]).is_empty(), "A farm takes no inputs")
	check(StopServiceRules.wanted_goods(stops[2]) == [GRAINS, MILK], "The bakery stop wants grains and milk, sorted: %s" % [StopServiceRules.wanted_goods(stops[2])])
	check(StopServiceRules.wanted_goods(stops[3]) == [LUMBER], "The sawmill stop wants lumber")
	check(StopServiceRules.wanted_goods(null).is_empty(), "A missing stop wants nothing")
	return true

## What a stop's industries produce, from the interchange's connections where it has one.
func test_produced_goods() -> bool:
	check(StopServiceRules.produced_goods(stops[1]) == [GRAINS], "The farm stop produces grains: %s" % [StopServiceRules.produced_goods(stops[1])])
	check(StopServiceRules.produced_goods(stops[2]) == [&"bread"], "The bakery's interchange produces bread")
	check(StopServiceRules.produced_goods(stops[3]) == [&"boards"], "The sawmill stop produces boards")
	check(StopServiceRules.produced_goods(null).is_empty(), "A missing stop produces nothing")
	return true

## Farm -> bakery and back: grains go on at the farm and come off at the bakery.
func test_freight_route() -> bool:
	var plan := _plan([_point(1), _point(2)])
	var at_farm := StopServiceRules.service_at(plan, 0, stops, null)
	var at_bakery := StopServiceRules.service_at(plan, 1, stops, null)
	check(_goods(at_farm, RouteAction.Kind.LOAD) == [GRAINS, MILK], "The farm loads what the bakery takes: %s" % [_goods(at_farm, RouteAction.Kind.LOAD)])
	check(_goods(at_farm, RouteAction.Kind.UNLOAD).is_empty(), "The farm unloads nothing")
	check(_goods(at_bakery, RouteAction.Kind.UNLOAD) == [GRAINS, MILK], "The bakery unloads its inputs")
	check(_goods(at_bakery, RouteAction.Kind.LOAD).is_empty(), "The bakery loads nothing nobody on the route takes")
	check(at_bakery.actions[0].kind == RouteAction.Kind.UNLOAD, "Unloading comes first")
	check(not at_farm.serve_passengers, "No passenger service without a passenger vehicle")
	return true

## Without repeating, the last stop has nothing after it; with repeating it wraps round.
func test_route_without_repeat() -> bool:
	var once := _plan([_point(2), _point(1)], false)
	check(StopServiceRules.loaded_goods(once, 1, stops).is_empty(), "The farm at the end of a one-way route loads nothing")
	var loop := _plan([_point(2), _point(1)], true)
	check(StopServiceRules.loaded_goods(loop, 1, stops) == [GRAINS, MILK], "On a loop the farm loads for the bakery at the start")
	return true

## A tanker only gets liquids, a freight truck only freight.
func test_capacity_filter() -> bool:
	var plan := _plan([_point(1), _point(2)])
	var tanker := StopServiceRules.service_at(plan, 0, stops, freight(GoodsType.ResourceCategory.LIQUID))
	check(_goods(tanker, RouteAction.Kind.LOAD) == [MILK], "A tanker loads milk only: %s" % [_goods(tanker, RouteAction.Kind.LOAD)])
	var bulk := StopServiceRules.service_at(plan, 0, stops, freight(GoodsType.ResourceCategory.AGGREGATE))
	check(_goods(bulk, RouteAction.Kind.LOAD) == [GRAINS], "A bulk truck loads grains only")
	var truck := StopServiceRules.service_at(plan, 0, stops, freight(GoodsType.ResourceCategory.FREIGHT))
	check(truck.is_empty(), "A box truck has nothing to do at the farm")
	return true

## A bus serves passengers automatically, but only at stops in an interchange, and moves no goods.
func test_passengers() -> bool:
	var plan := _plan([_point(1), _point(2)])
	var bus := freight(GoodsType.ResourceCategory.PASSENGER)
	var at_bakery := StopServiceRules.service_at(plan, 1, stops, bus)
	check(at_bakery.serve_passengers, "A bus serves passengers at a stop in an interchange")
	check(at_bakery.actions.is_empty(), "A bus moves no goods")
	check(StopServiceRules.service_at(plan, 0, stops, bus).is_empty(), "A stop outside any interchange has nothing for a bus")
	return true

## CUSTOM points keep the player's actions, and their unloads count for AUTO points before them.
func test_custom_points() -> bool:
	var unload_lumber := _action(RouteAction.Kind.UNLOAD, [LUMBER])
	var custom := _point(1, EnumStopService.CUSTOM, [unload_lumber])
	custom.serve_passengers = true
	var plan := _plan([_point(3), custom])
	var at_custom := StopServiceRules.service_at(plan, 1, stops, null)
	check(at_custom.actions == [unload_lumber], "A custom point keeps its actions")
	check(at_custom.serve_passengers, "A custom point keeps its passenger checkbox")
	check(StopServiceRules.loaded_goods(plan, 0, stops).is_empty(), "The sawmill doesn't load lumber it unloads itself")
	var feeder := _plan([_point(2), custom])
	check(StopServiceRules.loaded_goods(feeder, 0, stops) == [LUMBER], "An auto stop loads what a custom stop later unloads")
	return true

## A pass-through point serves nothing and takes nothing.
func test_pass_through() -> bool:
	var plan := _plan([_point(1), _point(2, EnumStopService.PASS_THROUGH)])
	check(StopServiceRules.service_at(plan, 1, stops, null).is_empty(), "Passing through serves nothing")
	check(StopServiceRules.loaded_goods(plan, 0, stops).is_empty(), "Nothing is loaded for a stop the vehicle only passes")
	var bus := freight(GoodsType.ResourceCategory.PASSENGER)
	check(not StopServiceRules.service_at(plan, 1, stops, bus).serve_passengers, "Passing through serves no passengers either")
	return true

## Two bakery visits: the first one doesn't load grains for the second, it unloads them itself.
func test_no_load_of_own_goods() -> bool:
	var plan := _plan([_point(2), _point(1), _point(2)])
	check(StopServiceRules.loaded_goods(plan, 0, stops).is_empty(), "A stop doesn't load what it unloads")
	check(StopServiceRules.loaded_goods(plan, 1, stops) == [GRAINS, MILK], "The farm between them loads for the bakery")
	return true

func test_points_after() -> bool:
	var plan := _plan([_point(1), _point(2), _point(3)], true)
	check(StopServiceRules.points_after(plan, 1) == [2, 0], "A loop wraps round after point 1: %s" % [StopServiceRules.points_after(plan, 1)])
	plan.repeat_route = false
	check(StopServiceRules.points_after(plan, 1) == [2], "A one-way route ends")
	check(StopServiceRules.points_after(plan, 2).is_empty(), "Nothing after the last point")
	return true

func test_mode_keys() -> bool:
	check(RoutePoint.new().service == EnumStopService.CUSTOM, "Old and new points default to CUSTOM")
	check(EnumStopService.from_key("AUTO") == EnumStopService.AUTO, "A stored key reads back")
	check(EnumStopService.from_key("nonsense") == EnumStopService.CUSTOM, "An unknown key falls back to CUSTOM")
	return true

## One answer for "are passengers served here", per mode and vehicle.
func test_serves_passengers() -> bool:
	var bus := freight(GoodsType.ResourceCategory.PASSENGER)
	var truck := freight(GoodsType.ResourceCategory.FREIGHT)
	check(StopServiceRules.serves_passengers(_point(2), stops, bus), "AUTO serves passengers at an interchange stop for a bus")
	check(not StopServiceRules.serves_passengers(_point(2), stops, truck), "AUTO serves none for a truck")
	check(StopServiceRules.serves_passengers(_point(2), stops, null), "AUTO serves passengers for an unknown vehicle, as it keeps every good")
	check(StopServicePresentation.summary(StopServiceRules.service_at(_plan([_point(1), _point(2)]), 1, stops, null)).ends_with("passengers"),
		"A line without vehicles shows passengers at its interchange stops, not only cargo")
	check(not StopServiceRules.serves_passengers(_point(1), stops, bus), "AUTO serves none outside an interchange")
	check(not StopServiceRules.serves_passengers(_point(2, EnumStopService.PASS_THROUGH), stops, bus), "PASS_THROUGH serves none")
	var ticked := _point(2, EnumStopService.CUSTOM)
	ticked.serve_passengers = true
	check(StopServiceRules.serves_passengers(ticked, stops, null), "CUSTOM follows its checkbox")
	check(not StopServiceRules.serves_passengers(_point(2, EnumStopService.CUSTOM), stops, bus), "An unticked CUSTOM point serves none")
	return true

## The passengers' route follows the same rule: AUTO stops of a bus are visits, of a truck not.
func test_transit_route() -> bool:
	var second := InterchangeData.new()
	second.num = 30
	var sawmill_stop: RoadStationData = stops[3]
	sawmill_stop.interchange = second
	second.stops.append(sawmill_stop)
	var plan := _plan([_point(1), _point(2), _point(3)])
	var bus_route: TransitRoute = RouteTransitBuilder.build(plan, stops, Callable(), EnumInfrDomain.ROAD, freight(GoodsType.ResourceCategory.PASSENGER))
	check(bus_route != null and str(bus_route.stops) == "[20, 30]", "A bus on AUTO stops visits both interchanges: %s" % [bus_route.stops if bus_route != null else null])
	check(RouteTransitBuilder.build(plan, stops, Callable(), EnumInfrDomain.ROAD, freight(GoodsType.ResourceCategory.FREIGHT)) == null, "A truck carries no passengers")
	sawmill_stop.interchange = null
	return true

func test_station_names() -> bool:
	check(StationNames.full("Wernigerode", "HBF") == "Wernigerode-HBF", "Town first, then the station")
	check(StationNames.full("Anklam", "Anklam HBF") == "Anklam HBF", "A station named after its town keeps its name")
	check(StationNames.full("Stralsund-Knieper", "Knieper") == "Stralsund-Knieper", "What the town ends with is not said twice")
	check(StationNames.full("Stralsund-Knieper", "Knieper Nord") == "Stralsund-Knieper Nord", "also when the station's name goes on")
	check(StationNames.full("Stralsund-Hafen", "Hafenstraße") == "Stralsund-Hafen-Hafenstraße", "Only whole words count")
	check(StationNames.full("", "Knieper") == "Knieper", "No town: the station alone")
	check(StationNames.full("Elend", " ") == "Elend", "No station name: the town alone")
	check(StationNames.full("", "") == "Station", "Nothing known: a generic name")
	return true

## Route points lead with names; numbers only tell stops of one interchange apart.
func test_point_labels() -> bool:
	interchange.town_name = "Barth"
	interchange.interchange_name = "Bakery"
	check(_point(2).label(stops) == "Barth-Bakery · auto", "A stop point shows its full name and mode: %s" % _point(2).label(stops))
	var custom := _point(2, EnumStopService.CUSTOM)
	check(custom.label(stops) == "Barth-Bakery", "A plain custom stop shows just its name")
	check(_point(9).label(stops) == "Stop 9 · auto", "An unknown stop falls back to its number")
	var second := RoadStationData.new(4, "Side")
	second.interchange = interchange
	interchange.stops.append(second)
	check(_point(2, EnumStopService.CUSTOM).label(stops) == "Barth-Bakery · stop 2", "Several stops in one interchange add the number")
	interchange.stops.erase(second)
	return true
