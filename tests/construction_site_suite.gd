## Where buildings may stand (ConstructionManager.site_error(), SiteRules, BuildingSite).
## godot --headless --path . --script res://tests/construction_site_test.gd -- --no-mcp
extends Node

const TRACK_X: float = 60.0

var failures: int = 0
var checks: int = 0
var world: WorldMapScene
var construction: ConstructionManager
var rails: RailsLoader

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
	var previous_rails: RailsLoader = Managers.rails
	construction = ConstructionManager.new()
	add_child(construction)
	for method: String in ["test_measurements", "test_slope", "test_terrain_edge", "test_track_distance", "test_track_heights",
			"test_structures", "test_extra_rule"]:
		_create_world()
		# Not added to the tree: only its track store is needed.
		rails = RailsLoader.new()
		Managers.rails = rails
		check(await call(method) == true, method + " completes without a runtime error")
		Managers.rails = previous_rails
		rails.free()
		world.free()
	construction.free()
	GlobalState.world_container = previous_world
	print("Construction site tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## A ramp that rises 1 m per 10 m along X: the ground at x is x / 10. It covers 0 to 2560 m.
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
	GlobalState.world_container = world

## A box-shaped building standing on its origin, outside the scene tree like the real candidates.
func _building(size: Vector3) -> Node3D:
	var building := Node3D.new()
	var body := StaticBody3D.new()
	building.add_child(body)
	var footprint := CollisionShape3D.new()
	footprint.shape = BoxShape3D.new()
	footprint.shape.size = size
	footprint.position.y = size.y * 0.5
	body.add_child(footprint)
	var component := Constructable.new()
	component.placement_collision_shape = footprint
	building.add_child(component)
	return building

## On the ramp at (x, z), turned by `degrees`.
func _at(x: float, z: float, degrees: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(degrees)), Vector3(x, x / 10.0, z))

func _error(building: Node3D, proposed: Transform3D, extra_rules: Array[Callable] = []) -> String:
	return construction.site_error(world, building, proposed, extra_rules)

## A straight track along Z at TRACK_X, 1500 m long, at height `y`.
func _add_track(y: float) -> void:
	var track := RailTrackData.new()
	track.num = rails.track_storage.next_num()
	for index: int in 4:
		track.add_node(RailNodeData.of(index, Vector3(TRACK_X, y, 20.0 + 500.0 * index), track), false)
	track.build_curve()
	rails.track_storage.add(track)

func test_measurements() -> bool:
	var building: Node3D = _building(Vector3(12, 6, 4))
	var site: BuildingSite = BuildingSite.of(world, building, _at(100, 100, 90))
	check(site.problem.is_empty(), "A building on the ramp is a usable site: %s" % site.problem)
	check(is_equal_approx(site.bottom, 10.0) and is_equal_approx(site.top, 16.0), "It stands on the ground: %f to %f" % [site.bottom, site.top])
	# Turned by 90 degrees, its 12 m run along Z and its 4 m along X.
	check(absf(site.distance_to(Vector3(105, 0, 100)) - 3.0) < 0.001, "Distance to the turned long wall: %f" % site.distance_to(Vector3(105, 0, 100)))
	check(absf(site.distance_to(Vector3(100, 0, 110)) - 4.0) < 0.001, "Distance to the turned short wall: %f" % site.distance_to(Vector3(100, 0, 110)))
	check(site.distance_to(Vector3(101, 0, 105)) == 0.0, "Inside is no distance")
	check(site.ground_points().size() == 5 * 3, "A ground point every 3 m at most: %d" % site.ground_points().size())
	building.free()
	return true

func test_slope() -> bool:
	# 30 m up the ramp are 3 m of height, across it there is no difference.
	var building: Node3D = _building(Vector3(30, 6, 8))
	check(_error(building, _at(200, 200)).contains("steep"), "Along the slope the ground is too steep: %s" % _error(building, _at(200, 200)))
	check(_error(building, _at(200, 200, 90)).is_empty(), "Turned across the slope it fits: %s" % _error(building, _at(200, 200, 90)))
	Constructable.find_on(building).max_height_difference = 4.0
	check(_error(building, _at(200, 200)).is_empty(), "A building can be allowed on steeper ground")
	building.free()
	return true

func test_terrain_edge() -> bool:
	var building: Node3D = _building(Vector3(10, 6, 10))
	check(_error(building, _at(2, 200)).contains("off the terrain"), "The walls must not stick out over the edge of the map")
	check(_error(building, _at(-20, 200)).contains("on the terrain"), "Beside the map there is nothing to build on")
	building.free()
	return true

func test_track_distance() -> bool:
	_add_track(TRACK_X / 10.0)
	var building: Node3D = _building(Vector3(10, 6, 10))
	# The wall is 5 m from the building's middle. Far along the track, so that the leaps are tested as well.
	check(_error(building, _at(TRACK_X + 7.0, 1300)).contains("track"), "2 m between wall and track are too little")
	check(_error(building, _at(TRACK_X + 8.0, 1300)).is_empty(), "3 m are enough: %s" % _error(building, _at(TRACK_X + 8.0, 1300)))
	check(_error(building, _at(TRACK_X + 8.0, 1300, 45)).contains("track"), "Turned by 45 degrees its corner is too close")
	check(_error(building, _at(TRACK_X, 700)).contains("track"), "Nor on the track itself")
	check(_error(building, _at(TRACK_X, 1540)).is_empty(), "Behind the end of the track there is room")
	building.free()
	return true

func test_track_heights() -> bool:
	var ground: float = TRACK_X / 10.0
	var building: Node3D = _building(Vector3(10, 6, 10))
	_add_track(ground + 8.0)
	check(_error(building, _at(TRACK_X, 700)).is_empty(), "A bridge above the roof is no obstacle")
	_add_track(ground - 8.0)
	check(_error(building, _at(TRACK_X, 700)).is_empty(), "Nor is a tunnel deep below")
	_add_track(ground - 2.0)
	check(_error(building, _at(TRACK_X, 700)).contains("track"), "A track in a shallow cutting is")
	building.free()
	return true

func test_structures() -> bool:
	var standing: Node3D = _building(Vector3(10, 6, 10))
	standing.transform = _at(300, 300)
	world.add_child(standing)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var building: Node3D = _building(Vector3(10, 6, 10))
	check(_error(building, _at(308, 300)).contains("overlap"), "Two buildings cannot stand in each other")
	check(_error(building, _at(312, 300)).is_empty(), "Side by side they can")
	building.free()
	return true

func test_extra_rule() -> bool:
	var building: Node3D = _building(Vector3(10, 6, 10))
	var near_station := func(site: BuildingSite) -> String:
		return "" if site.distance_to(Vector3(400, 0, 400)) < 50.0 else "Too far from the station."
	check(_error(building, _at(420, 400), [near_station]).is_empty(), "An extra rule can be met")
	check(_error(building, _at(500, 400), [near_station]) == "Too far from the station.", "and its problem is reported when it is not")
	check(_error(building, _at(500, 400)).is_empty(), "It counts for that one question only")
	building.free()
	return true
