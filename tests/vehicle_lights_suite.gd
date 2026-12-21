extends RefCounted
## VehicleLightsControl: the light switch every vehicle kind shares. Trains carry it in their scene,
## road vehicles get it on first use; switching emits lights_changed once per real change.
## The player's flashlight (PlayerFlashlight) shares the F key and is checked here too.
## VehicleLamp3D: which colour each kind shows, its glass and beam, and the lamps placed in models.
## On a train only the outer ends light up: white where it leads, red where it trails, swapping on
## reverse and following coupling; the end rule (VehicleLightsControl.end_role()) is checked alone first.
## Whether they sit right on the modelled glass needs a look in the editor.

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
	for test: Callable in [_test_lookup, _test_switching, _test_flashlight, _test_lamp_rule, _test_lamp_node, _test_model_lamps, _test_end_roles, _test_train_lamps]:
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

## Each kind of lamp: what it shows with the lights off, at the leading end and at the trailing end.
func _test_lamp_rule() -> bool:
	const Kind = VehicleLamp3D.Kind
	const Glow = VehicleLamp3D.Glow
	for kind: VehicleLamp3D.Kind in [Kind.HEAD, Kind.TAIL, Kind.HEAD_AND_TAIL]:
		check(VehicleLamp3D.glow_for(kind, false, true) == Glow.DARK and VehicleLamp3D.glow_for(kind, false, false) == Glow.DARK,
			"Lights off: lamp kind %d stays dark" % kind)
	check(VehicleLamp3D.glow_for(Kind.HEAD, true, true) == Glow.WHITE, "A head lamp shines white at the leading end")
	check(VehicleLamp3D.glow_for(Kind.HEAD, true, false) == Glow.DARK, "A head lamp is dark at the trailing end")
	check(VehicleLamp3D.glow_for(Kind.TAIL, true, true) == Glow.DARK, "A tail lamp is dark at the leading end")
	check(VehicleLamp3D.glow_for(Kind.TAIL, true, false) == Glow.RED, "A tail lamp shines red at the trailing end")
	check(VehicleLamp3D.glow_for(Kind.HEAD_AND_TAIL, true, true) == Glow.WHITE, "A switchable lamp is white when leading")
	check(VehicleLamp3D.glow_for(Kind.HEAD_AND_TAIL, true, false) == Glow.RED, "A switchable lamp is red when trailing")
	return true

## A lamp in the tree: the glass shows when lit, the beam only for white and only with `beam`,
## and a REAR lamp's beam points along +Z.
func _test_lamp_node() -> bool:
	var lamp := VehicleLamp3D.new()
	lamp.beam = true
	lamp.end = VehicleLamp3D.End.REAR
	tree.root.add_child(lamp)
	var glass := lamp.get_node_or_null("Glass") as MeshInstance3D
	check(glass != null and not glass.visible, "A lamp starts dark")
	check(lamp.get_child_count() == 0 and lamp.get_child_count(true) > 0, "The glass is an internal child, never saved into the model")

	lamp.show_state(true, true)
	var beam := lamp.get_node_or_null("Beam") as SpotLight3D
	check(glass != null and glass.visible, "Lit and leading: the glass shows")
	check(beam != null and beam.visible, "Lit and leading: a beam lamp shines")
	check(beam != null and beam.global_basis.z.dot(Vector3.BACK) < -0.99,
		"A rear lamp's beam shines out of the +Z end")
	check(glass != null and glass.position.z > 0.0, "A rear lamp's glass sits on its +Z side")

	lamp.show_state(true, false)
	check(glass != null and glass.visible, "Trailing: the switchable lamp still shows (red)")
	check(beam != null and not beam.visible, "Trailing: no beam from a red lamp")
	lamp.show_state(false, true)
	check(glass != null and not glass.visible and beam != null and not beam.visible, "Lights off: glass and beam go dark")
	lamp.free()
	return true

## The hand-placed lamps (measured from the meshes 2026-12-21): V100 three per end, MPSB 12 two at the
## smokebox end, one beam per lit end.
func _test_model_lamps() -> bool:
	for case: Array in [
		["res://assets/meshes/vehicles/rail/dr_v100/model_dr_v100.tscn", 3, 3],
		["res://assets/meshes/vehicles/rail/mpsb_12/model_mpsb_12.tscn", 2, 0],
	]:
		var model: Node3D = load(case[0]).instantiate()
		var front: Array[VehicleLamp3D] = []
		var rear: Array[VehicleLamp3D] = []
		for node: Node in model.find_children("*", "VehicleLamp3D", true, false):
			var lamp := node as VehicleLamp3D
			(front if lamp.end == VehicleLamp3D.End.FRONT else rear).append(lamp)
		check(front.size() == case[1] and rear.size() == case[2],
			"%s: %d front and %d rear lamps (found %d, %d)" % [case[0].get_file(), case[1], case[2], front.size(), rear.size()])
		for lamps: Array[VehicleLamp3D] in [front, rear]:
			if lamps.is_empty():
				continue
			check(lamps.filter(func(l: VehicleLamp3D) -> bool: return l.beam).size() == 1,
				"%s: one beam lamp per lit end" % case[0].get_file())
			for lamp: VehicleLamp3D in lamps:
				var on_its_end := lamp.position.z < 0.0 if lamp.end == VehicleLamp3D.End.FRONT else lamp.position.z > 0.0
				check(on_its_end, "%s: %s sits on its own end" % [case[0].get_file(), lamp.name])
		model.free()
	return true

## Which end of which vehicle leads, trails or is coupled, for a lone vehicle and a three-vehicle train,
## with the train reversed and with a vehicle turned round in the consist.
func _test_end_roles() -> bool:
	const Role = VehicleLightsControl.EndRole
	const FRONT = VehicleLamp3D.End.FRONT
	const REAR = VehicleLamp3D.End.REAR
	var role := VehicleLightsControl.end_role
	check(role.call(0, 1, false, false, FRONT) == Role.LEADING, "A lone vehicle leads with its front end")
	check(role.call(0, 1, false, false, REAR) == Role.TRAILING, "A lone vehicle trails with its rear end")
	check(role.call(0, 1, true, false, FRONT) == Role.TRAILING, "Reversed, its front end trails")
	check(role.call(0, 1, true, false, REAR) == Role.LEADING, "Reversed, its rear end leads")
	check(role.call(0, 1, false, true, REAR) == Role.LEADING, "Turned round, its rear end leads")
	check(role.call(0, 1, true, true, FRONT) == Role.LEADING, "Turned round and reversed, the front end leads again")

	check(role.call(0, 3, false, false, FRONT) == Role.LEADING, "Train: the first vehicle's front leads")
	check(role.call(0, 3, false, false, REAR) == Role.INNER, "Train: the first vehicle's rear is coupled")
	check(role.call(1, 3, false, false, FRONT) == Role.INNER and role.call(1, 3, false, false, REAR) == Role.INNER,
		"Train: both ends of a middle vehicle are coupled")
	check(role.call(2, 3, false, false, REAR) == Role.TRAILING, "Train: the last vehicle's rear trails")
	check(role.call(2, 3, false, false, FRONT) == Role.INNER, "Train: the last vehicle's front is coupled")
	check(role.call(2, 3, true, false, REAR) == Role.LEADING, "Reversed train: the last vehicle's rear leads")
	check(role.call(0, 3, true, false, FRONT) == Role.TRAILING, "Reversed train: the first vehicle's front trails")
	check(role.call(0, 3, true, false, REAR) == Role.INNER, "Reversed train: the first vehicle's rear stays coupled")
	check(role.call(2, 3, false, true, FRONT) == Role.TRAILING,
		"A last vehicle turned round trails with its front end")
	return true

## A train scene with two V100s: switching, reversing and a turned-round vehicle reach the lamps
## through the signals alone. The train stands in the tree without processing (no route needed).
func _test_train_lamps() -> bool:
	const Glow = VehicleLamp3D.Glow
	const FRONT = VehicleLamp3D.End.FRONT
	var train: Train3D = load("res://scenes/subscenes/vehicle/train_3d.tscn").instantiate()
	train.process_mode = Node.PROCESS_MODE_DISABLED
	var model_path := "res://assets/meshes/vehicles/rail/dr_v100/model_dr_v100.tscn"
	var first: RailVehicle3D = load(model_path).instantiate()
	var second: RailVehicle3D = load(model_path).instantiate()
	## The vehicles stay outside the tree: lamps keep their state there too, and the models need
	## no vehicle data this way.
	train.vehicles = [first, second]
	tree.root.add_child(train)
	var lights := VehicleLightsControl.of(train)
	## The glows of one vehicle's front and rear lamps, each end as one value or "mixed".
	var glows := func(vehicle: RailVehicle3D) -> Array:
		var result: Array = []
		for end: VehicleLamp3D.End in [FRONT, VehicleLamp3D.End.REAR]:
			var seen: Dictionary = {}
			for lamp: VehicleLamp3D in VehicleLightsControl.lamps_of(vehicle):
				if lamp.end == end:
					seen[lamp.current_glow()] = true
			result.append(seen.keys()[0] if seen.size() == 1 else "mixed")
		return result

	check(glows.call(first) == [Glow.DARK, Glow.DARK] and glows.call(second) == [Glow.DARK, Glow.DARK],
		"Lights off: every lamp is dark")
	lights.switch(true)
	check(glows.call(first) == [Glow.WHITE, Glow.DARK], "Lights on: the first V100 is white ahead, dark at the coupling")
	check(glows.call(second) == [Glow.DARK, Glow.RED], "Lights on: the second V100 is dark at the coupling, red behind")

	train.movement.is_reversed = true
	train.movement.reversing.emit()
	check(glows.call(first) == [Glow.RED, Glow.DARK], "Reversed: the first V100's front now trails red")
	check(glows.call(second) == [Glow.DARK, Glow.WHITE], "Reversed: the second V100's rear now leads white")

	train.movement.is_reversed = false
	second.faces_rear = true
	train.consist_changed.emit()
	check(glows.call(second) == [Glow.RED, Glow.DARK], "Turned round, the second V100 shows red at its front end")

	lights.switch(false)
	check(glows.call(first) == [Glow.DARK, Glow.DARK] and glows.call(second) == [Glow.DARK, Glow.DARK],
		"Lights off again: every lamp goes dark")
	train.free()
	first.free()
	second.free()
	return true
