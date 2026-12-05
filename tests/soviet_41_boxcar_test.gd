extends Node

var failures: int = 0
var checks: int = 0

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	if _check_vehicle() != true:
		check(false, "Integration test completed without a runtime error")
	print("Soviet class 41: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func _check_vehicle() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	var definition := GameTypes.get_veh_type("soviet_41_boxcar") as RailVehicleTypeData
	if definition == null:
		return false
	check(not definition.has_motor and definition.usable_infr.subtype == "750_MM", "Unpowered 750 mm rail wagon")
	check(definition.capacity.amount == 20 and definition.capacity.goods_cat == BaseGoodsType.ResourceCategory.FREIGHT, "Twenty units of general freight")
	check(definition.get_purchase_price() == definition.PRICING.price_for(definition), "Catalog price matches the pricing formula")
	var raw := load("res://assets/meshes/vehicles/rail/soviet_41_boxcar/model_soviet_41_boxcar.tscn").instantiate() as RailVehicle3D
	var mesh := raw.get_node("MeshSoviet41Boxcar/body") as MeshInstance3D
	check(mesh.layers == RenderLayers.VEHICLES and mesh.visibility_range_end == 200.0, "Editor scene has the correct layer and visibility range")
	check(mesh.mesh.get_surface_count() == 2, "One merged mesh retains its two texture resolutions")
	var triangles: int = 0
	var sizes: Array[Vector2] = [Vector2(1024, 1024), Vector2(512, 512)]
	var roughness: Array[float] = [0.75, 0.5]
	var tread_vertices: int = 0
	for surface: int in range(mesh.mesh.get_surface_count()):
		var arrays: Array = mesh.mesh.surface_get_arrays(surface)
		triangles += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		check(vertices.size() == normals.size() and vertices.size() == uvs.size(), "Surface %d retains normals and primary UVs" % surface)
		var material := mesh.get_active_material(surface) as StandardMaterial3D
		if material == null or material.albedo_texture == null:
			raw.free()
			return false
		check(material.albedo_texture.get_size() == sizes[surface], "Surface %d retains the original atlas dimensions" % surface)
		check(is_equal_approx(material.roughness, roughness[surface]) and is_zero_approx(material.metallic), "Surface %d retains its glTF roughness and metallic values" % surface)
		if surface == 1:
			for vertex: Vector3 in vertices:
				if absf(vertex.y - 0.0400525) < 0.0001 and absf(absf(vertex.x) - 0.40366) < 0.0001:
					tread_vertices += 1
					check(absf((mesh.transform * vertex).y) < 0.0001, "Measured wheel tread seats at the vehicle origin")
	check(triangles == 2991 and tread_vertices >= 8, "Approved geometry and measured wheel-tread vertices survive import")
	var bounds: AABB = mesh.transform * mesh.get_aabb()
	check(absf(bounds.position.y + 0.017077) < 0.001, "Flanges remain below the rail plane")
	check(absf(bounds.size.z - 10.786769) < 0.001 and bounds.size.z > definition.length_metres, "Coupler fingers extend beyond the mating planes without stretching the model")
	check(raw.find_children("*", "Camera3D", true, false).is_empty(), "Unpowered wagon has no driving camera")
	check((raw.get_node("VehicleCollider") as VehicleCollider).vehicle3d == raw, "Clickable collider resolves the owning vehicle")
	raw.free()
	var previous_rails: RailsLoader = Managers.rails
	var previous_forks: RailJunctionLoader = Managers.forks
	var previous_vehicles: VehiclePlacer = Managers.vehicles
	var rails := RailsLoader.new()
	var forks := RailJunctionLoader.new()
	Managers.rails = rails
	Managers.forks = forks
	var track := RailTrackData.new()
	track.num = 141
	track.infr_type_key = "750_MM"
	for i: int in range(4):
		track.add_node(RailNodeData.of(i, Vector3(0, 0, -200 * i), track), false)
	track.build_curve()
	rails.track_storage.add(track)
	var picker := VehicleListUi.new()
	picker.all_vehicle_types = [definition]
	picker.depot_track = track
	picker.filter()
	check(picker.filtered.has(definition), "Wagon is available in the 750 mm depot picker")
	track.infr_type_key = "1000_MM"
	picker.filter()
	check(not picker.filtered.has(definition), "Metre-gauge depot excludes the wagon")
	picker.free()
	track.infr_type_key = "750_MM"
	var placer := VehiclePlacer.new()
	add_child(placer)
	Managers.vehicles = placer
	var depot := RailDepotData.new()
	depot.num = 141
	depot.track_num = 141
	depot.track_pos = "START"
	GlobalState.rail_depots.append(depot)
	var order := TrainVehicleListDto.new()
	order.append(TrainVehicleDto.of(0, "loco_tu6a"))
	order.append(TrainVehicleDto.of(1, definition.key))
	order.append(TrainVehicleDto.of(2, definition.key))
	var action := SpawnAction.new()
	action.last_clicked_depot_num = depot.num
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	player.company.cash = CompanyData.STARTING_CASH
	var purchase_error := action.spawn_train(order)
	check(purchase_error.is_empty() and not placer.trains.is_empty(), "Production purchase creates a TU6A with two covered wagons: " + purchase_error)
	check(player.company.cash == CompanyData.STARTING_CASH - order.purchase_price(), "Purchase charges the locomotive and both wagons")
	GlobalState.player = previous_player
	player.free()
	if not placer.trains.is_empty():
		var train: Train3D = placer.trains[0]
		var movement: TrainMovement = train.movement
		movement.set_physics_process(false)
		for tick: int in range(3600):
			movement._physics_process(1.0 / 60.0)
		check(is_zero_approx(movement.speed_mps), "Purchased consist completes the depot rollout and parks")
		var first: RailVehicle3D = train.vehicles[1]
		var second: RailVehicle3D = train.vehicles[2]
		var rear := first.global_transform * Vector3(0, 0.616402, 5.2774575)
		var front := second.global_transform * Vector3(0, 0.616402, -5.2774575)
		check(rear.distance_to(front) < 0.002, "Adjacent mating planes coincide using the measured catalog length")
		check(absf(first.position.y - 0.262066) < 0.001, "Train controller places the vehicle at the catalog rail-head height")
		var before: Vector3 = first.global_position
		movement.speed.target = 1.0
		movement.start()
		for tick: int in range(600):
			movement._physics_process(1.0 / 60.0)
		check(first.global_position.distance_to(before) > 1.0 and movement.speed_mps > 0.5, "Production controller moves the purchased wagons")
		var speed_before: float = movement.speed_mps
		movement.speed.brake_applied = true
		for tick: int in range(300):
			movement._physics_process(1.0 / 60.0)
		check(movement.speed_mps < speed_before, "Driver brake slows the consist")
		var pose: Transform3D = first.global_transform
		movement.reverse_from_current_spot()
		check(first.global_transform.is_equal_approx(pose), "Reversing preserves the wagon pose")
		GlobalState.trains.erase(train)
	GlobalState.rail_depots.erase(depot)
	action.free()
	placer.free()
	Managers.vehicles = previous_vehicles
	Managers.rails = previous_rails
	Managers.forks = previous_forks
	rails.free()
	forks.free()
	return true
