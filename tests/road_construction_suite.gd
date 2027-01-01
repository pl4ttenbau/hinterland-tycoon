## Building roads in the game: drawing, placing, paying, and what the finished road is connected to.
extends RefCounted

var failures: int = 0
var checks: int = 0
var services: WorldServicesCoordinator
var player: PlayerAvatar


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func run(tree: SceneTree) -> int:
	check(GameTypes.ensure_initialized() == OK, "Types initialize")
	services = load("res://scenes/subscenes/world_services.tscn").instantiate()
	tree.root.add_child(services)
	check(services.initialize() == OK, "Services initialize")
	services.world_timer.stop()
	services.passenger_timer.stop()
	var in_menu: bool = UiState.in_main_menu
	UiState.in_main_menu = false
	player = PlayerAvatar.new()
	GlobalState.player = player
	for test: String in ["test_free_road", "test_undo_and_discard", "test_joining", "test_joining_anywhere", "test_road_in_use", "test_clicks_on_roads"]:
		check(await call(test, tree) == true, test + " completed")
	UiState.in_main_menu = in_menu
	GlobalState.player = null
	player.free()
	services.free()
	print("Road construction: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0


func _begin() -> PlannedRoad:
	var plan := PlannedRoad.new()
	services.roads.add_child(plan)
	return plan


## Sends a key to the plan, as the viewport does.
func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	UiState.build_plan._input(event)


## From nothing to nothing: there is no other road on this map at all.
func test_free_road(tree: SceneTree) -> bool:
	check(services.roads.storage.get_all().is_empty(), "There is no road to start from")
	var plan: PlannedRoad = _begin()
	check(UiState.build_plan == plan and plan.wants_clicks() and plan.caption().begins_with("New road"), "Drawing starts anywhere")
	plan.on_terrain_clicked(Vector3(10, 0, 10))
	check(plan.segment_count() == 0 and plan.price() == 0 and plan._start_marker.visible
		and plan._start_marker.position.x == 10.0, "The first click marks the start")
	_press(&"ui_enter")
	check(not plan.placed, "A start alone can't be placed")
	plan.on_terrain_clicked(Vector3(50, 0, 10))
	plan.on_terrain_clicked(Vector3(90, 0, 40))
	var preview := plan.get_node_or_null("RoadConstructionPreview") as RoadWay3D
	check(preview != null and preview.get_road_mesh().mesh != null, "The preview shows the road")
	if preview == null:
		return false
	check((preview.get_road_mesh().get_node("Body") as StaticBody3D).collision_layer == 0, "Nothing collides with the preview")
	var price: int = plan.price()
	check(price == roundi(plan.length() * CompanyData.ROAD_METRE_COST) and plan.length() > 89.0, "The price goes by length: %d" % price)
	check(services.roads.storage.get_all().is_empty() and player.company.spending == 0, "Drawing neither registers nor costs anything")

	_press(&"ui_enter")
	check(plan.placed and not plan.wants_clicks() and player.company.spending == 0, "The first Enter places the road")
	player.company.cash = price - 1
	_press(&"ui_enter")
	check(plan.placed and plan.details().begins_with("Insufficient funds") and services.roads.storage.get_all().is_empty(),
		"Without enough money it stays a plan")
	player.company.cash = price
	var revision: int = services.roads.network_revision
	_press(&"ui_enter")
	await tree.process_frame
	check(not is_instance_valid(plan) and UiState.build_plan == null and UiState.ui_mode == Enums.UiMode.WALKING, "The second Enter ends building mode")
	check(player.company.cash == 0 and player.company.spending == price, "and charges the price once")
	var roads: Array[RoadData] = services.roads.storage.get_all()
	check(roads.size() == 1, "and builds one road")
	if roads.size() != 1:
		return false
	var road: RoadData = roads[0]
	var view: RoadWay3D = services.roads.storage.find_container(road.num)
	check(road.nodes.size() == 3 and road.num >= 0 and road.infr_type_key == "rural_road", "The road has the clicked points, a number and a type")
	check(is_equal_approx(road.nodes[0].position.y, InfrUtils.GROUND_CLEARANCE), "It lies as high above the ground as the map's roads")
	check(view != null and (view.get_road_mesh().get_node("Body") as StaticBody3D).collision_layer != 0
		and view.get_road_mesh().material_override == null, "It can be driven on and has lost its green colour")
	check(services.roads.network_revision == revision + 1, "Vehicles and houses hear about the new road")
	return true


func test_undo_and_discard(tree: SceneTree) -> bool:
	var before: int = services.roads.storage.get_all().size()
	var next: int = services.roads.storage.next_num()
	var plan: PlannedRoad = _begin()
	plan.on_terrain_clicked(Vector3(10, 0, 100))
	plan.on_terrain_clicked(Vector3(50, 0, 100))
	_press(&"undo_point")
	check(plan.segment_count() == 0 and plan._start_marker.visible and plan.get_node_or_null("RoadConstructionPreview") == null,
		"Backspace leaves the start")
	plan.on_terrain_clicked(Vector3(10, 0, 130))
	check(plan.segment_count() == 1 and is_equal_approx(plan.length(), 30.0), "and drawing goes on from it")
	_press(&"undo_point")
	_press(&"undo_point")
	check(not plan._start_marker.visible and plan.line == null, "Once more takes the start away")
	_press(&"undo_point")
	plan.on_terrain_clicked(Vector3(200, 0, 100))
	plan.on_terrain_clicked(Vector3(230, 0, 100))
	check(is_equal_approx(plan.line.first_node().position.x, 200.0), "The next click is a new start")
	_press(&"ui_cancel")
	await tree.process_frame
	check(not is_instance_valid(plan) and services.roads.storage.get_all().size() == before and services.roads.storage.next_num() == next,
		"Esc discards the plan without using up a number")
	return true


## Draws a road through `clicks` and builds it.
func _build(clicks: Array[Vector3]) -> RoadData:
	var plan: PlannedRoad = _begin()
	for clicked: Vector3 in clicks:
		plan.on_terrain_clicked(clicked)
	var built: RoadData = plan.line as RoadData
	player.company.cash = plan.price()
	_press(&"ui_enter")
	_press(&"ui_enter")
	return built


func _can_drive(from: RoadNode, to: RoadNode) -> bool:
	var network := RoadPathfinder.new()
	network.build(services.roads.storage.get_all())
	return not network.find_path(from, to).is_empty()


## Clicks near the points of another road join it, at its ends and in its middle.
func test_joining(tree: SceneTree) -> bool:
	var main: RoadData = _build([Vector3(300, 0, 300), Vector3(350, 0, 300), Vector3(400, 0, 300)])
	var loose: RoadData = _build([Vector3(300, 0, 306), Vector3(300, 0, 340)])
	check(main.nodes[0].cross == null and not _can_drive(main.nodes[2], loose.nodes[1]), "A road that starts 6 m away is not joined")

	var at_end: RoadData = _build([Vector3(402, 0, 301), Vector3(440, 0, 340)])
	check(at_end.nodes[0].position == main.nodes[2].position, "A click near a road's end catches on to it")
	# Joining in the middle cuts the road there, so its last point will belong to another road.
	var main_end: RoadNode = main.nodes[2]
	check(_can_drive(main.nodes[0], at_end.nodes[1]) and _can_drive(at_end.nodes[1], main.nodes[0]), "and vehicles can drive through, both ways")

	var at_middle: RoadData = _build([Vector3(350, 0, 260), Vector3(349, 0, 298)])
	check(at_middle.nodes[1].position == main.nodes[1].position, "A click near a point in the middle of a road catches on to it")
	check(_can_drive(at_middle.nodes[0], main.nodes[0]) and _can_drive(at_middle.nodes[0], at_end.nodes[1]), "and vehicles can turn off both ways")
	check(main.node_count() == 2 and main_end.parent_line != main, "The older road is cut in two there")
	check(services.roads.get_crossing_views().size() == 1, "The turning is drawn as a crossing")

	# One new road that crosses an older one in both roads' middle.
	var side: RoadData = _build([Vector3(500, 0, 260), Vector3(500, 0, 300), Vector3(500, 0, 340)])
	var across: RoadData = _build([Vector3(460, 0, 300), Vector3(501, 0, 300), Vector3(540, 0, 300)])
	check(side.node_count() == 2 and across.node_count() == 2, "Crossing in their middles cuts both roads")
	var side_end: RoadNode = services.roads.nodes_at(Vector3(500, InfrUtils.GROUND_CLEARANCE, 340))[0]
	var across_end: RoadNode = services.roads.nodes_at(Vector3(540, InfrUtils.GROUND_CLEARANCE, 300))[0]
	check(_can_drive(side.nodes[0], across_end) and _can_drive(across.nodes[0], side_end), "Two roads can cross in their middles")
	check(services.roads.get_crossing_views().size() == 2, "which is drawn as a crossing too")

	check(services.roads.erase_segment(at_end, 0) == OK and main_end.cross == null, "Erasing a joined road takes its link away")

	# 6 m up, as on a bridge.
	var bridge: RoadData = RoadData.of(-1, "rural_road")
	for x: float in [620.0, 660.0]:
		bridge.add_node(RoadNode.of(bridge.node_count(), Vector3(x, 6, 300), bridge))
	bridge.build_curve()
	services.roads.build_road(bridge)
	var plan: PlannedRoad = _begin()
	check(plan.nearest_node(Vector3(620, 0, 300)) == null, "A click below a bridge doesn't catch on to it")
	plan.show_points_near(Vector3(350, 0, 300))
	check(plan._points.multimesh.instance_count == 8 and plan.hint().contains("green point"),
		"The points around are shown: %d" % plan._points.multimesh.instance_count)
	plan.discard()
	await tree.process_frame
	return true


## Away from its points a road can be joined as well. This one has only its two ends, 100 m apart.
func test_joining_anywhere(tree: SceneTree) -> bool:
	var main: RoadData = _build([Vector3(1000, 0, 300), Vector3(1100, 0, 300)])
	var main_end: RoadNode = main.nodes[1]
	var side: RoadData = _build([Vector3(1041, 0, 302), Vector3(1041, 0, 360)])
	var joint := Vector3(1041, InfrUtils.GROUND_CLEARANCE, 300)
	check(side.nodes[0].position.distance_to(joint) < 0.05, "The new road starts on the other one's middle line: %s" % side.nodes[0].position)
	check(main.node_count() == 2 and main_end.parent_line != main and absf(main.length() - 41.0) < 0.1, "The older road is cut in two there")
	check(_can_drive(side.nodes[1], main.nodes[0]) and _can_drive(side.nodes[1], main_end) and _can_drive(main.nodes[0], main_end),
		"Vehicles can turn off both ways and drive straight on")

	# One new road that joins the same piece twice, like a bypass.
	var rest := main_end.parent_line as RoadData
	var bypass: RoadData = _build([Vector3(1055, 0, 300), Vector3(1070, 0, 270), Vector3(1085, 0, 300)])
	check(rest.node_count() == 2 and absf(rest.length() - 14.0) < 0.1 and main_end.parent_line != rest, "It can be joined twice at once")
	check(_can_drive(bypass.nodes[1], main.nodes[0]) and _can_drive(bypass.nodes[1], main_end), "The bypass leads on both ways")

	var plan: PlannedRoad = _begin()
	check(plan.nearest_joint(Vector3(1006, 0, 300)) == main.nodes[0].position, "Close to a road's end the click goes to the end")
	check(not plan.nearest_joint(Vector3(1020, 0, 306)).is_finite(), "6 m beside a road is not on it")
	check(not plan.nearest_joint(Vector3(1020, 9, 300)).is_finite(), "9 m above it neither")
	plan.discard()
	await tree.process_frame

	# Something on the road is in the way here too.
	var marker := RoadMarkerData.new()
	marker.road_num = main.num
	services.roads.markers.markers.append(marker)
	plan = _begin()
	plan.on_terrain_clicked(Vector3(1020, 0, 340))
	plan.on_terrain_clicked(Vector3(1020, 0, 300))
	player.company.cash = plan.price()
	check(plan.details().contains("road marker"), "Drawing says what is in the way: %s" % plan.details())
	services.roads.markers.markers.clear()
	plan.discard()
	await tree.process_frame
	return true


## A road with something on it can't be cut yet. The player has to hear that before paying.
func test_road_in_use(tree: SceneTree) -> bool:
	var main: RoadData = _build([Vector3(700, 0, 500), Vector3(750, 0, 500), Vector3(800, 0, 500)])
	var marker := RoadMarkerData.new()
	marker.road_num = main.num
	services.roads.markers.markers.append(marker)
	var plan: PlannedRoad = _begin()
	plan.on_terrain_clicked(Vector3(750, 0, 560))
	plan.on_terrain_clicked(Vector3(750, 0, 500))
	player.company.cash = plan.price()
	check(plan.details().contains("road marker"), "Drawing already says what is in the way: %s" % plan.details())
	_press(&"ui_enter")
	_press(&"ui_enter")
	check(plan.placed and UiState.build_plan == plan and player.company.cash == plan.price() and main.node_count() == 3,
		"Nothing is built, cut or paid")
	services.roads.markers.markers.clear()
	_press(&"ui_enter")
	check(UiState.build_plan == null and player.company.cash == 0 and main.node_count() == 2, "Without the marker it works")
	var to_end: RoadData = _build([Vector3(700, 0, 560), Vector3(700, 0, 500)])
	marker.road_num = main.num
	services.roads.markers.markers.append(marker)
	check(services.roads.join_problem(to_end).is_empty(), "Joining at a road's end needs no cut")
	services.roads.markers.markers.clear()
	await tree.process_frame
	return true


func test_clicks_on_roads(tree: SceneTree) -> bool:
	var main: RoadData = _build([Vector3(800, 0, 300), Vector3(900, 0, 300)])
	var interaction := WorldInteraction.new()
	interaction.entity_click_handler = BaseEntityClickHandler.new()
	interaction.add_child(interaction.entity_click_handler)
	services.add_child(interaction)
	var body: Node3D = (services.roads.storage.find_container(main.num) as RoadWay3D).get_road_mesh().get_node("Body")
	# Without a plan a road is nothing to click on.
	interaction._on_world_picked(body, Vector3(850, 0.4, 300))
	var plan: PlannedRoad = _begin()
	interaction._on_world_picked(body, Vector3(850, 0.4, 300))
	check(plan.line != null and plan.line.first_node().position.distance_to(Vector3(850, InfrUtils.GROUND_CLEARANCE, 300)) < 0.05,
		"A click on a road starts there")
	plan.undo()
	interaction._on_world_picked(body, Vector3(899, 0.4, 301))
	check(plan.line != null and plan.line.first_node().position == main.nodes[1].position and plan.details().is_empty(),
		"A click on a road near its end starts there")
	plan.discard()
	interaction.free()
	await tree.process_frame
	return true
