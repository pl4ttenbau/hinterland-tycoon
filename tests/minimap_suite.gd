extends RefCounted
## The minimap: directions, which are easy to get mirrored, and what the ground shader is told. The picture itself cannot
## be judged headless.

var checks: int = 0
var failures: int = 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func run(tree: SceneTree) -> int:
	var map: Minimap = load("res://scenes/ui/ingame/minimap.tscn").instantiate()
	tree.root.add_child(map)
	# Only what the tests show, whatever camera there may be.
	map.set_process(false)
	_test_directions(map)
	_test_places(map)
	_test_ground(tree, map)
	for part: Node in [map] + map.find_children("*", "Control", true, false):
		check((part as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE, "Clicks go through %s into the world" % part.name)
	map.free()
	print("Minimap: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0


## Whatever the player looks at is at the top, and the letters on the rim agree.
func _test_directions(map: Minimap) -> void:
	var rim: MinimapRim = map.get_node("%Rim")
	var ways: Dictionary[String, Vector3] = {"N": Vector3.FORWARD, "E": Vector3.RIGHT, "S": Vector3.BACK, "W": Vector3.LEFT}
	for letter: String in ways:
		var level: Basis = Basis.looking_at(ways[letter])
		# 0 = level, then steeply down, straight down and up: pitch must not change the heading.
		for pitch: float in [0.0, -80.0, -90.0, 60.0]:
			map.look_at_place(Vector2(500, -200), Minimap.heading_of(level * Basis(Vector3.RIGHT, deg_to_rad(pitch))))
			var ahead := Vector2(500, -200) + Vector2(ways[letter].x, ways[letter].z) * 100.0
			var shown: Vector2 = map.to_map(ahead)
			check(absf(shown.x) < 0.01 and shown.y < 0.0, "Looking %s at pitch %d, what is ahead is at the top: %s" % [letter, pitch, shown])
			var place: Vector2 = rim.letter_place(letter)
			check(absf(place.x - rim.size.x / 2.0) < 0.1 and place.y < MinimapRim.WIDTH, "and so is %s on the rim: %s" % [letter, place])
	map.look_at_place(Vector2.ZERO, 0.0)
	check(map.to_map(Vector2(100, 0)).x > 0.0, "Looking north, east is on the right")
	map.look_at_place(Vector2.ZERO, Minimap.heading_of(Basis.looking_at(Vector3.RIGHT)))
	check(map.to_map(Vector2(0, 100)).x > 0.0, "Looking east, south is on the right")


func _test_places(map: Minimap) -> void:
	map.look_at_place(Vector2(1000, 2000), 0.7)
	check(map.to_map(Vector2(1000, 2000)).is_zero_approx(), "The player is in the middle")
	var edge: Vector2 = map.to_map(Vector2(1000, 2000) + Vector2(Minimap.METRES_ON_FOOT / 2.0, 0))
	check(is_equal_approx(edge.length(), map.radius()), "Half the metres across are at the edge: %f of %f" % [edge.length(), map.radius()])


## The shader gets the place, the terrain and the water.
func _test_ground(tree: SceneTree, map: Minimap) -> void:
	var material: ShaderMaterial = map.ground_material()
	map.look_at_place(Vector2(12, 34), 0.5)
	check(material.get_shader_parameter("centre") == Vector2(12, 34) and is_equal_approx(material.get_shader_parameter("heading"), 0.5),
		"The ground follows the player")
	var world := WorldMapScene.new()
	var terrain := Terrain3D.new()
	terrain.vertex_spacing = 10.0
	world.add_child(terrain)
	world.terrain = terrain
	var previous: WorldMapScene = GlobalState.world_container
	tree.root.add_child(world)
	terrain.data.import_images([Image.create(256, 256, false, Image.FORMAT_RF), null, null], Vector3.ZERO, 0.0, 1.0)
	# A lake, and a wall that is a plane too but stands upright.
	var lake := MeshInstance3D.new()
	lake.mesh = PlaneMesh.new()
	(lake.mesh as PlaneMesh).size = Vector2(40, 20)
	terrain.add_child(lake)
	lake.global_position = Vector3(50, 7, 60)
	var wall := MeshInstance3D.new()
	wall.mesh = PlaneMesh.new()
	terrain.add_child(wall)
	wall.rotation.x = PI / 2.0
	map.show_ground_of(world)
	check(material.get_shader_parameter("_vertex_spacing") == 10.0 and material.get_shader_parameter("_region_size") == float(terrain.region_size),
		"The ground knows the terrain's grid")
	check((material.get_shader_parameter("_region_map") as PackedInt32Array).size() == 1024, "and which region lies where")
	check(material.get_shader_parameter("water_count") == 1, "One lake; the wall is no water")
	var limits: PackedVector4Array = material.get_shader_parameter("water_limits")
	check(limits.size() == WaterPlanes.MOST and limits[0].is_equal_approx(Vector4(20, 10, 7.0 + WaterPlanes.SHORE, 0)), "Its size and height: %s" % limits[0])
	world.free()
	GlobalState.world_container = previous
