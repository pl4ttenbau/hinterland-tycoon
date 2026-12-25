extends RefCounted
## IndustryTruckRun: a rented truck drives from one road node to another on its own and disappears there. It is none of
## the player's vehicles, but it is in the way like one.

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var host: Node3D
var road: RoadData
var network := RoadPathfinder.new()

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	var old_roads: RoadsLoader = Managers.roads
	var old_vehicles: VehiclePlacer = Managers.vehicles
	host = Node3D.new()
	tree.root.add_child(host)
	Managers.roads = RoadsLoader.new()
	Managers.vehicles = VehiclePlacer.new()
	host.add_child(Managers.roads)
	host.add_child(Managers.vehicles)
	road = RoadMapper.road_from_data_json({"num": 100, "type": "rural_road", "autosmooth": false, "points": [
		{"pos": [0, 0, 0]}, {"pos": [0, 0, -30]}, {"pos": [0, 0, -60]}, {"pos": [0, 0, -100]}]})
	road.build_curve()
	Managers.roads.storage._list.append(road)
	Managers.roads.storage._by_id[100] = road
	var view: RoadWay3D = RoadWay3D.of(road)
	Managers.roads.add_child(view)
	Managers.roads.storage.add_container(view)
	network.build(Managers.roads.storage.get_all())
	for frame: int in range(4):
		await tree.process_frame

	for test: StringName in [&"test_drive", &"test_not_the_players", &"test_in_the_way", &"test_cannot_go_on", &"test_cannot_leave"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)

	host.free()
	Managers.roads = old_roads
	Managers.vehicles = old_vehicles
	print("Industry truck run tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## A trip between two nodes of the road. The industries don't matter for the drive.
func _trip(from: int, to: int) -> IndustryTruckTrip:
	var trip := IndustryTruckTrip.new()
	trip.truck = GameTypes.get_veh_type("ifa_w50_covered") as RoadVehicleTypeData
	trip.road = network.find_path(road.nodes[from], road.nodes[to])
	return trip

## Both ways along the road, from its ends and from the middle: the truck faces the target from the start, gets there and
## is gone.
func test_drive() -> bool:
	for ends: Array in [[0, 3], [3, 0], [1, 3]]:
		var label: String = "From node %d to %d" % ends
		var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(ends[0], ends[1]))
		check(drive != null, "%s: the truck leaves" % label)
		if drive == null:
			continue
		var truck: RoadVehicle3D = drive.vehicle
		var goal: Vector3 = road.nodes[ends[1]].position
		var start: Vector3 = truck.global_position
		check(start.distance_to(road.nodes[ends[0]].position) < 8.0, "%s: it starts at the sender's exit" % label)
		check(truck.global_basis.z.dot((goal - start).normalized()) > 0.9, "%s: it faces the target" % label)
		var results: Array[bool] = []
		var last: Array[Vector3] = [start]
		drive.finished.connect(func(arrived: bool) -> void:
			results.append(arrived)
			last[0] = truck.global_position)
		for frame: int in range(2700):
			await tree.physics_frame
			if not results.is_empty():
				break
		check(results == ([true] as Array[bool]), "%s: it arrives, and says so once: %s" % [label, results])
		check(last[0].distance_to(goal) < 8.0, "%s: at the target's exit, %.1f m away" % [label, last[0].distance_to(goal)])
		await tree.process_frame
		await tree.process_frame
		check(not is_instance_valid(truck) and Managers.vehicles.hired_trucks.is_empty(), "%s: then it is gone" % label)
	return true

## Not in the list that the vehicle list and the lines go by, not to be entered, and its goods are not on offer.
func test_not_the_players() -> bool:
	var truck: RoadVehicle3D = IndustryTruckRun.start(_trip(0, 3)).vehicle
	check(Managers.vehicles.road_vehicles.is_empty() and Managers.vehicles.hired_trucks == ([truck] as Array[RoadVehicle3D]), "It has a list of its own")
	check(not tree.get_nodes_in_group(InventoryContainer.GROUP).has(truck.inventory_component), "The transfer dialog doesn't find it")
	var player := PlayerAvatar.new()
	var control := PlayerControl.new()
	control.avatar = player
	check(not control.enter_vehicle(truck) and not control.is_in_vehicle(), "The player can't get in")
	control.free()
	player.free()
	truck.free()
	return true

## Nothing else is placed where it stands, and its road can't be split under it.
func test_in_the_way() -> bool:
	check(Managers.roads._split_blocker(road) == OK, "The empty road can be split")
	var truck: RoadVehicle3D = IndustryTruckRun.start(_trip(0, 3)).vehicle
	check(IndustryTruckRun.start(_trip(0, 3)) == null, "A second truck has to wait")
	check(Managers.vehicles.hired_trucks.size() == 1, "and leaves nothing behind")
	check(Managers.roads._split_blocker(road) == ERR_BUSY, "Not with a truck on it")
	truck.free()
	check(Managers.roads._split_blocker(road) == OK, "Free again without it")
	return true

## A drive that ends early is reported as such, and the truck goes too.
func test_cannot_go_on() -> bool:
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(0, 3))
	var truck: RoadVehicle3D = drive.vehicle
	var results: Array[bool] = []
	drive.finished.connect(func(arrived: bool) -> void: results.append(arrived))
	truck.plan_execution.stop(truck, "The road is gone")
	for frame: int in range(4):
		await tree.physics_frame
	await tree.process_frame
	check(results == ([false] as Array[bool]), "Not arrived: %s" % [results])
	check(not is_instance_valid(truck), "The truck is gone")
	return true

func test_cannot_leave() -> bool:
	check(IndustryTruckRun.start(null) == null, "No trip, no truck")
	check(IndustryTruckRun.start(_trip(1, 1)) == null, "Nowhere to drive")
	var trip: IndustryTruckTrip = _trip(0, 3)
	var view: RoadWay3D = Managers.roads.storage.get_container_by_num(100)
	Managers.roads.storage._containers_by_id.erase(100)
	check(IndustryTruckRun.start(trip) == null and Managers.vehicles.hired_trucks.is_empty(), "The road is gone since the trip was planned")
	Managers.roads.storage._containers_by_id[100] = view
	return true
