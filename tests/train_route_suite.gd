extends RefCounted
## Train routing step 4: a railway train drives a route plan by itself (TrainPlanExecutor on the
## shared AbstractRailPlanExecutor). 4a/4b: it runs through a rail marker without stopping, sets the
## switch into the siding on the way and stands centred at the siding's stop. 4c: it reverses in place
## when that is cheaper, stands at a marker to reverse there, and turns at a track end on the way.
## Step 5: the route dialog offers a train rail stops and rail markers. Step 6: trains run on lines.
## Step 7: trains serve rail stops for goods and passengers (transfer stops, reach from the middle).
## Reach test plan step 4 (test_rail_passengers): a passenger's whole trip by train, from waiting at one
## station to arriving at another and paying the fare.
##
## Fixture (all railway track, like rail_signal_test):
##   main_in (0..100 along +x) ──switch── main_out (100..300)
##                                  └──── siding (100,0,0 → 180,0,30)
## Marker 1 on main_in at 60 m, marker 2 on main_out at 80 m, rail stop 40 on the siding at 50 m.

const KMH_TO_MPS: float = 1.0 / 3.6

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var rails: RailsLoader
var forks: RailJunctionLoader
var catalog: InterchangesLoader
var main_in: RailTrackData
var main_out: RailTrackData
var siding: RailTrackData
var fork: RailJunctionData
var added_trains: Array[Train3D] = []
var _previous_rails: RailsLoader
var _previous_forks: RailJunctionLoader
var _previous_interchanges: InterchangesLoader

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	if GameTypes.ensure_initialized() != OK:
		push_error("Game catalogs failed to load")
		return 1
	_build_fixture()
	for test: StringName in [&"test_executor_choice", &"test_validation", &"test_drive", &"test_reverse_in_place", &"test_zigzag", &"test_route_dialog", &"test_lines", &"test_stop_service", &"test_rail_passengers"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	_free_fixture()
	print("Train route tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _build_fixture() -> void:
	_previous_rails = Managers.rails
	_previous_forks = Managers.forks
	_previous_interchanges = Managers.interchanges
	rails = RailsLoader.new()
	Managers.rails = rails
	forks = RailJunctionLoader.new()
	Managers.forks = forks
	main_in = make_track(1, [Vector3(0, 0, 0), Vector3(100, 0, 0)])
	main_out = make_track(2, [Vector3(100, 0, 0), Vector3(300, 0, 0)])
	siding = make_track(3, [Vector3(100, 0, 0), Vector3(180, 0, 30)])
	fork = make_fork(main_in, [main_out, siding])
	fork.set_connected_track(main_out.num)
	rails.markers.add(RailMarkerData.of(1, "Main west", main_in.num, 60.0))
	rails.markers.add(RailMarkerData.of(2, "Main east", main_out.num, 80.0))
	catalog = InterchangesLoader.new()
	var stop := RailStationData.new(40, "Siding", -1)
	stop.track_num = siding.num
	stop.anchor = LineAnchor.new(0, 50.0)
	catalog.stops_by_num[40] = stop
	catalog.stops_by_num[41] = RoadStationData.new(41, "Bus stop", -1)
	Managers.interchanges = catalog

func make_track(num: int, points: Array[Vector3]) -> RailTrackData:
	var track := RailTrackData.new()
	track.num = num
	for index: int in range(points.size()):
		track.add_node(RailNodeData.of(index, points[index], track), false)
	track.build_curve()
	rails.track_storage.add(track)
	return track

## Root exits at its last node; branches start at their first node.
func make_fork(root_track: RailTrackData, branches: Array[RailTrackData]) -> RailJunctionData:
	var connected: Array[RailTrackData] = [root_track]
	connected.append_array(branches)
	for track: RailTrackData in connected:
		var arm := RailJunctionArm.new()
		arm.railNode = track.nodes.back() if track == root_track else track.nodes[0]
		arm.static_track = track == root_track
		arm.railNode.fork = arm
		forks.add_new_or_connection(arm)
	var junction: RailJunctionData = forks.get_fork_at_pos(root_track.nodes.back().position)
	junction.setting.init_current_setting()
	return junction

## A powered 10 m railway vehicle (not a tram) facing increasing node order, its centre `distance`
## metres along `track`. 10 kN on 20 t, up to 36 km/h. With `capacity` it carries goods or passengers
## (a railcar); without, it is a bare locomotive that carries nothing.
func make_train(track: RailTrackData, distance: float, capacity: GoodsCapacity = null) -> Train3D:
	var train: Train3D = load(Train3D.EMPTY_SCENE_PATH).instantiate()
	train.movement.direction = Enums.PathDirection.TRACK_NODES_INCREASE
	train.movement.last_node = track.nodes[0]
	var vehicle := RailVehicle3D.new()
	vehicle.train3d = train
	vehicle.vehicle_obj = VehicleData.new()
	var veh_type := VehicleTypeData.new()
	veh_type.length_metres = 10.0
	veh_type.has_motor = true
	veh_type.max_speed_kmh = 36
	veh_type.mass_tonnes = 20.0
	veh_type.tractive_effort_kn = 10.0
	veh_type.motor_power_kw = 1000.0
	veh_type.capacity = capacity
	vehicle.vehicle_obj.veh_type = veh_type
	# The train's entity, as Train3D.spawn_locomotive() gives it in the game: it makes the train a TRAIN
	# to InventoryRoles, a carrier and deliverer, so boarding passengers count as picked up and arriving
	# ones pay their fares (test_rail_passengers).
	train.train_obj = TrainData.of(vehicle.vehicle_obj)
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	vehicle.add_child(camera)
	camera.owner = vehicle
	train.add_vehicle(vehicle, true)
	train.movement.init_segment_path()
	train.movement.m_passed_since_start = distance
	train.movement.get_active_path().ensure_lookahead(train.movement.get_front_distance())
	tree.root.add_child(train)
	train.movement.update_segment_progress()
	train.movement.place_vehicles()
	GlobalState.trains.append(train)
	added_trains.append(train)
	return train

func route_point(kind: RoutePoint.Kind, num: int) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = kind
	point.target_num = num
	return point

## Step the train and its executor until `done` holds (true), the plan stops, or ten minutes pass.
func drive_plan(train: Train3D, done: Callable) -> bool:
	for step: int in 60 * 600:
		train.movement.update_speed(1.0 / 60.0)
		train.movement.move_forwards(1.0 / 60.0)
		train.plan_execution.tick(train)
		if done.call():
			return true
		if not train.plan_execution.running:
			return done.call()
	return false

func _free_fixture() -> void:
	for train: Train3D in added_trains:
		GlobalState.trains.erase(train)
		if is_instance_valid(train):
			train.plan_execution.stop(train)
			train.free()
	for track: RailTrackData in [main_in, main_out, siding]:
		for rail_node: RailNodeData in track.nodes:
			if rail_node.fork != null:
				if rail_node.fork.junction != null:
					rail_node.fork.junction.setting.parent = null
				rail_node.fork.junction = null
				rail_node.fork.railNode = null
				rail_node.fork = null
	Managers.rails = _previous_rails
	Managers.forks = _previous_forks
	Managers.interchanges = _previous_interchanges
	rails.free()
	forks.free()
	catalog.free()
#endregion

func test_executor_choice() -> bool:
	var train: Train3D = make_train(main_in, 10.0)
	check(train.plan_execution is TrainPlanExecutor, "A railway train gets the train executor")
	check(train.plan_execution == train.plan_execution, "It keeps the same one")
	return true

func test_validation() -> bool:
	var train: Train3D = added_trains[0]
	var plan := RoutePlan.new()
	plan.points = [route_point(RoutePoint.Kind.RAIL_MARKER, 1), route_point(RoutePoint.Kind.STOP, 40)]
	check(train.plan_execution.validate(train, plan) == "", "Marker then siding stop: a valid train plan: %s" % train.plan_execution.validate(train, plan))
	plan.points = [route_point(RoutePoint.Kind.RAIL_MARKER, 1), route_point(RoutePoint.Kind.STOP, 41)]
	check(train.plan_execution.validate(train, plan) == "Point 2: trains can only visit rail stops and rail markers.",
		"A road stop is refused: %s" % train.plan_execution.validate(train, plan))
	return true

func test_drive() -> bool:
	var train: Train3D = added_trains[0]
	var executor: AbstractRailPlanExecutor = train.plan_execution
	train.route_plan.points = [route_point(RoutePoint.Kind.RAIL_MARKER, 1), route_point(RoutePoint.Kind.STOP, 40)]
	train.route_plan.repeat_route = false
	check(executor.start(train), "The plan starts: %s" % executor.status)
	check(fork.setting.current.connected == main_out.num, "At departure the switch still leads to the main line")
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	tree.root.add_child(player)
	train.owned_by = player.company.as_owner
	check(player.control.enter_train(train) and not train.player_driving, "Boarding a routed train leaves it in automatic control")

	check(drive_plan(train, func() -> bool: return executor.current_point == 1), "The train reaches the marker: %s" % executor.status)
	check(train.movement.speed_mps > 1.0, "It runs through the marker without stopping (%.1f m/s)" % train.movement.speed_mps)
	var front: TrackStopPoint = train.movement.front_point()
	check(front.track == main_in and absf(front.offset - 60.0) < 2.0, "Its front is at the marker: %s" % front)
	check(player.control.current_train() == train and GlobalState.active_cam == train.get_cam(), "The player rides through the marker in the train camera")
	check(player.control.exit_vehicle() and executor.running, "Leaving as a passenger keeps the plan running")
	player.free()

	check(drive_plan(train, func() -> bool: return executor.status == "Plan complete"), "It reaches the siding stop and completes the plan: %s" % executor.status)
	check(fork.setting.current.connected == siding.num, "On the way it set the switch into the siding")
	var at: TrackStopPoint = train.movement.front_point()
	check(at.track == siding and absf(at.offset - 50.0) < 1.0, "It stands centred at the stop: %s" % at)
	check(is_zero_approx(train.movement.speed_mps) and not executor.running, "At rest, plan done")
	return true

# Standing at the siding stop, with marker 1 behind it: the train reverses on the spot and runs back
# through the switch to the marker.
func test_reverse_in_place() -> bool:
	var train: Train3D = added_trains[0]
	var executor: AbstractRailPlanExecutor = train.plan_execution
	train.route_plan.points = [route_point(RoutePoint.Kind.STOP, 40), route_point(RoutePoint.Kind.RAIL_MARKER, 1)]
	train.route_plan.repeat_route = false
	check(not train.movement.is_reversed, "Before: the train runs forwards")
	check(executor.start(train), "The plan starts: %s" % executor.status)
	check(train.movement.is_reversed, "It reversed on the spot at the stop")
	check(drive_plan(train, func() -> bool: return executor.status == "Plan complete"), "It reaches the marker: %s" % executor.status)
	var front: TrackStopPoint = train.movement.front_point()
	check(front.track == main_in and front.direction == Enums.PathDirection.TRACK_NODES_DECREASE and absf(front.offset - 60.0) < 2.0,
		"Back on main_in at the marker, travelling against node order: %s" % front)
	return true

# A fresh train on main_out heading away from the switch, plan: marker 2 ahead, then the siding stop.
# Into the siding means back through the switch onto main_in, turning at its buffer, and forward into the
# siding. Reversing at marker 2 is cheaper than running on to main_out's buffer, so the train stands at
# the marker to reverse (that is how a route reverses at a chosen spot), then turns again at main_in's end.
func test_zigzag() -> bool:
	for old: Train3D in added_trains:
		old.plan_execution.stop(old)
		GlobalState.trains.erase(old)
		old.free()
	added_trains.clear()
	fork.set_connected_track(main_out.num)
	var train: Train3D = make_train(main_out, 20.0)
	var executor: AbstractRailPlanExecutor = train.plan_execution
	# Where the train's front is after each reversal. `reversing` fires before the movement has moved its
	# distance onto the reversed path, so the place is read on the `started` that ends the reversal.
	var turns: Array[TrackStopPoint] = []
	var reversing: Array[bool] = [false]
	train.movement.reversing.connect(func() -> void: reversing[0] = true)
	train.movement.started.connect(func() -> void:
		if reversing[0]:
			reversing[0] = false
			turns.append(train.movement.front_point()))
	train.route_plan.points = [route_point(RoutePoint.Kind.RAIL_MARKER, 2), route_point(RoutePoint.Kind.STOP, 40)]
	train.route_plan.repeat_route = false
	check(executor.start(train), "The plan starts: %s" % executor.status)
	check(drive_plan(train, func() -> bool: return executor.current_point == 1), "The train reaches marker 2: %s" % executor.status)
	check(turns.size() == 1 and turns[0].track == main_out and absf(turns[0].offset - 80.0) < 2.0,
		"It stood at the marker and reversed there: %s" % [turns])
	check(drive_plan(train, func() -> bool: return executor.status == "Plan complete"), "It reaches the siding stop: %s" % executor.status)
	check(turns.size() == 2 and turns[1].track == main_in and turns[1].offset < 10.0,
		"It turned again short of main_in's buffer: %s" % [turns])
	check(fork.setting.current.connected == siding.num, "It set the switch into the siding after turning")
	var at: TrackStopPoint = train.movement.front_point()
	check(at.track == siding and at.direction == Enums.PathDirection.TRACK_NODES_INCREASE and absf(at.offset - 50.0) < 1.0,
		"It stands centred at the siding stop: %s" % at)
	return true

# The route dialog for the train standing at the siding stop: titled for trains, offering rail stops (not
# the road stop) and rail markers, and Start hands the plan to the train's executor.
func test_route_dialog() -> bool:
	var train: Train3D = added_trains[0]
	var controls: Control = load("res://scenes/ui/ingame/vehicle_control/vehicle_control_outer.tscn").instantiate()
	tree.root.add_child(controls)
	var slider := controls.find_child("VSlider", true, false) as VSlider
	var brake := controls.find_child("BrakeButton", true, false) as Button
	var reverse_button := controls.find_child("ReverseButton", true, false) as Button
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	tree.root.add_child(player)
	train.owned_by = player.company.as_owner
	check(player.control.enter_train(train) and train.player_driving, "An idle train boards in manual control")
	# The draft starts as a copy of the train's plan; start from an empty one.
	train.route_plan = RoutePlan.new()
	var dialog := RouteDialog.create(train)
	tree.root.add_child(dialog)
	check(dialog.title_text.begins_with("Train route"), "Titled for trains: %s" % dialog.title_text)
	var points: Node = dialog.get_node("%Route points")
	var kind: OptionButton = points.get_node("%PointKind")
	check(kind.item_count == 2 and kind.get_item_id(0) == RoutePoint.Kind.STOP and kind.get_item_id(1) == RoutePoint.Kind.RAIL_MARKER
		and not kind.disabled, "A train adds rail stops and rail markers")
	var targets: OptionButton = points.get_node("%Targets")
	check(targets.item_count == 1 and targets.get_item_text(0).contains("stop 40"), "Only the rail stop is offered, not the road stop")
	var add: Button = points.get_node("%AddPoint")
	kind.select(1)
	kind.item_selected.emit(1)
	check(targets.item_count == 2 and targets.get_item_text(1).begins_with("Main east"), "Both rail markers are offered by name")
	targets.select(1)
	add.pressed.emit()
	check(not UiState.current_diag is StopServiceDialog, "A marker opens no service dialog")
	kind.select(0)
	kind.item_selected.emit(0)
	targets.select(0)
	add.pressed.emit()
	var service := UiState.current_diag as StopServiceDialog
	check(service != null, "Adding a rail stop opens its service dialog")
	if service != null:
		service.confirm()
		service.free()
	check(dialog.plan.points.size() == 2 and dialog.plan.points[0].kind == RoutePoint.Kind.RAIL_MARKER
		and dialog.plan.points[1].kind == RoutePoint.Kind.STOP, "Marker and stop are in the draft")
	var rows: ItemList = points.get_node("%Points")
	check(rows.get_item_text(0) == "1. Main east", "The marker row shows its name: %s" % rows.get_item_text(0))
	(dialog.get_node("%StartButton") as Button).pressed.emit()
	check(train.plan_execution.running and train.route_plan.points.size() == 2, "Start hands the plan to the train's executor: %s" % train.plan_execution.status)
	check(not train.player_driving and player.control.current_train() == train, "Start plan lets the driver stay aboard as a passenger")
	check(not slider.editable and brake.disabled and reverse_button.disabled, "Train controls are read-only while riding")
	if is_instance_valid(dialog):
		dialog.free()
	check(player.control.take_controls() and train.player_driving and not train.plan_execution.running, "Taking controls stops the train's plan")
	check(slider.editable and not brake.disabled and not reverse_button.disabled, "Taking controls enables the train controls")
	check(train.movement.stop_target == null and train.route_plan.points.size() == 2, "Manual control clears the automatic stop target and retains the saved plan")
	player.control.exit_vehicle()
	player.free()
	controls.free()
	return true

# Lines with trains: a RAIL line, which only trains join, checked on the railway.
func test_lines() -> bool:
	var train: Train3D = added_trains[0]
	var old_lines: LineStore = Managers.lines
	var lines := LineStore.new()
	Managers.lines = lines
	var plan := RoutePlan.new()
	plan.points = [route_point(RoutePoint.Kind.RAIL_MARKER, 2), route_point(RoutePoint.Kind.STOP, 40)]
	var rail_line: TransitLine = lines.create(EnumInfrDomain.RAIL, plan, "Branch")
	var tram_line: TransitLine = lines.create(EnumInfrDomain.TRAM, null, "Tram 1")
	check(LineAssignment.mode_of(train) == EnumInfrDomain.RAIL, "A railway train runs on RAIL lines")
	check(LineAssignment.assign(train, tram_line) == "Tram 1 is for trams.", "Not on a tram line")
	check(LineRouteUpdate.validate(rail_line, plan) == "", "Without vehicles a rail line is checked on the railway")
	var bad := RoutePlan.new()
	bad.points = [route_point(RoutePoint.Kind.RAIL_MARKER, 2), route_point(RoutePoint.Kind.STOP, 41)]
	check(LineRouteUpdate.validate(rail_line, bad) == "Point 2: trains can only visit rail stops and rail markers.",
		"A road stop on a rail line is refused: %s" % LineRouteUpdate.validate(rail_line, bad))
	check(LineAssignment.assign(train, rail_line) == "" and train.line_num == rail_line.num and train.plan_execution.running,
		"The train joins the rail line and starts: %s" % train.plan_execution.status)
	check(LineList.route_text(rail_line, {}).begins_with("Rail · "), "The Lines list calls its kind Rail")
	check(NewLineDialog.KINDS.has(EnumInfrDomain.RAIL), "New lines can be made for trains")
	train.plan_execution.stop(train)
	LineAssignment.release(train)
	Managers.lines = old_lines
	return true

## A train of `count` 10 m vehicles, outside the tree: enough for its inventory access point.
func consist(count: int) -> Train3D:
	var train: Train3D = load(Train3D.EMPTY_SCENE_PATH).instantiate()
	for index: int in range(count):
		var vehicle := RailVehicle3D.new()
		vehicle.vehicle_obj = VehicleData.new()
		vehicle.vehicle_obj.veh_type = VehicleTypeData.new()
		vehicle.vehicle_obj.veh_type.length_metres = 10.0
		train.add_vehicle(vehicle, index == 0)
	return train

func test_stop_service() -> bool:
	# Goods are moved at rail stops too: a rail stop is a transfer stop like a road stop.
	var train: Train3D = added_trains[0]
	var action := RouteAction.new()
	action.kind = RouteAction.Kind.UNLOAD
	var error: String = RouteTransferService._validate_action(train, route_point(RoutePoint.Kind.STOP, 40), action, catalog.stops_by_num)
	check(error != "The transfer stop is no longer available.", "A rail stop is a transfer stop: %s" % error)
	check(RouteTransferService._validate_action(train, route_point(RoutePoint.Kind.RAIL_MARKER, 1), action, catalog.stops_by_num)
		== "The transfer stop is no longer available.", "A marker is not")

	# Reach is measured from the train's middle, where it stands centred at the stop.
	var long: Train3D = consist(5)
	check(long.inventory_access_point() == long.vehicles[2], "A five-vehicle train is reached at its third vehicle")
	long.free()
	var single: Train3D = consist(1)
	check(single.inventory_access_point() == single.vehicles[0], "A single railcar at itself")
	single.free()
	return true

#region Rail passengers end to end
## Interchange numbers of the two stations in test_rail_passengers, and of a place no route reaches.
const TOWN_STATION: int = 501
const SIDING_STATION: int = 502
const NOWHERE: int = 599

## Reach test plan step 4 (2026-12-17): one passenger trip by train, from start to finish, through the
## real services: nothing in the passenger path is stubbed.
##
## Where (the suite's track layout, see the header):
##
##   main_in 0 ──── stop 42 "Town" (30 m) ────── 100 ──switch── main_out
##                  station A, interchange 501        └── siding ── stop 40 "Siding" (50 m)
##                                                                   station B, interchange 502
##
## Who: a railcar for 20 passengers, starting 10 m along main_in, before stop 42, facing the switch.
## Its plan: stop 42, then stop 40, both AUTO (what the route dialog makes new stops), not repeated.
##
## Waiting before it leaves:
## - at A, 3 passengers for B: the train takes them;
## - at A, 2 passengers for interchange 599, which no route reaches: they stay;
## - at B, 2 passengers for A: the train ends its plan at B and goes no further, so they stay.
##
## What a whole trip needs, in the order it happens, and what each check below proves:
## 1. Starting the plan registers it as a passenger route (PassengerTransitManager.register_plan), so
##    the waiting passengers can count on it: A → B is reachable.
## 2. At A the train stands centred at the platform; its middle vehicle (Train3D.inventory_access_point)
##    is within InventoryTransferService.REACH_METRES of the station view, and AUTO service boards
##    exactly those passengers the route brings closer to their target (PassengerBoardingPolicy).
##    Boarding from a stop is announced (SignalBus.passengers_boarded), which counts them as picked up
##    for their town (lines 7c).
## 3. The train sets the switch into the siding and stands at B. Its passengers arrive: they leave the
##    simulation instead of waiting at B (InventoryTransferService.completes_passenger_trip()), and the
##    company is paid their fares, from where they boarded to where they arrived (PassengerFares).
## 4. The finished plan no longer counts as a passenger route (unregister_route).
##
## The stations get real RailStation3D views (StationsHolder.create_station_3d()), because that is where
## passengers wait and what the train has to reach; the interchange's shared stock is their inventory.
## The company is the one of a player in the tree (CompanyData.current()). Everything made here is taken
## away again at the end, so the other tests see the suite's fixture unchanged.
func test_rail_passengers() -> bool:
	# A fresh train: earlier tests left theirs somewhere on the layout. The switch starts on the main line,
	# so the train has to set it itself.
	for old: Train3D in added_trains:
		old.plan_execution.stop(old)
		GlobalState.trains.erase(old)
		old.free()
	added_trains.clear()
	fork.set_connected_track(main_out.num)

	# The services a passenger trip goes through: station views and the passenger network.
	var old_stations: StationsHolder = Managers.stations
	var old_transit: PassengerTransitManager = Managers.passenger_transit
	var stations := StationsHolder.new()
	tree.root.add_child(stations)
	Managers.stations = stations
	var transit := PassengerTransitManager.new()
	tree.root.add_child(transit)
	Managers.passenger_transit = transit

	# Station A: a new platform on main_in. Station B: the suite's siding stop. Stops are placed where
	# their anchor puts them on the track, as the map loader does; the station views stand there too.
	var town_stop := RailStationData.new(42, "Town", -1)
	town_stop.track_num = main_in.num
	town_stop.anchor = LineAnchor.new(0, 30.0)
	town_stop.position = main_in.curve.sample_baked(30.0)
	catalog.stops_by_num[42] = town_stop
	var siding_stop: RailStationData = catalog.stops_by_num[40]
	var siding_position: Vector3 = siding_stop.position
	siding_stop.position = siding.curve.sample_baked(50.0)
	var station_a: InterchangeData = _rail_station(stations, TOWN_STATION, "Town", town_stop)
	var station_b: InterchangeData = _rail_station(stations, SIDING_STATION, "Siding", siding_stop)

	# A player, for the company that is paid the fares.
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	tree.root.add_child(player)
	var company: CompanyData = CompanyData.current()
	check(company != null, "The player's company is there to be paid")
	var cash_before: float = company.cash if company != null else 0.0
	var delivered_before: int = company.passengers_delivered if company != null else 0
	var boarded: Array[int] = [0]
	var count_boarding := func(_stock: GoodsInventory, amount: int) -> void: boarded[0] += amount
	SignalBus.passengers_boarded.connect(count_boarding)

	# Who waits (see above).
	check(station_a.inventory.change_stack(&"passenger", SIDING_STATION, 3), "3 wait at A for B")
	check(station_a.inventory.change_stack(&"passenger", NOWHERE, 2), "2 wait at A for a place no route reaches")
	check(station_b.inventory.change_stack(&"passenger", TOWN_STATION, 2), "2 wait at B for A")

	var train: Train3D = make_train(main_in, 10.0, GoodsCapacity.of(20, GoodsType.ResourceCategory.PASSENGER))
	var executor: AbstractRailPlanExecutor = train.plan_execution
	var on_board: GoodsInventory = train.get_inventory()
	check(on_board != null and InventoryContainer.find_on(train).accepts(&"passenger"), "The railcar carries passengers")
	train.route_plan.points = [_auto_rail_stop(42), _auto_rail_stop(40)]
	train.route_plan.repeat_route = false

	# 1. The running plan is a passenger route from A to B.
	check(executor.start(train), "The plan starts: %s" % executor.status)
	check(transit.route_of(train) != null and transit.is_reachable(TOWN_STATION, SIDING_STATION),
		"While the plan runs, passengers at A can count on it to reach B")

	# 2. At A: the three for B board, the two for nowhere stay.
	check(drive_plan(train, func() -> bool: return executor.current_point == 1), "The train serves A and leaves for B: %s" % executor.status)
	check(on_board.stack_amount(&"passenger", SIDING_STATION) == 3, "The 3 for B are on board: %d" % on_board.stack_amount(&"passenger", SIDING_STATION))
	check(station_a.inventory.stack_amount(&"passenger", SIDING_STATION) == 0, "Nobody for B is left at A")
	check(station_a.inventory.stack_amount(&"passenger", NOWHERE) == 2 and on_board.stack_amount(&"passenger", NOWHERE) == 0,
		"The 2 for a place the train doesn't go stay at A")
	check(boarded[0] == 3, "Boarding from the station was announced for 3 (picked up for the town): %d" % boarded[0])

	# 3. At B: the train stands at the siding platform and its passengers arrive.
	check(drive_plan(train, func() -> bool: return executor.status == "Plan complete"), "The train reaches B and completes the plan: %s" % executor.status)
	var at: TrackStopPoint = train.movement.front_point()
	check(at.track == siding and absf(at.offset - 50.0) < 1.0, "It stands centred at B, in the siding: %s" % at)
	check(on_board.storage.total_passengers == 0, "Everyone got off: %d still on board" % on_board.storage.total_passengers)
	check(station_b.inventory.stack_amount(&"passenger", SIDING_STATION) == 0, "Arrivals leave the game rather than wait at B")
	check(station_b.inventory.stack_amount(&"passenger", TOWN_STATION) == 2 and boarded[0] == 3,
		"The 2 at B for A stay: the plan ends here and goes no further")
	if company != null:
		# Fares as PassengerFares works them out, compared with the flat base fare: the distance A → B
		# has to be paid for, or the origin got lost on the way.
		var fare: float = PassengerFares.fare(PassengerFares.position_of(station_a), PassengerFares.position_of(station_b))
		check(company.passengers_delivered - delivered_before == 3, "The company delivered 3 passengers: %d" % (company.passengers_delivered - delivered_before))
		check(is_equal_approx(company.cash - cash_before, 3.0 * fare) and fare > PassengerFares.BASE_FARE,
			"It is paid 3 distance fares of %.2f: %.2f" % [fare, company.cash - cash_before])

	# 4. Done: the plan no longer counts for passengers.
	check(transit.route_of(train) == null, "The finished plan is no passenger route any more")

	# Take everything away again (see above).
	SignalBus.passengers_boarded.disconnect(count_boarding)
	player.free()
	executor.stop(train)
	catalog.stops_by_num.erase(42)
	siding_stop.interchange = null
	siding_stop.position = siding_position
	for interchange: InterchangeData in [station_a, station_b]:
		catalog.by_num.erase(interchange.num)
		catalog.interchanges.erase(interchange)
	Managers.stations = old_stations
	Managers.passenger_transit = old_transit
	stations.free()
	transit.free()
	return true

## Station `num` named `station_name` with `stop` as its only platform, registered with the suite's
## interchange catalog (passengers' targets and fares look it up there) and given its RailStation3D view,
## which holds the interchange's shared stock.
func _rail_station(stations: StationsHolder, num: int, station_name: String, stop: RailStationData) -> InterchangeData:
	var interchange := InterchangeData.new()
	interchange.num = num
	interchange.interchange_name = station_name
	interchange.stops.append(stop)
	stop.interchange = interchange
	catalog.by_num[num] = interchange
	catalog.interchanges.append(interchange)
	stations.create_station_3d(stop)
	return interchange

## A rail stop as the route dialog adds it: AUTO, so passengers are served wherever the stop belongs to
## an interchange and the train carries passengers (StopServiceRules).
func _auto_rail_stop(num: int) -> RoutePoint:
	var point: RoutePoint = route_point(RoutePoint.Kind.STOP, num)
	point.service = EnumStopService.AUTO
	return point
#endregion
