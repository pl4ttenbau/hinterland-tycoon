extends RefCounted
## Train routing step 4: a railway train drives a route plan by itself (TrainPlanExecutor on the
## shared AbstractRailPlanExecutor). 4a/4b: it runs through a rail marker without stopping, sets the
## switch into the siding on the way and stands centred at the siding's stop. 4c: it reverses in place
## when that is cheaper, stands at a marker to reverse there, and turns at a track end on the way.
## Step 5: the route dialog offers a train rail stops and rail markers. Step 6: trains run on lines.
## Step 7: trains serve rail stops for goods and passengers (transfer stops, reach from the middle).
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
	for test: StringName in [&"test_executor_choice", &"test_validation", &"test_drive", &"test_reverse_in_place", &"test_zigzag", &"test_route_dialog", &"test_lines", &"test_stop_service"]:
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
## metres along `track`. 10 kN on 20 t, up to 36 km/h.
func make_train(track: RailTrackData, distance: float) -> Train3D:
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
	vehicle.vehicle_obj.veh_type = veh_type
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
	check(LineList.row(rail_line, 1)[1] == "Trains", "The Lines list calls its kind Trains")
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
