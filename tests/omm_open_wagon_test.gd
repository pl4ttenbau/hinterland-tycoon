extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var passed := _check_consist()
	print("Omm standard-gauge consist: ", "PASS" if passed else "FAIL")
	_release_loaders()
	get_tree().quit(0 if passed else 1)

func _check_consist() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	var coach := GameTypes.get_veh_type("omm_open_wagon") as RailVehicleTypeData
	if coach == null or coach.has_motor or coach.capacity.amount != 26:
		return false
	if coach.get_purchase_price() != coach.PRICING.price_for(coach):
		return false
	Managers.rails = RailsLoader.new()
	Managers.forks = RailJunctionLoader.new()
	var track := RailTrackData.new()
	track.num = 0
	track.infr_type_key = "NORMAL_GAUGE"
	for i: int in range(4):
		track.add_node(RailNodeData.of(i, Vector3(0, 0, -100 * i), track), false)
	track.build_curve()
	Managers.rails.track_storage.add(track)
	var picker := VehicleListUi.new()
	picker.all_vehicle_types = [coach]
	picker.depot_track = track
	picker.hide_wagons = false
	picker.filter()
	var available := picker.filtered.has(coach)
	track.infr_type_key = "1000_MM"
	picker.filter()
	available = available and not picker.filtered.has(coach)
	picker.free()
	track.infr_type_key = "NORMAL_GAUGE"
	print("Depot filter: ", available)
	if not available:
		return false
	var start := VehicleStartPos.of(0, 1, Enums.PathDirection.TRACK_NODES_INCREASE)
	var train := Train3D.of("dr_v100", start)
	train.spawn_wagon(VehicleData.of(coach.key))
	train.spawn_wagon(VehicleData.of(coach.key))
	add_child(train)
	train.movement.set_physics_process(false)
	train.movement.place_vehicles()
	var wagon: RailVehicle3D = train.vehicles[1]
	var mesh := wagon.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var bounds := mesh.get_aabb()
	var mat := mesh.get_active_material(0) as StandardMaterial3D
	if mat == null or mat.albedo_texture == null:
		train.free()
		return false
	var ok := mesh.mesh.get_surface_count() == 1 and mat.albedo_texture.get_size() == Vector2(2048, 2048)
	ok = ok and is_equal_approx(mat.roughness, 0.79) and is_zero_approx(mat.metallic)
	ok = ok and mesh.layers == RenderLayers.VEHICLES
	ok = ok and mesh.visibility_range_end == 200.0
	ok = ok and mesh.mesh.get_faces().size() / 3 == 1700
	ok = ok and absf(bounds.position.y + 0.03) < 0.0001
	ok = ok and wagon.find_children("*", "Camera3D", true, false).is_empty()
	var collider := wagon.get_node("VehicleCollider/CollisionShape3D") as CollisionShape3D
	ok = ok and (collider.shape as BoxShape3D).size == Vector3(2.887, 2.78, 8.71)
	var next_wagon: RailVehicle3D = train.vehicles[2]
	# Straight track: both buffer contact planes must coincide, not overlap.
	var rear_buffer := wagon.global_transform * Vector3(0, 1.055, 5)
	var next_front_buffer := next_wagon.global_transform * Vector3(0, 1.055, -5)
	ok = ok and rear_buffer.distance_to(next_front_buffer) < 0.005
	ok = ok and absf(bounds.size.z - coach.length_metres) < 0.005
	ok = ok and (wagon.get_node("VehicleCollider") as VehicleCollider).vehicle3d == wagon
	var separation: float = (coach.length_metres + train.locomotive.vehicle_obj.veh_type.length_metres) / 2.0
	ok = ok and absf(train.locomotive.position.distance_to(wagon.position) - separation) < 0.005
	var before := wagon.position
	train.movement.start()
	train.movement.speed.target = 1.0
	for tick: int in range(600):
		train.movement._physics_process(1.0/60.0)
	ok = ok and wagon.position.distance_to(before) > 1.0
	print("Geometry: ", bounds, " surfaces=", mesh.mesh.get_surface_count(), " triangles=", mesh.mesh.get_faces().size() / 3, " texture=", mat.albedo_texture.get_size(), " roughness=", mat.roughness, " layer=", mesh.layers)
	print("Coupling: ", rear_buffer.distance_to(next_front_buffer), " spacing=", train.locomotive.position.distance_to(wagon.position), " expected=", separation, " movement=", wagon.position.distance_to(before))
	train.free()
	return ok

## The rail loaders this test installs never enter the tree, so nothing frees them; free them (which
## also releases their track and junction cycles) before quitting, or the run ends with leaks.
func _release_loaders() -> void:
	for loader: Node in [Managers.rails, Managers.forks]:
		if is_instance_valid(loader) and not loader.is_inside_tree():
			loader.free()
	Managers.rails = null
	Managers.forks = null
