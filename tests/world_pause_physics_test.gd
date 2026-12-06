extends SceneTree
## What WorldPause (economy plan 1d) relies on: with SceneTree.paused, which also switches the physics
## server off, a CharacterBody3D that keeps running (PROCESS_MODE_ALWAYS) still walks on and collides
## with the ground, raycasts still hit, and pausable RigidBody3D and VehicleBody3D stand still and
## keep their speed for afterwards. Started as a spike (2026-12-03, all yes on Jolt); kept so that a
## Godot or Jolt update breaking it shows up here, not as a player stuck in a paused world.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

## A check that also prints its numbers, so the log shows how close each one was.
func report(name: String, answer: bool, detail: String) -> void:
	print("%s: %s (%s)" % [name, "yes" if answer else "no", detail])
	check(answer, "%s failed: %s" % [name, detail])

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	# Ground: a 200 x 200 m box whose top is at y = 0.
	var ground := StaticBody3D.new()
	var ground_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 2.0, 200.0)
	ground_shape.shape = box
	ground_shape.position.y = -1.0
	ground.add_child(ground_shape)
	world.add_child(ground)
	# A wall at x = 5 the player walks into.
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(1.0, 4.0, 20.0)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	wall.position = Vector3(5.5, 2.0, 0.0)
	world.add_child(wall)
	# The player: keeps running while paused.
	var player := CharacterBody3D.new()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	var capsule := CollisionShape3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.position.y = 1.0
	player.add_child(capsule)
	player.position = Vector3(0.0, 0.5, 0.0)
	world.add_child(player)
	# A falling crate and a vehicle: pausable, as the world would be.
	var crate := RigidBody3D.new()
	var crate_shape := CollisionShape3D.new()
	crate_shape.shape = BoxShape3D.new()
	crate.add_child(crate_shape)
	crate.position = Vector3(-10.0, 20.0, 0.0)
	world.add_child(crate)
	var vehicle := VehicleBody3D.new()
	var vehicle_shape := CollisionShape3D.new()
	vehicle_shape.shape = BoxShape3D.new()
	vehicle.add_child(vehicle_shape)
	vehicle.mass = 1000.0
	vehicle.position = Vector3(-20.0, 0.6, 0.0)
	world.add_child(vehicle)

	# Running: let the player land and the crate start falling, push the vehicle.
	for frame: int in 20:
		await physics_frame
		_step_player(player, Vector3.ZERO)
	vehicle.linear_velocity = Vector3(0.0, 0.0, -10.0)
	await physics_frame
	var player_y: float = player.position.y
	check(player.is_on_floor(), "Setup: the player stands on the ground before pausing (y %.2f)" % player_y)

	paused = true
	var crate_before: Vector3 = crate.position
	var vehicle_before: Vector3 = vehicle.position
	# Walk towards the wall for 2 s at 5 m/s, with gravity.
	for frame: int in 120:
		await physics_frame
		_step_player(player, Vector3(5.0, 0.0, 0.0))
	report("player_walks", player.position.x > 3.0, "x %.2f after 2 s at 5 m/s" % player.position.x)
	report("player_stopped_by_wall", player.position.x < 5.0, "x %.2f, wall face at 5.0" % player.position.x)
	report("player_stays_on_ground", absf(player.position.y - player_y) < 0.1 and player.is_on_floor(),
		"y %.2f (was %.2f), on floor %s" % [player.position.y, player_y, player.is_on_floor()])
	report("crate_frozen", crate.position.is_equal_approx(crate_before), "moved %.3f m" % crate.position.distance_to(crate_before))
	report("vehicle_frozen", vehicle.position.is_equal_approx(vehicle_before), "moved %.3f m" % vehicle.position.distance_to(vehicle_before))
	# Raycast while paused: building tools aim with rays.
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(0.0, 10.0, 3.0), Vector3(0.0, -10.0, 3.0)))
	report("raycast_works", not hit.is_empty(), "hit %s" % [hit.get("position")])

	paused = false
	for frame: int in 10:
		await physics_frame
	report("vehicle_resumes_with_speed", vehicle.linear_velocity.length() > 5.0, "speed %.2f m/s after unpausing" % vehicle.linear_velocity.length())

	world.free()
	print("World pause physics tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)

## One physics step of the player: walk at `walk` (horizontal m/s), fall with gravity.
func _step_player(player: CharacterBody3D, walk: Vector3) -> void:
	var velocity: Vector3 = player.velocity
	velocity.x = walk.x
	velocity.z = walk.z
	velocity.y = 0.0 if player.is_on_floor() else velocity.y - 9.8 / Engine.physics_ticks_per_second
	player.velocity = velocity
	player.move_and_slide()
