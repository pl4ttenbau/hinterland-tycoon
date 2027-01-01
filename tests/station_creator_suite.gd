extends Node

var failures: int = 0
var checks: int = 0
var services: WorldServicesCoordinator
var tool: StationCreator
var town: TownData
var road: RoadData
var rail: RailTrackData

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func run() -> bool:
	if DisplayServer.get_name() == "headless":
		get_tree().root.size = Vector2i(1280, 720)
	# Plans follow the view and take keys only in the world, not in the main menu.
	var in_menu: bool = UiState.in_main_menu
	UiState.in_main_menu = false
	check(GameTypes.ensure_initialized() == OK, "Types initialize")
	services = load("res://scenes/subscenes/world_services.tscn").instantiate()
	add_child(services)
	check(services.initialize() == OK, "Services initialize")
	services.world_timer.stop()
	services.passenger_timer.stop()
	check(services.interchanges.load_definitions([]) == OK, "Empty catalog supports new stations")
	services.stations.is_loaded = true
	services.road_stops.is_loaded = true
	GlobalState.station_objs = services.stations.stations_objs
	tool = services.interchanges.get_node("StationCreator")
	town = TownData.of("Test town", Vector2(150, 100))
	town.num = 42
	GlobalState.towns.append(town)
	road = RoadMapper.road_from_data_json({"num": 5, "type": "rural_road", "points": [{"pos": [100, 5, 100]}, {"pos": [500, 5, 100]}]})
	road.build_curve()
	services.roads.storage.add(road)
	rail = RailMapper.rail_track_from_dict({"num": 6, "type": "750_MM", "points": [{"pos": [100, 5, 130]}, {"pos": [500, 5, 130]}]})
	rail.build_curve()
	services.rails.track_storage.add(rail)
	for test: String in ["test_physical_placement", "test_create_and_join", "test_validation", "test_dialogs", "test_planned_stop", "test_multiple_stations", "test_action_dispatch", "test_rail_confirmation"]:
		if await call(test) != true:
			check(false, test + " aborted")
	services.free()
	check(Managers.interchanges == null and town.stations.is_empty(), "Runtime stops clean up with their session")
	GlobalState.towns.erase(town)
	GlobalState.station_objs.clear()
	UiState.in_main_menu = in_menu
	print("Station creator: %d checks, %d failures" % [checks, failures])
	return true

func test_physical_placement() -> bool:
	var road_view: RoadWay3D = RoadWay3D.of(road)
	services.roads.add_child(road_view)
	services.rails.spawn_rail_track(rail)
	for frame: int in 5:
		await get_tree().process_frame
	await get_tree().physics_frame
	var road_placement: Dictionary = tool.placement_at(Vector3(150, 5.5, 100))
	check(not road_placement.is_empty() and road_placement.domain == "ROAD", "Player's supporting road supplies the anchor")
	var rail_placement: Dictionary = tool.placement_at(Vector3(170, 5.5, 130))
	check(not rail_placement.is_empty() and rail_placement.domain == "RAIL", "Player's supporting rail bedding supplies the anchor")
	# Junctions are patches of their own on top of the roads; standing on one is standing on a road.
	var patch: MeshInstance3D = RoadWay3D.new_mesh_instance("JunctionPatch")
	services.add_child(patch)
	patch.global_position = Vector3(150, 5.3, 100)
	(patch.get_node("Body/Shape") as CollisionShape3D).shape = BoxShape3D.new()
	await get_tree().physics_frame
	check(tool.placement_at(Vector3(150, 5.8, 100)).get("infrastructure_num") == road.num, "A junction patch doesn't hide the road")
	patch.free()
	check(tool.placement_at(Vector3(150, 5.5, 104)).get("domain") == "ROAD" and tool.placement_at(Vector3(150, 5.5, 106)).is_empty(),
		"The shoulder counts as the road, the meadow beside it doesn't")
	check(tool.placement_at(Vector3(150, 20, 100)).is_empty(), "A road far below the player cannot steal placement")
	check(tool.placement_at(Vector3(150, 5.5, 300)).is_empty(), "Off-network placement is rejected")
	return true

func test_create_and_join() -> bool:
	var house := Residence3D.new()
	house.res_bld_obj = ResidenceBuildingData.new(town.num, null)
	add_child(house)
	house.position = Vector3(155, 5, 105)
	town.res_bld_containers.append(house)
	var industry := IndustryData.new(GameTypes.industry_types[0].key, Vector3(160, 5, 110))
	var placement: Dictionary = tool.placement_on(road, Vector3(150, 5, 100))
	check(placement.position.is_equal_approx(Vector3(150, 5, 100)), "Placement retains a point between authored nodes")
	var result: Dictionary = StopBuilder.build(placement, -1, "New station", town.num, "", Enums.RoadStopDirection.BOTH_DIRECTIONS)
	check(result.has("stop"), "First stop creates a new interchange")
	if not result.has("stop"):
		return false
	var stop: RoadStationData = result.stop
	check(stop.station_name == "New station" and stop.connected_town == town and town.stations.has(stop), "New interchange owns shared name and town")
	check(services.road_stops.by_num[stop.num] == stop and services.interchanges.stops_by_num[stop.num] == stop, "Runtime road stop is registered in both lookups")
	var bus: BusStop3D = services.road_stops.containers_by_num[stop.num]
	check(bus.get_inventory() != null and bus.get_node("Model").get_child_count() == 2, "BOTH stop has its inventory and two shelters")
	check(bus.global_position.is_equal_approx(stop.position), "Road view is at the selected point")
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.STOP
	point.target_num = stop.num
	var anchor: RoadNode = point.resolve(services.roads.storage, services.road_stops.by_num, [])
	check(anchor is RoadRouteAnchor and anchor.position.is_equal_approx(stop.position), "Routing targets the actual stop instead of its nearest node")
	check((anchor as RoadRouteAnchor).arrival_direction == 0, "BOTH permits either approach")
	check(house.res_bld_obj.connected_interchange == stop.interchange and industry.station_connection != null, "Runtime placement refreshes residence and industry catchments")
	check(StopBuilder.nearby_interchanges(stop.position + Vector3(25, 0, 0)) == [stop.interchange], "Exactly 25 m joins the existing interchange")
	check(StopBuilder.nearby_interchanges(stop.position + Vector3(25.01, 0, 0)).is_empty(), "Beyond 25 m creates a new interchange")
	var too_far: Dictionary = StopBuilder.build(tool.placement_on(rail, Vector3(170, 5, 130)), stop.interchange_num, "", -1, "STATION_GOODS", Enums.RoadStopDirection.ROAD_NODES_INCREASE)
	check(too_far.has("error") and too_far.error.contains("within 25 m"), "The platform is 36 m away and can't join: %s" % too_far.get("error"))
	_give_stations_a_house()
	check(StopBuilder.nearby_interchanges(stop.position + Vector3(50, 0, 0)) == [stop.interchange], "With a station house 50 m will do")
	check(StopBuilder.nearby_interchanges(stop.position + Vector3(50.01, 0, 0)).is_empty(), "but no more")
	var rail_placement: Dictionary = tool.placement_on(rail, Vector3(170, 5, 130))
	var joined: Dictionary = StopBuilder.build(rail_placement, stop.interchange_num, "Ignored", -1, "STATION_GOODS", Enums.RoadStopDirection.ROAD_NODES_INCREASE)
	check(joined.has("stop"), "Rail stop can join a nearby road interchange")
	if not joined.has("stop"):
		return false
	var rail_stop: RailStationData = joined.stop
	check(rail_stop.interchange == stop.interchange and rail_stop.station_type == "STATION_GOODS", "Joined stop inherits identity and retains its own type")
	check(services.interchanges.interchanges.size() == 1 and stop.num != rail_stop.num, "Joining reuses the parent and allocates a unique stop ID across modes")
	check(rail_stop.platform_view.global_position.is_equal_approx(Vector3(170, 5, 130)), "Rail platform appears at the selected curve position")
	check(services.stations.get_station_3d_with_num(rail_stop.num).get_inventory() != null, "New rail stop has a working inventory")
	check(services.stations.get_station_3d_with_num(rail_stop.num).global_position.is_equal_approx(rail_stop.position), "Rail inventory access is located at the new stop")
	check(road.nodes.size() == 2 and rail.nodes.size() == 2, "Placement preserves authored geometry")
	check(rail_stop.anchor.position_on(rail).is_equal_approx(rail_stop.position), "The new rail stop is anchored where it was placed")
	check(services.interchanges.stop_definitions.is_empty(), "Gameplay does not rewrite the authored catalog")
	check(StopBuilder.nearby_interchanges(Vector3(160, 5, 115)).size() == 1, "Several physical stops yield one nearby station entry")
	# Both 95 m from the platform and far from the bus stop: only with the right building are they in reach.
	house.position = Vector3(265, 5, 130)
	industry.pos = Vector3(265, 5, 130)
	services.reconnect_catchments()
	check(house.res_bld_obj.connected_interchange == null and industry.station_connection == null, "95 m is too far for a bare platform")
	var waiting_room: StationFacility3D = _build_facility(StationBenefit.of(0.0, 0.0, 0.0, 10.0), stop.interchange)
	check(house.res_bld_obj.connected_interchange == stop.interchange and house.res_bld_obj.reachable_stops == [rail_stop], "A building for passengers connects the home at once")
	check(industry.station_connection == null, "but not the industry")
	StationFacilityBuilder.remove(waiting_room)
	check(house.res_bld_obj.connected_interchange == null, "Without the building the home is out of reach again")
	var shed: StationFacility3D = _build_facility(StationBenefit.of(0.0, 0.0, 0.0, 0.0, 10.0), stop.interchange)
	check(industry.station_connection != null and industry.station_connection.interchange == stop.interchange, "A building for goods connects the industry")
	check(house.res_bld_obj.connected_interchange == null, "but not the home")
	StationFacilityBuilder.remove(shed)
	check(industry.station_connection == null, "Without it the industry is out of reach again")
	GlobalState.industries.erase(industry)
	GlobalState.res_blds.erase(house.res_bld_obj)
	town.res_bld_containers.erase(house)
	house.free()
	return true

## Every station there is lets stops join from 50 m, as with a station house: road and rail are 30 m apart here.
func _give_stations_a_house() -> void:
	for station: InterchangeData in services.interchanges.interchanges:
		station.add_benefit(StationBenefit.of(0.0, 0.0, 0.0, 0.0, 0.0, 25.0))

func _build_facility(benefit: StationBenefit, station: InterchangeData) -> StationFacility3D:
	var type := StationFacilityType.new()
	type.benefit = benefit
	var building := StationFacility3D.new()
	var place := Transform3D(Basis.IDENTITY, Vector3(170, 5, 140))
	check(StationFacilityBuilder.build(type, building, place, station).is_empty(), "A building is put up")
	return building

func test_validation() -> bool:
	var placement: Dictionary = tool.placement_on(road, Vector3(400, 5, 100))
	var count: int = services.interchanges.interchanges.size()
	check(StopBuilder.build(placement, -1, " ", town.num, "", Enums.RoadStopDirection.ROAD_NODES_INCREASE).has("error"), "Blank name is rejected")
	check(StopBuilder.build(placement, -1, "Orphan", -1, "", Enums.RoadStopDirection.ROAD_NODES_INCREASE).has("error"), "Missing town is rejected")
	check(StopBuilder.build(placement, 0, "", -1, "", Enums.RoadStopDirection.ROAD_NODES_INCREASE).has("error"), "Distant interchange cannot be joined")
	check(services.interchanges.interchanges.size() == count, "Failed creation does not publish an empty parent")
	var duplicate: Dictionary = tool.placement_on(road, Vector3(150, 5, 100))
	check(not StopBuilder.placement_error(duplicate).is_empty(), "Duplicate placement is rejected")
	var stale: Dictionary = placement.duplicate()
	stale.offset = 10000.0
	check(not StopBuilder.placement_error(stale).is_empty(), "Outdated infrastructure anchors are rejected")
	return true

func test_dialogs() -> bool:
	var placement: Dictionary = tool.placement_on(road, Vector3(400, 5, 99), Vector3.LEFT)
	var before: int = services.interchanges.stops_by_num.size()
	var previous_blocked: bool = UiState.movement_blocked
	var dialog: ModalGameDialog = StationCreatorDialog.create(tool, placement)
	add_child(dialog)
	check(dialog.dialog_key == "CreateStationDialog" and dialog.get_node("%OkButton").text == "Place station · 5,000 DM", "No nearby stop opens the new-station menu")
	var sides: OptionButton = dialog.get_node("%RoadOptions/%RoadSide")
	check(sides.get_item_text(sides.selected) == "Right"
		and sides.get_selected_id() == Enums.RoadStopDirection.ROAD_NODES_DECREASE,
		"Looking back along the road makes the decreasing shelter the player's right")
	var preview := dialog.get_node("RoadPlacementPreview") as Node3D
	check(preview.get_node("ReverseShelter").visible and not preview.get_node("ForwardShelter").visible,
		"Only the selected shelter is previewed initially")
	sides.select(2)
	sides.item_selected.emit(sides.selected)
	check(preview.get_node("ReverseShelter").visible and preview.get_node("ForwardShelter").visible,
		"Both sides previews two shelters")
	await capture_preview(dialog, "create")
	check(UiState.movement_blocked, "Dialog suspends world input")
	dialog.close_all()
	await get_tree().process_frame
	check(not is_instance_valid(preview) and services.interchanges.stops_by_num.size() == before
		and UiState.movement_blocked == previous_blocked and UiState.current_diag == null,
		"Cancel removes the preview, makes no stop, and restores input")
	dialog = StationCreatorDialog.create(tool, tool.placement_on(road, placement.origin, Vector3.RIGHT))
	add_child(dialog)
	sides = dialog.get_node("%RoadOptions/%RoadSide")
	check(sides.get_item_text(sides.selected) == "Left"
		and sides.get_selected_id() == Enums.RoadStopDirection.ROAD_NODES_DECREASE,
		"Turning around changes the label while keeping the default shelter on the player's side of the road")
	var kinds: OptionButton = dialog.get_node("%RoadOptions/%StopType")
	var reach: Label = dialog.get_node("%RoadOptions/%StopReach")
	check(kinds.item_count == 3 and kinds.get_item_text(kinds.selected) == "Shelter · 5,000 DM"
		and reach.text == "Reaches homes and industries within 60 m", "The shelter is the usual choice, with its price and reach")
	var shelter_preview: Node = dialog.get_node("RoadPlacementPreview")
	kinds.select(0)
	kinds.item_selected.emit(0)
	var gravel_preview: Node3D = dialog.get_node("RoadPlacementPreview")
	check(gravel_preview != shelter_preview and gravel_preview.get_node_or_null("ReverseShelter/Stop") != null, "The H sign is previewed with its own model")
	check(gravel_preview.get_node("ReverseShelter").visible and not gravel_preview.get_node("ForwardShelter").visible, "on the same side as before")
	kinds.select(2)
	kinds.item_selected.emit(2)
	check(dialog.get_node("%OkButton").text == "Place station · 8,000 DM"
		and reach.text == "Reaches homes within 40 m, industries within 80 m", "Another kind shows its own price and reach")
	sides.select(1)
	sides.item_selected.emit(sides.selected)
	preview = dialog.get_node("RoadPlacementPreview")
	var forward: Node3D = preview.get_node("ForwardShelter")
	var expected_transform: Transform3D = forward.global_transform
	var geometry: MeshInstance3D = forward.find_children("*", "MeshInstance3D", true, false)[0]
	var material := geometry.material_override as StandardMaterial3D
	check(forward.visible and not preview.get_node("ReverseShelter").visible
		and material.albedo_color.is_equal_approx(Color("#39c962")),
		"Changing sides swaps the green shelter preview")
	var next_stop_num: int = services.interchanges.next_stop_num()
	dialog.get_node("%OkButton").pressed.emit()
	await get_tree().process_frame
	var plan: BuildPlan = UiState.build_plan
	check(plan is PlannedStop and not is_instance_valid(dialog) and is_instance_valid(forward)
		and forward.global_transform.is_equal_approx(expected_transform), "The first Enter places the stop: the dialog is gone, the preview stays")
	check(services.interchanges.stops_by_num.size() == before and UiState.ui_mode == Enums.UiMode.BUILD_STRUCTURE
		and not UiState.movement_blocked, "Nothing is built yet and the player can walk around")
	check(plan.caption() == "Cargo drop-off · 8,000 DM", "The plan names its kind and price: %s" % plan.caption())
	for body: CollisionObject3D in plan.find_children("*", "CollisionObject3D", true, false):
		check(body.collision_layer == 0, "The player walks through a planned stop")
	_press(&"ui_enter")
	await get_tree().process_frame
	check(not is_instance_valid(plan) and UiState.build_plan == null and UiState.ui_mode == Enums.UiMode.WALKING, "The second Enter ends building mode")
	check(services.interchanges.stops_by_num.size() == before + 1, "and builds the station")
	var created: RoadStationData = services.interchanges.stops_by_num.get(next_stop_num)
	check(created != null and created.direction == Enums.RoadStopDirection.ROAD_NODES_INCREASE, "The created stop keeps the direction for the selected side")
	check(created != null and created.station_type == "CARGO_DROP_OFF", "and the chosen kind")
	var view: BusStop3D = services.road_stops.containers_by_num.get(next_stop_num)
	var shelter: Node3D = view.get_node("Model/Shelter")
	check(shelter.global_transform.is_equal_approx(expected_transform), "The finished shelter matches the preview position and rotation")
	placement = tool.placement_on(road, Vector3(420, 5, 100))
	dialog = StationCreatorDialog.create(tool, placement)
	add_child(dialog)
	check(dialog.dialog_key == "AddStationStopDialog" and dialog.get_node("%OkButton").text == "Place stop · 5,000 DM", "Nearby stop opens the add-stop menu")
	check(not dialog.get_node("%NewStation/%StationName").is_visible_in_tree(), "Existing station dialog does not rename the interchange")
	await capture_preview(dialog, "add")
	dialog.get_node("%OkButton").pressed.emit()
	await get_tree().process_frame
	_press(&"ui_enter")
	await get_tree().process_frame
	check(services.interchanges.stops_by_num.size() == before + 2 and services.interchanges.interchanges.size() == 2, "Add-stop dialog reuses the existing parent")
	check(BuildTools.available(EnumBuildTool.CREATE_STOP), "Loaded session offers Create stop in the Build picker")
	return true

## Sends a key to the plan, as the viewport does.
func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_send(event)


func _send(event: InputEvent) -> void:
	var in_menu: bool = UiState.in_main_menu
	UiState.in_main_menu = false
	UiState.build_plan._input(event)
	UiState.in_main_menu = in_menu


## Discarding, replacing and failing plans, and what the HUD shows.
func test_planned_stop() -> bool:
	var before: int = services.interchanges.stops_by_num.size()
	var overlay: Node = load("res://scenes/ui/ingame/ingame_overlay.tscn").instantiate()
	var icon: BuildingModeIcon = overlay.get_node("BuildingModeIcon")
	overlay.remove_child(icon)
	overlay.free()
	add_child(icon)

	# A house 30 m from the first plan.
	var house := Residence3D.new()
	house.res_bld_obj = ResidenceBuildingData.new(town.num, null)
	var wall := MeshInstance3D.new()
	wall.mesh = BoxMesh.new()
	house.add_child(wall)
	services.add_child(house)
	house.global_position = Vector3(460, 5, 130)
	town.res_bld_containers.append(house)

	var first: PlannedStop = _plan_at(Vector3(460, 5, 100))
	check(icon.visible and icon.get_node("BuildDetails/TrackCost").text.begins_with("Shelter · 5,000 DM\nReaches 1 home, 0 industries") and icon.get_node("BuildDetails/BuildHint").text.begins_with("Enter to build"),
		"The building mode icon names the stop, its price, what it reaches and the keys: %s" % icon.get_node("BuildDetails/TrackCost").text)
	check(wall.material_overlay != null, "The house in reach is tinted while the stop is placed")
	# R and the wheel go through the sides, there and back.
	first.direction = Enums.RoadStopDirection.ROAD_NODES_INCREASE
	_press(&"turn_building")
	check(first.direction == Enums.RoadStopDirection.ROAD_NODES_DECREASE and first.find_child("ReverseShelter", true, false).visible
		and not first.find_child("ForwardShelter", true, false).visible, "R moves the stop to the other side of the road")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	_send(wheel)
	check(first.direction == Enums.RoadStopDirection.BOTH_DIRECTIONS and first.find_child("ReverseShelter", true, false).visible
		and first.find_child("ForwardShelter", true, false).visible, "The wheel goes on to both sides")
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	_send(wheel)
	check(first.direction == Enums.RoadStopDirection.ROAD_NODES_DECREASE, "and back")

	var second: PlannedStop = _plan_at(Vector3(470, 5, 100))
	await get_tree().process_frame
	check(not is_instance_valid(first) and UiState.build_plan == second and icon.visible, "A new plan replaces the old one")
	check(wall.material_overlay != null, "The new plan tints it too")
	_press(&"ui_cancel")
	check(wall.material_overlay == null, "Without a plan the house has its own look again")
	town.res_bld_containers.erase(house)
	GlobalState.res_blds.erase(house.res_bld_obj)
	house.free()
	await get_tree().process_frame
	check(not is_instance_valid(second) and not icon.visible and UiState.ui_mode == Enums.UiMode.WALKING
		and services.interchanges.stops_by_num.size() == before, "Esc discards the plan and builds nothing")

	# Something took the place since it was planned.
	var blocked: PlannedStop = _plan_at(Vector3(460, 5, 100))
	blocked.placement.offset = 10000.0
	var reasons: Array[String] = []
	blocked.rejected.connect(func(reason: String) -> void: reasons.append(reason))
	_press(&"ui_enter")
	check(reasons.size() == 1 and UiState.build_plan == blocked and services.interchanges.stops_by_num.size() == before,
		"A plan that can't be built says why and stays: %s" % [reasons])

	# Track building takes over.
	UiState.ui_mode = Enums.UiMode.BUILD_INFR
	SignalBus.ui_mode_switched.emit(Enums.UiMode.BUILD_INFR)
	await get_tree().process_frame
	check(not is_instance_valid(blocked) and UiState.build_plan == null and UiState.ui_mode == Enums.UiMode.BUILD_INFR, "Track building replaces the plan")
	check(icon.visible and icon.get_node("BuildDetails/TrackCost").text.ends_with("per track segment")
		and icon.get_node("BuildDetails/BuildHint").text.begins_with("Click terrain"), "and the icon shows its own texts again")
	UiState.ui_mode = Enums.UiMode.WALKING
	SignalBus.ui_mode_switched.emit(Enums.UiMode.WALKING)
	icon.free()
	return true


func _plan_at(position: Vector3) -> PlannedStop:
	var plan := PlannedStop.new()
	plan.placement = tool.placement_on(road, position)
	plan.station_name = "Planned station"
	plan.town_num = town.num
	plan.station_type = "SHELTER"
	plan.take_preview(tool.make_road_preview(plan.placement))
	tool.place(plan)
	return plan


func test_rail_confirmation() -> bool:
	var placement: Dictionary = tool.placement_on(rail, Vector3(270, 5, 130))
	var before: int = services.interchanges.stops_by_num.size()
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	player.walking_body.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	add_child(player)
	player.walking_body.global_position = Vector3(270, 5.5, 130)
	var handler := ActionHandler.new()
	add_child(handler)
	var cash: int = player.company.cash
	check(BuildTools.title(EnumBuildTool.CREATE_STOP) == "Build platform", "The Build picker says Build platform on the track")
	var opened: bool = BuildTools.start(EnumBuildTool.CREATE_STOP)
	var aim := UiState.build_plan as StopAim
	check(aim != null and aim.placement.get("domain") == EnumInfrDomain.RAIL and aim.find_child("PlatformModel", true, false) != null,
		"Create stop shows a platform where the player stands")
	_press(&"ui_enter")
	var dialog := UiState.current_diag as StationCreatorDialog
	check(opened and dialog != null, "Enter opens the rail confirmation")
	if dialog == null:
		_free_placement_player(player, handler)
		return false
	var preview := dialog.get_node("RailPlacementPreview") as Node3D
	var visual := preview.get_node("PlatformModel") as BuildingMesh3D
	var model := visual.get_child(0) as MeshInstance3D
	var tint := model.material_override as StandardMaterial3D
	var transform: Transform3D = preview.global_transform
	check(visual.transform.is_equal_approx(Transform3D.IDENTITY), "Passenger mesh scene starts at identity")
	check(tint.albedo_color.is_equal_approx(Color("#39c962")) and transform.origin.is_equal_approx(placement.position),
		"Rail confirmation shows the green platform at the track position")
	var build: Button = dialog.get_node("%OkButton")
	var cancel: Button = dialog.get_node("%CancelButton")
	check(build.visible and build.text.begins_with("Place platform") and cancel.text == "Cancel", "Rail construction offers Place platform and Cancel")
	cancel.pressed.emit()
	await get_tree().process_frame
	check(not is_instance_valid(preview) and services.interchanges.stops_by_num.size() == before
		and player.company.cash == cash, "Cancel clears the preview without placing or charging for the stop")
	check(UiState.build_plan == aim, "and goes back to aiming")
	_press(&"ui_enter")
	dialog = UiState.current_diag as StationCreatorDialog
	if dialog == null:
		_free_placement_player(player, handler)
		return false
	preview = dialog.get_node("RailPlacementPreview")
	var side := dialog.find_child("PlatformSide", true, false) as OptionButton
	side.select(side.get_item_index(RailStationData.PlatformSide.LEFT))
	side.item_selected.emit(side.selected)
	check(preview.global_position.is_equal_approx(transform.origin) and preview.global_basis.z.dot(transform.basis.z) < -0.99,
		"Left flips the platform without moving the stop")
	transform = preview.global_transform
	var types := dialog.find_child("PlatformType", true, false) as OptionButton
	types.select(1)
	types.item_selected.emit(types.selected)
	visual = preview.get_node("PlatformModel")
	model = visual.get_child(0)
	var cargo: StationBuildingCatalog = StationBuildingCatalog.rail_platform("STATION_GOODS")
	check(visual.scene_file_path == cargo.preview_scene.resource_path
		and visual.transform.is_equal_approx(Transform3D.IDENTITY)
		and preview.global_transform.is_equal_approx(transform)
		and (model.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Color("#39c962")),
		"Cargo swaps to its green BuildingMesh3D preview without resetting the selected side")
	var preview_mesh_transform: Transform3D = model.global_transform
	var next_stop: int = services.interchanges.next_stop_num()
	dialog.get_node("%OkButton").pressed.emit()
	await get_tree().process_frame
	check(player.company.cash == cash and UiState.build_plan != null, "A placed platform costs nothing yet")
	_press(&"turn_building")
	check(preview.global_position.is_equal_approx(transform.origin) and preview.global_basis.z.dot(transform.basis.z) < -0.99,
		"R gives the platform half a turn, to the other side of the track")
	_press(&"turn_building")
	_press(&"ui_enter")
	await get_tree().process_frame
	var stop := services.interchanges.stops_by_num.get(next_stop) as RailStationData
	check(stop != null and not is_instance_valid(dialog) and player.company.cash == cash - CompanyData.STOP_COST,
		"Enter builds the rail stop, charges once and closes the preview")
	if stop == null:
		_free_placement_player(player, handler)
		return false
	var link: RailStop3D = stop.platform_view
	var building := link.get_node("StationBuilding3D") as RailPlatform3D
	var built_model := building.platform_mesh.get_child(0) as MeshInstance3D
	check(stop.station_type == "STATION_GOODS" and building.scene_file_path == cargo.building_scene.resource_path
		and building.platform_mesh.scene_file_path == cargo.preview_scene.resource_path
		and built_model.global_transform.is_equal_approx(preview_mesh_transform),
		"The Cargo choice places the matching RailPlatform3D and mesh at the preview transform")
	await get_tree().physics_frame
	var body := building.get_node("StationBody") as ClickableCollider
	for sample: Vector3 in [Vector3(0, 1.1, -5.4), Vector3(13, 0.54, -5.4)]:
		var surface: Vector3 = building.to_global(sample)
		var query := PhysicsRayQueryParameters3D.create(surface + Vector3.UP * 2.0, surface - Vector3.UP * 2.0, 1)
		var hit: Dictionary = building.get_world_3d().direct_space_state.intersect_ray(query)
		check(hit.get("collider") == body and absf(hit.position.y - surface.y) < 0.08,
			"Cargo collision follows the visible deck and sloped ramp")
	var clicked := body.click_owner() as RailStop3D
	check(clicked != null and clicked.stop == stop, "The cargo platform collider opens its station information")
	var duplicate: Dictionary = tool.placement_on(rail, Vector3(290, 5, 130))
	var rejected: Dictionary = StopBuilder.build(duplicate, stop.interchange_num, "", -1, "STATION_PASS", Enums.RoadStopDirection.ROAD_NODES_INCREASE)
	check(rejected.has("error") and rejected.error.contains("already has a platform")
		and player.company.cash == cash - CompanyData.STOP_COST,
		"The same interchange cannot buy another platform on this track")

	player.walking_body.global_position = Vector3(485, 5.5, 130)
	BuildTools.start(EnumBuildTool.CREATE_STOP)
	_press(&"ui_enter")
	dialog = UiState.current_diag as StationCreatorDialog
	if dialog == null:
		_free_placement_player(player, handler)
		return false
	preview = dialog.get_node("RailPlacementPreview")
	var hide_option := dialog.find_child("HidePlatform", true, false) as CheckBox
	hide_option.button_pressed = true
	check(not preview.get_node("PlatformModel").visible and preview.get_node("StopMarker").visible,
		"Hiding the platform shows the stopping point in the preview")
	next_stop = services.interchanges.next_stop_num()
	dialog.get_node("%OkButton").pressed.emit()
	await get_tree().process_frame
	_press(&"ui_enter")
	await get_tree().process_frame
	_free_placement_player(player, handler)
	var hidden := services.interchanges.stops_by_num.get(next_stop) as RailStationData
	if hidden == null:
		return false
	var hidden_link: RailStop3D = hidden.platform_view
	var hidden_shape := hidden_link.get_node("StationBuilding3D/StationBody/StationShape3D") as CollisionShape3D
	check(hidden.interchange != stop.interchange and hidden.hide_building and hidden_shape.disabled
		and not hidden_link.get_node("StationBuilding3D").visible and hidden_link.get_node("StationSign3D").visible,
		"A different interchange may build a hidden stop on the same track with its sign and without collision")
	return true

func _free_placement_player(player: PlayerAvatar, handler: ActionHandler) -> void:
	GlobalState.player = null
	GlobalState.active_cam = null
	player.free()
	handler.free()


func test_multiple_stations() -> bool:
	var placement: Dictionary = tool.placement_on(road, Vector3(250, 5, 100))
	var created: Dictionary = StopBuilder.build(placement, -1, "Another station", town.num, "", Enums.RoadStopDirection.ROAD_NODES_DECREASE)
	check(created.has("stop"), "A separate station can be created beyond every existing station's radius")
	if not created.has("stop"):
		return false
	_give_stations_a_house()
	placement = tool.placement_on(road, Vector3(210, 5, 100))
	var nearby: Array[InterchangeData] = StopBuilder.nearby_interchanges(placement.origin)
	check(nearby.size() == 2 and nearby[0] == created.stop.interchange, "Nearby stations are deduplicated and ordered by closest stop")
	var dialog: ModalGameDialog = StationCreatorDialog.create(tool, placement)
	add_child(dialog)
	var selector: OptionButton = dialog.find_child("ExistingStation", true, false)
	check(selector != null and selector.item_count == 2 and selector.selected == 0, "Ambiguous placement offers both stations, with nearest selected")
	dialog.close_all()
	await get_tree().process_frame
	return true

func test_action_dispatch() -> bool:
	var player_scene: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	var body: BasicFpsPlayer = player_scene.walking_body
	body.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	add_child(player_scene)
	body.global_position = Vector3(300, 5.5, 100)
	var player: PlayerAvatar = GlobalState.player
	var handler := ActionHandler.new()
	add_child(handler)
	var before: int = services.interchanges.stops_by_num.size()
	player.walking_camera.look_at(player.walking_camera.global_position + Vector3.LEFT)
	check(BuildTools.start(EnumBuildTool.CREATE_STOP), "Create stop starts on a real player's road")
	var aim := UiState.build_plan as StopAim
	check(aim != null and UiState.current_diag == null and aim.visible and aim.placement.get("infrastructure_num") == road.num, "A stop shows at once, without a dialog")
	check(aim.caption() == "Stop on a road" and aim.details().begins_with("Reaches"), "It says where it is and what it reaches: %s" % aim.details())
	var place: Vector3 = aim.placement.position
	# Looking at the road further on moves it there, wherever the player stands.
	player.walking_camera.look_at(Vector3(318, 5, 101))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var looked_at: Dictionary = tool.aimed_placement()
	check(aim.placement.position.is_equal_approx(looked_at.position) and not aim.placement.position.is_equal_approx(place),
		"The stop follows the view: %s" % looked_at.position)
	aim.follow({})
	check(not aim.find_child("RoadPlacementPreview", true, false).visible and aim.caption() == "Look at a road or track", "Without a road in sight there is no stop")
	_press(&"ui_enter")
	check(UiState.current_diag == null and UiState.build_plan == aim, "and Enter places nothing")
	player.walking_camera.look_at(player.walking_camera.global_position + Vector3.LEFT)
	aim.follow(tool.aimed_placement())
	_press(&"ui_enter")
	check(UiState.current_diag != null and body.process_mode == Node.PROCESS_MODE_DISABLED, "Creator dialog suspends the walking player")
	var road_side: OptionButton = UiState.current_diag.get_node("%RoadOptions/%RoadSide")
	check(road_side.get_item_id(1) == Enums.RoadStopDirection.ROAD_NODES_DECREASE,
		"The real action maps Right from the walking camera's view")
	check(not BuildTools.start(EnumBuildTool.CREATE_STOP), "Starting again cannot open a duplicate dialog")
	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	UiState.current_diag._input(escape)
	await get_tree().process_frame
	check(body.process_mode == Node.PROCESS_MODE_WHEN_PAUSED and services.interchanges.stops_by_num.size() == before, "Escape restores the exact player process mode without creating a stop")
	_press(&"ui_cancel")
	check(UiState.build_plan == null, "A second Escape ends building")
	var placement: Dictionary = tool.placement_on(road, Vector3(300, 5, 100))
	player.company.cash = 4_999
	var rejected: Dictionary = StopBuilder.build(placement, 0, "", -1, "", Enums.RoadStopDirection.BOTH_DIRECTIONS)
	check(rejected.has("error") and rejected.error.contains("Insufficient funds")
		and services.interchanges.stops_by_num.size() == before and player.company.cash == 4_999,
		"An unaffordable stop leaves cash and infrastructure unchanged")
	player.company.cash = 5_000
	var nearby: Array[InterchangeData] = StopBuilder.nearby_interchanges(placement.origin)
	var created: Dictionary = StopBuilder.build(placement, nearby[0].num, "", -1, "", Enums.RoadStopDirection.BOTH_DIRECTIONS)
	check(created.has("stop") and player.company.cash == 0, "A successful stop charges the company once")
	# The kinds of road stops have their own prices. 30 m further on, so the stop joins the same station.
	placement = tool.placement_on(road, Vector3(330, 5, 100))
	var station_num: int = nearby[0].num
	player.company.cash = 7_999
	check(StopBuilder.build(placement, station_num, "", -1, "CARGO_DROP_OFF", Enums.RoadStopDirection.BOTH_DIRECTIONS).has("error")
		and player.company.cash == 7_999, "A cargo drop-off costs more than a shelter")
	check(StopBuilder.build(placement, station_num, "", -1, "STATION_GOODS", Enums.RoadStopDirection.BOTH_DIRECTIONS).has("error"),
		"A platform type is no kind of road stop")
	player.company.cash = 2_000
	created = StopBuilder.build(placement, station_num, "", -1, "H_SIGN", Enums.RoadStopDirection.BOTH_DIRECTIONS)
	check(created.has("stop") and player.company.cash == 0 and created.stop.stop_type().key == "H_SIGN", "A stop with only a sign costs 2,000 and remembers its kind")
	var vehicle := RoadVehicle3D.of("trabant_601_green")
	vehicle.freeze = true
	add_child(vehicle)
	vehicle.owned_by = player.company.as_owner
	check(player.control.enter_road_vehicle(vehicle), "Fixture boards the road vehicle")
	check(not BuildTools.available(EnumBuildTool.CREATE_STOP), "Create stop is hidden inside a road vehicle")
	check(not BuildTools.start(EnumBuildTool.CREATE_STOP), "Starting the tool rechecks vehicle occupancy")
	player.control.exit_vehicle()
	vehicle.free()
	GlobalState.player = null
	GlobalState.active_cam = null
	player_scene.free()
	handler.free()
	return true

func capture_preview(dialog: Control, kind: String) -> void:
	for frame: int in 3:
		await get_tree().process_frame
	var panel: Control = dialog.get_node("Panel")
	check(get_viewport().get_visible_rect().encloses(panel.get_global_rect()), "Dialog fits the viewport: " + kind)
	if "--station-preview" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/station-creator-%s.png" % kind)
