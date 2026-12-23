extends RefCounted
## VehicleLightsControl: the light switch every vehicle kind shares. Trains carry it in their scene,
## road vehicles get it on first use; switching emits lights_changed once per real change.
## The player's flashlight (PlayerFlashlight) shares the F key and is checked here too.
## VehicleLamp3D: which colour each kind shows, its glass and beam, and the lamps placed in models.
## On a train only the outer ends light up: white where it leads, red where it trails, swapping on
## reverse and following coupling; the end rule (VehicleLightsControl.end_state()) is checked alone first.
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

## Each kind of lamp: what it shows at a dark end, at the leading end and at the trailing end.
func _test_lamp_rule() -> bool:
	const Kind = VehicleLamp3D.Kind
	const Glow = VehicleLamp3D.Glow
	const State = VehicleLamps.EndState
	for kind: VehicleLamp3D.Kind in [Kind.HEAD, Kind.TAIL, Kind.HEAD_AND_TAIL]:
		check(VehicleLamp3D.glow_for(kind, State.DARK) == Glow.DARK, "A dark end: lamp kind %d stays dark" % kind)
	check(VehicleLamp3D.glow_for(Kind.HEAD, State.LEADING) == Glow.WHITE, "A head lamp shines white at the leading end")
	check(VehicleLamp3D.glow_for(Kind.HEAD, State.TRAILING) == Glow.DARK, "A head lamp is dark at the trailing end")
	check(VehicleLamp3D.glow_for(Kind.TAIL, State.LEADING) == Glow.DARK, "A tail lamp is dark at the leading end")
	check(VehicleLamp3D.glow_for(Kind.TAIL, State.TRAILING) == Glow.RED, "A tail lamp shines red at the trailing end")
	check(VehicleLamp3D.glow_for(Kind.HEAD_AND_TAIL, State.LEADING) == Glow.WHITE, "A switchable lamp is white when leading")
	check(VehicleLamp3D.glow_for(Kind.HEAD_AND_TAIL, State.TRAILING) == Glow.RED, "A switchable lamp is red when trailing")
	return true

## A lamp in the tree: the glass shows when lit, the beam only for white and only with `beam`,
## and a REAR lamp's beam points along +Z.
func _test_lamp_node() -> bool:
	var lamp := VehicleLamp3D.new()
	lamp.beam = true
	lamp.end = "REAR"
	tree.root.add_child(lamp)
	var glass := lamp.get_node_or_null("Glass") as MeshInstance3D
	check(glass != null and not glass.visible, "A lamp starts dark")
	check(lamp.get_child_count() == 0 and lamp.get_child_count(true) > 0, "The glass is an internal child, never saved into the model")

	const State = VehicleLamps.EndState
	lamp.show_state(State.LEADING)
	var beam := lamp.get_node_or_null("Beam") as SpotLight3D
	check(glass != null and glass.visible, "Lit and leading: the glass shows")
	check(beam != null and beam.visible, "Lit and leading: a beam lamp shines")
	check(beam != null and beam.global_basis.z.dot(Vector3.BACK) < -0.99,
		"A rear lamp's beam shines out of the +Z end")
	check(glass != null and glass.position.z > 0.0, "A rear lamp's glass sits on its +Z side")

	lamp.show_state(State.TRAILING)
	check(glass != null and glass.visible, "Trailing: the switchable lamp still shows (red)")
	check(beam != null and not beam.visible, "Trailing: no beam from a red lamp")
	lamp.show_state(State.DARK)
	check(glass != null and not glass.visible and beam != null and not beam.visible, "Lights off: glass and beam go dark")
	check(glass != null and glass.mesh is CylinderMesh, "A lamp's glass is round by default")
	lamp.diameter = 0.11
	lamp.height = 0.06
	var plate: BoxMesh = (glass.mesh as BoxMesh) if glass != null else null
	check(plate != null and plate.size.is_equal_approx(Vector3(0.11, 0.06, VehicleLamp3D.GLASS_THICKNESS)),
		"With a height the glass is a rectangle, diameter wide")
	lamp.height = 0.0
	check(glass != null and glass.mesh is CylinderMesh, "Without a height it is round again")
	check(not lamp._get_configuration_warnings().is_empty(), "A lamp outside a VehicleLamps node warns in the editor")
	lamp.free()

	var model := Node3D.new()
	var group := VehicleLamps.new()
	group.name = VehicleLamps.NODE_NAME
	var inside := VehicleLamp3D.new()
	var outside := VehicleLamp3D.new()
	model.add_child(group)
	group.add_child(inside)
	model.add_child(outside)
	var found := _lamps(model)
	check(found.size() == 1 and found[0] == inside, "Only lamps in the VehicleLamps node count")
	check(inside._get_configuration_warnings().is_empty(), "A lamp in the VehicleLamps node gives no warning")
	check(group._get_configuration_warnings().is_empty(), "A VehicleLamps node with lamps gives no warning")
	var front_lamp := VehicleLamp3D.new()
	group.add_child(front_lamp)
	inside.end = "REAR"
	group.show_ends(State.LEADING, State.TRAILING)
	check(front_lamp.current_glow() == VehicleLamp3D.Glow.WHITE and inside.current_glow() == VehicleLamp3D.Glow.RED,
		"show_ends() gives each lamp the state of its own end")
	check(outside.current_glow() == VehicleLamp3D.Glow.DARK, "A lamp outside VehicleLamps gets nothing")
	var plain := Node3D.new()
	plain.name = VehicleLamps.NODE_NAME
	var plain_holder := Node3D.new()
	plain_holder.add_child(plain)
	check(VehicleLamps.of(plain_holder) == null, "A plain Node3D named VehicleLamps is no lamps node")
	plain_holder.free()
	model.free()
	var bare := Node3D.new()
	check(_lamps(bare).is_empty(), "A model without VehicleLamps has no lamps")
	bare.free()
	return true

## The hand-placed lamps (measured from the meshes 2026-12-21): V100 three per end, MPSB 12 two at the
## smokebox end, MKD-35 two ahead and one behind, A20-7 five per end (placed by the user); V60, TU6A
## and TG16 measured from mesh and texture (2026-12-21): V60 five per end (white, red markers, top),
## TU6A two at the cab end and three at the hood end, TG16 five at the cab end and none at the door end,
## Saxon IV K three at the smokebox and two at the bunker. The rest measured from the meshes 2026-12-23,
## except the C12's three and the ET50's headlamps (placed by the user).
## One beam per lit end, all in the model's VehicleLamps node.
func _test_model_lamps() -> bool:
	for case: Array in [
		["res://assets/meshes/vehicles/rail/dr_v100/model_dr_v100.tscn", 3, 3],
		["res://assets/meshes/vehicles/rail/mpsb_12/model_mpsb_12.tscn", 2, 0],
		["res://assets/meshes/vehicles/rail/mkd_35_rail_tractor/model_mkd_35_rail_tractor.tscn", 2, 1],
		["res://assets/meshes/vehicles/rail/sakhalin_a20_7_railcar/model_sakhalin_a20_7_railcar.tscn", 5, 5],
		["res://assets/meshes/vehicles/rail/dr_v60/model_dr_v60.tscn", 5, 5],
		["res://assets/meshes/vehicles/rail/loco_tu6a/model_loco_tu6a.tscn", 2, 3],
		["res://assets/meshes/vehicles/rail/sakhalin_tg16_diesel/model_sakhalin_tg16_diesel.tscn", 5, 0],
		["res://assets/meshes/vehicles/rail/saxon_iv_k/model_saxon_iv_k.tscn", 3, 2],
		["res://assets/meshes/vehicles/rail/loco_faur/model_loco_faur.tscn", 3, 3],
		["res://assets/meshes/vehicles/rail/wismar_railbus/model_wismar_railbus.tscn", 5, 5],
		["res://assets/meshes/vehicles/rail/soviet_tgm6/model_soviet_tgm6.tscn", 5, 5],
		["res://assets/meshes/vehicles/rail/fkb_t2_137_532/model_fkb_t2_137_532.tscn", 3, 3],
		["res://assets/meshes/vehicles/rail/harz_99_23_24/model_harz_99_23_24.tscn", 3, 3],
		["res://assets/meshes/vehicles/tram/koenigsberg_tram/model_koenigsberg_tram.tscn", 1, 1],
		["res://assets/meshes/vehicles/tram/et50/model_et50.tscn", 5, 5],
		["res://assets/meshes/vehicles/rail/sakhalin_c12/model_sakhalin_c12.tscn", 3, 0],
	]:
		var model: Node3D = load(case[0]).instantiate()
		var front: Array[VehicleLamp3D] = []
		var rear: Array[VehicleLamp3D] = []
		var all_lamps := model.find_children("*", "VehicleLamp3D", true, false)
		check(all_lamps.size() == _lamps(model).size(),
			"%s: every lamp sits in the VehicleLamps node, where the lights find it" % case[0].get_file())
		for node: Node in all_lamps:
			var lamp := node as VehicleLamp3D
			check(lamp._get_configuration_warnings().is_empty(), "%s: %s has no editor warning" % [case[0].get_file(), lamp.name])
			(front if lamp.end == EnumVehicleEnd.FRONT else rear).append(lamp)
		check(front.size() == case[1] and rear.size() == case[2],
			"%s: %d front and %d rear lamps (found %d, %d)" % [case[0].get_file(), case[1], case[2], front.size(), rear.size()])
		for lamps: Array[VehicleLamp3D] in [front, rear]:
			if lamps.is_empty():
				continue
			check(lamps.filter(func(l: VehicleLamp3D) -> bool: return l.beam).size() == 1,
				"%s: one beam lamp per lit end" % case[0].get_file())
			for lamp: VehicleLamp3D in lamps:
				var on_its_end := lamp.position.z < 0.0 if lamp.end == EnumVehicleEnd.FRONT else lamp.position.z > 0.0
				check(on_its_end, "%s: %s sits on its own end" % [case[0].get_file(), lamp.name])
		model.free()
	return true

## Which end of which vehicle leads, trails or is coupled (dark), for a lone vehicle and a three-vehicle
## train, with the train reversed and with a vehicle turned round in the consist.
func _test_end_roles() -> bool:
	const State = VehicleLamps.EndState
	const FRONT = EnumVehicleEnd.FRONT
	const REAR = EnumVehicleEnd.REAR
	var state := VehicleLightsControl.end_state
	check(state.call(0, 1, false, false, FRONT) == State.LEADING, "A lone vehicle leads with its front end")
	check(state.call(0, 1, false, false, REAR) == State.TRAILING, "A lone vehicle trails with its rear end")
	check(state.call(0, 1, true, false, FRONT) == State.TRAILING, "Reversed, its front end trails")
	check(state.call(0, 1, true, false, REAR) == State.LEADING, "Reversed, its rear end leads")
	check(state.call(0, 1, false, true, REAR) == State.LEADING, "Turned round, its rear end leads")
	check(state.call(0, 1, true, true, FRONT) == State.LEADING, "Turned round and reversed, the front end leads again")

	check(state.call(0, 3, false, false, FRONT) == State.LEADING, "Train: the first vehicle's front leads")
	check(state.call(0, 3, false, false, REAR) == State.DARK, "Train: the first vehicle's rear is coupled")
	check(state.call(1, 3, false, false, FRONT) == State.DARK and state.call(1, 3, false, false, REAR) == State.DARK,
		"Train: both ends of a middle vehicle are coupled")
	check(state.call(2, 3, false, false, REAR) == State.TRAILING, "Train: the last vehicle's rear trails")
	check(state.call(2, 3, false, false, FRONT) == State.DARK, "Train: the last vehicle's front is coupled")
	check(state.call(2, 3, true, false, REAR) == State.LEADING, "Reversed train: the last vehicle's rear leads")
	check(state.call(0, 3, true, false, FRONT) == State.TRAILING, "Reversed train: the first vehicle's front trails")
	check(state.call(0, 3, true, false, REAR) == State.DARK, "Reversed train: the first vehicle's rear stays coupled")
	check(state.call(2, 3, false, true, FRONT) == State.TRAILING,
		"A last vehicle turned round trails with its front end")
	return true

## A train scene with two V100s: switching, reversing and a turned-round vehicle reach the lamps
## through the signals alone. The train stands in the tree without processing (no route needed).
func _test_train_lamps() -> bool:
	const Glow = VehicleLamp3D.Glow
	const FRONT = EnumVehicleEnd.FRONT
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
		for end: StringName in [FRONT, EnumVehicleEnd.REAR]:
			var seen: Dictionary = {}
			for lamp: VehicleLamp3D in _lamps(vehicle):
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

## The lamps of a model, through its VehicleLamps node; none without one.
func _lamps(model: Node) -> Array[VehicleLamp3D]:
	var group := VehicleLamps.of(model)
	return group.lamps() if group != null else ([] as Array[VehicleLamp3D])
