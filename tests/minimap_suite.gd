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
	_test_places()
	_test_zoom()
	_test_view_reaches_ground(map)
	_test_ground(tree, map)
	_test_icon_places()
	_test_places_found(tree)
	_test_ribbon()
	_test_line_layer(map)
	_test_route(tree, map)
	_test_labels(tree)
	_test_vehicles(tree, map)
	_test_key(map)
	for part: Node in [map] + map.find_children("*", "Control", true, false):
		check((part as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE, "Clicks go through %s into the world" % part.name)
	map.free()
	print("Minimap: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0


## Whatever the player looks at is at the top, and the letters on the rim agree.
func _test_directions(map: Minimap) -> void:
	var rim: MinimapRim = map.get_node("%Rim")
	var ways: Dictionary[String, Vector3] = {"N": Vector3.FORWARD, "E": Vector3.RIGHT, "S": Vector3.BACK, "W": Vector3.LEFT}
	check(rim.font != null, "The letters have the lettering of the name plates")
	map.view.centre = Vector2(500, -200)
	for letter: String in ways:
		var level: Basis = Basis.looking_at(ways[letter])
		# 0 = level, then steeply down, straight down and up: pitch must not change the heading.
		for pitch: float in [0.0, -80.0, -90.0, 60.0]:
			map.view.heading = MinimapView.heading_of(level * Basis(Vector3.RIGHT, deg_to_rad(pitch)))
			map.refresh()
			var shown: Vector2 = map.view.to_map(map.view.centre + Vector2(ways[letter].x, ways[letter].z) * 100.0)
			check(absf(shown.x) < 0.01 and shown.y < 0.0, "Looking %s at pitch %d, what is ahead is at the top: %s" % [letter, pitch, shown])
			var place: Vector2 = rim.letter_place(letter)
			check(absf(place.x - rim.size.x / 2.0) < 0.1 and place.y < MinimapRim.WIDTH, "and so is %s on the rim: %s" % [letter, place])
	check(MinimapView.turned(Vector2(100, 0), 0.0).x > 0.0, "Looking north, east is on the right")
	var east: float = MinimapView.heading_of(Basis.looking_at(Vector3.RIGHT))
	check(MinimapView.turned(Vector2(0, 100), east).x > 0.0, "Looking east, south is on the right")


func _test_places() -> void:
	var view := MinimapView.new()
	view.centre = Vector2(1000, 2000)
	view.heading = 0.7
	view.pixels_across = 200.0
	check(view.to_map(view.centre).is_zero_approx(), "The player is in the middle")
	for metres: float in [MinimapZoom.METRES_ON_FOOT, MinimapZoom.METRES_FAST]:
		view.metres_across = metres
		var edge: Vector2 = view.to_map(view.centre + Vector2(metres / 2.0, 0))
		check(is_equal_approx(edge.length(), view.radius()), "%d m across: half of that is at the edge: %f" % [metres, edge.length()])


## Faster means farther, slowly, and the same at any frame rate.
func _test_zoom() -> void:
	check(MinimapZoom.metres_at(0.0) == MinimapZoom.METRES_ON_FOOT and MinimapZoom.metres_at(MinimapZoom.SLOW_KMH) == MinimapZoom.METRES_ON_FOOT,
		"On foot and when crawling, the map stays close")
	check(is_equal_approx(MinimapZoom.metres_at(MinimapZoom.FAST_KMH), MinimapZoom.METRES_FAST)
		and MinimapZoom.metres_at(300.0) == MinimapZoom.metres_at(MinimapZoom.FAST_KMH), "There is an end to zooming out")
	check(MinimapZoom.metres_at(30.0) > MinimapZoom.METRES_ON_FOOT and MinimapZoom.metres_at(60.0) > MinimapZoom.metres_at(30.0),
		"Faster shows more")
	check(MinimapZoom.speed_kmh_of(null) == 0.0, "On foot there is no vehicle's speed")
	var bus := RoadVehicle3D.new()
	bus.linear_velocity = Vector3(0, 0, -10)
	check(is_equal_approx(MinimapZoom.speed_kmh_of(bus), 36.0), "10 m/s backwards are 36 km/h: %f" % MinimapZoom.speed_kmh_of(bus))
	bus.free()

	var one_frame := MinimapZoom.new()
	one_frame.follow(80.0, 0.025)
	check(one_frame.metres_across > MinimapZoom.METRES_ON_FOOT and one_frame.metres_across < 400.0, "One frame zooms a little: %f" % one_frame.metres_across)
	var smooth := MinimapZoom.new()
	for frame: int in 60:
		smooth.follow(80.0, 1.0 / 60.0)
	var jerky := MinimapZoom.new()
	for frame: int in 10:
		jerky.follow(80.0, 0.1)
	check(absf(jerky.metres_across - smooth.metres_across) < 0.5, "10 fps zoom as quickly as 60: %f, %f" % [jerky.metres_across, smooth.metres_across])


func _test_view_reaches_ground(map: Minimap) -> void:
	var ground: MinimapGround = map.get_node("%Ground")
	map.view.centre = Vector2(12, 34)
	map.view.heading = 0.5
	map.view.metres_across = 700.0
	map.refresh()
	var drawn: ShaderMaterial = ground.shader_material()
	check(drawn.get_shader_parameter("centre") == Vector2(12, 34) and is_equal_approx(drawn.get_shader_parameter("heading"), 0.5)
		and is_equal_approx(drawn.get_shader_parameter("metres_across"), 700.0), "The ground follows place, heading and zoom")
	check(is_equal_approx(map.view.radius() * 2.0, ground.size.x), "Things on the map are placed at the ground's size")


## The shader gets the terrain and the water.
func _test_ground(tree: SceneTree, map: Minimap) -> void:
	var ground: MinimapGround = map.get_node("%Ground")
	var material: ShaderMaterial = ground.shader_material()
	check(not ground.follow_world(null), "Without a map there is no ground")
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
	check(ground.follow_world(world), "A map with terrain has ground")
	check(material.get_shader_parameter("_vertex_spacing") == 10.0 and material.get_shader_parameter("_region_size") == float(terrain.region_size),
		"The ground knows the terrain's grid")
	check((material.get_shader_parameter("_region_map") as PackedInt32Array).size() == 1024, "and which region lies where")
	check(material.get_shader_parameter("water_count") == 1, "One lake; the wall is no water")
	var limits: PackedVector4Array = material.get_shader_parameter("water_limits")
	check(limits.size() == WaterPlanes.MOST and limits[0].is_equal_approx(Vector4(20, 10, 7.0 + WaterPlanes.SHORE, 0)), "Its size and height: %s" % limits[0])
	world.free()
	GlobalState.world_container = previous


## On the map an icon is where its place is, a little outside at the edge in the right direction, far away nowhere.
func _test_icon_places() -> void:
	var view := MinimapView.new()
	view.centre = Vector2(100, 100)
	view.pixels_across = 200.0
	view.metres_across = 400.0
	var near: Vector2 = view.centre + Vector2(50, 0)
	check(MinimapIcons.icon_place(view, near).is_equal_approx(Vector2(25, 0)) and MinimapIcons.metres_beyond(view, near) == 0.0,
		"50 m east at 2 m per pixel: %s" % MinimapIcons.icon_place(view, near))
	var outside: Vector2 = view.centre + Vector2(0, -400)
	var at_edge: Vector2 = MinimapIcons.icon_place(view, outside)
	check(is_zero_approx(at_edge.x) and is_equal_approx(at_edge.y, -MinimapIcons.edge(view)), "North of the map: at the top edge: %s" % at_edge)
	check(-at_edge.y + MinimapIcons.ICON_SIZE / 2.0 < view.radius(), "and all of the icon is on the map")
	var beyond: float = MinimapIcons.metres_beyond(view, outside)
	check(beyond > 200.0 and beyond < MinimapIcons.EDGE_REACH, "It is near enough to be shown: %f m" % beyond)
	check(MinimapIcons.metres_beyond(view, view.centre + Vector2(900, 0)) > MinimapIcons.EDGE_REACH, "900 m away is too far")
	view.metres_across = 1500.0
	check(MinimapIcons.metres_beyond(view, view.centre + Vector2(900, 0)) < MinimapIcons.EDGE_REACH, "but not when the map is zoomed out")


## Stations count once however many stops they have, and what is gone has no icon.
func _test_places_found(tree: SceneTree) -> void:
	var station := InterchangeData.new()
	for x: float in [10.0, 30.0]:
		var stop := RoadStationData.new()
		stop.position = Vector3(x, 5, 40)
		station.stops.append(stop)
	var empty := InterchangeData.new()
	var stations: Array[MinimapPlace] = MinimapPlaces.stations([station, empty])
	check(stations.size() == 1, "Two stops are one station; one without stops is nowhere: %d" % stations.size())
	check(stations[0].place == Vector2(20, 40) and stations[0].icon == MinimapPlaces.STATION, "in the middle of its stops: %s" % stations[0].place)
	var depot := Node3D.new()
	tree.root.add_child(depot)
	depot.global_position = Vector3(7, 1, 8)
	var gone := Node3D.new()
	var nodes: Array = [depot, gone]
	gone.free()
	var depots: Array[MinimapPlace] = MinimapPlaces.views(nodes, MinimapPlaces.ROAD_DEPOT)
	check(depots.size() == 1 and depots[0].place == Vector2(7, 8), "A depot is where it stands, a removed one nowhere")
	depot.free()


## A line becomes two triangles per piece, with the direction across it packed into the UVs.
func _test_ribbon() -> void:
	# 10 m east, twice the same point, then 5 m south.
	var ribbon := MinimapRibbon.of_points([Vector2(0, 0), Vector2(10, 0), Vector2(10, 0), Vector2(10, 5)])
	check(ribbon.corners.size() == 12 and ribbon.uvs.size() == 12, "Two pieces, four triangles: %d corners" % ribbon.corners.size())
	var across := Vector2.from_angle(absf(ribbon.uvs[0].y) - 1.0)
	check(is_zero_approx(across.x) and is_equal_approx(absf(across.y), 1.0), "Across an eastward line is north or south: %s" % across)
	check(signf(ribbon.uvs[0].y) == -signf(ribbon.uvs[1].y), "Both edges are there")
	check(ribbon.uvs[2].x == 10.0 and is_equal_approx(ribbon.uvs[10].x, 15.0), "Metres along the line: %f, %f" % [ribbon.uvs[2].x, ribbon.uvs[10].x])
	check(is_equal_approx(ribbon.uvs[2].y, ribbon.uvs[6].y), "In the bend both pieces have the same edge")
	check(MinimapRibbon.of_points([Vector2.ONE, Vector2.ONE]).corners.is_empty(), "A line without length is nothing")


## The mesh follows what is built, and lies on the map where to_map() says.
func _test_line_layer(map: Minimap) -> void:
	var layer: MinimapLineLayer = map.get_node("%Lines/Roads")
	var edges: MinimapLineLayer = map.get_node("%Lines/RoadEdges")
	var lines: MinimapLines = map.get_node("%Lines")
	var roads: Array[RoadData] = [_road(1, Vector3(0, 3, 0), Vector3(100, 3, 0)), _road(2, Vector3(100, 3, 0), Vector3(100, 3, 80))]
	lines.take_roads(roads)
	check(layer.mesh != null and edges.mesh == layer.mesh, "Roads and their edges are the same mesh")
	var before: Mesh = layer.mesh
	check(not layer.take(roads) and layer.mesh == before, "Nothing new, nothing made")
	roads.append(_road(3, Vector3(0, 3, 0), Vector3(0, 3, 50)))
	check(layer.take(roads) and layer.mesh != before, "A new road is noticed")
	roads.clear()
	check(layer.take(roads) and layer.mesh == null, "and so are removed ones")
	map.view.centre = Vector2(300, -500)
	map.view.heading = 0.7
	map.view.metres_across = 600.0
	map.refresh()
	var place := Vector2(420, -460)
	check((layer.transform * place).distance_to(map.view.to_map(place)) < 0.01, "Lines and icons agree on where a place is: %s, %s" % [
		layer.transform * place, map.view.to_map(place)])
	check(lines.position.is_equal_approx(map.size / 2.0), "Lines start from the middle of the map")


func _road(num: int, from: Vector3, to: Vector3) -> RoadData:
	var road := RoadData.of(num, "rural_road")
	road.curve = Curve3D.new()
	road.curve.add_point(from)
	road.curve.add_point(to)
	return road


## The way ahead of a bus: only while it has one, and in the colour of its line.
func _test_route(tree: SceneTree, map: Minimap) -> void:
	var layer: MinimapRouteLayer = map.get_node("%Lines/Route")
	layer.follow(null)
	check(layer.mesh == null, "On foot there is no route")
	var path := Path3D.new()
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(100, 0, 0))
	tree.root.add_child(path)
	var bus := RoadVehicle3D.new()
	layer.follow(bus)
	check(layer.mesh == null, "nor for a bus without one")
	var paths: Array[Path3D] = [path]
	check(bus.route.assign(paths), "The bus gets a way")
	bus.route.progress = 30.0
	layer.follow(bus)
	var drawn := layer.material as ShaderMaterial
	check(layer.mesh != null and is_equal_approx(drawn.get_shader_parameter("starts_at"), 30.0), "Its way is shown from where it is")
	check(drawn.get_shader_parameter("colour") == MinimapRouteLayer.OWN_ROUTE_COLOUR, "in pink without a line")
	var line := TransitLine.new()
	line.color = Color.GREEN
	check(MinimapRouteLayer.colour_of(line) == Color.GREEN, "in the line's colour with one")
	var before: Mesh = layer.mesh
	bus.route.progress = 40.0
	layer.follow(bus)
	check(layer.mesh == before, "Driving on makes no new mesh")
	layer.follow(null)
	check(layer.mesh == null, "Getting out hides it")
	bus.free()
	path.free()


## Towns have their name below the icon, as long as it fits into the round map.
func _test_labels(tree: SceneTree) -> void:
	var centre: Town3D = load(WorldTowns.TOWN_ROOT_SCENE_PATH).instantiate()
	centre.town = TownData.of("Elend", Vector2(3, 4))
	tree.root.add_child(centre)
	centre.global_position = Vector3(30, 5, 40)
	var towns: Array[MinimapPlace] = MinimapPlaces.towns([centre])
	check(towns.size() == 1 and towns[0].label == "Elend" and towns[0].place == Vector2(30, 40), "A town has its name, where its centre stands")
	centre.free()
	var box: Rect2 = MinimapLabels.label_box(Vector2(10, 0), Vector2(50, 16), 11.0)
	check(is_equal_approx(box.get_center().x, 10.0) and box.position.y > 0.0, "The name is centred below the icon: %s" % box)
	check(MinimapLabels.visibility(box, 100.0) == 1.0, "In the middle of the map it can be read")
	var last: float = 1.0
	for x: float in [60.0, 65.0, 70.0, 75.0, 80.0]:
		var strength: float = MinimapLabels.visibility(MinimapLabels.label_box(Vector2(x, 0), Vector2(50, 16), 11.0), 100.0)
		check(strength <= last, "It fades towards the edge")
		last = strength
	check(last == 0.0, "and never runs into the rim")
	check(MinimapLabels.visibility(MinimapLabels.label_box(Vector2(-80, 0), Vector2(50, 16), 11.0), 100.0) == 0.0, "nor on the left")
	for x: float in [-80.0, 80.0]:
		var moved: Rect2 = MinimapLabels.moved_inside(MinimapLabels.label_box(Vector2(x, 0), Vector2(50, 16), 11.0), 100.0)
		check(MinimapLabels.visibility(moved, 100.0) > 0.99, "Moved towards the middle it can be read: %s" % moved)
		check(moved.position.x - 0.01 <= x and moved.end.x + 0.01 >= x, "and is still below its place")
	check(MinimapLabels.moved_inside(box, 100.0) == box, "Names with enough room stay where they are")
	var below: Rect2 = MinimapLabels.moved_inside(MinimapLabels.label_box(Vector2(0, 88), Vector2(50, 16), 11.0), 100.0)
	check(MinimapLabels.visibility(below, 100.0) == 0.0, "At the bottom there is no room at all")
	# Above or below the icon: wherever less is in the way.
	var above: Rect2 = MinimapLabels.label_box_above(Vector2(10, 0), Vector2(50, 16), 11.0)
	check(above == Rect2(-15, -27, 50, 16), "Above the icon, as far away as below: %s" % above)
	var icons: Array[Rect2] = [Rect2(-15, 11, 25, 16)]
	check(is_equal_approx(MinimapLabels.covered(box, icons), 0.5), "An icon under half the name: %f" % MinimapLabels.covered(box, icons))
	check(MinimapLabels.covered(above, icons) == 0.0, "and nothing above")
	check(MinimapLabels.goes_above(0.5, 0.0, false), "So the name goes up")
	check(not MinimapLabels.goes_above(0.0, 0.5, true), "and comes down when it is the other way round")
	check(not MinimapLabels.goes_above(0.1, 0.0, false) and MinimapLabels.goes_above(0.0, 0.1, true), "For a little it stays where it is")
	check(not MinimapLabels.goes_above(0.0, 0.0, false), "Without anything in the way it is below")
	var view := MinimapView.new()
	view.pixels_across = 200.0
	view.metres_across = 400.0
	check(MinimapIcons.icon_box(view, Vector2(50, 0)).is_equal_approx(Rect2(13, -12, 24, 24)), "Names know where the icons are: %s" % MinimapIcons.icon_box(view, Vector2(50, 0)))


## The player's own vehicles, except the one they sit in; names only while zoomed in.
func _test_vehicles(tree: SceneTree, map: Minimap) -> void:
	var layer: MinimapVehicles = map.get_node("%Vehicles")
	var vehicles: Array[Node] = []
	for kind: StringName in [EnumOwnerKind.PLAYER, EnumOwnerKind.PLAYER, EnumOwnerKind.INDUSTRY]:
		var bus := RoadVehicle3D.new()
		bus.freeze = true
		bus.name = "Bus%d" % vehicles.size()
		bus.vehicle_obj = VehicleData.new()
		bus.owned_by = OwnerData.of(kind, "Somebody", 0.0)
		# Nothing of the world is there for them to drive in.
		bus.process_mode = Node.PROCESS_MODE_DISABLED
		tree.root.add_child(bus)
		bus.global_position = Vector3(20.0 * vehicles.size(), 0, 0)
		vehicles.append(bus)
	map.view.centre = Vector2.ZERO
	map.view.heading = 0.0
	map.view.metres_across = MinimapZoom.METRES_ON_FOOT
	layer.take(vehicles)
	layer.follow(null)
	map.refresh()
	check(layer.names().size() == 2, "The player's two buses, not the industry's truck: %d" % layer.names().size())
	layer.follow(vehicles[0] as Node3D)
	check(layer.names().size() == 1 and layer.names()[0].label == "Bus1" and layer.names()[0].place == Vector2(20, 0), "Not the one they sit in")
	(vehicles[1] as Node3D).global_position = Vector3(5000, 0, 0)
	check(layer.names().is_empty(), "nor one that is far away")
	(vehicles[1] as Node3D).global_position = Vector3(20, 0, 0)
	map.view.metres_across = MinimapZoom.METRES_FAST
	map.refresh()
	check(layer.names().is_empty(), "At speed there are no names")
	map.view.metres_across = MinimapZoom.METRES_ON_FOOT
	map.refresh()
	for vehicle: Node in vehicles:
		vehicle.free()
	check(layer.names().is_empty(), "Sold vehicles are gone")


## G hides the map and shows it again; not in cinematic mode, where nothing of it can be seen.
func _test_key(map: Minimap) -> void:
	check(InputMap.has_action(&"toggle_minimap"), "There is a key for it")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_G
	key.pressed = true
	var was_in_menu: bool = UiState.in_main_menu
	var was_cinematic: bool = UiState.cinematic_mode
	UiState.in_main_menu = false
	UiState.cinematic_mode = false
	map._unhandled_key_input(key)
	check(not map.visible, "G hides the map")
	map._unhandled_key_input(key)
	check(map.visible, "and shows it again")
	UiState.cinematic_mode = true
	map._unhandled_key_input(key)
	check(map.visible, "In cinematic mode it does nothing")
	UiState.cinematic_mode = was_cinematic
	UiState.in_main_menu = was_in_menu
