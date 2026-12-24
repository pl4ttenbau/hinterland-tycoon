## Lines drawn on a map that follow its terrain (GroundPath3D).
## godot --headless --path . --script res://tests/ground_path_test.gd -- --no-mcp
extends Node

var failures: int = 0
var checks: int = 0
var world: WorldMapScene
var updates: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	var previous_world: WorldMapScene = GlobalState.world_container
	for method: String in ["test_follows_ground", "test_moved_and_turned", "test_switched_off", "test_sculpting", "test_place_on_ground", "test_smooth", "test_outside_a_map"]:
		_create_world()
		updates = 0
		check(await call(method) == true, method + " completes without a runtime error")
		world.free()
	GlobalState.world_container = previous_world
	print("Ground path tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## A ramp that rises 1 m per 10 m along X: the ground at x is x / 10.
func _create_world() -> void:
	world = WorldMapScene.new()
	var terrain := Terrain3D.new()
	terrain.vertex_spacing = 10.0
	world.add_child(terrain)
	world.terrain = terrain
	get_tree().root.add_child(world)
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	for x: int in range(256):
		image.fill_rect(Rect2i(x, 0, 1, 256), Color(x, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)

## A line along X from 20 to 60, drawn far above the ground.
func _path() -> GroundPath3D:
	var path := GroundPath3D.new()
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3(20, 30, 40))
	path.curve.add_point(Vector3(60, 30, 40))
	path.ground_curve_changed.connect(func() -> void: updates += 1)
	return path

func _height(path: GroundPath3D, index: int) -> float:
	return path.to_global(path.ground_curve.get_point_position(index)).y

func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

func test_follows_ground() -> bool:
	var path: GroundPath3D = _path()
	world.add_child(path)
	await _settle()
	check(path.ground_curve.point_count == 41, "A ground point every metre: %d" % path.ground_curve.point_count)
	check(absf(_height(path, 15) - 3.5) < 0.01, "It lies on the ramp: %f" % _height(path, 15))
	check(path.curve.point_count == 2 and path.curve.get_point_position(0).y == 30.0, "The drawn curve is not changed")
	updates = 0
	path.curve.set_point_position(1, Vector3(50, 30, 40))
	path.curve.add_point(Vector3(80, 30, 40))
	await _settle()
	check(updates == 1, "Two changes in one frame make one update: %d" % updates)
	check(path.ground_curve.point_count == 61, "The ground line follows the drawn one: %d" % path.ground_curve.point_count)
	return true

func test_moved_and_turned() -> bool:
	var path: GroundPath3D = _path()
	path.position = Vector3(200, 12, 300)
	path.rotation.y = PI / 2.0
	world.add_child(path)
	await _settle()
	# Every point of the turned line has the ground height of the place it is at now.
	for index: int in [0, 20, 40]:
		var on_map: Vector3 = path.to_global(path.ground_curve.get_point_position(index))
		check(absf(on_map.y - on_map.x / 10.0) < 0.01, "Turned point %d is on the ground: %s" % [index, on_map])
	path.position.x += 100.0
	await _settle()
	var moved: Vector3 = path.to_global(path.ground_curve.get_point_position(0))
	check(absf(moved.y - moved.x / 10.0) < 0.01, "It follows the ground after moving the node: %s" % moved)
	return true

func test_switched_off() -> bool:
	var path: GroundPath3D = _path()
	path.follow_ground = false
	world.add_child(path)
	await _settle()
	check(path.ground_curve.point_count == 41 and _height(path, 15) == 30.0, "Without Follow Ground the drawn heights count")
	path.follow_ground = true
	await _settle()
	check(absf(_height(path, 0) - 2.0) < 0.01, "Switching it on puts the line on the ground: %f" % _height(path, 0))
	return true

func test_sculpting() -> bool:
	var path: GroundPath3D = _path()
	world.add_child(path)
	await _settle()
	var data: Terrain3DData = world.terrain.data
	for x: int in range(0, 110, 10):
		for z: int in range(0, 110, 10):
			data.set_height(Vector3(x, 0, z), 8.0)
	updates = 0
	data.maps_edited.emit(AABB(Vector3(1000, 0, 1000), Vector3(50, 1, 50)))
	await _settle()
	check(updates == 0, "Sculpting elsewhere does not rebuild the line")
	data.maps_edited.emit(AABB(Vector3.ZERO, Vector3(100, 1, 100)))
	await _settle()
	check(updates == 1 and absf(_height(path, 20) - 8.0) < 0.01, "Sculpting below the line moves it: %f" % _height(path, 20))
	world.remove_child(path)
	check(not data.maps_edited.is_connected(path._on_terrain_edited), "A removed line stops listening")
	path.free()
	return true

func test_place_on_ground() -> bool:
	var path: GroundPath3D = _path()
	path.position = Vector3(0, 5, 0)
	world.add_child(path)
	path.do_place_on_ground()
	check(path.curve.point_count == 2, "No points are added to the drawn curve")
	check(absf(path.to_global(path.curve.get_point_position(1)).y - 6.0) < 0.01, "The drawn points are on the ground")
	return true

func test_smooth() -> bool:
	var path: GroundPath3D = _path()
	path.curve.add_point(Vector3(60, 90, 80)) # a right-angled corner at (60, 40), at very different heights
	world.add_child(path)
	await _settle()
	var corner := Vector2(60, 40)
	check(_farthest_outside(path) < 0.01, "Without Smooth the line turns a sharp corner")
	path.smooth = true
	await _settle()
	var bulge: float = _farthest_outside(path)
	check(bulge > 0.5, "With Smooth it bends around the corner: %f" % bulge)
	var nearest: float = INF
	for index: int in range(path.ground_curve.point_count):
		var point: Vector3 = path.ground_curve.get_point_position(index)
		nearest = minf(nearest, corner.distance_to(Vector2(point.x, point.z)))
		if index % 10 == 0:
			check(absf(point.y - point.x / 10.0) < 0.01, "The bend is on the ground too: %s" % point)
	check(nearest < 0.01, "It still runs through the drawn point")
	check(path.curve.get_point_out(1) == Vector3.ZERO, "The drawn curve gets no handles")
	path.do_place_on_ground()
	await _settle()
	check(absf(_farthest_outside(path) - bulge) < 0.01, "Place On Ground does not change the bend")
	path.smooth = false
	await _settle()
	check(_farthest_outside(path) < 0.01, "Switched off, the sharp corner is back")
	return true

## How far the line leaves the sharp corner's two straight sides (x up to 60, z from 40) on the outside.
func _farthest_outside(path: GroundPath3D) -> float:
	var farthest: float = 0.0
	for index: int in range(path.ground_curve.point_count):
		var point: Vector3 = path.ground_curve.get_point_position(index)
		farthest = maxf(farthest, maxf(point.x - 60.0, 40.0 - point.z))
	return farthest

func test_outside_a_map() -> bool:
	var path: GroundPath3D = _path()
	add_child(path)
	await _settle()
	check(updates == 1 and _height(path, 15) == 30.0, "Without a map the line stays as drawn")
	path.curve = null
	await _settle()
	check(path.ground_curve.point_count == 0, "Without a drawn curve the ground line is empty")
	path.free()
	return true
