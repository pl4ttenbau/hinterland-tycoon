extends RefCounted

## Shared integration state keeps test phases explicit without repeating setup.
## Saved globals are restored after every phase, including an aborted phase.
class DrivingFixture:
	var roads: RoadsLoader
	var manager: VehiclePlacer
	var body: RoadVehicle3D
	var avatar: PlayerAvatar
	var player: BasicFpsPlayer
	var walking_process_mode: int
	var walking_mask: int
	var walking_layer: int
	var previous_roads: RoadsLoader
	var previous_vehicles: VehiclePlacer
	var previous_player: PlayerAvatar
	var previous_camera: Camera3D

var failures: int = 0
var passed: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func frames(count: int) -> void:
	for frame: int in range(count):
		await tree.physics_frame

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	# Tests may switch the global driving mode; each one starts from the game default.
	var default_follow: bool = RoadVehicle3D.follow_road_path
	for test: StringName in [&"test_models", &"test_drive_animation", &"test_vaz_ground_clearance", &"test_routes", &"test_driving", &"test_corner_braking", &"test_fixed_path", &"test_depot_spawning", &"test_spawn_dialog"]:
		RoadVehicle3D.follow_road_path = default_follow
		if await call(test) != true:
			check(false, "%s aborted" % test)
	RoadVehicle3D.follow_road_path = default_follow
	print("Road vehicle tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

func test_models() -> bool:
	check(GameTypes.ensure_initialized() == OK, "Catalog initializes")
	var layouts := {
		"trabant_601_green": Vector4(2.0073933, 0.10205, 1.255804, 1.255804),
		"daimler_1911_bus": Vector4(4.01, 1.28, 1.61, 1.87),
		"ifa_w50_covered": Vector4(3.20, 0.45, 1.70, 1.78),
		"vaz1201": Vector4(2.4535582, 0.00995, 1.38, 1.38),
		"zis_155": Vector4(4.09, 0.615, 2.15, 2.15),
		"mercedes_l1000_covered": Vector4(3.25, 0.0, 1.425, 1.425),
	}
	for key: String in ["oldtimer_car", "gaz_aa_truck", "trabant_601_green", "daimler_1911_bus", "ifa_w50_covered", "vaz1201", "zis_155", "mercedes_l1000_covered"]:
		var body := RoadVehicle3D.of(key)
		check(body != null and body.vehicle_obj.veh_type.key == key, "Catalog vehicle spawns as a road body")
		if body == null:
			continue
		var wheels: int = 0
		for child: Node in body.get_children():
			if child is VehicleWheel3D:
				wheels += 1
		check(wheels == 4, "Vehicle has four raycast wheels")
		check(body.mass > 500.0 and body.camera != null, "Mass and camera are configured before tree insertion")

		# The authored box supplies runtime dimensions. Check the measured axle layouts.
		var chassis := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
		check(chassis != null and chassis.shape is BoxShape3D and body.dimensions_metres.is_equal_approx(chassis.shape.size),
			"Runtime dimensions come from the mounted chassis box for %s" % key)
		var front: VehicleWheel3D = body.get_node("FrontLeft")
		var rear: VehicleWheel3D = body.get_node("RearLeft")
		var layout: Vector4 = layouts.get(key, Vector4(body.dimensions_metres.z * 0.6, 0, 0, 0))
		check(is_equal_approx(front.position.z - rear.position.z, layout.x) \
			and is_equal_approx((front.position.z + rear.position.z) * 0.5, layout.y) \
			and is_equal_approx(body.wheelbase, layout.x), "Physics and steering use the scene axle layout for %s" % key)
		if layouts.has(key):
			var front_right: VehicleWheel3D = body.get_node("FrontRight")
			var rear_right: VehicleWheel3D = body.get_node("RearRight")
			check(is_equal_approx(front.position.x - front_right.position.x, layout.z) \
				and is_equal_approx(rear.position.x - rear_right.position.x, layout.w), "%s wheels follow the two authored track widths" % key)

		tree.root.add_child(body)
		body.freeze = true
		body._physics_process(1.0 / 60.0)
		check(body.brake > 0.0 and is_zero_approx(body.engine_force), "Unassigned vehicle parks safely")
		body.free()
	return true

## The mule cart walks at the speed it drives, and every catalog entry names an animation its model really has.
func test_drive_animation() -> bool:
	for type: VehicleTypeData in GameTypes.vehicle_types:
		if type is RoadVehicleTypeData and type.drive_animation != null:
			var vehicle := RoadVehicle3D.of(type.key)
			check(vehicle != null and vehicle.has_node("DriveAnimation"), "%s has the animation its catalog entry names" % type.key)
			if vehicle != null:
				vehicle.free()
	var car := RoadVehicle3D.of("vaz1201")
	check(not car.has_node("DriveAnimation"), "Vehicles without an entry play nothing")
	car.free()

	var cart := RoadVehicle3D.of("mulecart_open")
	check(cart != null and is_equal_approx(cart.wheelbase, 2.54), "The cart spawns with its axle and the mule's")
	if cart == null or not cart.has_node("DriveAnimation"):
		return false
	tree.root.add_child(cart)
	cart.freeze = true
	var animation: VehicleDriveAnimation = cart.get_node("DriveAnimation")
	animation.set_process(false)
	var player: AnimationPlayer = animation.player
	var walk: Animation = player.get_animation(&"Walk")
	check(walk.loop_mode == Animation.LOOP_LINEAR and absf(walk.length - 3.5) < 0.02, "The walk repeats, without a pause at its start: %f s" % walk.length)
	animation.show_speed(0.0)
	check(not player.is_playing(), "A standing mule doesn't walk")
	animation.show_speed(3.52 / walk.length)
	check(player.is_playing() and is_equal_approx(player.speed_scale, 1.0), "One loop takes the cart 3.52 m: %f" % player.speed_scale)
	animation.show_speed(-2.0 * 3.52 / walk.length)
	check(is_equal_approx(player.speed_scale, -2.0), "Twice as fast backwards")
	var skeleton: Skeleton3D = cart.find_children("*", "Skeleton3D", true, false)[0]
	# Godot may replace the dot of the glTF's "Wheel.L".
	var wheel: int = -1
	for bone: int in skeleton.get_bone_count():
		if skeleton.get_bone_name(bone).begins_with("Wheel"):
			wheel = bone
	check(wheel >= 0, "The cart's wheels are bones")
	if wheel >= 0:
		player.seek(0.0, true)
		var before: Quaternion = skeleton.get_bone_pose_rotation(wheel)
		player.seek(walk.length * 0.25, true)
		check(absf(before.angle_to(skeleton.get_bone_pose_rotation(wheel)) - PI * 0.5) < 0.05, "A quarter of the loop turns the wheels by a quarter")
	animation.show_speed(0.0)
	check(not player.is_playing(), "It stops with the cart")
	cart.free()

	for broken: Variant in [5, {}, {"name": "", "metres_per_loop": 1.0}, {"name": "Walk"}, {"name": "Walk", "metres_per_loop": 0}]:
		check(not DriveAnimationData.validation_error(broken).is_empty(), "Broken entry is refused: %s" % [broken])
	return true

## A body-sized collider must leave the tyres supporting the car, not the chassis.
## Exercise real road collision and throttle: valid axle metadata alone is insufficient.
func test_vaz_ground_clearance() -> bool:
	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(0, 0, -150))
	var fixture: DrivingFixture = _create_driving_fixture(curve)
	fixture.body = fixture.manager.spawn_road_vehicle("vaz1201", [9101])
	var body: RoadVehicle3D = fixture.body
	check(body != null, "VAZ spawns on the test road")
	if body == null:
		_free_driving_fixture(fixture)
		return false

	# Let the suspension settle without route movement, then inspect its support.
	body.set_physics_process(false)
	body.contact_monitor = true
	body.max_contacts_reported = 8
	await frames(120)
	var contacts: int = 0
	for child: Node in body.get_children():
		if child is VehicleWheel3D and child.is_in_contact():
			contacts += 1
	check(contacts == 4, "All four VAZ tyres reach the road at rest")
	check(body.get_colliding_bodies().is_empty(), "VAZ chassis clears the road instead of carrying the car")

	# Manual driving must accelerate using wheel traction, without scripted motion.
	var start: Vector3 = body.global_position
	for frame: int in range(240):
		body.apply_driver_input(0.0, 1.0, 0.0, 1.0 / 60.0)
		await tree.physics_frame
	check(body.global_position.distance_to(start) > 5.0 and body.signed_speed_mps() > 2.0,
		"VAZ accelerates from rest under manual throttle")

	# Re-enable the regular controller and confirm automatic routing still advances.
	start = body.global_position
	body.set_physics_process(true)
	await frames(180)
	check(body.global_position.distance_to(start) > 5.0, "VAZ resumes automatic route following")
	_free_driving_fixture(fixture)
	return true

func test_routes() -> bool:
	var host := Node3D.new()
	host.position = Vector3(12, 5, 20)
	host.rotation.y = 0.5
	host.scale = Vector3.ONE * 1.5
	tree.root.add_child(host)
	var first := Path3D.new()
	first.curve = Curve3D.new()
	first.curve.add_point(Vector3.ZERO)
	first.curve.add_point(Vector3(0, 0, 30))
	host.add_child(first)
	var second := Path3D.new()
	second.curve = Curve3D.new()
	second.curve.add_point(Vector3(0, 0, 60))
	second.curve.add_point(Vector3(0, 0, 30))
	host.add_child(second)
	var route := RoadVehicleRoute.new()
	check(route.assign([first, second]), "Route orients an oppositely authored connecting road")
	check(is_equal_approx(route.curve.get_baked_length(), 90.0), "Route stores world-space metres under scaled parent")
	check(route.sample_ahead(90).is_equal_approx(host.to_global(Vector3(0, 0, 60))), "Connected route reaches correct world-space endpoint")
	check(route.assign([second, first]), "Route supports travel in the opposite direction")
	check(route.sample_ahead(90).is_equal_approx(host.to_global(Vector3.ZERO)), "Reverse route ends at original start")
	check(route.assign([first], true) and route.sample_ahead(45).is_equal_approx(host.to_global(Vector3.ZERO)), "First road can be explicitly reversed")
	second.position.x = 5.0
	var previous: Curve3D = route.curve
	check(not route.assign([first, second]) and route.curve == previous, "Disconnected assignment is rejected atomically")
	host.free()
	check(not route.is_valid(), "Removed infrastructure invalidates the route")
	return true

## Run the same physical scenario in small phases, counting an aborted phase as
## a failure while still restoring fixture nodes and session globals afterward.
func test_driving() -> bool:
	var fixture: DrivingFixture = _create_driving_fixture()
	for frame: int in range(4):
		await tree.process_frame
	fixture.body = fixture.manager.spawn_road_vehicle("trabant_601_green", [9101])
	check(fixture.body != null, "Production service spawns a road vehicle with its route")
	if fixture.body == null:
		_free_driving_fixture(fixture)
		return false
	var phases: Array[StringName] = [
		&"_test_automatic_acceleration", &"_test_takeover", &"_test_route_resumption",
		&"_test_free_steering_and_exit", &"_test_offroad_deletion", &"_test_terminal_stop"
	]
	for phase: StringName in phases:
		if await call(phase, fixture) != true:
			check(false, "%s aborted" % phase)
			break
	_free_driving_fixture(fixture)
	return true

func _create_driving_fixture(curve: Curve3D = null) -> DrivingFixture:
	var fixture := DrivingFixture.new()
	fixture.previous_roads = Managers.roads
	fixture.previous_vehicles = Managers.vehicles
	fixture.previous_player = GlobalState.player
	fixture.previous_camera = GlobalState.active_cam
	fixture.roads = RoadsLoader.new()
	fixture.manager = VehiclePlacer.new()
	tree.root.add_child(fixture.roads)
	tree.root.add_child(fixture.manager)
	Managers.roads = fixture.roads
	Managers.vehicles = fixture.manager
	_add_fixture_road(fixture.roads, curve)
	return fixture

## A straight approach followed by a bend tests both acceleration and steering.
func _add_fixture_road(roads: RoadsLoader, curve: Curve3D = null) -> void:
	var road := RoadWay3D.new()
	var data := RoadData.of(9101, "rural_road")
	if curve == null:
		curve = Curve3D.new()
		curve.add_point(Vector3.ZERO)
		curve.add_point(Vector3(0, 0, -70), Vector3(0, 0, 15), Vector3(0, 0, -15))
		curve.add_point(Vector3(15, 0, -100), Vector3(-15, 0, 0), Vector3(15, 0, 0))
		curve.add_point(Vector3(45, 0, -100))
	data.curve = curve
	road.road = data
	roads.add_child(road)
	roads.storage.add_container(road)

func _test_automatic_acceleration(fixture: DrivingFixture) -> bool:
	var body: RoadVehicle3D = fixture.body
	await frames(60)
	var contacts: int = 0
	for child: Node in body.get_children():
		if child is VehicleWheel3D and child.is_in_contact():
			contacts += 1
	check(contacts >= 3, "Road geometry supports vehicle wheel contacts without terrain")
	var start: Vector3 = body.global_position
	await frames(180)
	check(body.global_position.distance_to(start) > 5.0, "Automatic driver physically accelerates along its route")
	check(body.global_position.y > 0.0 and body.global_position.y < 1.5, "Vehicle stays supported on the road")
	return true

## Capture walking settings before the service suspends the actual player scene.
func _add_fixture_player(fixture: DrivingFixture) -> void:
	fixture.avatar = load("res://scenes/subscenes/player.tscn").instantiate()
	tree.root.add_child(fixture.avatar)
	fixture.player = fixture.avatar.walking_body
	fixture.walking_process_mode = fixture.player.process_mode
	fixture.walking_mask = fixture.player.collision_mask
	fixture.walking_layer = fixture.player.collision_layer
	if is_instance_valid(fixture.body):
		fixture.body.owned_by = fixture.avatar.company.as_owner

func _test_takeover(fixture: DrivingFixture) -> bool:
	_add_fixture_player(fixture)
	var body: RoadVehicle3D = fixture.body
	var position_before: Vector3 = body.global_position
	var velocity_before: Vector3 = body.linear_velocity
	fixture.avatar.control.enter_vehicle(body)
	check(fixture.avatar.control.current_road_vehicle() == body and body.player_driving, "Entering switches the input source")
	check(body.global_position == position_before and body.linear_velocity == velocity_before, "Takeover preserves position and momentum")
	check(fixture.player.process_mode == Node.PROCESS_MODE_DISABLED and fixture.player.collision_layer == 0, "Walking player cannot move or collide while driving")
	check(fixture.avatar.control.current_road_vehicle() == body and GlobalState.active_cam == body.camera, "Player state and camera follow the road vehicle")
	body.apply_driver_input(0.0, -1.0, 0.0, 1.0 / 60.0)
	check(body.brake > 0.0 and is_zero_approx(body.engine_force), "Opposite pedal brakes before reverse")
	Input.action_press("move_right")
	body._physics_process(0.5)
	Input.action_release("move_right")
	check(body.steering < 0.0, "Right input steers right from the forward-facing chase camera")
	return true

func _test_route_resumption(fixture: DrivingFixture) -> bool:
	fixture.avatar.control.exit_vehicle()
	var progress_before: float = fixture.body.route.progress
	await frames(60)
	check(fixture.body.route.progress > progress_before + 1.0, "Automatic route following resumes after releasing control on the road")
	fixture.avatar.control.enter_vehicle(fixture.body)
	return true

## Hold real wheel steering over physics frames; movement must leave the centreline.
func _test_free_steering_and_exit(fixture: DrivingFixture) -> bool:
	var body: RoadVehicle3D = fixture.body
	body.set_physics_process(false)
	for frame: int in range(80):
		body.apply_driver_input(-1.0, 0.5, 0.0, 1.0 / 60.0)
		await tree.physics_frame
	check(absf(body.global_position.x) > 0.5, "Player steering moves the car away from the route centreline")
	var position_before: Vector3 = body.global_position
	var velocity_before: Vector3 = body.linear_velocity
	fixture.avatar.control.exit_vehicle()
	check(not body.player_driving and fixture.avatar.control.current_road_vehicle() == null, "Leaving restores automatic route control")
	check(body.global_position == position_before and body.linear_velocity == velocity_before, "Release preserves position and momentum")
	check(fixture.player.process_mode == fixture.walking_process_mode and fixture.player.collision_layer == fixture.walking_layer and fixture.player.collision_mask == fixture.walking_mask, "Leaving restores original player collision and processing")
	check(GlobalState.active_cam == fixture.avatar.walking_camera and not fixture.avatar.control.is_in_vehicle(), "Leaving restores walking camera and state")
	return true

func _test_offroad_deletion(fixture: DrivingFixture) -> bool:
	var body: RoadVehicle3D = fixture.body
	body.freeze = true
	body.global_position += Vector3(40, 0, 0)
	body._physics_process(1.0 / 60.0)
	check(body.brake > 0 and is_zero_approx(body.engine_force), "Off-route recovery holds the brakes without teleporting")
	fixture.avatar.control.enter_vehicle(body)
	body.queue_free()
	await tree.process_frame
	check(fixture.avatar.control.current_road_vehicle() == null and fixture.player.collision_mask == fixture.walking_mask, "Deleting an occupied vehicle restores the player")
	return true

## A fresh, uninterrupted run reaches the bend and terminal stop.
func _test_terminal_stop(fixture: DrivingFixture) -> bool:
	fixture.body = fixture.manager.spawn_road_vehicle("trabant_601_green", [9101])
	var completions: Array[int] = [0]
	fixture.body.route_finished.connect(func(): completions[0] += 1)
	await frames(1800)
	check(fixture.body.global_position.y > 0.0 and fixture.body.global_position.y < 1.5, "Automatic driver stays on the road through its bend")
	check(completions[0] == 1 and absf(fixture.body.signed_speed_mps()) < 0.3, "Automatic driver stops at route end and signals once")
	return true

## Test a small car and a long bus on the same bend and outside obstacle.
func test_corner_braking() -> bool:
	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(0, 0, -100), Vector3.ZERO, Vector3(0, 0, -3.31))
	curve.add_point(Vector3(6, 0, -106), Vector3(-3.31, 0, 0))
	curve.add_point(Vector3(51, 0, -106))
	var fixture: DrivingFixture = _create_driving_fixture(curve)
	var house: StaticBody3D = _add_corner_house(fixture.roads)
	for frame: int in range(4):
		await tree.process_frame

	# Braking and steering through the bend are wheel-physics behaviour.
	RoadVehicle3D.follow_road_path = false
	var car_completed: bool = await _check_house_bend(fixture, house, "trabant_601_green", 9.0, 3.0)
	var bus_completed: bool = await _check_house_bend(fixture, house, "daimler_1911_bus", 5.0, 1.5)
	_free_driving_fixture(fixture)
	return car_completed and bus_completed


## The global switch keeps the body on the centreline through the tight house bend
## that the physical driver has to steer through, then stops held at the route end.
## A car nobody drives freezes once it stands still, so it can't fall through terrain whose
## collision exists only near the camera; taking the wheel hands it back to wheel physics.
func test_rest_freeze() -> bool:
	var fixture: DrivingFixture = _create_driving_fixture()
	for frame: int in range(4):
		await tree.process_frame
	var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle("trabant_601_green", [9101])
	check(body != null, "Production service spawns a road vehicle")
	if body == null:
		_free_driving_fixture(fixture)
		return false
	body.clear_route()
	await frames(240)
	check(body.freeze and body.is_at_rest(), "A stopped car without a route freezes at rest")
	var position_before: Vector3 = body.global_position
	await frames(60)
	check(body.global_position == position_before, "A car at rest stays where it stopped")
	body.set_player_driving(true)
	check(not body.freeze and not body.is_at_rest(), "Taking the wheel unfreezes the car")
	body.set_player_driving(false)
	body.free()
	_free_driving_fixture(fixture)
	return true

func test_fixed_path() -> bool:
	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(0, 0, -100), Vector3.ZERO, Vector3(0, 0, -3.31))
	curve.add_point(Vector3(6, 0, -106), Vector3(-3.31, 0, 0))
	curve.add_point(Vector3(51, 0, -106))
	var fixture: DrivingFixture = _create_driving_fixture(curve)
	_add_corner_house(fixture.roads)
	for frame: int in range(4):
		await tree.process_frame
	RoadVehicle3D.follow_road_path = true
	var run_completed: bool = await _check_fixed_path_run(fixture)
	var takeover_completed: bool = await _check_fixed_path_takeover(fixture)
	var blocker_completed: bool = await _check_blocker_is_named(fixture)
	var hump_completed: bool = await _check_road_never_blocks(fixture)
	_free_driving_fixture(fixture)
	return run_completed and takeover_completed and blocker_completed and hump_completed

## MPSB, 2026-12-27: a GAZ-AA stood for good on an empty street, "Blocked by RoadCrossing_…/PatchMesh/Body".
## Part of a crossing that reaches up into the chassis must not stop a vehicle that follows the road, but a
## wall behind it must.
func _check_road_never_blocks(fixture: DrivingFixture) -> bool:
	var crossing := RoadCrossing3D.new()
	fixture.roads.add_child(crossing)
	# The same box as the house, sunk until it reaches 1 m above the road: well into the chassis. It
	# covers z = -26.5 to -33.5.
	var hump: StaticBody3D = _add_corner_house(crossing)
	hump.position = Vector3(0, -2, -30)
	var wall: StaticBody3D = _add_corner_house(fixture.roads)
	wall.position = Vector3(0, 3, -60)
	var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle("gaz_aa_truck", [9101])
	if body == null:
		return false
	for frame: int in range(1800):
		await tree.physics_frame
		if not body._blocked_by.is_empty():
			break
	check(body.global_position.z < -40.0, "The truck drives over the crossing (%s, blocked by \"%s\")" % [body.global_position, body._blocked_by])
	check(body._blocked_by == str(wall.get_path()), "The wall behind it still stops the truck (%s)" % body._blocked_by)
	body.free()
	wall.free()
	crossing.free()
	return true

## A wall across the straight: the car waits in front of it and says what holds it up, and drives on
## (and forgets the wall) once it is gone.
func _check_blocker_is_named(fixture: DrivingFixture) -> bool:
	var wall: StaticBody3D = _add_corner_house(fixture.roads)
	wall.name = "Wall"
	# The box is 7 m deep, so its near face is at z = -56.5; the car starts near z = 0.
	wall.position = Vector3(0, 3, -60)
	var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle("trabant_601_green", [9101])
	if body == null:
		return false
	for frame: int in range(1200):
		await tree.physics_frame
		if not body._blocked_by.is_empty():
			break
	check(body._blocked_by == str(wall.get_path()), "A blocked car knows what is in its way (%s)" % body._blocked_by)
	check(body._blocker_label().ends_with("/Wall"), "The status line names the obstacle (%s)" % body._blocker_label())
	wall.free()
	await frames(30)
	check(body._blocked_by.is_empty() and body.signed_speed_mps() > 0.1, "With the obstacle gone it drives on")
	body.free()
	return true

func _check_fixed_path_run(fixture: DrivingFixture) -> bool:
	var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle("trabant_601_green", [9101])
	if body == null:
		return false
	var completions: Array[int] = [0]
	body.route_finished.connect(func(): completions[0] += 1)
	var started: bool = false
	var worst: float = 0.0
	var worst_height: float = 0.0
	var samples: int = 0
	for frame: int in range(2400):
		await tree.physics_frame
		if body.is_following_fixed_path():
			started = true
			# Measure after the entry blend from the settled spawn pose.
			if body.route.progress > body._path_entry_progress + RoadVehicle3D.PATH_BLEND_METRES:
				var on_curve: Vector3 = body.route.curve.sample_baked(body.route.progress)
				worst = maxf(worst, Vector2(body.global_position.x - on_curve.x, body.global_position.z - on_curve.z).length())
				# The wheels must stand on the road: the body its ride height above the surface.
				var surface: float = RoadVehicleRoute.road_surface_at(body.get_world_3d().direct_space_state, on_curve)
				worst_height = maxf(worst_height, absf(body.global_position.y - surface - body.ride_height))
				samples += 1
		if completions[0] > 0:
			break
	check(started, "A settled vehicle switches to fixed-path following")
	check(samples > 100, "Fixed path moves the vehicle past its entry blend (%d samples)" % samples)
	check(worst < 0.05, "Fixed path stays on the centreline through the tight bend (%.3f m off)" % worst)
	check(worst_height < 0.03, "The wheels stand on the road, neither in it nor above it (%.3f m off)" % worst_height)
	check(completions[0] == 1 and body.freeze and absf(body.signed_speed_mps()) < 0.01,
		"Fixed path stops once at the route end, held and stationary")
	check(body.global_position.x > 40.0 and body.global_position.y > 0.0 and body.global_position.y < 1.5,
		"Fixed path reaches the end of the road at ride height (%s)" % body.global_position)
	body.free()
	return true

## Manual takeover mid-route hands back wheel physics with the scripted speed.
func _check_fixed_path_takeover(fixture: DrivingFixture) -> bool:
	var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle("trabant_601_green", [9101])
	if body == null:
		return false
	for frame: int in range(1200):
		await tree.physics_frame
		if body.is_following_fixed_path() and body.signed_speed_mps() > 3.0:
			break
	var speed: float = body.signed_speed_mps()
	check(speed > 3.0 and body.freeze, "Fixed-path vehicle accelerates while held")
	body.set_player_driving(true)
	check(not body.freeze and not body.is_following_fixed_path(), "Manual takeover restores wheel physics")
	check(absf(body.linear_velocity.dot(body.global_basis.z) - speed) < 0.5, "Manual takeover keeps the scripted speed")
	body.free()
	return true

func _add_corner_house(parent: Node) -> StaticBody3D:
	# A solid box stands outside the bend, directly in the path of an overshoot.
	var house := StaticBody3D.new()
	house.name = "House"
	house.position = Vector3(-1, 3, -110)
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5, 6, 7)
	collider.shape = box
	house.add_child(collider)
	parent.add_child(house)
	return house


func _check_house_bend(fixture: DrivingFixture, house: StaticBody3D, vehicle_key: String,
		minimum_straight_speed: float, minimum_speed_drop: float) -> bool:
	var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle(vehicle_key, [9101])
	if body == null:
		return false
	body.cruise_speed_kmh = 55
	body.max_contacts_reported = 8
	body.contact_monitor = true
	var house_hit: Array[bool] = [false]
	body.body_entered.connect(func(other: Node): house_hit[0] = house_hit[0] or other == house)

	# Compare speed on the open straight with speed before the turn-in point.
	var straight_speed: float = 0.0
	var approach_speed: float = INF
	for frame: int in range(2100):
		await tree.physics_frame
		if body.global_position.z > -80.0:
			straight_speed = maxf(straight_speed, body.signed_speed_mps())
		if body.global_position.z <= -97.0 and is_inf(approach_speed):
			approach_speed = body.signed_speed_mps()
		if body.global_position.x > 24.0:
			break
	check(straight_speed > minimum_straight_speed and approach_speed < straight_speed - minimum_speed_drop,
		"%s brakes on the straight before the house bend (%.2f to %.2f m/s)" % [vehicle_key, straight_speed, approach_speed])
	check(body.global_position.x > 24.0 and absf(body.global_position.z + 106.0) < 1.5 and body.global_position.y > 0.0,
		"%s clears the bend and stays on the road (%s)" % [vehicle_key, body.global_position])
	check(not house_hit[0], "%s clears the house without a collision" % vehicle_key)
	body.free()
	return true

func _free_driving_fixture(fixture: DrivingFixture) -> void:
	if is_instance_valid(fixture.avatar):
		fixture.avatar.free()
	fixture.manager.free()
	fixture.roads.free()
	Managers.roads = fixture.previous_roads
	Managers.vehicles = fixture.previous_vehicles
	GlobalState.player = fixture.previous_player
	GlobalState.active_cam = fixture.previous_camera

## Both endpoint directions use world metres even under a transformed road parent.
func test_depot_spawning() -> bool:
	# Arrange a scaled, rotated road to distinguish local offsets from world metres.
	var fixture: DrivingFixture = _create_driving_fixture()
	var road: RoadWay3D = fixture.roads.storage.get_container_by_num(9101)
	road.transform = Transform3D(Basis(Vector3.UP, 0.45).scaled(Vector3.ONE * 1.5), Vector3(30, 8, 20))
	var path: Path3D = road.get_path_3d()
	var depot := RoadDepotData.new()
	depot.road_num = 9101

	# Exercise both endpoint directions through the public depot-spawning API.
	for endpoint: String in ["START", "END"]:
		depot.road_pos = endpoint
		var body: RoadVehicle3D = fixture.manager.spawn_road_vehicle_at_depot("daimler_1911_bus", depot)
		check(body != null, "Daimler bus spawns from a %s depot" % endpoint)
		if body == null:
			continue

		# Check arc distance and heading independently of the spawn implementation.
		var offset: float = 10.0 / 1.5
		if endpoint == "END":
			offset = path.curve.get_baked_length() - offset
		var tangent: Vector3 = path.to_global(path.curve.sample_baked(offset + 0.1)) - path.to_global(path.curve.sample_baked(offset - 0.1))
		if endpoint == "END":
			tangent = -tangent
		# Beside the centre line, in the right-hand lane of the way the bus leaves.
		var lane: float = RoadVehicleRoute.lane_on(path, body.dimensions_metres.x * 0.5)
		check(lane > 0.5, "The bus has a lane on the rural road: %.2f m" % lane)
		var right: Vector3 = Vector3(tangent.x, 0.0, tangent.z).normalized().cross(Vector3.UP)
		var expected: Vector3 = path.to_global(path.curve.sample_baked(offset)) + right * lane
		check((body.global_position - Vector3.UP * 0.8).distance_to(expected) < 0.05, "Spawn is 10 world metres along the road from %s, in the lane" % endpoint)
		check(body.global_basis.z.dot(tangent.normalized()) > 0.999, "Vehicle faces away from the %s depot" % endpoint)
		# The imported bus nose points along the mesh scene's local +X axis.
		var mesh: Node3D = body.get_node_or_null("StaticDaimler1911Bus/MeshDaimler1911Bus")
		check(mesh != null and mesh.global_basis.x.normalized().dot(tangent.normalized()) > 0.999,
			"Daimler bus nose faces away from the %s depot" % endpoint)
		check(not body.route.is_valid() and body.brake > 0, "Depot bus is parked without an automatic route")

		# A rejected duplicate must not leave a registered car behind.
		check(fixture.manager.spawn_road_vehicle_at_depot("trabant_601_green", depot) == null, "An occupied depot spawn point rejects another car")
		check(fixture.manager.road_vehicles.size() == 1, "Rejected spawn leaves no extra vehicle registered")
		body.free()

	# Reject roads too short for the requested distance instead of clamping it.
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(0, 0, -5))
	check(fixture.manager.spawn_road_vehicle_at_depot("trabant_601_green", depot) == null, "Road shorter than 10 world metres rejects spawning")

	# Restore session globals so subsequent tests remain independent.
	_free_driving_fixture(fixture)
	return true

## The click request opens a road-only selector and its actual button spawns a car.
func test_spawn_dialog() -> bool:
	# Arrange an actual SpawnAction subscriber and remember the surrounding UI state.
	var fixture: DrivingFixture = _create_driving_fixture()
	_add_fixture_player(fixture)
	var previous_mouse: Input.MouseMode = Input.mouse_mode
	var previous_blocked: bool = UiState.movement_blocked
	var depot := RoadDepotData.new()
	depot.depot_name = "Test road depot"
	depot.road_num = 9101
	depot.road_pos = "START"
	var action: Node = load("res://game/gamescripts/actions/spawn_action.gd").new()
	tree.root.add_child(action)

	# Open through the same signal used by a road-depot click.
	SignalBus.request_road_vehicle_spawn.emit(depot)
	var dialog: GameDialog = UiState.current_diag
	check(dialog != null and dialog.dialog_key == "SpawnRoadVehicleDialog", "Road request opens the car spawning dialog")
	if dialog == null:
		action.free()
		_free_driving_fixture(fixture)
		return false
	# Counted from the catalog rather than fixed, so adding a road vehicle doesn't break the test.
	var road_types: int = GameTypes.vehicle_types.filter(func(type: VehicleTypeData) -> bool: return type is RoadVehicleTypeData).size()
	check(road_types > 0 and dialog.get("_list").item_count == road_types,
		"Selector lists every road vehicle of the catalog (%d) and no trains" % road_types)
	check(UiState.movement_blocked and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Dialog blocks world controls and exposes the mouse")
	check(fixture.player.process_mode == Node.PROCESS_MODE_DISABLED, "Dialog suspends the actual walking player")

	# The same selection can be retried once sufficient funds are available.
	var company := CompanyData.current()
	var price: int = GameTypes.get_veh_type("oldtimer_car").get_purchase_price()
	company.cash = price - 1
	(dialog.get_node("%OkButton") as Button).pressed.emit()
	check(company.cash == price - 1 and fixture.manager.road_vehicles.is_empty()
		and dialog.get_node("%Status").text.contains("Insufficient funds"), "Unaffordable purchase reports an error without spawning")
	company.cash = CompanyData.STARTING_CASH
	(dialog.get_node("%OkButton") as Button).pressed.emit()
	check(fixture.manager.road_vehicles.size() == 1, "Buy button creates the selected car")
	check(fixture.manager.road_vehicles[0].owned_by == company.as_owner, "It belongs to the company")
	check(company.cash == CompanyData.STARTING_CASH - price and company.spending == price, "A road purchase charges its catalog price")
	await tree.process_frame
	check(UiState.current_diag == null and UiState.movement_blocked == previous_blocked, "Successful spawning closes the dialog and restores controls")
	check(Input.mouse_mode == previous_mouse, "Dialog restores the previous mouse mode")
	check(fixture.player.process_mode == fixture.walking_process_mode, "Closing restores the original walking process mode")

	# A second attempt shows the occupancy error and can be cancelled safely.
	SignalBus.request_road_vehicle_spawn.emit(depot)
	dialog = UiState.current_diag
	(dialog.get_node("%OkButton") as Button).pressed.emit()
	check(not dialog.is_queued_for_deletion() and dialog.get_node("%Status").visible, "Occupied spawn reports an error and keeps the dialog open")
	check(company.cash == CompanyData.STARTING_CASH - price, "Occupied spawn and cancellation leave cash unchanged")
	dialog.close_all()
	await tree.process_frame
	check(UiState.current_diag == null and fixture.manager.road_vehicles.size() == 1, "Cancel closes without spawning another car")

	# Release the signal subscriber and restore the previous session.
	action.free()
	_free_driving_fixture(fixture)
	return true
