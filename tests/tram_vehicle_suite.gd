extends RefCounted
## Tram vehicles: the tram catalog, TramVehicleTypeData kept apart from rail and road types, the
## Königsberg tram scene (TramVehicle3D root, one atlas material, clickable collider), and a tram
## driving round a tram line with the rail movement (Train3D on TramTrackNetwork running tracks), and
## buying one at a tram depot.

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
	for test: Callable in [test_catalog, test_mapper, test_scene, test_drive, test_depot]:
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

## A tram on a lone 100 m road along +X: it leaves on the right-hand track, turns at the far end,
## comes back on the left-hand track and turns again, all through the unchanged rail movement.
func test_drive() -> bool:
	var road := RoadData.of(90, "rural_road")
	for pos: Vector3 in [Vector3.ZERO, Vector3(50, 0, 0), Vector3(100, 0, 0)]:
		road.add_node(RoadNode.of(road.nodes.size(), pos, road))
	road.build_curve()
	var tram_track := TramTrackData.of(1, 90)
	tram_track.follow(road)
	# The movement finds tram running tracks through Managers.tram_tracks, like rails via Managers.rails.
	var loader := TramTracksLoader.new()
	loader.network = TramTrackNetwork.build([tram_track])
	loader.is_loaded = true
	var previous: TramTracksLoader = Managers.tram_tracks
	Managers.tram_tracks = loader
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
	# Drive at full speed and note every track the tram's front runs on, in order.
	movement.start()
	movement.speed.target = 1.0
	var visited: Array[RailTrackData] = [right]
	# Positions of the tram while its front runs on the left-hand track, to see which way it goes.
	var on_left: Array[Vector3] = []
	for step: int in 60 * 240:
		movement.update_speed(1.0 / 60.0)
		movement.move_forwards(1.0 / 60.0)
		var track: RailTrackData = movement.current_segment.as_rail_track()
		if track != visited.back():
			visited.append(track)
		if track == left:
			on_left.append(train.locomotive.global_position)
		if visited.size() >= 5 or movement.derailed or not movement.is_started:
			break
	check(not movement.derailed and movement.is_started, "The tram keeps running through both U-turns")
	check(visited.size() >= 5 and visited[2] == left and visited[4] == right and visited[1].line_name.contains("U-turn")
		and visited[3].line_name.contains("U-turn"), "Right track, U-turn, left track, U-turn, right track again: %s" % str(visited))
	check(on_left.size() > 2 and on_left.back().x < on_left.front().x - 50.0 and absf(on_left[on_left.size() / 2].z + 1.2) < 0.05,
		"On the left-hand track the tram drives back towards the start, left of the road centre (keeps right)")
	train.free()
	Managers.tram_tracks = previous
	loader.free()
	return true

## A tram depot at either end of a lone road: trams leave on the track leading away from it, roll out,
## and the depot exit must be clear for the next one. Also the depot view and the buy dialog.
func test_depot() -> bool:
	var road := RoadData.of(91, "rural_road")
	for pos: Vector3 in [Vector3.ZERO, Vector3(50, 0, 0), Vector3(100, 0, 0)]:
		road.add_node(RoadNode.of(road.nodes.size(), pos, road))
	road.build_curve()
	var tram_track := TramTrackData.of(2, 91)
	tram_track.follow(road)
	var loader := TramTracksLoader.new()
	loader.storage.add(tram_track)
	loader.network = TramTrackNetwork.build([tram_track])
	loader.is_loaded = true
	var previous_trams: TramTracksLoader = Managers.tram_tracks
	Managers.tram_tracks = loader
	var depot: TramDepotData = TramDepotData.of_json({"num": 4, "name": "Test tram depot", "tramTrackNum": 2, "trackPos": "START"})
	check(depot.num == 4 and depot.depot_name == "Test tram depot" and depot.tram_track_num == 2 and depot.is_at_start()
		and depot.type == EnumEntityType.TRAM_DEPOT, "A tram depot record is read")
	var at_end: TramDepotData = TramDepotData.of_json({"num": 5, "tramTrackNum": 2, "trackPos": "END"})
	var end_start: VehicleStartPos = at_end.start_position(loader.network)
	var left: RailTrackData = loader.network.left_track(2)
	check(end_start.track_obj == left and end_start.node_index == left.node_count() - 1 and end_start.dir == Enums.PathDirection.TRACK_NODES_DECREASE,
		"At the road's last node, trams leave on the left-hand track, against its node order")

	# The view stands beyond the line end, its entrance on the end.
	var view: TramDepot3D = TramDepot3D.of(depot)
	tree.root.add_child(view)
	check(view.align_to_track(tram_track.ensure_curve()) and view.get_node("TrackEntrance").global_position.distance_to(Vector3.ZERO) < 0.01
		and view.global_position.x < -1.0, "The depot entrance sits on the line end, the building beyond it")
	check(view.get_node("TramDepotCollider").get_click_ref().entity_type == EnumEntityType.TRAM_DEPOT, "Clicking the depot refers to the tram depot")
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
	check(placer.spawn_tram_at_depot(KEY, depot) != null, "Once the exit is clear, the next tram can be bought")

	# The buy dialog lists only trams.
	var action: Node = load("res://game/gamescripts/actions/spawn_action.gd").new()
	tree.root.add_child(action)
	SignalBus.request_tram_vehicle_spawn.emit(depot)
	var dialog: GameDialog = UiState.current_diag
	check(dialog != null and dialog.dialog_key == "SpawnTramDialog" and dialog.get("_list").item_count == 1,
		"A tram depot click opens the tram dialog, listing only trams")
	if dialog != null:
		dialog.close_all()
	action.free()
	placer.free()
	Managers.vehicles = previous_vehicles
	Managers.tram_tracks = previous_trams
	loader.free()
	return true
