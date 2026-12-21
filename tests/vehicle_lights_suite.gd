extends RefCounted
## VehicleLightsControl: the light switch every vehicle kind shares. Trains carry it in their scene,
## road vehicles get it on first use; switching emits lights_changed once per real change.
## The player's flashlight (PlayerFlashlight) shares the F key and is checked here too.
## The lamps themselves (VehicleLamp3D) come in a later step and need a look in game.

var tree: SceneTree

var passed: int = 0
var failed: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(context: SceneTree) -> int:
	tree = context
	for test: Callable in [_test_lookup, _test_switching, _test_flashlight]:
		if await test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Vehicle lights tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1

## Which vehicles have a light switch, and that asking twice gives the same one.
func _test_lookup() -> bool:
	check(VehicleLightsControl.of(null) == null, "No vehicle, no lights")
	var other := Node3D.new()
	check(VehicleLightsControl.of(other) == null, "A node that is no vehicle has no lights")
	check(other.get_child_count() == 0, "Asking a non-vehicle adds nothing to it")
	other.free()

	var train: Train3D = load("res://scenes/subscenes/vehicle/train_3d.tscn").instantiate()
	var train_lights := VehicleLightsControl.of(train)
	check(train_lights != null and train_lights.get_parent() == train, "Trains carry a light switch in their scene")
	check(train_lights != null and not train_lights.lights_on, "Train lights start off")
	check(VehicleLightsControl.of(train) == train_lights, "A train keeps one light switch")
	train.free()

	var car := RoadVehicle3D.new()
	check(car.get_node_or_null(NodePath(VehicleLightsControl.NODE_NAME)) == null, "Road vehicles start without a light switch")
	var car_lights := VehicleLightsControl.of(car)
	check(car_lights != null and car_lights.get_parent() == car, "Road vehicles get a light switch on first use")
	check(car_lights != null and not car_lights.lights_on, "Road vehicle lights start off")
	check(VehicleLightsControl.of(car) == car_lights, "Asking again does not add a second switch")
	car.free()
	return true

## switch() and toggle() change the state and signal each real change exactly once.
func _test_switching() -> bool:
	var lights := VehicleLightsControl.new()
	var seen: Array = []
	lights.lights_changed.connect(func(on: bool) -> void: seen.append(on))

	lights.switch(false)
	check(seen.is_empty(), "Switching off lights that are off emits nothing")
	lights.switch(true)
	check(lights.lights_on and seen == [true], "switch(true) turns the lights on and signals once")
	lights.switch(true)
	check(seen.size() == 1, "Switching on lights that are on emits nothing")
	check(lights.toggle() == false and not lights.lights_on, "toggle() turns them off and returns the new state")
	check(lights.toggle() == true and lights.lights_on, "toggle() turns them on again")
	check(seen == [true, false, true], "Every toggle signals its new state")
	lights.free()
	return true

## The flashlight shines only when switched on and walking; driving hides it without switching it off.
func _test_flashlight() -> bool:
	var torch := PlayerFlashlight.new()
	var seen: Array = []
	torch.switched.connect(func(on: bool) -> void: seen.append(on))
	tree.root.add_child(torch)
	check(not torch.on and not torch.visible, "The flashlight starts off")
	check(torch.toggle() and torch.visible, "toggle() switches it on")
	torch.suspended = true
	check(torch.on and not torch.visible, "Driving hides it but keeps it switched on")
	torch.suspended = false
	check(torch.visible, "Getting off shows it again")
	check(not torch.toggle() and not torch.visible, "toggle() switches it off")
	check(seen == [true, false], "Only the player's switching signals, not hiding")
	torch.free()

	var player: Node = load("res://scenes/subscenes/player.tscn").instantiate()
	var avatar := player as PlayerAvatar
	check(avatar != null and avatar.flashlight != null and avatar.flashlight.get_parent() == avatar.walking_camera,
		"The player carries a flashlight on the walking camera")
	player.free()
	return true
