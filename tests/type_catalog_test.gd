extends Node

const AUTHORED_TOWNS_PATH := "res://world/harzmountains/mapscenes/towns_harzmountains.tscn"

var failures: int = 0
var categories: Array[StringName] = []
var failed_loader_completions: int = 0
var completion_count: int = 0
var session_ready_count: int = 0
var completion_had_all_types: bool = false
var residence_loader_completions: int = 0

func _ready() -> void:
	self._run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		self.failures += 1
		push_error(message)

func _on_catalog_loaded(category: StringName) -> void:
	self.categories.append(category)
	self.check(GameTypes.is_initializing, "Category events occur during initialization")
	self.check(GameTypes.ensure_initialized() == ERR_BUSY, "Reentrant initialization cannot start a second load")

func _on_initialized() -> void:
	self.completion_count += 1
	self.completion_had_all_types = GameTypes.is_initialized and not GameTypes.is_initializing \
		and not GameTypes.resource_types.is_empty() and not GameTypes.infr_types.is_empty() \
		and not GameTypes.industry_buildings.is_empty() and not GameTypes.industry_types.is_empty() \
		and not GameTypes.res_bld_type_store.get_all().is_empty() \
		and not GameTypes.vehicle_types_dict.is_empty()

func _on_session_ready() -> void:
	self.session_ready_count += 1
	self.check(self.completion_had_all_types and Managers.are_world_services_initialized(), "Session readiness follows catalog and services completion")

func _run() -> void:
	self.check(self.test_catalog_lifecycle(), "Catalog lifecycle test finished")
	self.check(self.test_depot_gauges(), "Depot gauge filtering test finished")
	self.check(self.test_mandatory_tenders(), "Mandatory tender test finished")
	self.check(self.test_invalid_catalogs(), "Invalid catalog test finished")
	self.check(self.test_road_catalogs(), "Road catalog test finished")
	self.check(self.test_failure_reason(), "Failure reason test finished")
	self.check(self.test_industry_catalogs(), "Industry catalogs test finished")
	self.check(self.test_goods_catalog(), "Goods catalog test finished")
	test_town_wealth_is_local_to_map()
	self.check(self.test_residence_catalogs(), "Residence catalog test finished")
	self.check(self.test_map_locations(), "Map location test finished")
	print("Type catalog tests: %d failures" % self.failures)
	get_tree().quit(1 if self.failures > 0 else 0)

func test_mandatory_tenders() -> bool:
	var catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(RailVehicleTypesLoader.CATALOG_PATH))
	var engine_data: Dictionary = catalog.filter(func(row: Dictionary) -> bool: return row.key == "mpsb_12")[0].duplicate(true)
	var tender_data: Dictionary = catalog.filter(func(row: Dictionary) -> bool: return row.key == "mpsb_wismar_wagon")[0].duplicate(true)
	engine_data.key = "test_tender_engine"
	engine_data.mandatory_tender_key = "test_tender"
	tender_data.key = "test_tender"
	tender_data.is_tender = true
	var engine := VehicleMapper.rail_type_dict_to_class(engine_data)
	var tender := VehicleMapper.rail_type_dict_to_class(tender_data)
	if engine == null or tender == null:
		return false
	GameTypes.vehicle_types_dict[engine.key] = engine
	GameTypes.vehicle_types_dict[tender.key] = tender
	check(engine.mandatory_tender_key == tender.key and tender.is_tender, "JSON tender fields reach rail vehicle data")
	var picker := VehicleListUi.new()
	picker.all_vehicle_types = [engine, tender]
	picker.filter()
	check(picker.filtered == [engine], "Tender is hidden even when wagons are listed")
	picker.free()
	var order := TrainVehicleListDto.new()
	order.append(TrainVehicleDto.of(0, engine.key))
	check(order.purchase_rows().size() == 2 and order.purchase_rows()[1].veh_type_key == tender.key, "Purchase expands the engine into its required pair")
	check(order.purchase_price() == int(engine.get_purchase_price()) + int(tender.get_purchase_price()) \
		and order.purchase_price() == engine.purchase_bundle_price(), "Displayed bundle and actual purchase both include the tender price")
	var forbidden := TrainVehicleListDto.new()
	forbidden.append(TrainVehicleDto.of(0, tender.key))
	check(forbidden.purchase_price() == -1 and Train3D.of(tender.key, null) == null, "Tender cannot be purchased or spawned alone")
	check(TrainCoupling.required_tender_joint(engine, tender) and TrainCoupling.required_tender_joint(tender, engine), "Mandatory joint is protected in either consist order")
	var previous_rails: RailsLoader = Managers.rails
	Managers.rails = RailsLoader.new()
	var track := RailTrackData.new()
	track.num = 142
	track.infr_type_key = engine.usable_infr.subtype
	track.add_node(RailNodeData.of(0, Vector3.ZERO, track), false)
	track.add_node(RailNodeData.of(1, Vector3(0, 0, -100), track), false)
	track.build_curve()
	Managers.rails.track_storage.add(track)
	var train := Train3D.of(engine.key, VehicleStartPos.of(142, 0, Enums.PathDirection.TRACK_NODES_INCREASE))
	check(train.vehicles.size() == 2 and train.vehicles[1].vehicle_obj.veh_type == tender, "Factory automatically spawns the tender immediately behind its engine")
	train.spawn_wagon(VehicleData.of(tender.key))
	check(train.vehicles.size() == 2, "Direct wagon spawning cannot add a standalone tender")
	train.free()
	Managers.rails.free()
	Managers.rails = previous_rails
	GameTypes.vehicle_types_dict.erase(engine.key)
	GameTypes.vehicle_types_dict.erase(tender.key)
	return true

func test_depot_gauges() -> bool:
	var picker := VehicleListUi.new()
	var track := RailTrackData.new()
	picker.depot_track = track
	for definition: VehicleTypeData in GameTypes.vehicle_types_dict.values():
		if definition is RailVehicleTypeData:
			picker.all_vehicle_types.append(definition)
	for gauge: String in ["600_MM", "750_MM", "NORMAL_GAUGE"]:
		track.infr_type_key = gauge
		picker.filter()
		check(not picker.filtered.is_empty(), "%s depot has matching vehicles" % gauge)
		for definition: VehicleTypeData in picker.all_vehicle_types:
			check(picker.filtered.has(definition) == (definition.usable_infr.subtype == gauge and not definition.is_tender),
				"%s depot filters %s by exact gauge" % [gauge, definition.key])
	picker.free()
	return true

func test_catalog_lifecycle() -> bool:
	self.check(not GameTypes.is_initialized, "Catalog initialization is explicit")
	var unused_loader := GoodsTypesLoader.new()
	self.check(GameTypes.resource_types.is_empty(), "Constructing a loader does not load definitions")
	unused_loader = null
	SignalBus.type_catalog_loaded.connect(self._on_catalog_loaded)
	SignalBus.all_types_initialized.connect(self._on_initialized)
	var first_session := GameSession.new()
	first_session.add_child(load("res://scenes/subscenes/world_services.tscn").instantiate())
	first_session.scene_root_ready.connect(self._on_session_ready)
	self.add_child(first_session)
	self.check(self.completion_had_all_types, "Completion includes vehicles and every other catalog")
	self.check(self.categories == [&"goods", &"infrastructure", &"industries", &"residences", &"rail_vehicles", &"road_vehicles", &"tram_vehicles"], "All categories load in dependency order")
	self.check(self.session_ready_count == 1, "First session starts after loading")
	var source_catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(RailVehicleTypesLoader.CATALOG_PATH))
	var road_catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(RoadVehicleTypesLoader.CATALOG_PATH))
	var tram_catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(TramVehicleTypesLoader.CATALOG_PATH))
	self.check(not source_catalog.is_empty() and GameTypes.vehicle_types.size() == source_catalog.size() + road_catalog.size() + tram_catalog.size(),
		"Rail, road and tram catalogs load together")
	for index: int in range(source_catalog.size()):
		var vehicle: VehicleTypeData = GameTypes.vehicle_types[index]
		self.check(vehicle is RailVehicleTypeData, "Rail catalog creates rail definitions")
		self.check(vehicle.motor_type == GameEnums.MotorType[source_catalog[index].get("motor_type", "UNKNOWN")], "Catalog motor types load through the shared enum")
		self.check(vehicle.mass_tonnes == source_catalog[index].get("mass_tonnes") and vehicle.motor_power_kw == source_catalog[index].get("motor_power_kw"), "Catalog mass and power values are preserved")
		self.check(vehicle.usable_infr.domain == EnumInfrDomain.RAIL, "Rail loader supplies the runtime domain")
	self.check(GameTypes.get_veh_type("loco_faur").max_speed_kmh == 40, "Current FAUR speed (L45H, 40 km/h) survives migration")
	self.check(is_equal_approx(GameTypes.get_veh_type("loco_faur").length_metres, 9.5), "Vehicle length survives migration")
	self.check(GameTypes.get_veh_type("wismar_railbus").capacity.amount == 65, "Current railbus capacity survives migration")
	self.check(GameTypes.get_veh_type("mpsb_open_wagon").capacity.goods_cat == GoodsType.ResourceCategory.AGGREGATE, "Capacity category survives migration")
	var first_vehicle: VehicleTypeData = GameTypes.vehicle_types[0]
	self.check(GameTypes.get_veh_type(first_vehicle.key) == first_vehicle, "Vehicle array and lookup share definitions")
	self.check(GameTypes.get_res_bld_type("wooden_shack") != null, "Residential lookup works")
	self.check(GameTypes.res_bld_type_store.get_all().size() == 36, "All migrated residence types load")
	self.check(GameTypes.get_res_bld_type("ru_stalinka_1").pops == [55, 18], "Residence population values survive migration")
	self.check(GameTypes.get_res_bld_type("village_house_3").pops == [4, 1], "Residence population division keeps its original rounding")
	self.check(GameTypes.get_res_bld_type("city_manor").block_auto_placement, "Manual-only residence flag survives migration")
	var first_residence: ResBldType = GameTypes.get_res_bld_type("wooden_shack")
	self.check(GameTypes.get_rnd_placable_res_bld() != null, "Random residential lookup works")
	first_session.free()
	var later_session := GameSession.new()
	later_session.add_child(load("res://scenes/subscenes/world_services.tscn").instantiate())
	later_session.scene_root_ready.connect(self._on_session_ready)
	self.add_child(later_session)
	self.check(GameTypes.ensure_initialized() == OK, "Repeated initialization succeeds")
	self.check(self.completion_count == 1 and self.categories.size() == 7, "Scene changes do not reload or repeat completion events")
	self.check(self.session_ready_count == 2, "Late session starts using persistent readiness")
	self.check(GameTypes.get_veh_type(first_vehicle.key) == first_vehicle, "Scene changes preserve definition identity")
	self.check(GameTypes.get_res_bld_type(first_residence.key) == first_residence, "Scene changes preserve residence definition identity")
	later_session.free()
	return true

## A loader stopping with fail() keeps its message, so GameTypes can show the player why loading
## failed; the road texture check names the missing image and the command that cuts it.
func test_failure_reason() -> bool:
	var loader := InfrTypesLoader.new()
	self.check(loader.failure.is_empty(), "A fresh loader has no failure")
	self.check(loader.fail("Road texture x has no image") == ERR_INVALID_DATA and loader.failure == "Road texture x has no image",
		"fail() keeps the message and returns the error")
	var problems: Array[String] = []
	self.check(not InfrTypesLoader._load_road_textures(problems).is_empty() and problems.is_empty(), "The shipped road textures load without problems")
	return true

func _on_failed_loader_finished() -> void:
	self.failed_loader_completions += 1

func test_invalid_catalogs() -> bool:
	var path: String = "/tmp/hinterland-rail-catalog-%d.json" % OS.get_process_id()
	var raw_catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(RailVehicleTypesLoader.CATALOG_PATH))
	var wrong_domain: Dictionary = raw_catalog[0].duplicate(true)
	wrong_domain["usable_infr"]["domain"] = "ROAD"
	var wrong_speed: Dictionary = raw_catalog[0].duplicate(true)
	wrong_speed["max_speed_kmh"] = "fast"
	var populated: Dictionary = raw_catalog[0].duplicate(true)
	populated["mass_tonnes"] = null
	populated["motor_power_kw"] = null
	## Start without working-order data, whatever the real catalog entry carries.
	for field: String in ["service_mass_tonnes", "adhesive_mass_tonnes", "braked_mass_tonnes"]:
		populated.erase(field)
	var unknown: RailVehicleTypeData = VehicleMapper.rail_type_dict_to_class(populated)
	self.check(unknown != null and unknown.mass_tonnes == null and unknown.motor_power_kw == null, "Unknown mass and power remain null")
	populated["mass_tonnes"] = 32
	populated["motor_power_kw"] = 331.5
	var mapped: RailVehicleTypeData = VehicleMapper.rail_type_dict_to_class(populated)
	self.check(mapped != null and mapped.mass_tonnes == 32.0 and mapped.motor_power_kw == 331.5, "Mass and power load when supplied")
	self.check(not populated["usable_infr"].has("domain"), "Mapping does not mutate the source definition")
	var invalid_mass: Dictionary = populated.duplicate(true)
	invalid_mass["mass_tonnes"] = "unknown"
	var invalid_power: Dictionary = populated.duplicate(true)
	invalid_power["motor_power_kw"] = -1
	## Masses in working order: optional, loaded when present, and checked against each other.
	var with_masses: Dictionary = populated.duplicate(true)
	with_masses["service_mass_tonnes"] = 34.0
	with_masses["adhesive_mass_tonnes"] = 30.0
	with_masses["braked_mass_tonnes"] = 0
	var massed: RailVehicleTypeData = VehicleMapper.rail_type_dict_to_class(with_masses)
	self.check(massed != null and massed.service_mass_tonnes == 34.0 and massed.adhesive_mass_tonnes == 30.0 \
		and massed.braked_mass_tonnes == 0.0, "Service, adhesive and braked masses load; zero braked mass means unbraked")
	self.check(massed != null and massed.get_service_mass_tonnes() == 34.0 and massed.get_adhesive_mass_tonnes() == 30.0,
		"Mass getters prefer authored values")
	self.check(mapped.get_service_mass_tonnes() == 32.0 and mapped.get_adhesive_mass_tonnes() == 32.0,
		"Without service data the empty mass stands in, all on driven axles")
	var light_service: Dictionary = populated.duplicate(true)
	light_service["service_mass_tonnes"] = 20.0
	var heavy_adhesion: Dictionary = with_masses.duplicate(true)
	heavy_adhesion["adhesive_mass_tonnes"] = 40.0
	var existing_count: int = GameTypes.vehicle_types.size()
	var fixture_contents: Array[String] = [
		"{broken json", "{}", JSON.stringify([raw_catalog[0], raw_catalog[0]]),
		JSON.stringify([wrong_domain]), JSON.stringify([wrong_speed]),
		JSON.stringify([invalid_mass]), JSON.stringify([invalid_power]),
		JSON.stringify([light_service]), JSON.stringify([heavy_adhesion])
	]
	print("Checking invalid catalogs; the following validation errors are expected.")
	for contents: String in fixture_contents:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return false
		file.store_string(contents)
		file.close()
		var loader := RailVehicleTypesLoader.new()
		loader.catalog_path = path
		loader.loading_finished.connect(self._on_failed_loader_finished)
		self.check(loader.load_types() != OK, "Invalid catalogs are rejected")
		self.check(GameTypes.vehicle_types.size() == existing_count, "Rejected catalogs do not partially register definitions")
	self.check(self.failed_loader_completions == 0, "Failed loaders never announce completion")
	DirAccess.remove_absolute(path)
	return true

func test_road_catalogs() -> bool:
	var source: Array = JSON.parse_string(FileAccess.get_file_as_string(RoadVehicleTypesLoader.CATALOG_PATH))
	# No fixed count: the loop below checks every entry, so a new road vehicle doesn't break this.
	self.check(not source.is_empty() and GameTypes.get_veh_type("daimler_1911_bus") is RoadVehicleTypeData
		and GameTypes.get_veh_type("ifa_w50_covered") is RoadVehicleTypeData
		and GameTypes.get_veh_type("vaz1201") is RoadVehicleTypeData,
		"Road catalog includes the Daimler bus, covered IFA W50 and VAZ-1201")
	for entry: Dictionary in source:
		var definition: VehicleTypeData = GameTypes.get_veh_type(entry["key"])
		self.check(definition is RoadVehicleTypeData, "Road catalog creates road definitions")
		if not definition is RoadVehicleTypeData:
			continue
		self.check(definition.usable_infr.domain == EnumInfrDomain.ROAD, "Road domain is supplied by its catalog")
		self.check(definition.max_speed_kmh == entry.get("max_speed_kmh") \
			and definition.mass_tonnes == entry.get("mass_tonnes") \
			and definition.motor_power_kw == entry.get("motor_power_kw"), "Known specifications load and unknown specifications remain null")
		if entry.get("capacity") == null:
			self.check(definition.capacity == null, "Unknown road capacity remains null")
		else:
			self.check(definition.capacity != null and definition.capacity.amount == int(entry["capacity"]["amount"]) \
				and definition.capacity.goods_cat == GoodsType.ResourceCategory[entry["capacity"]["cat"]], "Road capacity loads its amount and shared goods category")
		self.check(definition.payload_tonnes == entry.get("payload_tonnes"), "Physical payload loads independently of game cargo counts")
		self.check(definition.get_mesh_path() == entry["model_scene_path"] \
			and FileAccess.file_exists(definition.get_mesh_path()), "Road model path is explicit and exists")
		self.check(definition.length_metres == 0.0 and definition.width_metres == null \
			and definition.height_metres == null, "Scene-authored road models need no catalog dimensions")
	# Complete specifications can be authored later without changing the mapper.
	var populated: Dictionary = source[0].duplicate(true)
	populated["max_speed_kmh"] = 40
	populated["capacity"] = {"cat": "PASSENGER", "amount": 4}
	populated["payload_tonnes"] = 0
	populated["length_metres"] = 5.0
	var mapped: RoadVehicleTypeData = VehicleMapper.road_type_dict_to_class(populated)
	self.check(mapped != null and mapped.max_speed_kmh == 40 and mapped.capacity.amount == 4, "Road specifications load when supplied")
	self.check(mapped != null and mapped.payload_tonnes == 0, "Explicit zero payload is distinct from unknown payload")
	self.check(mapped != null and mapped.length_metres == 5.0, "Legacy road catalogs can still provide length")
	self.check(not populated["usable_infr"].has("domain"), "Road mapping leaves source data unchanged")
	var existing_count: int = GameTypes.vehicle_types.size()
	var path: String = "/tmp/hinterland-road-catalog-%d.json" % OS.get_process_id()
	var invalid_fields: Array[Dictionary] = [
		{"usable_infr": {"domain": "RAIL"}}, {"max_speed_kmh": "fast"},
		{"max_speed_kmh": 0}, {"max_speed_kmh": 1.5}, {"length_metres": -1},
		{"width_metres": 0}, {"height_metres": -1},
		{"wheelbase_metres": 0}, {"wheelbase_metres": "4"}, {"axle_offset_metres": true}, {"model_yaw_degrees": "90"},
		{"payload_tonnes": -1}, {"payload_tonnes": "1.5"}, {"payload_tonnes": true},
		{"capacity": {"cat": "PASSENGER", "amount": -1}}
	]
	var contents: Array[String] = ["{broken", "{}", "[]", "[null]", JSON.stringify(source)]
	for fields: Dictionary in invalid_fields:
		var invalid: Dictionary = populated.duplicate(true)
		invalid.merge(fields, true)
		invalid["key"] = "invalid_road_fixture"
		var valid: Dictionary = populated.duplicate(true)
		valid["key"] = "valid_road_fixture"
		contents.append(JSON.stringify([valid, invalid]))
	var duplicate: Dictionary = populated.duplicate(true)
	duplicate["key"] = "duplicate_road_fixture"
	contents.append(JSON.stringify([duplicate, duplicate]))
	duplicate["key"] = "loco_faur"
	contents.append(JSON.stringify([duplicate]))
	print("Checking invalid road catalogs; the following validation errors are expected.")
	for fixture: String in contents:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return false
		file.store_string(fixture)
		file.close()
		var loader := RoadVehicleTypesLoader.new()
		loader.catalog_path = path
		loader.loading_finished.connect(self._on_failed_loader_finished)
		self.check(loader.load_types() != OK, "Invalid road catalogs are rejected")
		self.check(GameTypes.vehicle_types.size() == existing_count \
			and not GameTypes.vehicle_types_dict.has("valid_road_fixture"), "Rejected road catalogs register no partial batch")
	self.check(self.failed_loader_completions == 0, "Failed road loaders never announce completion")
	DirAccess.remove_absolute(path)
	return true

## Goods come from game/jsondata/goods.json (until 2026-12-07 a hard-coded list): every row becomes a good
## in file order, and a broken catalog is rejected whole without touching the registered goods.
func test_goods_catalog() -> bool:
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(GoodsTypesLoader.CATALOG_PATH))
	check(GameTypes.resource_types.size() == rows.size(), "Every catalog row becomes one good")
	check(GameTypes.resource_types.keys() == rows.map(func(row: Dictionary) -> StringName: return StringName(row.key)),
		"Goods keep the catalog order")
	var milk: GoodsType = GameTypes.resource_types.get(&"milk")
	check(milk != null and milk.res_cat == GoodsType.ResourceCategory.LIQUID, "Categories load by name")
	var passenger: GoodsType = GameTypes.resource_types.get(&"passenger")
	check(passenger != null and passenger.is_passenger(), "Passenger kinds load as passengers")

	var registered: Dictionary = GameTypes.resource_types
	var path: String = "/tmp/hinterland-goods-catalog-%d.json" % OS.get_process_id()
	var fixtures: Array[String] = [
		"{broken json", "[]", "{}", '["milk"]',
		'[{"key": "milk"}]', '[{"key": "milk", "category": "liquid"}]', '[{"key": "milk", "category": "SOUP"}]',
		'[{"key": "Milk", "category": "LIQUID"}]', '[{"key": "", "category": "LIQUID"}]', '[{"key": 7, "category": "LIQUID"}]',
		'[{"key": "milk", "category": "LIQUID"}]', '[{"key": "passenger", "category": "PASSENGER", "price": 5}]',
		'[{"key": "milk", "category": "LIQUID", "price": 5}, {"key": "milk", "category": "FREIGHT", "price": 5}]',
	]
	print("Checking invalid goods catalogs; the following validation errors are expected.")
	for contents: String in fixtures:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return false
		file.store_string(contents)
		file.close()
		var loader := GoodsTypesLoader.new()
		loader.catalog_path = path
		loader.loading_finished.connect(self._on_failed_loader_finished)
		check(loader.load_types() != OK and not loader.failure.is_empty(), "Invalid goods catalog is rejected: %s" % contents)
		check(GameTypes.resource_types == registered, "A rejected goods catalog leaves the registered goods alone")
	check(self.failed_loader_completions == 0, "Failed goods loaders never announce completion")
	DirAccess.remove_absolute(path)
	return true

func test_industry_catalogs() -> bool:
	var mine: IndustryBuildingType = GameTypes.industry_buildings["mineshaft"]
	check(GameTypes.get_ind_type("COAL_MINE").building == mine and GameTypes.get_ind_type("IRON_MINE").building == mine,
		"Different recipes share the same keyed building")
	var mall: IndustryType = GameTypes.get_ind_type("BIG_STORE")
	check(mall.name == "Big Store" and mall.building.key == "corner_mall",
		"The recipe name is independent of the building it uses")
	check(mall.building.construction_cost == 12000 and mine.construction_cost == 10000,
		"Both configured buildings keep their construction prices")
	check(GameTypes.get_ind_type("SAWMILL").building.construction_cost < 0,
		"A building with no construction data has no purchase price")

	for definition: IndustryBuildingType in GameTypes.industry_buildings.values():
		var scene := load(definition.scene_path) as PackedScene
		var building: Node = scene.instantiate()
		check(building is Industry3D, "%s uses a playable industry scene" % definition.key)
		if definition.construction_cost >= 0:
			check(ResourceLoader.exists(definition.preview_scene_path, "PackedScene"),
				"%s has a catalog preview scene" % definition.key)
			var component := Constructable.find_on(building)
			check(component != null and component._get_configuration_warnings().is_empty(),
				"%s has placement geometry" % definition.key)
		building.free()

	# A misspelled building key cannot leave a half-loaded catalog.
	var path: String = "/tmp/industry-catalog-%d.json" % OS.get_process_id()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(IndustryRecipeCatalog.INDUSTRIES_PATH))
	rows[0]["building_key"] = "missing_building"
	file.store_string(JSON.stringify(rows))
	file.close()
	var catalog := IndustryRecipeCatalog.new()
	check(catalog.read(IndustryRecipeCatalog.BUILDINGS_PATH, path) == ERR_INVALID_DATA,
		"A recipe requires a building defined in the building catalog")
	check(catalog.buildings.is_empty() and catalog.industries.is_empty(), "The failed read exposes no partial definitions")
	DirAccess.remove_absolute(path)
	return true


func test_town_wealth_is_local_to_map() -> void:
	var scene := load(AUTHORED_TOWNS_PATH) as PackedScene
	var first := scene.instantiate() as WorldTowns
	var second := scene.instantiate() as WorldTowns
	var first_town: TownData = first.get_town_objs()[0]
	var second_town: TownData = second.get_town_objs()[0]
	first_town.wealth = 2.0
	check(second_town.wealth == 0.0, "A second instance of the authored map starts with fresh town wealth")
	first.free()
	second.free()


func _on_residence_loader_finished() -> void:
	self.residence_loader_completions += 1

func test_residence_catalogs() -> bool:
	var path: String = "/tmp/hinterland-residence-catalog-%d.json" % OS.get_process_id()
	var original_store: ResBldTypeStore = GameTypes.res_bld_type_store
	var source: Array = JSON.parse_string(FileAccess.get_file_as_string(ResidentialBldTypeLoader.CATALOG_PATH))
	for entry: Dictionary in source:
		var definition: ResBldType = original_store.get_by_key(entry["key"])
		self.check(definition != null, "Every residence catalog key is registered")
		if definition == null:
			continue
		self.check(definition.name == entry["name"] and definition.pops[0] == int(entry["pops"][0]) \
			and definition.pops[1] == int(entry["pops"][1]), "Residence name and both population counts load from JSON")
		self.check(definition.get_scene_path() == entry["scene_path"] and definition.block_auto_placement == entry["block_auto_placement"], "Residence scene and placement flag load from JSON")
		self.check(definition.themes.size() == entry["themes"].size(), "All residence themes are loaded")
		for theme_name: String in entry["themes"]:
			self.check(definition.themes.has(Enums.Location[theme_name]), "Residence theme names map to shared location enum values")
	var loader := ResidentialBldTypeLoader.new()
	loader.catalog_path = path + ".missing"
	loader.loading_finished.connect(self._on_residence_loader_finished)
	self.check(loader.load_types() != OK, "Missing residence catalog is rejected")
	self.check(GameTypes.res_bld_type_store == original_store, "Missing residence catalog preserves the existing store")
	loader.catalog_path = path
	var fixture_contents: Array[String] = [
		"{broken json", "{}", "[]", "[null]", "[42]", "[{}]",
		JSON.stringify([source[0], source[0]])
	]
	var invalid_fields: Array[Dictionary] = [
		{"key": ""}, {"name": " "}, {"scene_path": "house.tscn"},
		{"scene_path": 123}, {"scene_path": "res://house.obj"},
		{"pops": null}, {"pops": [3]}, {"pops": [3, 1, 0]},
		{"pops": [-1, 0]}, {"pops": [3, 1.5]}, {"pops": [true, 1]},
		{"pops": ["3", 1]}, {"block_auto_placement": "false"},
		{"themes": null}, {"themes": "POLAND"}, {"themes": [2]},
		{"themes": ["poland"]}, {"themes": ["UNKNOWN"]},
		{"themes": ["POLAND", "POLAND"]}
	]
	for fields: Dictionary in invalid_fields:
		var invalid: Dictionary = source[0].duplicate(true)
		invalid.merge(fields, true)
		# A valid first entry must not be registered before a later invalid one.
		fixture_contents.append(JSON.stringify([source[1], invalid]))
	print("Checking invalid residence catalogs; the following validation errors are expected.")
	for contents: String in fixture_contents:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return false
		file.store_string(contents)
		file.close()
		self.check(loader.load_types() != OK, "Invalid residence catalog is rejected")
		self.check(GameTypes.res_bld_type_store == original_store, "Rejected residence catalog does not replace or partially modify the store")
		self.check(original_store.get_all().size() == source.size(), "Rejected residence catalog preserves all definitions")
	self.check(self.residence_loader_completions == 0, "Failed residence loads never announce completion")
	# An explicit scene may differ from the key, and both counts are authored data.
	var custom: Dictionary = source[0].duplicate(true)
	custom["key"] = "custom_residence"
	custom["pops"] = [7, 5]
	custom["themes"] = ["NORTHERN_GERMANY", "POLAND"]
	custom.erase("block_auto_placement")
	var unclassified: Dictionary = custom.duplicate(true)
	unclassified["key"] = "unclassified_residence"
	unclassified.erase("themes")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify([custom, unclassified]))
	file.close()
	self.check(loader.load_types() == OK, "Valid alternate residence catalog loads")
	var mapped: ResBldType = GameTypes.get_res_bld_type("custom_residence")
	self.check(mapped != null and mapped.pops == [7, 5], "Both residence population counts are preserved without recalculation")
	self.check(mapped != null and mapped.get_scene_path() == source[0]["scene_path"], "Scene lookup honors the catalog path independently of the key")
	self.check(mapped != null and not mapped.block_auto_placement, "Residence auto placement defaults to enabled")
	self.check(mapped != null and mapped.themes == [Enums.Location.NORTHERN_GERMANY, Enums.Location.POLAND], "A residence can belong to multiple enum themes")
	self.check(GameTypes.get_res_bld_type("unclassified_residence").themes.is_empty(), "Missing themes leave a residence unclassified")
	self.check(self.residence_loader_completions == 1, "Successful residence loading announces completion once")
	GameTypes.res_bld_type_store = original_store
	DirAccess.remove_absolute(path)
	return true

func test_map_locations() -> bool:
	var expected: Dictionary = {
		"franzburger": Enums.Location.NORTHERN_GERMANY,
		"mpsb": Enums.Location.NORTHERN_GERMANY,
		"harzmountains": Enums.Location.SOUTHERN_GERMANY,
		"sachalin": Enums.Location.SOVIET_UNION
	}
	for map_key: String in expected:
		var map: MapData = MapData.parse(map_key)
		self.check(map != null and map.loc == expected[map_key], "Map location uses the shared enum: %s" % map_key)
	print("Checking invalid map locations; the following validation errors are expected.")
	for invalid: Variant in ["poland", "UNKNOWN", 2, null]:
		self.check(MapData.of_dict({"key": "invalid", "loc": invalid}) == null, "Map rejects unknown or non-string locations")
	return true
