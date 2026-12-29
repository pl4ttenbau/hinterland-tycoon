## Buildings the player adds to a station (StationFacilityCatalog, FacilityPlacement, StationFacilityBuilder).
## godot --headless --path . --script res://tests/station_facility_test.gd -- --no-mcp
extends Node

const HOUSE: String = "altefaehr_station_house"
## Two stations on the ramp, both stops at z = 300.
const FIRST_X: float = 300.0
const SECOND_X: float = 370.0

var failures: int = 0
var checks: int = 0
var world: WorldMapScene
var interchanges: InterchangesLoader

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	check(GameTypes.ensure_initialized() == OK, "Types initialize")
	var previous_world: WorldMapScene = GlobalState.world_container
	var previous_interchanges: InterchangesLoader = Managers.interchanges
	var previous_construction: ConstructionManager = Managers.construction
	var previous_menu: bool = UiState.in_main_menu
	UiState.in_main_menu = false
	Managers.construction = ConstructionManager.new()
	add_child(Managers.construction)
	for method: String in ["test_catalog", "test_nearest_station", "test_room_of_stops", "test_placing", "test_no_money", "test_station_dialog"]:
		_create_world()
		check(await call(method) == true, method + " completes without a runtime error")
		interchanges.free()
		world.free()
	Managers.construction.free()
	Managers.construction = previous_construction
	Managers.interchanges = previous_interchanges
	GlobalState.world_container = previous_world
	UiState.in_main_menu = previous_menu
	print("Station facility tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## A ramp that rises 1 m per 10 m along X, with two stations of one stop each.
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

	interchanges = InterchangesLoader.new()
	add_child(interchanges)
	Managers.interchanges = interchanges
	check(interchanges.load_definitions([{"num": 0, "name": "First", "townNum": 0, "stops": []},
		{"num": 1, "name": "Second", "townNum": 0, "stops": []}]) == OK, "The stations load")
	for num: int in 2:
		var stop := RoadStationData.new(num, "Stop", 0)
		stop.position = _on_ramp([FIRST_X, SECOND_X][num])
		check(interchanges.register_stop(stop, num) == OK, "The stop belongs to its station")

func _on_ramp(x: float) -> Vector3:
	return Vector3(x, x / 10.0, 300.0)

func _house() -> StationFacility3D:
	return (load(StationFacilityCatalog.find(HOUSE).scene_path) as PackedScene).instantiate()

func test_catalog() -> bool:
	var facilities: Array[StationFacilityType] = StationFacilityCatalog.load_all()
	check(not facilities.is_empty() and facilities.any(func(facility: StationFacilityType) -> bool: return facility.key == HOUSE), "The station house is in the catalog")
	for facility: StationFacilityType in facilities:
		var building: Node = (load(facility.scene_path) as PackedScene).instantiate()
		var component: Constructable = Constructable.find_on(building)
		check(building is StationFacility3D, "%s: the scene's root is a StationFacility3D" % facility.key)
		check(component != null and component.placement_collision_shape != null, "%s has a placement shape" % facility.key)
		check(ResourceLoader.exists(facility.preview_scene_path), "%s has a preview model" % facility.key)
		check(not facility.describe().is_empty(), "%s does something for its station" % facility.key)
		building.free()
	var house: StationFacilityType = StationFacilityCatalog.find(HOUSE)
	check(house.construction_cost == 15000 and house.benefit.patience_seconds == 360.0 and house.benefit.passenger_room == 60.0, "Its numbers are read")
	check(house.describe() == "Passengers wait 6 min longer\nRoom for 60 more passengers\nPlatforms reach homes 10 m further away\nNew stops can join from 25 m further away", "and told to the player: %s" % house.describe())
	var hut: StationFacilityType = StationFacilityCatalog.find("wellblechbude")
	check(hut != null and hut.construction_cost == 5000 and hut.describe() == "Passengers wait 3 min longer\nRoom for 15 more passengers\nPlatforms reach homes 5 m further away\nNew stops can join from 15 m further away", "The waiting hut is the cheap one")
	var shed: StationFacilityType = StationFacilityCatalog.find("gartz_goods_shed")
	check(shed != null and shed.construction_cost == 12000 and shed.describe() == "Room for 60 more units of cargo\nPlatforms reach industries 10 m further away", "The goods shed is for cargo only")
	return true

func test_nearest_station() -> bool:
	var building: StationFacility3D = _house()
	for example: Array in [[320.0, 0], [350.0, 1], [500.0, -1]]:
		var site: BuildingSite = BuildingSite.of(world, building, Transform3D(Basis.IDENTITY, _on_ramp(example[0])))
		check(site.problem.is_empty(), "The site is usable: %s" % site.problem)
		var station: InterchangeData = StationFacilityBuilder.station_near(site)
		check((station.num if station != null else -1) == example[1], "At x = %d it belongs to station %d" % [example[0], example[1]])
		check(StationFacilityBuilder.near_station(site).is_empty() == (station != null), "Without a station near, the site is refused")
	building.free()
	return true

## A bus stop has less room for people than a platform; cargo has the same everywhere.
func test_room_of_stops() -> bool:
	var station: InterchangeData = interchanges.by_num[0]
	check(station.inventory.capacity(true) == 30.0 and station.inventory.capacity(false) == 60.0, "A bus stop: 30 people, 60 units of cargo")
	var platform := RailStationData.new(9)
	check(interchanges.register_stop(platform, 0) == OK, "A platform joins the station")
	check(station.inventory.capacity(true) == 60.0, "With a platform: 60 people")
	interchanges.unregister_stop(platform)
	check(station.inventory.capacity(true) == 30.0, "Without it 30 again")
	return true

func test_placing() -> bool:
	var type: StationFacilityType = StationFacilityCatalog.find(HOUSE)
	var choice: BuildChoice = BuildChoice.of_building(type, load(type.scene_path), load(type.preview_scene_path), Transform3D.IDENTITY)
	check(FacilityPlacement.start(world, choice), "Placing starts")
	var preview := UiState.current_diag as BuildPreview
	check(preview != null, "with a preview")
	if preview == null:
		return true
	# Without a camera the preview cannot follow a mouse, so it is put in place by hand, within one frame.
	preview._anchor.show()
	preview._anchor.global_position = _on_ramp(500.0)
	check(not preview._check_site() and preview._problem.text.contains("no stop"), "Far from any stop it is red: %s" % preview._problem.text)
	preview._anchor.global_position = _on_ramp(320.0)
	preview._turn_by(90.0)
	check(preview._problem.text.is_empty(), "Near a stop it is green: %s" % preview._problem.text)
	check(preview._site_detail.text.contains("First"), "and names the station: %s" % preview._site_detail.text)
	var enter := InputEventAction.new()
	enter.action = "ui_enter"
	enter.pressed = true
	preview._input(enter)
	for frame: int in 4:
		await get_tree().process_frame
	check(UiState.current_diag == null, "The preview is gone")

	var station: InterchangeData = interchanges.by_num[0]
	var built: Array[Node] = interchanges.get_children().filter(func(child: Node) -> bool: return child is StationFacility3D)
	check(built.size() == 1, "One building stands: %d" % built.size())
	if built.is_empty():
		return true
	var house: StationFacility3D = built[0]
	check(house.global_position.is_equal_approx(_on_ramp(320.0)) and absf(house.global_rotation_degrees.y - 90.0) < 0.01, "where and how it was placed")
	check(station.inventory.capacity(true) == 90.0 and station.inventory.capacity(false) == 60.0, "The bus stop has room for 60 more people")
	check(station.patience_seconds() == GameConstants.PASSENGER_PATIENCE_SECONDS + 360.0, "and they wait 6 minutes longer")
	check(interchanges.by_num[1].inventory.capacity(true) == 30.0, "The other station gains nothing")

	await get_tree().physics_frame
	await get_tree().physics_frame
	var second: StationFacility3D = _house()
	check(Managers.construction.site_error(world, second, house.global_transform).contains("overlap"), "Nothing else fits into the same place")
	second.free()
	house.free()
	check(station.inventory.capacity(true) == 30.0 and station.patience_seconds() == GameConstants.PASSENGER_PATIENCE_SECONDS, "Without the house everything is as before")
	return true

## The Stops tab lists the station's buildings, and "Remove" tears one down on the second press.
func test_station_dialog() -> bool:
	var type: StationFacilityType = StationFacilityCatalog.find(HOUSE)
	check(type.summary() == "+6 min patience · +60 people · +10 m to homes · +25 m to join", "One row says what it adds: %s" % type.summary())
	var station: InterchangeData = interchanges.by_num[0]
	var houses: Array[StationFacility3D] = [_house(), _house()]
	for index: int in houses.size():
		var place := Transform3D(Basis.IDENTITY, _on_ramp(320.0 + 40.0 * index))
		check(StationFacilityBuilder.build(type, houses[index], place, station).is_empty(), "The house is built")
	check(StationFacilityBuilder.facilities_of(station) == houses, "The station knows its two houses")
	check(StationFacilityBuilder.facilities_of(interchanges.by_num[1]).is_empty(), "The other station has none")

	var dialog := StationInfoDialog.create(station.stops[0])
	get_tree().root.add_child(dialog)
	await get_tree().process_frame
	var list: StationFacilityList = dialog.get_node("%Facilities")
	var totals: Label = list.get_node("%Totals")
	var rows: Node = list.get_node("%Rows")
	var status: Label = dialog.get_node("%Status")
	check((dialog.get_node("%StationTabs") as TabContainer).get_tab_title(0) == "Stops", "The tab is still called Stops")
	check(totals.text == "People wait 24 min on average · Room for 150 people and 60 cargo", "Both houses count: %s" % totals.text)
	check(rows.get_child_count() == 2, "One row per house")
	if rows.get_child_count() != 2:
		dialog.free()
		return true
	var caption: Label = rows.get_child(0).get_node("%Caption")
	check(caption.text == "Station house · +6 min patience · +60 people · +10 m to homes · +25 m to join", "The row: %s" % caption.text)

	var remove: Button = rows.get_child(0).get_node("%Remove")
	remove.pressed.emit()
	check(remove.text == "Confirm removal" and status.visible and status.text.contains("Station house"), "The first press asks again: %s" % status.text)
	check(StationFacilityBuilder.facilities_of(station).size() == 2, "and removes nothing")
	(dialog.get_node("%RemoveStop") as Button).pressed.emit()
	check(remove.text == "Remove" and dialog._confirming, "Asking about the stop drops the question about the house")
	remove.pressed.emit()
	check(not dialog._confirming and remove.text == "Confirm removal", "and the other way round")
	remove.pressed.emit()
	check(StationFacilityBuilder.facilities_of(station) == [houses[1]], "The second press removes this house only")
	check(rows.get_child_count() == 1 and not status.visible, "Its row and the question are gone")
	check(totals.text == "People wait 18 min on average · Room for 90 people and 60 cargo", "The station offers less: %s" % totals.text)
	check((dialog.get_node("%Inventory/%Capacity") as Label).text.contains("/ 90"), "also in the Inventory tab")
	dialog.free()
	return true

func test_no_money() -> bool:
	var previous_player: PlayerAvatar = GlobalState.player
	# Outside the tree: only its company is needed.
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	GlobalState.player = player
	var company: CompanyData = CompanyData.current()
	var type: StationFacilityType = StationFacilityCatalog.find(HOUSE)
	var station: InterchangeData = interchanges.by_num[0]
	var place := Transform3D(Basis.IDENTITY, _on_ramp(320.0))
	var house: StationFacility3D = _house()
	company.cash = type.construction_cost - 1
	check(StationFacilityBuilder.build(type, house, place, station).contains("Insufficient funds"), "It has to be paid for")
	check(not house.is_inside_tree() and station.benefits.is_empty() and company.cash == type.construction_cost - 1, "Otherwise nothing happens")
	company.cash = type.construction_cost + 500
	check(StationFacilityBuilder.build(type, house, place, station).is_empty() and house.is_inside_tree(), "With enough money it is built")
	check(company.cash == 500.0, "and charged: %f left" % company.cash)
	house.free()
	GlobalState.player = previous_player
	player.free()
	return true
