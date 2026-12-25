extends RefCounted
## StopEraser: erasing stops during play. The station goes with its last stop; a stop a route visits
## can't be erased.
##
## Fixture: one straight road with bus stops on it, registered the way the loaders do at runtime
## (stop loader, catalog, interchange, town, 3D view).

var tree: SceneTree
var host: Node3D
var road: RoadData
var town: TownData
## Stops hold their interchange weakly; the catalog holds them in the game, the suite keeps them here
## too so a test can still look at an interchange the catalog dropped.
var interchanges: Array[InterchangeData] = []
var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	var old_stops: RoadStopsLoader = Managers.road_stops
	var old_roads: RoadsLoader = Managers.roads
	var old_vehicles: VehiclePlacer = Managers.vehicles
	var old_catalog: InterchangesLoader = Managers.interchanges
	_setup()
	for test: StringName in [&"test_erase_one_of_two", &"test_erase_last", &"test_refused_while_used", &"test_standalone_stop", &"test_takes_buildings",
			&"test_station_dialog"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)
	host.free()
	Managers.road_stops = old_stops
	Managers.roads = old_roads
	Managers.vehicles = old_vehicles
	Managers.interchanges = old_catalog
	print("Stop eraser tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _setup() -> void:
	host = Node3D.new()
	tree.root.add_child(host)
	Managers.road_stops = RoadStopsLoader.new()
	Managers.roads = RoadsLoader.new()
	Managers.vehicles = VehiclePlacer.new()
	Managers.interchanges = InterchangesLoader.new()
	for service: Node in [Managers.road_stops, Managers.roads, Managers.vehicles, Managers.interchanges]:
		host.add_child(service)
	road = RoadMapper.road_from_data_json({"num": 100, "type": "rural_road", "autosmooth": false, "points": [
		{"pos": [0, 0, 0]}, {"pos": [0, 0, -30]}, {"pos": [0, 0, -60]}, {"pos": [0, 0, -100]}]})
	road.build_curve()
	Managers.roads.storage._list.append(road)
	Managers.roads.storage._by_id[100] = road
	town = TownData.new()
	town.town_name = "Barth"

func _interchange(num: int) -> InterchangeData:
	var interchange := InterchangeData.new()
	interchange.num = num
	interchange.interchange_name = "Station %d" % num
	interchange.connected_town = town
	Managers.interchanges.by_num[num] = interchange
	Managers.interchanges.interchanges.append(interchange)
	interchanges.append(interchange)
	return interchange

## A bus stop at node `index`, in `interchange` (or standalone), wired like a stop built at runtime.
func _stop(id: int, index: int, interchange: InterchangeData = null) -> RoadStationData:
	var stop := RoadStationData.new(id, "Stop %d" % id)
	stop.road_num = road.num
	stop.anchor = LineAnchor.new(index)
	stop.hide_building = true
	if interchange != null:
		stop.interchange = interchange
		interchange.stops.append(stop)
	Managers.interchanges.stops_by_num[id] = stop
	stop.connected_town = town
	town.connect_new_station(stop)
	Managers.road_stops.add_runtime_stop(stop)
	return stop
#endregion

func test_erase_one_of_two() -> bool:
	var station: InterchangeData = _interchange(7)
	var first: RoadStationData = _stop(1, 0, station)
	var second: RoadStationData = _stop(2, 1, station)
	var view: Node = Managers.road_stops.containers_by_num.get(1)
	check(not StopEraser.takes_station(first), "A stop with a sibling doesn't take its station along")
	check(StopEraser.erase(first) == "", "An unused stop can be erased")
	check(not Managers.interchanges.stops_by_num.has(1) and not Managers.road_stops.by_num.has(1)
		and not Managers.road_stops.stops.has(first), "The stop is gone from the catalog and its loader")
	check(not Managers.road_stops.containers_by_num.has(1) and is_instance_valid(view) and view.is_queued_for_deletion(), "Its view is freed")
	check(station.stops == [second] and Managers.interchanges.by_num.has(7), "The station keeps its other stop")
	check(not town.stations.has(first) and first.interchange == null and first.connected_town == null, "The stop lets go of its station and town")
	check(StopEraser.takes_station(second), "The remaining stop is now the station's last")
	await tree.process_frame
	return true

func test_erase_last() -> bool:
	var station: InterchangeData = Managers.interchanges.by_num.get(7)
	var last: RoadStationData = station.stops[0] if station != null and not station.stops.is_empty() else null
	check(last != null, "Fixture: station 7 still has a stop")
	if last == null:
		return false
	check(StopEraser.erase(last) == "", "The last stop can be erased")
	check(not Managers.interchanges.by_num.has(7) and not Managers.interchanges.interchanges.has(station), "The station goes with its last stop")
	check(station.stops.is_empty() and station.connected_town == null, "The erased station is released")
	check(not town.stations.has(last), "The town lets go of it")
	await tree.process_frame
	return true

## A route visiting the stop keeps it; once the route lets go, it can be erased.
func test_refused_while_used() -> bool:
	var stop: RoadStationData = _stop(3, 2, _interchange(8))
	var bus := RoadVehicle3D.of("oldtimer_car")
	bus.freeze = true
	bus.set_physics_process(false)
	host.add_child(bus)
	Managers.vehicles.road_vehicles.append(bus)
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.STOP
	point.target_num = 3
	bus.route_plan.points.append(point)
	var error: String = StopEraser.erase(stop)
	check(error.begins_with("Used by the route of") and error.contains(StopEraser.vehicle_name(bus)), "Erasing is refused and names the vehicle: %s" % error)
	check(Managers.interchanges.stops_by_num.has(3) and Managers.road_stops.by_num.has(3), "A refused stop stays")
	bus.route_plan.points.clear()
	check(StopEraser.erase(stop) == "", "Once the route lets go, the stop can be erased")
	Managers.vehicles.road_vehicles.erase(bus)
	bus.free()
	# A line's route holds on to its stops the same way.
	var old_lines: LineStore = Managers.lines
	Managers.lines = LineStore.new()
	var line_stop: RoadStationData = _stop(8, 2, _interchange(11))
	var line: TransitLine = Managers.lines.create(EnumInfrDomain.ROAD, null, "Ring")
	line.plan.points.append(point)
	point.target_num = 8
	error = StopEraser.erase(line_stop)
	check(error == "Used by Ring. Take the stop out of that line first." and Managers.road_stops.by_num.has(8),
		"A stop a line visits is refused: %s" % error)
	line.plan.points.clear()
	check(StopEraser.erase(line_stop) == "", "Once the line lets go, the stop can be erased")
	Managers.lines = old_lines
	await tree.process_frame
	return true

## Old maps may hold stops outside any station: they go alone.
func test_standalone_stop() -> bool:
	var stop: RoadStationData = _stop(4, 3)
	check(StopEraser.takes_station(stop), "A stop without a station counts as its own station")
	check(StopEraser.erase(stop) == "" and not Managers.interchanges.stops_by_num.has(4), "A standalone stop can be erased")
	await tree.process_frame
	return true

## The buildings the player added to a station stay while it has a stop, and go with its last one.
func test_takes_buildings() -> bool:
	var station: InterchangeData = _interchange(12)
	var first: RoadStationData = _stop(6, 0, station)
	var last: RoadStationData = _stop(7, 1, station)
	var type: StationFacilityType = StationFacilityCatalog.find("altefaehr_station_house")
	var house: StationFacility3D = (load(type.scene_path) as PackedScene).instantiate()
	check(StationFacilityBuilder.build(type, house, Transform3D.IDENTITY, station) == "", "Fixture: the station has a house")
	check(StopEraser.erase(first) == "" and StationFacilityBuilder.facilities_of(station) == [house], "The house stays with the other stop")
	check(StopEraser.loss_summary(last) == "Station house", "Before the last stop goes, the house is named: %s" % StopEraser.loss_summary(last))
	check(StopEraser.erase(last) == "" and house.is_queued_for_deletion() and not house.is_inside_tree(), "It goes with the last stop")
	await tree.process_frame
	return true

## The station dialog's "Remove this stop": the first press says what goes and what is lost, the
## second erases and closes.
func test_station_dialog() -> bool:
	var station: InterchangeData = _interchange(9)
	var stop: RoadStationData = _stop(5, 1, station)
	station.inventory.change_stack(&"passenger", 9, 3)
	station.inventory.change_stack(&"lumber", -1, 2)
	check(StopEraser.loss_summary(stop) == "3 passengers, 2 lumber", "The loss names what waits at the station: %s" % StopEraser.loss_summary(stop))
	var dialog: StationInfoDialog = load("res://scenes/ui/dialogs/station_info/station_info_dialog.tscn").instantiate()
	dialog.stop = stop
	var closed: Array[bool] = [false]
	dialog.closed.connect(func(_result: Variant) -> void: closed[0] = true)
	tree.root.add_child(dialog)
	var remove: Button = dialog.get_node("%RemoveStop")
	var status: Label = dialog.get_node("%Status")
	remove.pressed.emit()
	check(remove.text == "Confirm removal" and status.visible and status.text.contains("3 passengers, 2 lumber") and status.text.contains("last stop"),
		"The first press asks again and says what is lost: %s" % status.text)
	check(Managers.interchanges.stops_by_num.has(5), "Nothing is erased on the first press")
	remove.pressed.emit()
	check(not Managers.interchanges.stops_by_num.has(5) and not Managers.interchanges.by_num.has(9), "The second press erases the stop and its station")
	check(closed[0], "The dialog closes, its stop is gone")
	await tree.process_frame
	return true
