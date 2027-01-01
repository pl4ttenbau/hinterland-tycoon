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
	for test: String in ["test_free_road", "test_undo_and_discard"]:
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
