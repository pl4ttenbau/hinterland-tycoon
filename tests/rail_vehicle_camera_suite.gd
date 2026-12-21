extends RefCounted
## RailVehicleCamera3D: cab cameras marked with the vehicle end they look out of (EnumVehicleEnd),
## found per end so the driving view can later change cabs when a train reverses.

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
	for test: Callable in [_test_vehicle_end, _test_find_in]:
		if await test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Rail vehicle camera tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1

## The end constants: their own names, valid as text from a scene, each the other's opposite.
func _test_vehicle_end() -> bool:
	check(EnumVehicleEnd.FRONT == &"FRONT" and EnumVehicleEnd.REAR == &"REAR", "Each end is its own name")
	check(EnumVehicleEnd.is_valid("REAR") and EnumVehicleEnd.is_valid(&"FRONT"), "Ends are valid as String and StringName")
	check(not EnumVehicleEnd.is_valid("LEFT") and not EnumVehicleEnd.is_valid(1), "Anything else is no end")
	check(EnumVehicleEnd.opposite(EnumVehicleEnd.FRONT) == EnumVehicleEnd.REAR
		and EnumVehicleEnd.opposite(EnumVehicleEnd.REAR) == EnumVehicleEnd.FRONT, "opposite() swaps the ends")
	return true

## A vehicle with a camera per cab gives each by its end; one with only a plain Camera3D gives none.
func _test_find_in() -> bool:
	var camera := RailVehicleCamera3D.new()
	check(camera is Camera3D and camera.end == "FRONT", "A new cab camera is a Camera3D looking out of the front")
	camera.free()

	var vehicle := Node3D.new()
	var front := RailVehicleCamera3D.new()
	var rear := RailVehicleCamera3D.new()
	rear.end = "REAR"
	var cab := Node3D.new()
	vehicle.add_child(front)
	vehicle.add_child(cab)
	cab.add_child(rear)
	check(RailVehicleCamera3D.find_in(vehicle, EnumVehicleEnd.FRONT) == front, "The front cab camera is found")
	check(RailVehicleCamera3D.find_in(vehicle, EnumVehicleEnd.REAR) == rear, "The rear cab camera is found, also nested")
	vehicle.free()

	var plain := Node3D.new()
	plain.add_child(Camera3D.new())
	check(RailVehicleCamera3D.find_in(plain, EnumVehicleEnd.FRONT) == null, "A plain Camera3D is no cab camera")
	plain.free()
	check(RailVehicleCamera3D.find_in(null, EnumVehicleEnd.FRONT) == null, "No vehicle, no camera")
	return true
