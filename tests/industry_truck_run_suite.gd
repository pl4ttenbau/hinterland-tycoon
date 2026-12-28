extends RefCounted

const FixedPrices = preload("res://tests/fixed_prices.gd")
## IndustryTruckRun: a rented truck brings goods from one industry to another and disappears there, or brings them back.
## It is none of the player's vehicles, but it is in the way like one.

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var host: Node3D
var road: RoadData
var network := RoadPathfinder.new()
var sender: Industry3D
var target: Industry3D
## Industries hold their connection weakly, so the suite keeps the interchanges alive.
var interchanges: Array[InterchangeData] = []

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	FixedPrices.apply()
	var old_roads: RoadsLoader = Managers.roads
	var old_vehicles: VehiclePlacer = Managers.vehicles
	var old_industries: IndustrySpawner = Managers.industries
	host = Node3D.new()
	tree.root.add_child(host)
	Managers.roads = RoadsLoader.new()
	Managers.vehicles = VehiclePlacer.new()
	host.add_child(Managers.roads)
	host.add_child(Managers.vehicles)
	Managers.industries = IndustrySpawner.new()
	host.add_child(Managers.industries)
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

	for test: StringName in [&"test_drive", &"test_not_the_players", &"test_click", &"test_in_the_way", &"test_goods", &"test_players_goods", &"test_shop_pays", &"test_fetched", &"test_target_full", &"test_cannot_go_on", &"test_stuck", &"test_cannot_leave"]:
		_make_industries()
		if await call(test) != true:
			check(false, "%s aborted" % test)
		_clear_industries()

	host.free()
	Managers.roads = old_roads
	Managers.vehicles = old_vehicles
	Managers.industries = old_industries
	print("Industry truck run tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## A sawmill with 40 boards and a yard that needs them, each with a storage of its own for 60 units.
func _make_industries() -> void:
	sender = _industry("Sawmill", {}, {"boards": 1})
	target = _industry("Yard", {"boards": 1}, {})
	sender.get_inventory().add(&"boards", 40.0)
	sender.industry.record_production(40.0)

func _industry(label: String, requires: Dictionary, produces: Dictionary) -> Industry3D:
	var recipe := IndustryType.new(label, label, null, 0, RecipeItem.of_dict(requires), RecipeItem.of_dict(produces))
	var industry := IndustryData.new(label, Vector3.ZERO, recipe)
	var interchange := InterchangeData.new()
	interchange.connections.connect_industry(industry)
	interchange.inventory.amount_max = 60.0
	interchanges.append(interchange)
	var view := Industry3D.new()
	view.industry = industry
	Managers.industries.storage.add_container(view)
	return view

func _clear_industries() -> void:
	for view: Variant in [sender, target]:
		if is_instance_valid(view):
			Managers.industries.storage.remove_runtime_industry(view)
			view.free()
	interchanges.clear()

func _boards(at: Industry3D) -> float:
	return at.get_inventory().get_amount("boards")

## Let the truck drive until its trip is over: [true] delivered, [false] brought back, [] still not done.
func _finish(drive: IndustryTruckRun, frames: int = 2700) -> Array[bool]:
	var results: Array[bool] = []
	drive.finished.connect(func(delivered: bool) -> void: results.append(delivered))
	for frame: int in range(frames):
		await tree.physics_frame
		if not results.is_empty():
			break
	await tree.process_frame
	await tree.process_frame
	return results

## A trip with 12 boards between two nodes of the road, for 400 DM.
func _trip(from: int, to: int) -> IndustryTruckTrip:
	var trip := IndustryTruckTrip.new()
	trip.sender = sender
	trip.target = target
	trip.good = &"boards"
	trip.amount = 12.0
	trip.rent = 400.0
	trip.truck = GameTypes.get_veh_type("ifa_w50_covered") as RoadVehicleTypeData
	trip.road = network.find_path(road.nodes[from], road.nodes[to])
	return trip

## Both ways along the road, from its ends and from the middle: the truck faces the target from the start, gets there and
## is gone. Three loads are on the way in all, which the yard has room for.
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
		var last: Array[Vector3] = [start]
		drive.finished.connect(func(_delivered: bool) -> void: last[0] = truck.global_position)
		var results: Array[bool] = await _finish(drive)
		check(results == ([true] as Array[bool]), "%s: it arrives, and says so once: %s" % [label, results])
		check(last[0].distance_to(goal) < 8.0, "%s: at the target's exit, %.1f m away" % [label, last[0].distance_to(goal)])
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
	check(truck.owned_by == sender.industry.as_owner, "It belongs to the sawmill")
	check(not control.owns(truck) and not control.enter_vehicle(truck) and not control.is_in_vehicle(), "The player can't get in")
	truck.owned_by = null
	check(not control.owns(truck) and not control.enter_vehicle(truck), "Nor into nobody's truck")
	truck.owned_by = CompanyData.new().as_owner
	check(not control.owns(truck), "Nor into another company's")
	truck.owned_by = player.company.as_owner
	check(control.owns(truck), "Their own would be fine")
	control.free()
	player.free()
	truck.free()
	return true

## A click on it tells whose it is, what it carries and where it's going; a click on an own truck gets in.
func test_click() -> bool:
	sender.industry.ind_name = "VEB Holz"
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(0, 3))
	var truck: RoadVehicle3D = drive.vehicle
	var old_player: PlayerAvatar = GlobalState.player
	var old_camera: Camera3D = GlobalState.active_cam
	var old_mouse: Input.MouseMode = Input.mouse_mode
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	host.add_child(player)
	GlobalState.player = player
	check(truck.on_click(), "The click does something")
	var dialog := UiState.current_diag as VehicleInfoDialog
	check(dialog != null and not player.control.is_in_vehicle(), "It opens a dialog instead of getting in")
	if dialog != null:
		check(dialog.title_text == truck.vehicle_obj.veh_type.display_name, "Headed with the truck: %s" % dialog.title_text)
		check(dialog.get_node("%VehicleOwner").text == "VEB Holz", "Whose it is: %s" % dialog.get_node("%VehicleOwner").text)
		check(dialog.get_node("%Load").text.begins_with("12") and dialog.get_node("%Load").text.ends_with(" Boards"), "What it carries: %s" % dialog.get_node("%Load").text)
		check(dialog.get_node("%Heading").visible and dialog.get_node("%Heading").text == "Yard", "Where it goes: %s" % dialog.get_node("%Heading").text)
		check(not truck.on_click(), "No second dialog on top")
		drive.returning = true
		dialog.refresh()
		check(dialog.get_node("%Heading").text == "VEB Holz, bringing the goods back", "It follows the trip: %s" % dialog.get_node("%Heading").text)
		truck.free()
		dialog.refresh()
		await tree.process_frame
		check(not is_instance_valid(dialog) and UiState.current_diag == null, "It closes when the truck is gone")
	var own := RoadVehicle3D.of("trabant_601_green")
	own.freeze = true
	host.add_child(own)
	check(own.on_click(), "Nobody's car answers a click, too")
	dialog = UiState.current_diag as VehicleInfoDialog
	check(dialog != null and dialog.get_node("%VehicleOwner").text == "Nobody" and dialog.get_node("%Load").text == "Nothing" and not dialog.get_node("%Heading").visible, "It has no owner, load or trip")
	if dialog != null:
		dialog.close_all()
		await tree.process_frame
	own.owned_by = player.company.as_owner
	check(own.on_click() and player.control.current_road_vehicle() == own and UiState.current_diag == null, "The player gets into their own")
	player.control.exit_vehicle()
	own.free()
	player.free()
	GlobalState.player = old_player
	GlobalState.active_cam = old_camera
	Input.mouse_mode = old_mouse
	return true

## A shop pays for what the truck brings, but never more than it has by then.
func test_shop_pays() -> bool:
	target.industry.ind_type.shop_kind = EnumShopKind.STORE
	target.industry.wealth = 1000.0
	var start: float = sender.industry.wealth
	var results: Array[bool] = await _finish(IndustryTruckRun.start(_trip(0, 3)))
	check(results == ([true] as Array[bool]) and _boards(target) == 12.0, "The boards arrive")
	check(target.industry.wealth == 0.0, "They cost more than the shop has, so it gives all of it: %.2f" % target.industry.wealth)
	check(is_equal_approx(sender.industry.wealth, start - 400.0 + 1000.0), "The sender gets that, less the rent: %.2f" % sender.industry.wealth)
	return true

## The yard orders the boards itself: it pays the rent at once and the goods on arrival.
func test_fetched() -> bool:
	var trip: IndustryTruckTrip = _trip(0, 3)
	trip.fetched = true
	trip.earnings = 2000.0
	target.industry.wealth = 2399.0
	check(IndustryTruckRun.start(trip) == null and target.industry.wealth == 2399.0, "2,399 DM aren't enough for goods and rent")
	target.industry.wealth = 5000.0
	var start: float = sender.industry.wealth
	var drive: IndustryTruckRun = IndustryTruckRun.start(trip)
	check(drive != null, "5,000 are")
	if drive == null:
		return true
	check(drive.vehicle.owned_by == target.industry.as_owner, "The truck is the yard's")
	check(IndustryTruckRun.ordered_by(target) == drive and IndustryTruckRun.ordered_by(sender) == null and IndustryTruckRun.sent_by(sender) == drive, "The Industries tab finds it for both")
	check(target.industry.wealth == 4600.0 and sender.industry.wealth == start, "So far only the rent is paid")
	var results: Array[bool] = await _finish(drive)
	check(results == ([true] as Array[bool]), "It arrives")
	check(is_equal_approx(target.industry.wealth, 2600.0) and is_equal_approx(sender.industry.wealth, start + 2000.0), "Now the boards are paid for, too")
	var bought: OwnedGoods = target.get_inventory().owners.goods_of(&"boards", target.industry.as_owner)
	check(bought != null and bought.amount == 12.0 and is_equal_approx(bought.paid, 2400.0), "They are the yard's, and cost it the rent as well")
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

## Goods and rent leave the sender with the truck; the target gets the goods and the sender its money on arrival. The
## company has nothing to do with it.
func test_goods() -> bool:
	var player := PlayerAvatar.new()
	var old_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var wealth: float = sender.industry.wealth
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(2, 3))
	check(_boards(sender) == 28.0 and drive.vehicle.get_inventory().get_amount("boards") == 12.0, "12 boards are on the truck")
	check(sender.industry.wealth == wealth - 400.0, "The rent is paid: %.0f" % sender.industry.wealth)
	check(_boards(target) == 0.0 and sender.industry.own_transported_total == 0.0, "Nothing has arrived yet")
	check(IndustryTruckRun.sent_by(sender) == drive and IndustryTruckRun.sent_by(target) == null, "It is found by its sender")
	check(IndustriesTab.title_for(sender) == "Connections of Sawmill · Truck to Yard: 12 Boards", "The Industries tab says where it goes: %s" % IndustriesTab.title_for(sender))
	check(await _finish(drive) == ([true] as Array[bool]), "The truck delivers")
	check(_boards(target) == 12.0 and _boards(sender) == 28.0, "The yard has the 12 boards")
	# 12 boards into the empty room for 60: 143 % of 250 DM on average.
	check(is_equal_approx(sender.industry.wealth, wealth - 400.0 + 4290.0), "The sender earned the yard's price, 4,290: %.0f" % sender.industry.wealth)
	var bought: OwnedGoods = target.get_inventory().owners.goods_of(&"boards", target.industry.as_owner)
	check(bought != null and bought.amount == 12.0 and is_equal_approx(bought.paid, 4290.0), "The boards belong to the yard, so the player can't take them")
	check(sender.industry.own_transported_total == 12.0 and sender.industry.transported_total == 0.0, "It counts as the sender's own transport, not the player's")
	check(target.get_inventory().owners.amount_of(&"boards", player.company.as_owner) == 0.0, "The player won't be paid for them")
	check(player.company.cash == CompanyData.STARTING_CASH and player.company.cargo_delivered == 0.0, "nor has been")
	check(IndustriesTab.title_for(sender) == "Connections of Sawmill", "Nothing under way any more")
	sender.industry.record_transport(100.0)
	check(sender.industry.transported_total == 28.0, "Both kinds of transport together are never more than was made")
	GlobalState.player = old_player
	player.free()
	return true

## Boards the player unloaded at the sender's station stay there, and stay the player's.
func test_players_goods() -> bool:
	var players: OwnerData = OwnerData.of(EnumOwnerKind.PLAYER, "Player", 0.0)
	sender.get_inventory().owners.add(&"boards", 28.0, players)
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(0, 3))
	check(drive != null, "The 12 of its own can go")
	check(sender.get_inventory().owners.amount_of(&"boards", players) == 28.0, "The player's 28 are still marked")
	if drive != null:
		drive.vehicle.free()
	check(IndustryTruckRun.start(_trip(0, 3)) == null and _boards(sender) == 28.0, "The rest is the player's, so no truck leaves")
	return true

## No room at the target on arrival: the truck turns round and brings the goods home.
func test_target_full() -> bool:
	var wealth: float = sender.industry.wealth
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(2, 3))
	target.get_inventory().add(&"bricks", 55.0)
	var home: Vector3 = road.nodes[2].position
	var last: Array[Vector3] = [Vector3.INF]
	drive.finished.connect(func(_delivered: bool) -> void: last[0] = drive.vehicle.global_position)
	check(await _finish(drive, 6000) == ([false] as Array[bool]), "It is not delivered")
	check(last[0].distance_to(home) < 8.0, "The truck came back to the sender, %.1f m from its exit" % last[0].distance_to(home))
	check(_boards(sender) == 40.0 and _boards(target) == 0.0, "The boards are back")
	check(sender.industry.wealth == wealth - 400.0 and sender.industry.own_transported_total == 0.0, "Only the rent is gone")
	return true

## The road ahead is gone: the truck drives back. When it can't do that either, the goods go back without it.
func test_cannot_go_on() -> bool:
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(0, 3))
	var truck: RoadVehicle3D = drive.vehicle
	# Far enough from the sender not to count as back already.
	for frame: int in range(1200):
		await tree.physics_frame
		if truck.global_position.z < -30.0:
			break
	check(truck.global_position.z < -30.0, "The truck is on its way")
	truck.plan_execution.stop(truck, "The road is gone")
	for frame: int in range(4):
		await tree.physics_frame
	check(is_instance_valid(truck) and drive.returning, "It turns back")
	check(drive.describe() == "Truck coming back with 12 Boards", drive.describe())
	truck.plan_execution.stop(truck, "This one too")
	check(await _finish(drive, 4) == ([false] as Array[bool]), "Not delivered")
	check(_boards(sender) == 40.0, "The boards are back all the same")
	check(not is_instance_valid(truck), "The truck is gone")
	return true

## A truck that doesn't get any further is taken away after a while, and its goods go back.
func test_stuck() -> bool:
	var drive: IndustryTruckRun = IndustryTruckRun.start(_trip(0, 3))
	drive.vehicle.set_physics_process(false)
	drive.vehicle.freeze = true
	drive._physics_process(IndustryTruckRun.STUCK_SECONDS - 1.0)
	check(_boards(sender) == 28.0, "It waits for a while")
	var results: Array[bool] = []
	drive.finished.connect(func(delivered: bool) -> void: results.append(delivered))
	drive._physics_process(2.0)
	check(results == ([false] as Array[bool]) and _boards(sender) == 40.0, "Then the boards are back")
	await tree.process_frame
	await tree.process_frame
	check(Managers.vehicles.hired_trucks.is_empty(), "and the truck is gone")
	return true

func test_cannot_leave() -> bool:
	check(IndustryTruckRun.start(null) == null, "No trip, no truck")
	check(IndustryTruckRun.start(_trip(1, 1)) == null, "Nowhere to drive")
	var trip: IndustryTruckTrip = _trip(0, 3)
	var view: RoadWay3D = Managers.roads.storage.get_container_by_num(100)
	Managers.roads.storage._containers_by_id.erase(100)
	check(IndustryTruckRun.start(trip) == null and Managers.vehicles.hired_trucks.is_empty(), "The road is gone since the trip was planned")
	Managers.roads.storage._containers_by_id[100] = view
	check(_boards(sender) == 40.0 and sender.industry.wealth == IndustryData.STARTING_WEALTH, "Nothing was moved or paid")
	sender.industry.wealth = 399.0
	check(IndustryTruckRun.start(_trip(0, 3)) == null, "It can't pay the rent any more")
	return true
