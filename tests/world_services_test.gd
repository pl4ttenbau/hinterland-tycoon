extends Node

const SERVICES = preload("res://scenes/subscenes/world_services.tscn")

var failures: int = 0
var local_completions: int = 0
var global_completions: int = 0

func _ready() -> void:
	self._run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		self.failures += 1
		push_error(message)

func _on_global_initialized() -> void:
	self.global_completions += 1
	self.check(GameTypes.is_initialized and Managers.are_world_services_initialized(), "Global completion publishes ready services after types")

func _on_local_initialized(coordinator: WorldServicesCoordinator) -> void:
	self.local_completions += 1
	self.check(Managers.world_services == coordinator, "Coordinator owns active services at completion")
	self.check(Managers.towns == coordinator.towns and Managers.town_buildings == coordinator.town_buildings, "Town services are registered")
	self.check(Managers.rails == coordinator.rails and Managers.forks == coordinator.forks and Managers.roads == coordinator.roads, "Infrastructure services are registered")
	self.check(Managers.stations == coordinator.stations and Managers.depots == coordinator.depots, "Stations and depots are registered")
	self.check(Managers.interchanges == coordinator.interchanges and Managers.road_stops == coordinator.road_stops, "Interchange and road stop services are registered before loading")
	self.check(Managers.vehicles == coordinator.vehicles and Managers.industries == coordinator.industries and Managers.map_spawner == coordinator.map_spawner, "Remaining world services are registered")
	self.check(Managers.construction == coordinator.construction, "Construction is registered with the session")
	self.check(Managers.prospecting == coordinator.prospecting, "Prospecting is registered with the session")
	self.check(Managers.unserved_trips != null, "Failed passenger trips are counted from the start")
	self.check(coordinator.town_buildings.has_res_bld_types_loaded, "Late subscribers use persistent type readiness")
	self.check(not coordinator.world_timer.is_stopped() and not coordinator.passenger_timer.is_stopped(), "Timers start after wiring")
	# World pause (economy plan 1d): the simulation stops, the tools keep running.
	for node: Node in [coordinator.vehicles, coordinator.industries, coordinator.passenger_spawner,
			coordinator.passenger_transit, coordinator.world_timer, Managers.clock]:
		self.check(node != null and node.process_mode == Node.PROCESS_MODE_PAUSABLE, "%s stops while the world is paused" % node)
	for node: Node in [coordinator.construction, coordinator.eraser, coordinator.rail_builder, coordinator.roads]:
		self.check(node.process_mode == Node.PROCESS_MODE_INHERIT, "%s keeps the session's mode (runs while paused)" % node)

func _run() -> void:
	self.check(self.test_service_lifecycle(), "Service lifecycle test finished")
	self.check(self.test_road_depot(), "Road depot integration test finished")
	self.check(self.test_residence_conversion(), "Residence conversion test finished")
	self.check(self.test_all_residence_variants(), "All residence variants test finished")
	self.test_world_input_wiring()
	self.test_world_pause()
	self.test_duplicate_stop_number()
	await self.test_failed_map_start()
	print("World services tests: %d failures" % self.failures)
	get_tree().quit(1 if self.failures > 0 else 0)

func test_world_input_wiring() -> void:
	var session: GameSession = load("res://scenes/game_session.tscn").instantiate()
	add_child(session)
	var picker: WorldPicker = session.get_node("Input/WorldPicker")
	var interaction := session.world_interaction
	var menu: RadialActionMenu = session.get_node("GameWindow/OuterRadialMenu")
	var actions: ActionHandler = session.get_node("Input/ActionHandler")
	check(menu.action_requested.is_connected(actions._on_action_triggered), "Session routes menu selections to its action handler")
	check(interaction.pick_requested.is_connected(picker.pick), "Session routes click requests to the picker")
	check(picker.picked.is_connected(interaction._on_world_picked), "Session routes picks back to world interaction")
	check(interaction.terrain_clicked.is_connected(session.world_services.rail_builder._on_terrain_click), "Session routes terrain clicks to the rail builder")
	session.free()


## Two stations with a stop 31, as in MPSB on 2026-12-27: the message must name both of them.
func test_duplicate_stop_number() -> void:
	var records: Array = []
	for station: Array in [[11, "Ort", "Blesewitz"], [26, "Farm", "Rossin"]]:
		records.append({"num": station[0], "name": station[1], "townNum": station[0], "townName": station[2],
			"stops": [{"num": 31, "domain": "ROAD", "roadNum": 1, "nodeIndex": 0, "roadStopDirection": "BOTH_DIRECTIONS"}]})
	check(InterchangesLoader.validate_definitions(records) != OK, "A stop number used twice is rejected")
	var problem: String = InterchangesLoader.last_problem
	check("31" in problem and "Blesewitz" in problem and "Rossin" in problem, "The error names the number and both stations: %s" % problem)
	InterchangesLoader.last_problem = ""


## A map that can't load must say so on screen, not leave the player in the placeholder world.
func test_failed_map_start() -> void:
	var previous_map: String = GlobalState.selected_map_name
	var session: GameSession = load("res://scenes/game_session.tscn").instantiate()
	add_child(session)
	var reasons: Array[String] = []
	session.world_services.map_loading_failed.connect(func(_map: MapData, reason: String): reasons.append(reason))
	var map := MapData.new()
	map.key = "__no_such_map"
	map.name = "Nowhere"
	session.world_services._on_map_selected(map)
	check(reasons.size() == 1 and "__no_such_map" in reasons[0], "The failed start is announced once, with its reason: %s" % [reasons])
	for frame: int in 5:
		await get_tree().process_frame
	var dialog := UiState.find_dialog(MessageConfirmDialog) as MessageConfirmDialog
	check(dialog != null, "A dialog tells the player that the map can't start")
	if dialog != null:
		check(dialog.title_text == "Nowhere can't start" and dialog.get_node("%Message").text == reasons[0], "It names the map and the reason")
		dialog.free()
	session.free()
	GlobalState.selected_map_name = previous_map
	get_tree().root.process_mode = Node.PROCESS_MODE_INHERIT


## WorldPause: a session makes the root keep running; pausing pauses the tree and announces it once,
## pausing again changes nothing, toggling lets it run again.
func test_world_pause() -> void:
	var session: GameSession = load("res://scenes/game_session.tscn").instantiate()
	add_child(session)
	check(get_tree().root.process_mode == Node.PROCESS_MODE_ALWAYS, "A session keeps everything running unless marked as simulation")
	var announced: Array = []
	var listener := func(paused: bool) -> void: announced.append(paused)
	SignalBus.world_pause_changed.connect(listener)
	WorldPause.set_paused(get_tree(), true)
	WorldPause.set_paused(get_tree(), true)
	check(get_tree().paused and WorldPause.is_paused(get_tree()) and announced == [true], "Pausing pauses the tree, announced once: %s" % [announced])
	WorldPause.toggle(get_tree())
	check(not get_tree().paused and announced == [true, false], "Toggling lets the world run again: %s" % [announced])
	WorldPause.set_paused(get_tree(), true)
	session.free()
	check(not get_tree().paused, "Leaving a session while paused unpauses")
	SignalBus.world_pause_changed.disconnect(listener)
	get_tree().root.process_mode = Node.PROCESS_MODE_INHERIT


## Exercise the real road-loaded/spawned signal chain without terrain or rail views.
func test_road_depot() -> bool:
	var previous_map: String = GlobalState.selected_map_name
	var previous_depots: Array[RoadDepotData] = GlobalState.road_depots.duplicate()
	var coordinator: WorldServicesCoordinator = SERVICES.instantiate()
	self.add_child(coordinator)
	self.check(coordinator.initialize() == OK, "Depot fixture initializes its services")
	GlobalState.selected_map_name = "franzburger"
	coordinator.roads.load_roads()
	# Found by its road, not by place or count: the map may get more depots at any time.
	var depot: RoadDepotData = null
	for candidate: RoadDepotData in coordinator.depots.road_depots:
		if candidate.road_num == 363:
			depot = candidate
	self.check(depot != null, "Road-loaded signal loads the authored road depot")
	if depot == null:
		coordinator.free()
		GlobalState.selected_map_name = previous_map
		GlobalState.road_depots = previous_depots
		return false
	self.check(coordinator.depots.rail_depots.is_empty(), "Road loading does not reload rail depots")
	self.check(depot.road_pos == "END", "Road depot JSON uses road anchor fields")
	# Only this depot from here on, as only its road is spawned below.
	coordinator.depots.road_depots.assign([depot])
	depot.num = 73
	coordinator.roads.spawn_road(depot.road)
	var road: RoadWay3D = coordinator.roads.storage.get_container_by_num(depot.road_num)
	road.rotate_y(0.3)
	var path: Path3D = road.get_path_3d()
	var length: float = path.curve.get_baked_length()
	SignalBus.roads_spawned.emit()
	self.check(coordinator.depots.road_containers.size() == 1, "Zero-argument road-spawned signal creates a depot view")
	var view: RoadDepot3D = coordinator.depots.road_containers[0]
	self.check(view.depot == depot and depot.num == 73, "Spawning preserves the authored depot identity")
	self.check(RoadDepotData.get_by_num(73) == depot, "Road depot lookup uses the road collection")
	var entrance: Marker3D = view.get_node("RoadEntrance")
	var endpoint: Vector3 = path.to_global(path.curve.sample_baked(length))
	var inward: Vector3 = path.to_global(path.curve.sample_baked(length - 0.5)) - endpoint
	inward.y = 0.0
	self.check(entrance.global_position.distance_to(endpoint) < 0.001, "Garage entrance meets the live road endpoint")
	self.check(entrance.global_basis.z.dot(inward.normalized()) > 0.999, "Garage entrance faces back along the road")
	self.check((view.get_node("RoadDepotCollider") as ClickableCollider).click_owner() == view, "A click on the building reaches the road depot")
	coordinator.free()
	GlobalState.selected_map_name = previous_map
	GlobalState.road_depots = previous_depots
	return true

func test_service_lifecycle() -> bool:
	var map_list_loader: MapLoader = Managers.map_list_loader
	var initial_connections: int = SignalBus.map_selected.get_connections().size()
	SignalBus.services_initialized.connect(self._on_global_initialized)
	var coordinator: WorldServicesCoordinator = SERVICES.instantiate()
	# Reverse siblings before mounting: initialization must not rely on their order.
	for child: Node in coordinator.get_children():
		coordinator.move_child(child, 0)
	self.check(Managers.world_services == null and Managers.towns == null, "Construction does not publish services")
	self.add_child(coordinator)
	self.check(Managers.world_services == null, "Tree entry does not publish services")
	self.check(coordinator.world_timer.is_stopped() and coordinator.passenger_timer.is_stopped(), "Timers wait for initialization")
	self.check(coordinator.initialize() == ERR_UNCONFIGURED, "Services cannot initialize before types")
	self.check(not Managers.are_world_services_initialized(), "Failed initialization does not publish readiness")
	self.check(GameTypes.ensure_initialized() == OK, "Type catalog initializes")
	coordinator.services_initialized.connect(self._on_local_initialized.bind(coordinator))
	self.check(coordinator.initialize() == OK, "Reordered services initialize after types")
	var connection_count: int = SignalBus.map_selected.get_connections().size()
	self.check(connection_count > initial_connections, "Map listeners are connected explicitly")
	self.check(coordinator.initialize() == OK, "Repeated initialization is harmless")
	self.check(SignalBus.map_selected.get_connections().size() == connection_count, "Repeated initialization does not duplicate listeners")
	self.check(self.local_completions == 1 and self.global_completions == 1, "Completion signals fire once per coordinator")
	self.check(coordinator.rails.track_storage.line_added.is_connected(coordinator.forks._on_track_loaded), "Fork loader is wired to track storage")
	self.check(SignalBus.roads_spawned.is_connected(coordinator.town_buildings._on_roads_spawned), "House connections wait for roads to spawn")
	self.check(SignalBus.map_spawned.is_connected(coordinator.prospecting.set_world), "Prospecting activates when the map spawns")
	var replacement: WorldServicesCoordinator = SERVICES.instantiate()
	self.add_child(replacement)
	self.check(replacement.initialize() == ERR_ALREADY_IN_USE, "A second active session cannot replace service registrations")
	self.check(Managers.world_services == coordinator, "Rejected session preserves active services")
	self.remove_child(coordinator)
	self.check(not Managers.are_world_services_initialized() and Managers.rails == null and Managers.towns == null and Managers.unserved_trips == null, "Unmounting clears session registrations")
	self.check(Managers.construction == null, "Unmounting releases the construction manager")
	self.check(Managers.prospecting == null, "Unmounting releases the prospecting manager")
	self.check(Managers.map_list_loader == map_list_loader, "Application services survive session cleanup")
	self.check(SignalBus.map_selected.get_connections().size() == initial_connections, "Unmounted services release global listeners before being freed")
	self.check(not coordinator.rails.track_storage.line_added.is_connected(coordinator.forks._on_track_loaded), "Unmounting releases Resource listeners")
	self.check(coordinator.world_timer.is_stopped() and coordinator.passenger_timer.is_stopped(), "Unmounting stops timers")
	coordinator.free()
	replacement.services_initialized.connect(self._on_local_initialized.bind(replacement))
	self.check(replacement.initialize() == OK, "A replacement can initialize after the previous session exits")
	self.check(self.local_completions == 2 and self.global_completions == 2, "Replacement announces its own completion")
	replacement.free()
	self.check(Managers.world_services == null and Managers.map_spawner == null, "Freeing the replacement clears its services")
	self.check(SignalBus.map_selected.get_connections().size() == initial_connections, "Replacement cleanup restores listener count")
	return true

func test_residence_conversion() -> bool:
	var previous_world: WorldMapScene = GlobalState.world_container
	var towns := TownPlacer.new()
	Managers.towns = towns
	var town := TownData.with_num(9876)
	towns.storage.add(town)
	var world := WorldMapScene.new()
	self.add_child(world)
	var houses := Node3D.new()
	houses.name = "Residences"
	houses.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(100, 7, 20))
	world.add_child(houses)
	houses.owner = world
	var editor: Node3D = load("res://assets/meshes/structures/wooden_shack/editor_wooden_shack.tscn").instantiate()
	editor.placed_town_num = town.num
	editor.transform = Transform3D(Basis(Vector3.UP, 0.8).scaled(Vector3(2, 2, 2)), Vector3(3, 2, 1))
	houses.add_child(editor)
	var expected_transform: Transform3D = editor.global_transform
	var door: Marker3D = editor.get_node("Door")
	door.position = Vector3(1, 0, -2)
	var door_position: Vector3 = door.global_position
	var legacy := Residence3D.new()
	legacy.placed_res_bld_type = "wooden_shack"
	legacy.placed_town_num = town.num
	houses.add_child(legacy)
	var holder := TownBuildingHolder.new()
	self.add_child(holder)
	var initial_count: int = GlobalState.res_blds.size()
	holder.load_preplaced_town_buildings()
	holder.load_preplaced_town_buildings()
	self.check(holder.placed_buildings.size() == 2 and town.res_bld_containers.size() == 2, "Both editor and legacy houses register exactly once")
	self.check(GlobalState.res_blds.size() == initial_count + 2, "Repeated loading creates no duplicate simulation data")
	var runtime: Residence3D = door.get_parent() as Residence3D
	self.check(runtime != null and editor.get_parent() == null, "Editor placement is replaced with a runtime residence")
	self.check(runtime.global_transform.is_equal_approx(expected_transform), "Conversion preserves the full world transform")
	self.check(door.global_position.is_equal_approx(door_position), "Authored door and child overrides survive conversion")
	self.check(runtime.get_node_or_null("StaticBody3D") != null, "Shared model collider survives conversion")
	self.check(runtime.res_bld_obj.is_registered and runtime.res_bld_obj.town_num == town.num, "Converted house has registered runtime data and town assignment")
	self.check(runtime.num != legacy.num, "Runtime houses receive distinct IDs")
	var roads := RoadsLoader.new()
	Managers.roads = roads
	var road := RoadData.of(77, "rural_road")
	var door_script: Script = load("res://game/gamescripts/nodes/structures/residence_door.gd")
	self.check(door.get_script() == door_script, "Runtime door retains the exit helper")
	var road_start: Vector3 = door.get_exit_position() - Vector3(20, 0, 0)
	road.curve = Curve3D.new()
	road.curve.add_point(road_start)
	road.curve.add_point(road_start + Vector3(100, 0, 0))
	roads.storage.add(road)
	holder._on_roads_spawned()
	self.check(runtime.res_bld_obj.road_connection != null and is_equal_approx(runtime.res_bld_obj.road_connection.dist_from_zero, 20), "Runtime loading connects using the door tail")
	self.check(legacy.res_bld_obj.road_connection != null, "Legacy houses without doors use their origins")
	for point: int in road.curve.point_count:
		road.curve.set_point_position(point, road.curve.get_point_position(point) + Vector3.UP * 100)
	holder.refresh_road_connections()
	self.check(runtime.res_bld_obj.road_connection == null, "Runtime refresh clears a connection outside the cutoff")
	Managers.roads = null
	roads.free()
	for residence: Residence3D in holder.placed_buildings:
		GlobalState.res_blds.erase(residence.res_bld_obj)
		GlobalState.res_bld_containers.erase(residence)
	GlobalState.towns.erase(town)
	town.res_bld_containers.clear()
	world.free()
	editor.free()
	holder.free()
	towns.free()
	Managers.towns = null
	GlobalState.world_container = previous_world
	return true

func test_all_residence_variants() -> bool:
	var catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(ResidentialBldTypeLoader.CATALOG_PATH))
	var editor_script: Script = load("res://game/gamescripts/nodes/structures/editor_residence_3d.gd")
	var container := Node3D.new()
	self.add_child(container)
	for entry: Dictionary in catalog:
		var runtime_path: String = entry["scene_path"]
		var editor_path: String = runtime_path.get_base_dir().path_join("editor_" + runtime_path.get_file())
		var packed: PackedScene = load(editor_path)
		self.check(packed != null, "Editor scene loads: %s" % entry["key"])
		if packed == null:
			continue
		var placement: Node3D = packed.instantiate()
		self.check(placement.get_script() == editor_script, "House uses the editor script: %s" % entry["key"])
		self.check(placement.placed_res_bld_type == entry["key"], "House resolves its catalog type: %s" % entry["key"])
		var door: Node3D = placement.get_node_or_null("Door")
		self.check(door != null and door.get_script() == load("res://game/gamescripts/nodes/structures/residence_door.gd"), "House has a typed door marker: %s" % entry["key"])
		container.add_child(placement)
		self.check(door != null and door.get_child_count() == 0, "Direction preview is absent at runtime: %s" % entry["key"])
		var children: Array[Node] = placement.get_children()
		var converted: Residence3D = placement.create_runtime()
		self.check(converted != null and converted.get_children() == children, "All authored children survive: %s" % entry["key"])
		self.check(converted.placed_res_bld_type == entry["key"], "Runtime retains catalog key: %s" % entry["key"])
		converted.free()
		placement.free()
	container.free()
	return true
