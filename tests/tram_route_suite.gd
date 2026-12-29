extends RefCounted
## Building blocks of automatic tram driving (tram routes 1-3):
## - where trams stand at a road stop (TramTrackNetwork.stop_points(), TrackStopPoint);
## - the way from one place to another and the switches to set (RailRoutePath over the network graph);
## - stopping at a chosen place (TrainMovement stop target), with a real tram on the rail movement;
## - driving a whole route plan (TramPlanExecutor, tram routes step 4): validation, switches, stops.

const KEY: String = "koenigsberg_tram"

var failures: int = 0
var tree: SceneTree
## Tracks hold their road weakly; the test keeps the roads alive like the road store does in the game.
var _roads: Array[RoadData] = []
var _previous_interchanges: InterchangesLoader = Managers.interchanges

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	if GameTypes.ensure_initialized() != OK:
		push_error("Game catalogs failed to load")
		return 1
	var previous: TramTracksLoader = Managers.tram_tracks
	for test: Callable in [test_stop_points, test_route_path, test_stop_target, test_plan_validation, test_plan_executor, test_plan_from_depot, test_route_dialog, test_corner_drive]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	Managers.tram_tracks = previous
	if is_instance_valid(Managers.interchanges) and Managers.interchanges != _previous_interchanges:
		Managers.interchanges.free()
	Managers.interchanges = _previous_interchanges
	print("Tram route tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## A tram network from roads given as [road num, tram track num, points], installed as the game's
## (tram route segments find their tracks through Managers.tram_tracks).
func loader_of(lines: Array) -> TramTracksLoader:
	var loader := TramTracksLoader.new()
	var tram_tracks: Array[TramTrackData] = []
	for line: Array in lines:
		var road := RoadData.of(line[0], "rural_road")
		for pos: Vector3 in line[2]:
			road.add_node(RoadNode.of(road.nodes.size(), pos, road))
		road.build_curve()
		_roads.append(road)
		var tram_track := TramTrackData.of(line[1], line[0])
		tram_track.follow(road)
		loader.storage.add(tram_track)
		tram_tracks.append(tram_track)
	loader.network = TramTrackNetwork.build(tram_tracks)
	loader.is_loaded = true
	Managers.tram_tracks = loader
	return loader

func road_stop(num: int, road_num: int, node_index: int, offset: float, direction: Enums.RoadStopDirection) -> RoadStationData:
	var stop := RoadStationData.new(num, "Stop %d" % num)
	stop.road_num = road_num
	stop.anchor = LineAnchor.new(node_index, offset)
	stop.direction = direction
	return stop

## A road stop maps onto the running track trams use in the direction it serves, level with the stop.
func test_stop_points() -> bool:
	var loader: TramTracksLoader = loader_of([[95, 10, [Vector3.ZERO, Vector3(50, 0, 0), Vector3(100, 0, 0)]]])
	var network: TramTrackNetwork = loader.network
	var h: float = network.right_track(10).get_rail_node(0).position.y
	var onward: Array[TrackStopPoint] = network.stop_points(road_stop(1, 95, 1, 0.0, Enums.RoadStopDirection.ROAD_NODES_INCREASE))
	check(onward.size() == 1 and onward[0].track == network.right_track(10) and onward[0].direction == Enums.PathDirection.TRACK_NODES_INCREASE,
		"A stop served in the road's node order lies on the right-hand track, driven in node order")
	check(onward[0].world_position().distance_to(Vector3(50, h, 1.2)) < 0.05 and absf(onward[0].offset - 44.0) < 0.1,
		"The tram stands level with the stop: 50 m along the road is 44 m along the running track, which starts after the U-turn")
	var back: Array[TrackStopPoint] = network.stop_points(road_stop(2, 95, 1, 0.0, Enums.RoadStopDirection.ROAD_NODES_DECREASE))
	check(back.size() == 1 and back[0].track == network.left_track(10) and back[0].direction == Enums.PathDirection.TRACK_NODES_DECREASE
		and back[0].world_position().distance_to(Vector3(50, h, -1.2)) < 0.05,
		"A stop served against the node order lies on the left-hand track, driven against it")
	check(network.stop_points(road_stop(3, 95, 1, 10.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)).size() == 2,
		"A stop for both directions has a place on both running tracks")
	check(network.stop_points(road_stop(4, 95, 0, 2.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)).is_empty(),
		"A stop inside the U-turn clearance has no place on a running track")
	check(network.stop_points(road_stop(5, 12345, 0, 0.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)).is_empty(),
		"A stop on a road without tram track has no place either")
	loader.free()
	return true

## A T: main road a (0 -> 50 along +X), b (50 -> 100), side road c from (50, 0, 50) down to the main
## road. From the start of a to a stop up the side road the path turns in at the T, and only the
## facing switch where a's track arrives needs setting.
func test_route_path() -> bool:
	var loader: TramTracksLoader = loader_of([
		[96, 11, [Vector3.ZERO, Vector3(50, 0, 0)]],
		[97, 12, [Vector3(50, 0, 0), Vector3(100, 0, 0)]],
		[98, 13, [Vector3(50, 0, 50), Vector3(50, 0, 0)]],
	])
	var network: TramTrackNetwork = loader.network
	var graph: RailNetworkGraph = network.graph()
	var start := TrackStopPoint.of(network.right_track(11), 2.0, Enums.PathDirection.TRACK_NODES_INCREASE)
	# Road c runs towards the T, so trams going up it drive against its node order, on its left track.
	var targets: Array[TrackStopPoint] = network.stop_points(road_stop(6, 98, 0, 20.0, Enums.RoadStopDirection.ROAD_NODES_DECREASE))
	check(targets.size() == 1 and targets[0].track == network.left_track(13), "The stop up the side road lies on its left-hand track")
	var path: RailRoutePath = RailRoutePath.find(graph, start, targets[0])
	check(path != null and path.vertices.size() == 3, "Three tracks: a's right-hand track, the turn in, the side road's left-hand track")
	if path == null:
		loader.free()
		return true
	var steps: Array[Array] = path.steps(graph)
	var turn_in: RailTrackData = steps[1][0]
	check(steps[0][0] == network.right_track(11) and turn_in.line_name.contains("turn in") and steps[2][0] == network.left_track(13)
		and steps[2][1] == Enums.PathDirection.TRACK_NODES_DECREASE, "The path turns into the side road and drives up it on the right side")
	var expected: float = start.remaining_on_track() + turn_in.curve.get_baked_length() + targets[0].into_track()
	check(absf(path.length - expected) < 0.01, "The length runs from the start point to the stop: %.2f against %.2f" % [path.length, expected])
	var facing: RailJunctionData = network.right_track(11).end_junction()
	check(path.switch_settings.size() == 1 and path.switch_settings[0].junction == facing and path.switch_settings[0].movable_track_num == turn_in.num
		and absf(path.switch_settings[0].metres_from_start - start.remaining_on_track()) < 0.01,
		"Only the facing switch where a's track arrives must be set, to the turn in, at the end of a's track")
	check(facing.setting.current.connected != turn_in.num, "Planning a path changes no switch")
	path.apply_switches()
	check(facing.setting.current.connected == turn_in.num, "Applying the path sets the switch")

	var ahead := RailRoutePath.find(graph, start, TrackStopPoint.of(network.right_track(11), 20.0, Enums.PathDirection.TRACK_NODES_INCREASE))
	check(ahead != null and ahead.vertices.size() == 1 and absf(ahead.length - 18.0) < 0.01 and ahead.switch_settings.is_empty(),
		"A place ahead on the same track is just the distance along it")
	var behind := RailRoutePath.find(graph, start, TrackStopPoint.of(network.right_track(11), 1.0, Enums.PathDirection.TRACK_NODES_INCREASE))
	var turns: int = 0
	if behind != null:
		for step: Array in behind.steps(graph):
			turns += 1 if step[0].line_name.contains("U-turn") else 0
	check(behind != null and behind.vertices.front() == behind.vertices.back() and turns >= 1 and behind.length > 50.0,
		"A place just behind on the same track is reached the long way round, through a U-turn")
	loader.free()
	return true

## A tram stops by itself with its centre at a stop target, braking like for a red signal, and drives
## on once the target is cleared. A target beyond a U-turn is reached through it.
func test_stop_target() -> bool:
	var loader: TramTracksLoader = loader_of([[99, 14, [Vector3.ZERO, Vector3(50, 0, 0), Vector3(100, 0, 0)]]])
	var right: RailTrackData = loader.network.right_track(14)
	var left: RailTrackData = loader.network.left_track(14)
	var tram: Train3D = Train3D.of(KEY, VehicleStartPos.of_track(right, 0, Enums.PathDirection.TRACK_NODES_INCREASE))
	tree.root.add_child(tram)
	var movement: TrainMovement = tram.movement
	movement.set_stop_target(TrackStopPoint.of(right, 30.0, Enums.PathDirection.TRACK_NODES_INCREASE))
	movement.start()
	movement.speed.target = 1.0
	check(run_until_stopped(movement), "The tram comes to a stand at its stop target")
	var at: Vector3 = tram.locomotive.global_position
	check(absf(at.x - 36.0) < TrainMovement.STOP_REACHED_METRES + 0.1 and absf(at.z - 1.2) < 0.05,
		"Its centre stands at the target, 30 m along the right-hand track (x = 36): %s" % at)

	movement.clear_stop_target()
	# Pulling away is slow on purpose: brakes release over 2 s, then the throttle opens over 8 s.
	for step: int in 60 * 15:
		movement.update_speed(1.0 / 60.0)
		movement.move_forwards(1.0 / 60.0)
	check(tram.locomotive.global_position.x > at.x + 1.0, "With the target cleared it drives on")

	movement.set_stop_target(TrackStopPoint.of(left, 30.0, Enums.PathDirection.TRACK_NODES_DECREASE))
	check(run_until_stopped(movement), "A target on the left-hand track is reached through the U-turn at the far end")
	at = tram.locomotive.global_position
	check(absf(at.x - 36.0) < TrainMovement.STOP_REACHED_METRES + 0.1 and absf(at.z + 1.2) < 0.05,
		"It stands at the target on the way back, left of the road centre: %s" % at)
	tram.free()
	loader.free()
	return true

## A real tram drives round a right-angle corner (its corner tracks, see TramTrackNetwork
## ._connect_corner()) without derailing, stops on the far road, and comes back round the same corner
## on the other track after the U-turn at the far end.
func test_corner_drive() -> bool:
	var loader: TramTracksLoader = loader_of([
		[190, 24, [Vector3(-60, 0, 0), Vector3.ZERO]],
		[191, 25, [Vector3.ZERO, Vector3(0, 0, 60)]],
	])
	var network: TramTrackNetwork = loader.network
	check(network.corner_tracks.size() == 2, "The two roads meet at a corner with two corner tracks")
	var tram: Train3D = Train3D.of(KEY, VehicleStartPos.of_track(network.right_track(24), 0, Enums.PathDirection.TRACK_NODES_INCREASE))
	tree.root.add_child(tram)
	var movement: TrainMovement = tram.movement
	var beyond := TrackStopPoint.of(network.right_track(25), 20.0, Enums.PathDirection.TRACK_NODES_INCREASE)
	movement.set_stop_target(beyond)
	movement.start()
	movement.speed.target = 1.0
	check(run_until_stopped(movement) and not movement.derailed, "The tram rounds the corner and stops on the far road")
	var at: Vector3 = tram.locomotive.global_position
	var expected: Vector3 = beyond.world_position()
	check(Vector2(at.x, at.z).distance_to(Vector2(expected.x, expected.z)) < 1.0, "It stands at the target: %s, expected %s" % [at, expected])
	var back := TrackStopPoint.of(network.left_track(24), 20.0, Enums.PathDirection.TRACK_NODES_DECREASE)
	movement.set_stop_target(back)
	check(run_until_stopped(movement) and not movement.derailed, "After the U-turn it rounds the corner again on the other track and stops")
	tram.free()
	loader.free()
	return true

## Drive at full speed until the tram stands at its stop target (true), or give up after four minutes.
func run_until_stopped(movement: TrainMovement) -> bool:
	for step: int in 60 * 240:
		movement.update_speed(1.0 / 60.0)
		movement.move_forwards(1.0 / 60.0)
		if movement.is_at_stop_target():
			return true
		if movement.derailed or not movement.is_started:
			return false
	return false

#region Route plans (TramPlanExecutor)
## The T of test_route_path, under other numbers, with a stop up the side road (served going up it,
## away from the T) and one on the main road beyond the T (both directions). The stops are installed
## as the game's (the executor reads them from Managers.interchanges).
func t_network_with_stops() -> TramTracksLoader:
	var loader: TramTracksLoader = loader_of([
		[196, 21, [Vector3.ZERO, Vector3(50, 0, 0)]],
		[197, 22, [Vector3(50, 0, 0), Vector3(100, 0, 0)]],
		[198, 23, [Vector3(50, 0, 50), Vector3(50, 0, 0)]],
	])
	var catalog := InterchangesLoader.new()
	catalog.stops_by_num[30] = road_stop(30, 198, 0, 20.0, Enums.RoadStopDirection.ROAD_NODES_DECREASE)
	catalog.stops_by_num[31] = road_stop(31, 197, 0, 25.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)
	if is_instance_valid(Managers.interchanges) and Managers.interchanges != _previous_interchanges:
		Managers.interchanges.free()
	Managers.interchanges = catalog
	return loader

func stop_point(num: int, kind: RoutePoint.Kind = RoutePoint.Kind.STOP) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = kind
	point.target_num = num
	return point

## A tram plan needs stops on tram track, joined by tram paths; depots and markers are road things.
func test_plan_validation() -> bool:
	var loader: TramTracksLoader = t_network_with_stops()
	var stops: Dictionary = Managers.interchanges.stops_by_num
	var plan := RoutePlan.new()
	plan.points = [stop_point(30)]
	check(TramPlanExecutor.validate_plan(plan, loader.network, stops, null).contains("at least two"), "One point is not a route")
	plan.points = [stop_point(30), stop_point(31)]
	check(TramPlanExecutor.validate_plan(plan, loader.network, stops, null) == "", "Two stops on the network make a valid plan")
	plan.repeat_route = true
	check(TramPlanExecutor.validate_plan(plan, loader.network, stops, null) == "", "And it may repeat: the way back runs through the U-turns")
	plan.points = [stop_point(30), stop_point(31, RoutePoint.Kind.DEPOT)]
	check(TramPlanExecutor.validate_plan(plan, loader.network, stops, null).contains("only visit stops"), "A depot point is refused")
	var off_track := road_stop(32, 12345, 0, 0.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)
	stops[32] = off_track
	plan.points = [stop_point(30), stop_point(32)]
	check(TramPlanExecutor.validate_plan(plan, loader.network, stops, null).contains("not on tram track"), "A stop on a road without tram track is refused")
	loader.free()
	return true

## A tram drives a plan by itself: from the start of the main road up the side road (the facing switch
## at the T is set on the way), stands at the side-road stop, then turns at the side road's end, comes
## back down, turns onto the main road beyond the T and stands at the second stop.
func test_plan_executor() -> bool:
	var loader: TramTracksLoader = t_network_with_stops()
	var network: TramTrackNetwork = loader.network
	var stops: Dictionary = Managers.interchanges.stops_by_num
	var tram: Train3D = Train3D.of(KEY, VehicleStartPos.of_track(network.right_track(21), 0, Enums.PathDirection.TRACK_NODES_INCREASE))
	tree.root.add_child(tram)
	tram.route_plan.points = [stop_point(30), stop_point(31)]
	var executor: TramPlanExecutor = tram.plan_execution as TramPlanExecutor
	check(executor != null, "A tram gets the tram executor")
	check(executor.start(tram), "The plan starts: %s" % executor.status)
	var facing: RailJunctionData = network.right_track(21).end_junction()
	var side_place: TrackStopPoint = network.stop_points(stops[30])[0]
	var turn_in: int = -1
	for setting: RailRoutePath.SwitchSetting in RailRoutePath.find(network.graph(), tram.movement.front_point(), side_place).switch_settings:
		turn_in = setting.movable_track_num
	check(facing.setting.current.connected != turn_in, "At departure the facing switch still leads straight on: it is set only when the tram comes near")

	check(drive_plan(tram, func() -> bool: return executor.current_point == 1), "The tram reaches the side-road stop: %s" % executor.status)
	check(facing.setting.current.connected == turn_in, "On the way it set the facing switch at the T to the turn in")
	var at: Vector3 = tram.locomotive.global_position
	var expected: Vector3 = side_place.world_position()
	check(Vector2(at.x, at.z).distance_to(Vector2(expected.x, expected.z)) < 1.0, "It stood at the stop, on the side road's left-hand track: %s, expected %s" % [at, expected])

	check(drive_plan(tram, func() -> bool: return executor.status == "Plan complete"), "It reaches the main-road stop and completes the plan: %s" % executor.status)
	at = tram.locomotive.global_position
	var ends: Array[Vector3] = []
	for place: TrackStopPoint in network.stop_points(stops[31]):
		ends.append(place.world_position())
	check(ends.any(func(end: Vector3) -> bool: return Vector2(at.x, at.z).distance_to(Vector2(end.x, end.z)) < 1.0),
		"It stands at one of the main-road stop's places: %s" % at)
	check(not executor.running and is_zero_approx(tram.movement.speed.target), "A completed plan leaves the tram without traction")

	# Manual takeover pauses the plan; leaving the tram resumes it.
	tram.route_plan.points = [stop_point(30), stop_point(31)]
	check(executor.start(tram), "The plan starts again")
	tram.player_driving = true
	tram.movement.speed.target = 0.0
	for step: int in 60:
		executor.tick(tram)
	check(executor.running and executor.current_point == 0 and is_zero_approx(tram.movement.speed.target), "While the player drives, the executor leaves the controls alone")
	executor.stop(tram)
	tram.free()
	loader.free()
	return true

## A plan started while a new tram is still rolling out of its depot, on a depot road as short as the one
## in Stralsund: the tram's nose reaches the T's switch at once, and the switch leads the wrong way.
## The tram must get to its first stop anyway. The Königsberg tram stands just short of the switch and
## can still set it; the longer ET50 stands on it, so it goes the way the switch is set and turns round.
## Before 2026-12-28 the end of the rollout stopped both for good, and the ET50 waited for itself.
func test_plan_from_depot() -> bool:
	for key: String in [KEY, "et50"]:
		var loader: TramTracksLoader = loader_of([
			[196, 21, [Vector3.ZERO, Vector3(50, 0, 0)]],
			[197, 22, [Vector3(50, 0, 0), Vector3(100, 0, 0)]],
			[198, 23, [Vector3(50, 0, 17.5), Vector3(50, 0, 0)]],
		])
		var network: TramTrackNetwork = loader.network
		var catalog := InterchangesLoader.new()
		catalog.stops_by_num[30] = road_stop(30, 196, 0, 25.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)
		catalog.stops_by_num[31] = road_stop(31, 197, 0, 25.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)
		if is_instance_valid(Managers.interchanges) and Managers.interchanges != _previous_interchanges:
			Managers.interchanges.free()
		Managers.interchanges = catalog
		var tram: Train3D = Train3D.of(key, VehicleStartPos.of_track(network.right_track(23), 0, Enums.PathDirection.TRACK_NODES_INCREASE))
		tree.root.add_child(tram)
		tram.movement.start_rollout(tram.length_in_m() + 10.0)
		# The first stop lies on the arm the switch is not set to.
		tram.route_plan.points = [stop_point(31), stop_point(30)]
		var executor: TramPlanExecutor = tram.plan_execution as TramPlanExecutor
		check(executor.start(tram), "%s: the plan starts during the rollout: %s" % [key, executor.status])
		check(drive_plan(tram, func() -> bool: return executor.current_point == 1), "%s: the tram gets from the depot to its first stop: %s" % [key, executor.status])
		check(not tram.movement.derailed, "%s: it did not derail at the depot's switch" % key)
		executor.stop(tram)
		tram.free()
		loader.free()
	return true

## The route dialog opened for a tram: titled for trams, stops only, and only stops on tram track.
## Starting the plan from it hands the plan to the tram's executor.
func test_route_dialog() -> bool:
	var loader: TramTracksLoader = t_network_with_stops()
	var network: TramTrackNetwork = loader.network
	Managers.interchanges.stops_by_num[32] = road_stop(32, 12345, 0, 0.0, Enums.RoadStopDirection.BOTH_DIRECTIONS)
	var tram: Train3D = Train3D.of(KEY, VehicleStartPos.of_track(network.right_track(21), 0, Enums.PathDirection.TRACK_NODES_INCREASE))
	tree.root.add_child(tram)
	var dialog := RouteDialog.create(tram)
	tree.root.add_child(dialog)
	check(dialog.title_text.begins_with("Tram route · "), "The dialog is titled for trams, with the tram type: %s" % dialog.title_text)
	var points: Node = dialog.get_node("%Route points")
	var kind: OptionButton = points.get_node("%PointKind")
	check(kind.item_count == 1 and kind.get_item_id(0) == RoutePoint.Kind.STOP and kind.disabled, "Trams can only add stops")
	var targets: OptionButton = points.get_node("%Targets")
	var offered: Array[String] = []
	for index: int in range(targets.item_count):
		offered.append(targets.get_item_text(index))
	check(offered.size() == 2 and offered.all(func(text: String) -> bool: return not text.contains("stop 32")),
		"Only the two stops on tram track are offered, not the one on a road without track: %s" % [offered])
	var add: Button = points.get_node("%AddPoint")
	for index: int in range(2):
		targets.select(index)
		add.pressed.emit()
		# Each new stop opens its service dialog; keep the Auto service it starts with.
		var service := UiState.current_diag as StopServiceDialog
		check(service != null, "Adding a tram stop opens its service dialog")
		if service != null:
			service.confirm()
			# The suite runs synchronously: free the closed dialog now instead of waiting a frame.
			service.free()
	check(dialog.plan.points.size() == 2, "Both stops are added to the draft")
	check(dialog.plan.points.all(func(point: RoutePoint) -> bool: return point.service == EnumStopService.AUTO), "New tram stops are on Auto")
	(dialog.get_node("%StartButton") as Button).pressed.emit()
	check(tram.plan_execution.running and tram.route_plan.points.size() == 2, "Start hands the plan to the tram's executor: %s" % tram.plan_execution.status)
	check(RouteStatusLabel.status_line(tram).contains("Take controls"), "The HUD line offers a manual handoff while the tram runs")
	tram.player_driving = true
	check(RouteStatusLabel.status_line(tram).contains("paused while you drive"), "The HUD distinguishes a line waiting for its manual driver")
	tram.player_driving = false
	tram.plan_execution.stop(tram)
	check(RouteStatusLabel.status_line(tram) == "Route: Stopped · Take controls in the action wheel",
		"After stopping the passenger sees why the plan stopped and how to take over")
	check(RouteStatusLabel.status_line(null) == "", "No vehicle, no line")
	if is_instance_valid(dialog):
		dialog.free()
	tram.free()
	loader.free()
	return true

## Step the tram and its executor until `done` holds (true), the plan stops, or ten minutes pass.
func drive_plan(tram: Train3D, done: Callable) -> bool:
	for step: int in 60 * 600:
		tram.movement.update_speed(1.0 / 60.0)
		tram.movement.move_forwards(1.0 / 60.0)
		tram.plan_execution.tick(tram)
		if done.call():
			return true
		if not tram.plan_execution.running:
			return done.call()
	return false
#endregion
