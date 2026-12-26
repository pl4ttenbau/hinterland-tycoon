extends RefCounted
## Tram vehicles: the tram catalog, TramVehicleTypeData kept apart from rail and road types, the
## Königsberg tram scene (TramVehicle3D root, one atlas material, clickable collider), and a tram
## driving round a tram line with the rail movement (Train3D on TramTrackNetwork running tracks),
## buying one at a tram depot, and serving a road stop by hand.

const KEY: String = "koenigsberg_tram"

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

var tree: SceneTree

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	if GameTypes.ensure_initialized() != OK:
		push_error("Game catalogs failed to load")
		return 1
	for test: Callable in [test_catalog, test_mapper, test_scene, test_et50, test_track_addresses, test_drive, test_drive_fork, test_depot, test_stop]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Tram vehicle tests: %d failures" % failures)
	return 1 if failures > 0 else 0

func test_catalog() -> bool:
	var tram: VehicleTypeData = GameTypes.get_veh_type(KEY)
	check(tram is TramVehicleTypeData, "The Königsberg tram is loaded from the tram catalog")
	if not tram is TramVehicleTypeData:
		return true
	# Rail depots and the road spawn dialog filter on these classes, so a tram never shows up there.
	check(not tram is RailVehicleTypeData and not tram is RoadVehicleTypeData, "A tram is neither a rail nor a road vehicle type")
	check(tram.usable_infr.domain == EnumInfrDomain.TRAM and tram.usable_infr.subtype.is_empty(), "A tram runs on tram track, which has no gauge choice")
	check(tram.has_motor and tram.motor_type == GameEnums.MotorType.ELECTRIC and tram.capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER,
		"The tram is an electric passenger railcar")
	check(tram.get_purchase_price() == TramVehicleTypeData.PRICING.price_for(tram), "The stored price matches the rail pricing formula")
	return true

func test_mapper() -> bool:
	var entry: Dictionary = {"key": "t", "display_name": "T", "model_scene_path": "res://t.tscn", "max_speed_kmh": 25,
		"has_motor": true, "motor_type": "ELECTRIC", "length_metres": 9.0}
	var bare: TramVehicleTypeData = VehicleMapper.tram_type_dict_to_class(entry)
	check(bare != null and bare.usable_infr.domain == EnumInfrDomain.TRAM, "The tram catalog implies the TRAM domain")
	print("Checking invalid tram vehicle entries; the following errors are expected.")
	for usable: Dictionary in [{"domain": "RAIL"}, {"subtype": "1000_MM"}]:
		var bad: Dictionary = entry.duplicate(true)
		bad["usable_infr"] = usable
		check(VehicleMapper.tram_type_dict_to_class(bad) == null, "Rejected tram infrastructure: %s" % str(usable))
	return true

func test_scene() -> bool:
	var vehicle: RailVehicle3D = RailVehicle3D.of_vehicle_obj(VehicleData.of(KEY))
	check(vehicle is TramVehicle3D, "The tram scene root is a TramVehicle3D")
	var meshes: Array[Node] = vehicle.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() == 1, "The tram is one merged mesh")
	if meshes.size() == 1:
		var mesh := meshes[0] as MeshInstance3D
		check(mesh.name == "koenigsberg_tram" and mesh.layers == RenderLayers.VEHICLES, "The mesh is named after the tram and renders on Vehicles")
		check(mesh.mesh.get_surface_count() == 1, "The tram has one atlas material")
		var triangles: int = (mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		check(triangles == 3166, "The tram keeps its 3,166 triangles (got %d)" % triangles)
		var mat := mesh.get_active_material(0) as StandardMaterial3D
		check(mat != null and mat.albedo_texture != null and mat.normal_enabled and mat.normal_texture != null
			and mat.roughness_texture != null and mat.metallic_texture != null, "The atlas carries albedo, normal and metallic/roughness maps")
		var box: AABB = mesh.get_aabb()
		check(absf(box.size.z - vehicle.vehicle_obj.veh_type.length_metres) < 0.01 and absf(box.get_center().z) < 0.01,
			"The catalog length matches the mesh, centred between its ends")
		check(absf(box.position.y + 0.025) < 0.005, "Wheel treads sit at Y = 0, only the lifeguard reaches below")
	var collider := vehicle.get_node_or_null("VehicleCollider") as VehicleCollider
	check(collider != null and collider.vehicle3d == vehicle, "The tram is clickable through its VehicleCollider")
	vehicle.free()
	return true

## The LOWA ET50: a second tram type, with its route sign as a separate material on its own UV set.
func test_et50() -> bool:
	var tram: VehicleTypeData = GameTypes.get_veh_type("et50")
	check(tram is TramVehicleTypeData and tram.usable_infr.domain == EnumInfrDomain.TRAM, "The ET50 is loaded from the tram catalog")
	if not tram is TramVehicleTypeData:
		return true
	check(tram.has_motor and tram.motor_type == GameEnums.MotorType.ELECTRIC and tram.capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER,
		"The ET50 is an electric passenger railcar")
	check(tram.get_purchase_price() == TramVehicleTypeData.PRICING.price_for(tram),
		"The ET50's stored price matches the rail pricing formula: %s vs %s" % [tram.get_purchase_price(), TramVehicleTypeData.PRICING.price_for(tram)])
	var vehicle: RailVehicle3D = RailVehicle3D.of_vehicle_obj(VehicleData.of("et50"))
	check(vehicle is TramVehicle3D, "The ET50 scene root is a TramVehicle3D")
	var meshes: Array[Node] = vehicle.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() == 1, "The ET50 is one merged mesh")
	if meshes.size() == 1:
		var mesh := meshes[0] as MeshInstance3D
		check(mesh.name == "et50" and mesh.layers == RenderLayers.VEHICLES, "The mesh is named after the tram and renders on Vehicles")
		check(mesh.mesh.get_surface_count() == 2, "Body atlas and route sign are two materials")
		if mesh.mesh.get_surface_count() == 2:
			var triangles: int = 0
			for surface: int in 2:
				triangles += (mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			check(triangles == 4434, "The ET50 keeps its 4,434 triangles (got %d)" % triangles)
			var body := mesh.get_active_material(0) as StandardMaterial3D
			var signs := mesh.get_active_material(1) as StandardMaterial3D
			check(body != null and body.albedo_texture != null and body.albedo_texture.get_width() == 4096, "The body atlas is 4096 px wide")
			check(signs != null and signs.albedo_texture != null and signs.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED,
				"The route sign is a transparent material of its own")
			check((mesh.mesh.surface_get_arrays(1)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).size() > 0, "The route sign keeps its second UV set")
		var box: AABB = mesh.get_aabb()
		check(absf(box.size.z - tram.length_metres) < 0.01 and absf(box.get_center().z) < 0.01,
			"The catalog length matches the mesh, centred between its ends")
		check(absf(box.position.y) < 0.005, "Wheel treads sit at Y = 0")
	var collider := vehicle.get_node_or_null("VehicleCollider") as VehicleCollider
	check(collider != null and collider.vehicle3d == vehicle, "The ET50 is clickable through its VehicleCollider")
	var camera := vehicle.get_node_or_null("Camera3D") as Camera3D
	check(camera != null and camera.position.z > -tram.length_metres / 2.0 and camera.position.z < 0.0, "The driving camera sits in the front cab")
	vehicle.free()
	return true

## Track numbers repeat across networks: railway track 0 and tram running track 0 are different
## tracks. RailTrackData.find_in() and VehicleStartPos must always find the one in the named network.
func test_track_addresses() -> bool:
	var previous_rails: RailsLoader = Managers.rails
	var previous_trams: TramTracksLoader = Managers.tram_tracks
	var rails := RailsLoader.new()
	Managers.rails = rails
	var rail := RailTrackData.new()
	rail.num = 0
	rail.add_node(RailNodeData.of(0, Vector3(0, 0, 500), rail))
	rail.add_node(RailNodeData.of(1, Vector3(0, 0, 600), rail))
	rails.track_storage.add(rail)
	var loader: TramTracksLoader = lone_line(93, 4)
	var tram_zero: RailTrackData = loader.network.find(0)
	check(tram_zero != null and tram_zero != rail and tram_zero.infr_domain == EnumInfrDomain.TRAM,
		"The tram network has its own track 0")
	check(RailTrackData.find_in(EnumInfrDomain.RAIL, 0) == rail and RailTrackData.find_in(EnumInfrDomain.TRAM, 0) == tram_zero,
		"find_in() looks a number up in the named network only")
	check(RailTrackData.find_in(EnumInfrDomain.TRAM, 999) == null, "A number the network doesn't have finds nothing")
	var on_tram: VehicleStartPos = VehicleStartPos.of_track(tram_zero, 1, Enums.PathDirection.TRACK_NODES_INCREASE)
	var on_rail: VehicleStartPos = VehicleStartPos.of(0, 1, Enums.PathDirection.TRACK_NODES_INCREASE)
	check(on_tram.infr_domain == EnumInfrDomain.TRAM and on_tram.track() == tram_zero and on_tram.start_node() == tram_zero.get_rail_node(1),
		"A tram start position keeps its address and finds the tram track")
	check(on_rail.infr_domain == EnumInfrDomain.RAIL and on_rail.track() == rail and on_rail.start_node() == rail.get_rail_node(1),
		"A rail start position with the same number finds the railway track")
	var segment := VehiclePathSegment.of_track(tram_zero, Enums.PathDirection.TRACK_NODES_INCREASE)
	check(segment.as_rail_track() == tram_zero and not segment.same_track(VehiclePathSegment.of_rail(0, Enums.PathDirection.TRACK_NODES_INCREASE)),
		"Path segments on tram track 0 and rail track 0 are on different tracks")
	on_tram.node_index = 9999
	check(on_tram.start_node() == null, "A start node beyond the track's end is null, not an error")
	Managers.tram_tracks = previous_trams
	loader.free()
	Managers.rails = previous_rails
	rails.free()
	return true

## Roads are held weakly by their tram tracks; the test keeps them alive like the road store does.
var _roads: Array[RoadData] = []

## A lone 100 m road along +X with a tram track and its running tracks, made the current tram network
## (Managers.tram_tracks), the way the movement finds tram tracks. Callers restore the previous one.
func lone_line(road_num: int, tram_num: int) -> TramTracksLoader:
	return loader_of([[road_num, tram_num, [Vector3.ZERO, Vector3(50, 0, 0), Vector3(100, 0, 0)]]])

## A tram network from roads given as [road num, tram track num, points], installed as the game's.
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

## Run a tram at full speed and note every track its front runs on, in order, until it has been on
## `count` tracks, stops or derails. `on_step`, if given, is called after every step with the track
## the front is on, e.g. to record positions.
func run_tram(train: Train3D, count: int, on_step: Callable = Callable()) -> Array[RailTrackData]:
	var movement: TrainMovement = train.movement
	movement.start()
	movement.speed.target = 1.0
	var visited: Array[RailTrackData] = [movement.current_segment.as_rail_track()]
	for step: int in 60 * 240:
		movement.update_speed(1.0 / 60.0)
		movement.move_forwards(1.0 / 60.0)
		var track: RailTrackData = movement.current_segment.as_rail_track()
		if track != visited.back():
			visited.append(track)
		if on_step.is_valid():
			on_step.call(track)
		if visited.size() >= count or movement.derailed or not movement.is_started:
			break
	return visited

## A tram on a lone 100 m road along +X: it leaves on the right-hand track, turns at the far end,
## comes back on the left-hand track and turns again, all through the unchanged rail movement.
func test_drive() -> bool:
	var previous: TramTracksLoader = Managers.tram_tracks
	var loader: TramTracksLoader = lone_line(90, 1)
	var tram_track: TramTrackData = loader.storage.find(1) as TramTrackData
	var right: RailTrackData = loader.network.right_track(1)
	var left: RailTrackData = loader.network.left_track(1)
	var start := VehicleStartPos.of_track(right, 0, Enums.PathDirection.TRACK_NODES_INCREASE)
	var train: Train3D = Train3D.of(KEY, start)
	tree.root.add_child(train)
	var movement: TrainMovement = train.movement
	check(movement.current_segment.infr_domain == EnumInfrDomain.TRAM and movement.current_segment.as_rail_track() == right,
		"The tram starts on the right-hand running track")
	var on_road: float = tram_track.surface_height() + TramTrackNetwork.RAIL_HEAD_HEIGHT
	check(absf(train.locomotive.global_position.y - on_road) < 0.01 and absf(train.locomotive.global_position.z - 1.2) < 0.05,
		"The tram stands on the rails on the road surface, right of the road centre")
	# Positions of the tram while its front runs on the left-hand track, to see which way it goes.
	var on_left: Array[Vector3] = []
	var visited: Array[RailTrackData] = run_tram(train, 5, func(track: RailTrackData) -> void:
		if track == left:
			on_left.append(train.locomotive.global_position))
	check(not movement.derailed and movement.is_started, "The tram keeps running through both U-turns")
	check(visited.size() >= 5 and visited[2] == left and visited[4] == right and visited[1].line_name.contains("U-turn")
		and visited[3].line_name.contains("U-turn"), "Right track, U-turn, left track, U-turn, right track again: %s" % str(visited))
	check(on_left.size() > 2 and on_left.back().x < on_left.front().x - 50.0 and absf(on_left[on_left.size() / 2].z + 1.2) < 0.05,
		"On the left-hand track the tram drives back towards the start, left of the road centre (keeps right)")
	train.free()
	Managers.tram_tracks = previous
	loader.free()
	return true

## A T: main road a (0 → 50 along +X) and b (50 → 100), side road c from (50, 0, 50) down to the main
## road. A tram goes straight through by default; with the switch set it turns into the side road, keeps
## right there, turns round at its end and comes back out onto the main road, all through the
## unchanged rail movement.
func test_drive_fork() -> bool:
	var previous: TramTracksLoader = Managers.tram_tracks
	var loader: TramTracksLoader = loader_of([
		[92, 3, [Vector3.ZERO, Vector3(50, 0, 0)]],
		[93, 4, [Vector3(50, 0, 0), Vector3(100, 0, 0)]],
		[94, 5, [Vector3(50, 0, 50), Vector3(50, 0, 0)]],
	])
	var network: TramTrackNetwork = loader.network
	var start := VehicleStartPos.of_track(network.right_track(3), 0, Enums.PathDirection.TRACK_NODES_INCREASE)

	var straight_on: Train3D = Train3D.of(KEY, start)
	tree.root.add_child(straight_on)
	var straight: Array[RailTrackData] = run_tram(straight_on, 3)
	check(not straight_on.movement.derailed and straight.size() == 3 and straight[1].line_name.contains("through")
		and straight[2] == network.right_track(4), "By default the tram runs straight through the T: %s" % str(straight))
	straight_on.free()

	# Set the facing switch at the end of a's right-hand track to the turn into the side road.
	var facing: RailJunctionData = network.right_track(3).end_junction()
	var turn_in: RailTrackData = null
	for arm: RailJunctionArm in facing.node_forks:
		if arm.track.line_name.contains("turn in"):
			turn_in = arm.track
	check(turn_in != null and facing.set_connected_track(turn_in.num), "The facing switch is set to turn into the side road")
	var turning: Train3D = Train3D.of(KEY, start)
	tree.root.add_child(turning)
	var visited: Array[RailTrackData] = run_tram(turning, 7)
	check(not turning.movement.derailed and turning.movement.is_started, "The tram takes the turns without derailing")
	check(visited.size() == 7 and visited[1] == turn_in and visited[2] == network.left_track(5) and visited[3].line_name.contains("U-turn")
		and visited[4] == network.right_track(5) and visited[5].line_name.contains("turn out") and visited[6] == network.left_track(3),
		"Turn in, up the side road on its left track, U-turn, back on its right track, turn out onto the main road: %s" % str(visited))
	turning.free()
	Managers.tram_tracks = previous
	loader.free()
	return true

## A tram depot at either end of a lone road: trams leave on the track leading away from it, roll out,
## and the depot exit must be clear for the next one. Also the depot view and the buy dialog.
func test_depot() -> bool:
	var previous_trams: TramTracksLoader = Managers.tram_tracks
	var loader: TramTracksLoader = lone_line(91, 2)
	var tram_track: TramTrackData = loader.storage.find(2) as TramTrackData
	var depot: TramDepotData = TramDepotData.of_json({"num": 4, "name": "Test tram depot", "tramTrackNum": 2, "trackPos": "START"})
	check(depot.num == 4 and depot.depot_name == "Test tram depot" and depot.tram_track_num == 2 and depot.is_at_start()
		and depot.type == EnumEntityType.TRAM_DEPOT, "A tram depot record is read")
	var at_end: TramDepotData = TramDepotData.of_json({"num": 5, "tramTrackNum": 2, "trackPos": "END"})
	var end_start: VehicleStartPos = at_end.start_position(loader.network)
	var left: RailTrackData = loader.network.left_track(2)
	check(end_start.track() == left and end_start.node_index == left.node_count() - 1 and end_start.dir == Enums.PathDirection.TRACK_NODES_DECREASE,
		"At the road's last node, trams leave on the left-hand track, against its node order")

	# The view covers the U-turn: entrance where the running tracks start, building towards the line end.
	var view: TramDepot3D = TramDepot3D.of(depot)
	tree.root.add_child(view)
	var entrance: Vector3 = Vector3(TramTrackNetwork.ENDCAP_LENGTH, 0, 0)
	check(view.align_to_track(tram_track.ensure_curve()) and view.get_node("TrackEntrance").global_position.distance_to(entrance) < 0.01
		and view.global_position.x < entrance.x - 1.0, "The depot entrance sits where the running tracks start, the building over the U-turn")
	var start: VehicleStartPos = depot.start_position(loader.network)
	check(start.start_node().position.distance_to(view.get_node("TrackEntrance").global_position) < 1.5,
		"Trams leave the depot right at its entrance (on the right-hand track, 1.2 m beside the centre)")
	var previous_depots: Array[TramDepotData] = GlobalState.tram_depots
	var only_this: Array[TramDepotData] = [depot]
	GlobalState.tram_depots = only_this
	check(TramDepotData.at_end(2, false) == depot and TramDepotData.at_end(2, true) == null, "The depot is found at its track end")
	check(not TramTracksLoader.shows_endcap(loader.network, 2, false) and TramTracksLoader.shows_endcap(loader.network, 2, true),
		"No U-turn endcap is drawn where the depot stands; the other line end keeps its endcap")
	check(loader.network.is_capped(2, false), "The U-turn track itself stays: trams turn round inside the depot")
	GlobalState.tram_depots = previous_depots
	check((view.get_node("TramDepotCollider") as ClickableCollider).click_owner() == view, "A click on the building reaches the tram depot")
	view.free()

	# Buying: no player, so no money changes hands here (the road suite covers paying).
	var placer := VehiclePlacer.new()
	tree.root.add_child(placer)
	var previous_vehicles: VehiclePlacer = Managers.vehicles
	Managers.vehicles = placer
	var tram: Train3D = placer.spawn_tram_at_depot(KEY, depot)
	check(tram != null and placer.trains.has(tram) and tram.movement.current_segment.as_rail_track() == loader.network.right_track(2)
		and tram.movement.is_started, "A bought tram leaves on the right-hand track and starts rolling out")
	check(placer.spawn_tram_at_depot(KEY, depot) == null and placer.last_tram_spawn_error.contains("Move the tram"),
		"The next tram waits until the depot exit is clear")
	if tram != null:
		for step: int in 60 * 60:
			tram.movement.update_speed(1.0 / 60.0)
			tram.movement.move_forwards(1.0 / 60.0)
		check(absf(tram.movement.m_passed_since_start - (tram.length_in_m() + VehiclePlacer.TRAM_DEPOT_CLEARANCE_METRES)) < 0.01,
			"The tram rolls out by its length plus the clearance and stops")
	var old_player: PlayerAvatar = GlobalState.player
	var player := PlayerAvatar.new()
	GlobalState.player = player
	var next: Train3D = placer.spawn_tram_at_depot(KEY, depot)
	check(next != null, "Once the exit is clear, the next tram can be bought")
	check(next != null and next.owned_by == player.company.as_owner, "It belongs to the company")
	GlobalState.player = old_player
	player.free()

	# The buy dialog lists only trams.
	var action: Node = load("res://game/gamescripts/actions/spawn_action.gd").new()
	tree.root.add_child(action)
	SignalBus.request_tram_vehicle_spawn.emit(depot)
	var dialog: GameDialog = UiState.current_diag
	var trams: int = GameTypes.vehicle_types.filter(func(type: VehicleTypeData) -> bool: return type is TramVehicleTypeData).size()
	check(trams >= 2 and dialog != null and dialog.dialog_key == "SpawnTramDialog" and dialog.get("_list").item_count == trams,
		"A tram depot click opens the tram dialog, listing every tram and nothing else (%d trams)" % trams)
	if dialog != null:
		dialog.close_all()
	action.free()
	placer.free()
	Managers.vehicles = previous_vehicles
	Managers.tram_tracks = previous_trams
	loader.free()
	return true

## Trams use the road stops. Service is by hand, like trains: a tram standing at a bus stop is within
## reach of it, so passengers move through the normal inventory transfer. Reach is measured from the
## driving camera, as the transfer dialog's InventorySelectionService does for trains.
func test_stop() -> bool:
	var previous_trams: TramTracksLoader = Managers.tram_tracks
	var previous_interchanges: InterchangesLoader = Managers.interchanges
	var loader: TramTracksLoader = lone_line(92, 3)
	var interchanges := InterchangesLoader.new()
	Managers.interchanges = interchanges
	var market := InterchangeData.new()
	market.num = 9
	market.inventory.amount_max = 100
	interchanges.by_num[9] = market
	# A bus stop at the middle of the road (its position is on the road centre).
	var stop := RoadStationData.new(41, "Market")
	stop.interchange = market
	stop.hide_building = true
	stop.position = Vector3(50, 0, 0)
	var view: BusStop3D = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn").instantiate()
	view.station = stop
	tree.root.add_child(view)
	var right: RailTrackData = loader.network.right_track(3)
	# Right-hand running track nodes lie every ~2 m from x = 6, so node 22 is at the stop.
	var tram: Train3D = Train3D.of(KEY, VehicleStartPos.of_track(right, 22, Enums.PathDirection.TRACK_NODES_INCREASE))
	tree.root.add_child(tram)
	check(tram.get_cam() != null, "The tram has a driving camera, so the player can drive it and reach stops from it")
	var at_tram: InventoryEndpoint = InventoryEndpoint.from_node(tram, "Tram", tram.get_cam())
	var at_stop: InventoryEndpoint = InventoryEndpoint.from_node(view, "Market")
	check(InventoryTransferService.validate_access(at_tram, at_stop).is_empty(), "A tram standing at a road stop can reach it")
	# A train's inventory follows its vehicles' catalog capacity (Train3D.refresh_capacity).
	check(at_tram.inventory().amount_max == 40 and at_tram.component().accepts(&"passenger") and not at_tram.component().accepts(&"coal"),
		"The tram carries its catalog's 40 passengers, and only passengers")
	at_stop.inventory().change_stack(&"passenger", 7, 3)
	check(InventoryTransferService.transfer(at_stop, at_tram, InventoryStack.new(&"passenger", 3, 7), 3).is_empty()
		and at_tram.inventory().stack_amount(&"passenger", 7) == 3, "Passengers board the tram at the road stop")
	tram.free()
	var far: Train3D = Train3D.of(KEY, VehicleStartPos.of_track(right, 0, Enums.PathDirection.TRACK_NODES_INCREASE))
	tree.root.add_child(far)
	check(not InventoryTransferService.validate_access(InventoryEndpoint.from_node(far, "Tram", far.get_cam()), at_stop).is_empty(),
		"A tram far from the stop cannot reach it")
	far.free()
	view.free()
	Managers.interchanges = previous_interchanges
	interchanges.free()
	Managers.tram_tracks = previous_trams
	loader.free()
	return true
