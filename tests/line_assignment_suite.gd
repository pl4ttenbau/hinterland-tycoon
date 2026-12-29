extends RefCounted
## LineAssignment: putting vehicles on transit lines, taking them off, and removing lines.
##
## Fixture as in road_routing_suite.test_execution: one rendered straight road (100) with a depot at
## its start, a real VehiclePlacer and cars spawned there. Plans are started but never driven, so no
## physics frames are needed.

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var loader: RoadsLoader
var manager: VehiclePlacer
var depot: RoadDepotData
var lines: LineStore

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	var old_roads: RoadsLoader = Managers.roads
	var old_vehicles: VehiclePlacer = Managers.vehicles
	var old_lines: LineStore = Managers.lines
	await _setup()
	for test: StringName in [&"test_assign", &"test_refused", &"test_release", &"test_remove_line", &"test_freed_vehicle", &"test_route_dialog", &"test_lines_dialog", &"test_line_account", &"test_station_lines", &"test_vehicles_dialog", &"test_scrap", &"test_scrap_confirmation", &"test_scrap_from_list", &"test_line_actions", &"test_line_route_update", &"test_line_route_dialog", &"test_new_line", &"test_line_vehicles", &"test_line_color", &"test_line_picker"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)
	manager.free()
	loader.free()
	Managers.roads = old_roads
	Managers.vehicles = old_vehicles
	Managers.lines = old_lines
	print("Line assignment tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _setup() -> void:
	loader = RoadsLoader.new()
	manager = VehiclePlacer.new()
	lines = LineStore.new()
	Managers.roads = loader
	Managers.vehicles = manager
	Managers.lines = lines
	tree.root.add_child(loader)
	tree.root.add_child(manager)
	var road: RoadData = RoadMapper.road_from_data_json({"num": 100, "type": "rural_road", "autosmooth": false, "points": [
		{"pos": [0, 0, 0]}, {"pos": [0, 0, -30]}, {"pos": [0, 0, -60]}, {"pos": [0, 0, -100]}]})
	road.build_curve()
	loader.storage._list.append(road)
	loader.storage._by_id[100] = road
	var view: RoadWay3D = RoadWay3D.of(road)
	loader.add_child(view)
	loader.storage.add_container(view)
	for frame: int in range(4):
		await tree.process_frame
	depot = RoadDepotData.new()
	depot.road_num = 100
	depot.road_pos = "START"

## A car standing just ahead of the depot, not driving anything. Moved 8 m on along the road, because
## the depot refuses to spawn another car while one stands at its spawn point; still short of the
## plans' first point (node 1, 30 m in).
func _car() -> RoadVehicle3D:
	var car: RoadVehicle3D = manager.spawn_road_vehicle_at_depot("trabant_601_green", depot)
	check(car != null, "A car spawns at the depot: %s" % manager.last_road_spawn_error)
	car.global_position.z -= 8.0
	car.freeze = true
	car.set_physics_process(false)
	return car

func _node_point(index: int) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.NODE
	point.road_num = 100
	point.node_index = index
	return point

## A road line visiting nodes 1, 2 and 3 of road 100.
func _road_line(line_name: String = "") -> TransitLine:
	var plan := RoutePlan.new()
	plan.points.assign([_node_point(1), _node_point(2), _node_point(3)])
	return lines.create(EnumInfrDomain.ROAD, plan, line_name)
#endregion

## The car gets its own copy of the line's plan, the line's number, and starts.
func test_assign() -> bool:
	var line: TransitLine = _road_line("Ring")
	var car: RoadVehicle3D = _car()
	check(LineAssignment.mode_of(car) == EnumInfrDomain.ROAD, "A car fits road lines")
	check(LineAssignment.assign(car, line) == "", "A car can run on a road line")
	check(car.line_num == line.num and LineAssignment.line_of(car) == line, "The car knows its line")
	check(car.route_plan != line.plan and car.route_plan.points.size() == 3, "The car drives a copy of the line's plan")
	check(car.plan_execution.running, "Assigning starts the car")
	check(LineAssignment.vehicles_of(line) == [car], "The line lists the car")
	line.plan.points.remove_at(0)
	check(car.route_plan.points.size() == 3, "Editing the line leaves a running car's plan alone")
	car.free()
	return true

## A refused assignment says why and changes nothing.
func test_refused() -> bool:
	var car: RoadVehicle3D = _car()
	var own := RoutePlan.new()
	car.route_plan = own
	var tram_line: TransitLine = lines.create(EnumInfrDomain.TRAM, null, "Tram 1")
	check(LineAssignment.assign(car, tram_line) == "Tram 1 is for trams.", "A car can't run on a tram line: %s"
		% LineAssignment.assign_error(car, tram_line))
	var empty_line: TransitLine = lines.create(EnumInfrDomain.ROAD)
	check(LineAssignment.assign(car, empty_line) != "", "A line whose plan can't run is refused")
	check(car.line_num == 0 and car.route_plan == own and not car.plan_execution.running, "A refused car keeps its own route")
	check(LineAssignment.assign(car, null) != "", "A missing line is refused")
	car.free()
	return true

## Released, the car keeps driving its copy as its own route.
func test_release() -> bool:
	var line: TransitLine = _road_line()
	var car: RoadVehicle3D = _car()
	LineAssignment.assign(car, line)
	var copy: RoutePlan = car.route_plan
	LineAssignment.release(car)
	check(car.line_num == 0 and LineAssignment.line_of(car) == null, "A released car has no line")
	check(car.plan_execution.running and car.route_plan == copy, "It keeps driving its copy")
	check(LineAssignment.vehicles_of(line).is_empty(), "The line no longer lists it")
	car.free()
	return true

## Removing a line releases its cars first.
func test_remove_line() -> bool:
	var line: TransitLine = _road_line()
	var first: RoadVehicle3D = _car()
	var second: RoadVehicle3D = _car()
	LineAssignment.assign(first, line)
	LineAssignment.assign(second, line)
	check(LineAssignment.vehicles_of(line) == [first, second], "Both cars run on the line")
	check(LineAssignment.remove_line(line.num), "The line is removed")
	check(lines.get_by_num(line.num) == null, "The store no longer has it")
	check(first.line_num == 0 and second.line_num == 0 and first.plan_execution.running, "Its cars are released and keep driving")
	check(not LineAssignment.remove_line(line.num), "Removing it again does nothing")
	first.free()
	second.free()
	return true

## A sold or freed car drops out of its line by itself.
func test_freed_vehicle() -> bool:
	var line: TransitLine = _road_line()
	var car: RoadVehicle3D = _car()
	LineAssignment.assign(car, line)
	car.free()
	await tree.process_frame
	check(LineAssignment.vehicles_of(line).is_empty(), "A freed car is no longer listed")
	return true

## The route dialog's "Runs on": pick a line, start on it, reopen, go back to the own route.
func test_route_dialog() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var car: RoadVehicle3D = _car()
	car.route_plan.points.assign([_node_point(1), _node_point(2), _node_point(3)])
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := RouteDialog.create(car)
	viewport.add_child(dialog)
	var picker: OptionButton = dialog.get_node("%Line")
	check((dialog.get_node("%LineRow") as Control).visible and picker.get_item_text(0) == "Own route", "A car is offered 'Own route'")
	check(picker.disabled and picker.tooltip_text.contains("Lines dialog"), "Without lines the picker says where to make one")
	check(dialog.get_node_or_null("%NewLine") == null, "'New line from route' is gone; lines are made in the Lines dialog")
	dialog.free()
	var line: TransitLine = _road_line("Ring")
	dialog = RouteDialog.create(car)
	viewport.add_child(dialog)
	picker = dialog.get_node("%Line")
	var editor: RoutePointsEditor = dialog.get_node("%Route points")
	check(not picker.disabled and picker.get_item_text(1) == "Ring", "A road line is offered")
	picker.select(1)
	picker.item_selected.emit(1)
	check(dialog.picked_line() == line, "Picking it picks the line")
	check(editor.is_read_only() and (dialog.get_node("%RepeatRoute") as CheckBox).disabled, "A picked line's route is shown read-only")
	(dialog.get_node("%StartButton") as Button).pressed.emit()
	await tree.process_frame
	check(car.line_num == line.num and car.plan_execution.running, "Start puts the car on the line and starts it")

	dialog = RouteDialog.create(car)
	viewport.add_child(dialog)
	picker = dialog.get_node("%Line")
	editor = dialog.get_node("%Route points")
	check(dialog.picked_line() == line, "Reopened, the dialog shows the car's line")
	picker.select(0)
	picker.item_selected.emit(0)
	check(not editor.is_read_only() and dialog.plan.points.size() == 3, "'Own route' makes the route editable again")
	(dialog.get_node("%OkButton") as Button).pressed.emit()
	await tree.process_frame
	check(car.line_num == 0 and LineAssignment.vehicles_of(line).is_empty(), "Saving an own route takes the car off the line")
	viewport.free()
	car.free()
	return true

## The Lines dialog lists every line with its kind, stops and vehicles, and follows the store.
func test_lines_dialog() -> bool:
	var store := LineStore.new()
	Managers.lines = store
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := LinesDialog.create()
	viewport.add_child(dialog)
	var list: LineList = dialog.get_node("%LineList")
	var table: Tree = list.get_node("%LinesTable")
	check((list.get_node("%NoLines") as Label).visible and not table.visible, "Without lines the dialog says how to make one")
	lines = store
	var ring: TransitLine = _road_line("Ring")
	var car: RoadVehicle3D = _car()
	LineAssignment.assign(car, ring)
	store.create(EnumInfrDomain.TRAM, null, "Harbour")
	list.refresh()
	var rows: Array[TreeItem] = table.get_root().get_children()
	check(rows.size() == 2 and table.visible, "One row per line: %d" % rows.size())
	if rows.size() == 2:
		check(rows[0].get_text(LineList.Column.NAME) == "Ring\nRoad · no stops" and rows[0].get_text(LineList.Column.VEHICLES) == "1",
			"The bus line shows its kind and its car")
		check(rows[1].get_text(LineList.Column.NAME) == "Harbour\nTram · no stops" and rows[1].get_text(LineList.Column.VEHICLES) == "0",
			"The tram line shows its kind and no stops")
	store.remove(ring.num)
	check(table.get_root().get_child_count() == 1, "A removed line drops out of the open dialog")
	check(LineList.route_text(ring, {}) == "Road · no stops" and LineList.row(ring, 3)[LineList.Column.VEHICLES] == "3", "Node points are no stops; the vehicle count is shown")
	check(LineList.row(ring, 3, "every 3 min")[LineList.Column.FREQUENCY] == "every 3 min" and LineList.row(ring, 0)[LineList.Column.FREQUENCY] == "—", "The last column tells how often one comes")
	_check_route_text(store)
	viewport.free()
	car.free()
	return true

## A line keeps what its vehicles earn while they run on it, also when they leave or are scrapped.
func test_line_account() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var coast: TransitLine = _road_line("Coast")
	var car: RoadVehicle3D = _car()
	var car_end: InventoryEndpoint = InventoryEndpoint.from_node(car)
	TransportBooking.earn(car_end, 100.0)
	check(car.account.total.income == 100.0 and ring.account.total.income == 0.0, "On its own route only the car earns")
	LineAssignment.assign(car, ring)
	TransportBooking.earn(car_end, 340.0)
	TransportBooking.spend(car_end, 40.0)
	TransportBooking.carried_passengers(car_end, 5, true)
	TransportBooking.carried_passengers(car_end, 207, false)
	check(ring.account.total.profit() == 300.0 and ring.account.total.passengers() == 212 and car.account.total.profit() == 400.0,
		"On the line both do, and the line doesn't get what the car earned before")
	LineAssignment.assign(car, coast)
	TransportBooking.earn(car_end, 50.0)
	TransportBooking.carried_cargo(car_end, 2.5)
	check(ring.account.total.income == 340.0 and coast.account.total.income == 50.0, "On another line it earns for that one")
	check(TransportBooking.accounts_of(null).is_empty(), "No vehicle, nothing to book on")

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := LinesDialog.create()
	viewport.add_child(dialog)
	var list: LineList = dialog.get_node("%LineList")
	var table: Tree = list.get_node("%LinesTable")
	car.free()
	list.refresh()
	var row: TreeItem = table.get_root().get_child(0)
	check(row.get_text(LineList.Column.WEEK) == "300 DM\n212 passengers" and row.get_text(LineList.Column.TOTAL) == "300 DM\n212 passengers",
		"The Line Manager shows it, also without the car: %s" % row.get_text(LineList.Column.WEEK))
	check(table.get_root().get_child(1).get_text(LineList.Column.TOTAL) == "50 DM\n2.5 cargo units", "Cargo in units: %s" % table.get_root().get_child(1).get_text(LineList.Column.TOTAL))
	table.column_title_clicked.emit(LineList.Column.WEEK, MOUSE_BUTTON_LEFT)
	check(table.get_root().get_child(0).get_text(LineList.Column.NAME).begins_with("Ring"), "Sorted by money, the best line comes first")
	table.column_title_clicked.emit(LineList.Column.WEEK, MOUSE_BUTTON_LEFT)
	check(table.get_root().get_child(0).get_text(LineList.Column.NAME).begins_with("Coast"), "and turned around, the poorest")
	viewport.free()
	check(LineList.money_text(TransportSums.new()) == "0 DM", "Nothing carried, nothing to add")
	return true

## Below a line's name: its kind and its stations in order, each once, without those it only drives through.
func _check_route_text(store: LineStore) -> void:
	var stops: Dictionary = {}
	for num: int in [601, 602, 603]:
		stops[num] = RoadStationData.new(num, ["Barth", "Velgast", "Franzburg"][num - 601])
	var line: TransitLine = _line_to(store, "Coast", 601)
	check(LineList.route_text(line, stops) == "Road · 1 stop · Barth", "One stop: %s" % LineList.route_text(line, stops))
	for num: int in [602, 603, 602]:
		var point := RoutePoint.new()
		point.kind = RoutePoint.Kind.STOP
		point.target_num = num
		line.plan.points.append(point)
	check(LineList.route_text(line, stops) == "Road · 3 stops · Barth, Velgast, Franzburg", "There and back names each once: %s" % LineList.route_text(line, stops))
	line.plan.points[2].service = EnumStopService.PASS_THROUGH
	check(LineList.route_text(line, stops) == "Road · 2 stops · Barth, Velgast", "Driving through is no stop: %s" % LineList.route_text(line, stops))
	check(LineList.route_text(line, {}) == "Road · 2 stops", "Unknown stops are counted, not named")

## The Lines tab of the station dialog lists the lines that stop anywhere at the station: also at its other
## stop, but not those that only drive through or go elsewhere.
func test_station_lines() -> bool:
	var store := LineStore.new()
	Managers.lines = store
	var station := InterchangeData.new()
	for num: int in [501, 502]:
		var stop := RoadStationData.new(num)
		stop.interchange = station
		station.stops.append(stop)
	var here: TransitLine = _line_to(store, "Here", 501)
	_line_to(store, "Other platform", 502)
	var through: TransitLine = _line_to(store, "Express", 501)
	through.plan.points[0].service = EnumStopService.PASS_THROUGH
	_line_to(store, "Elsewhere", 503)
	check(here.calls_at_station(station.stops[1]), "The station counts, not the single stop")
	check(through.references_stop(501) and not through.calls_at_station(station.stops[0]), "Driving through is no call")

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := StationInfoDialog.create(station.stops[0])
	viewport.add_child(dialog)
	var list: LineList = dialog.get_node("%Lines")
	var table: Tree = list.get_node("%LinesTable")
	var names: Array[String] = []
	for row: TreeItem in table.get_root().get_children():
		names.append(DataTable.first_line(row.get_text(LineList.Column.NAME)))
	check(names == (["Here", "Other platform"] as Array[String]), "The lines of this station: %s" % [names])
	store.remove(here.num)
	check(table.get_root().get_child_count() == 1, "A removed line drops out")
	var lone := RoadStationData.new(504)
	dialog.show_stop(lone)
	check(not list.get_node("%LinesTable").visible and (list.get_node("%NoLines") as Label).text.begins_with("No line stops here"),
		"A stop without lines says so")
	viewport.free()
	return true

## A road line in `store` with a single stop, `stop_num`.
func _line_to(store: LineStore, line_name: String, stop_num: int) -> TransitLine:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.STOP
	point.target_num = stop_num
	var plan := RoutePlan.new()
	plan.points = [point] as Array[RoutePoint]
	return store.create(EnumInfrDomain.ROAD, plan, line_name)

## The Vehicles dialog lists every vehicle with its kind, line and status.
func test_vehicles_dialog() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var on_line: RoadVehicle3D = _car()
	LineAssignment.assign(on_line, ring)
	var own: RoadVehicle3D = _car()
	own.set_player_driving(true)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := VehiclesDialog.create()
	viewport.add_child(dialog)
	var list: VehicleList = dialog.get_node("%VehicleList")
	var table: Tree = list.get_node("%VehiclesTable")
	var rows: Array[TreeItem] = table.get_root().get_children()
	check(rows.size() == 2 and table.visible, "One row per vehicle: %d" % rows.size())
	if rows.size() == 2:
		var lines_of_name: PackedStringArray = rows[0].get_text(VehicleList.Column.NAME).split("\n")
		check(lines_of_name.size() == 2 and lines_of_name[0] == StopEraser.vehicle_name(on_line), "A row names the vehicle: %s" % [lines_of_name])
		check(lines_of_name[-1] == "%s · %s" % [VehicleList.kind(on_line), on_line.plan_execution.status] and VehicleList.kind(on_line) in ["Bus", "Truck"],
			"Below that its kind and its route status: %s" % [lines_of_name])
		check(rows[0].get_text(VehicleList.Column.LINE) == "Ring", "A car on a line shows the line")
		check(rows[1].get_text(VehicleList.Column.LINE) == "Own route" and rows[1].get_text(VehicleList.Column.NAME).ends_with(" · Driven by you"),
			"A car the player drives says so")
		check(rows[0].get_text(VehicleList.Column.LOAD) == _load_amounts(on_line, "0"), "An empty car only shows its room: %s" % rows[0].get_text(VehicleList.Column.LOAD))
	on_line.get_inventory().add(&"coal", 4.0)
	list.refresh()
	var coal: GoodsType = GameTypes.resource_types.get(&"coal")
	var load_cell: String = table.get_root().get_child(0).get_text(VehicleList.Column.LOAD)
	check(load_cell == "%s\n4 %s" % [_load_amounts(on_line, "4"), coal.get_display_text()], "A loaded car shows how full it is and what it carries (%s)" % load_cell)
	var narrow: float = table.get_column_width(VehicleList.Column.LOAD)
	check(on_line.get_inventory().change_stack(&"passenger", 900, 3), "Three passengers get on as well")
	list.refresh()
	await tree.process_frame
	check(table.get_root().get_child(0).get_text(VehicleList.Column.LOAD).contains(", ") and is_equal_approx(table.get_column_width(VehicleList.Column.LOAD), narrow), "More on board makes the table no wider")
	check(DataTable.first_line("IFA H6B\nBus") == "IFA H6B" and DataTable.two_lines("Bus", "") == "Bus", "Sorting looks at the first line; an empty second one is left out")
	_check_details(dialog, list, on_line)
	own.set_player_driving(false)
	own.free()
	list.refresh()
	check(table.get_root().get_child_count() == 1, "A sold car drops out on the next refresh")
	viewport.free()
	on_line.free()
	return true

## Below the table: what the selected vehicle earned and carried, kept up to date by the table's redraws.
func _check_details(dialog: VehiclesDialog, list: VehicleList, car: RoadVehicle3D) -> void:
	var details: VehicleDetails = dialog.get_node("%VehicleDetails")
	var rows: Control = details.get_node("%VehicleRows")
	var title: Label = details.get_node("%VehicleTitle")
	check(not rows.visible and title.text == VehicleDetails.NOTHING_SELECTED, "Nothing selected, no numbers")
	list.select_vehicle(car)
	check(rows.visible and title.text == StopEraser.vehicle_name(car), "The selected vehicle's numbers are shown")
	check(not (details.get_node("%CostLabel") as Label).visible and not (details.get_node("%ProfitLabel") as Label).visible, "Without bought cargo there is only what it earned")
	car.account.earn(340.0, GoodsWaiting.now_minutes())
	car.account.carried_passengers(32, true, GoodsWaiting.now_minutes())
	car.account.carried_passengers(180, false, GoodsWaiting.now_minutes())
	list.refresh()
	check((details.get_node("%IncomeWeek") as Label).text == "340 DM" and (details.get_node("%IncomeTotal") as Label).text == "340 DM", "They follow the vehicle")
	check((details.get_node("%PassengersWeek") as Label).text == "212 (180 changed)" and (details.get_node("%PassengersLabel") as Label).visible, "A feeder shows whom it brought to other vehicles")
	car.account.spend(100.0, GoodsWaiting.now_minutes())
	list.refresh()
	check((details.get_node("%ProfitWeek") as Label).text == "240 DM" and (details.get_node("%ProfitLabel") as Label).visible, "With bought cargo there is a profit")

## "4 / 10": the first line of a car's load.
func _load_amounts(car: RoadVehicle3D, amount: String) -> String:
	return "%s / %s" % [amount, InventoryPresentationHelper.quantity(car.get_inventory().capacity())]

## Scrapping stops the car, takes it off its line, tells listeners and removes it.
func test_scrap() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var car: RoadVehicle3D = _car()
	car.owned_by = OwnerData.of(EnumOwnerKind.INDUSTRY, "VEB Holz", 0.0)
	check(VehicleScrapper.scrap(car) == "This vehicle belongs to VEB Holz." and is_instance_valid(car), "Somebody else's truck can't be scrapped")
	car.owned_by = OwnerData.of(EnumOwnerKind.PLAYER, "Your company", 0.0)
	LineAssignment.assign(car, ring)
	var heard: Array = []
	var listener := func(vehicle: Node, line_num: int) -> void: heard.append([vehicle, line_num, vehicle.line_num, vehicle.plan_execution.running])
	SignalBus.vehicle_scrapped.connect(listener)
	check(VehicleScrapper.scrap(car) == "", "A car can be scrapped")
	SignalBus.vehicle_scrapped.disconnect(listener)
	check(heard.size() == 1 and heard[0][0] == car and heard[0][1] == ring.num, "The signal names the car and its line once")
	check(heard.size() == 1 and heard[0][2] == 0 and not heard[0][3], "By then it has left its line and stopped")
	check(not manager.road_vehicles.has(car) and LineAssignment.vehicles_of(ring).is_empty(), "It is out of the lists at once")
	check(VehicleScrapper.scrap(car) != "", "Scrapping it twice is refused")
	await tree.process_frame
	check(not is_instance_valid(car), "The car is freed at the end of the frame")
	check(VehicleScrapper.scrap(null) != "", "A missing vehicle is refused")
	return true

## The confirmation the radial menu opens: Cancel keeps the car, Scrap removes it.
func test_scrap_confirmation() -> bool:
	var car: RoadVehicle3D = _car()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := MessageConfirmDialog.create("Scrap it?", "Gone for good.", "Scrap", VehicleScrapper.scrap.bind(car), true)
	viewport.add_child(dialog)
	var ok: Button = dialog.get_node("%OkButton")
	check(ok.visible and ok.text == "Scrap" and ok.theme_type_variation == &"DangerButton", "The confirm button is a red Scrap")
	check((dialog.get_node("%Message") as Label).text == "Gone for good.", "The message is shown")
	(dialog.get_node("%CancelButton") as Button).pressed.emit()
	await tree.process_frame
	check(is_instance_valid(car) and manager.road_vehicles.has(car), "Cancel keeps the car")
	dialog = MessageConfirmDialog.create("Scrap it?", "Gone for good.", "Scrap", VehicleScrapper.scrap.bind(car), true)
	viewport.add_child(dialog)
	(dialog.get_node("%OkButton") as Button).pressed.emit()
	await tree.process_frame
	check(not is_instance_valid(car), "Scrap removes the car")
	viewport.free()
	return true

## "Scrap vehicle" in the Vehicles dialog: disabled without a selection, asks once, then scraps.
func test_scrap_from_list() -> bool:
	var keep: RoadVehicle3D = _car()
	var wreck: RoadVehicle3D = _car()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := VehiclesDialog.create()
	viewport.add_child(dialog)
	var list: VehicleList = dialog.get_node("%VehicleList")
	var scrap: Button = dialog.get_node("%ScrapVehicle")
	check(scrap.disabled, "Nothing selected, nothing to scrap")
	list.select_vehicle(wreck)
	check(not scrap.disabled and list.selected_vehicle() == wreck, "Selecting a vehicle allows scrapping it")
	scrap.pressed.emit()
	check(is_instance_valid(wreck) and scrap.text == VehiclesDialog.CONFIRM_TEXT, "The first press only asks")
	list.refresh()
	check(scrap.text == VehiclesDialog.CONFIRM_TEXT, "The periodic refresh keeps the question open")
	list.select_vehicle(keep)
	check(scrap.text == VehiclesDialog.SCRAP_TEXT, "Selecting another vehicle cancels the question")
	list.select_vehicle(wreck)
	scrap.pressed.emit()
	scrap.pressed.emit()
	check(not manager.road_vehicles.has(wreck) and table_rows(list) == 1, "The second press scraps it and the row goes")
	check(scrap.disabled, "With the row gone, the button is disabled again")
	await tree.process_frame
	check(not is_instance_valid(wreck) and is_instance_valid(keep), "Only the scrapped car is freed")
	viewport.free()
	keep.free()
	return true

func table_rows(list: VehicleList) -> int:
	return (list.get_node("%VehiclesTable") as Tree).get_root().get_child_count()

## Rename and remove in the Lines dialog.
func test_line_actions() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var car: RoadVehicle3D = _car()
	LineAssignment.assign(car, ring)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := LinesDialog.create()
	viewport.add_child(dialog)
	var list: LineList = dialog.get_node("%LineList")
	var menu: MenuButton = dialog.get_node("%LineMenu")
	check(menu.disabled, "Nothing selected, no actions")
	list.select_line(ring)
	check(not menu.disabled, "A selected line can be renamed and removed through the ⋯ menu")
	check(menu.get_parent() is SectionHeader and (dialog.get_node("%NewLine") as Node).get_parent() == menu.get_parent(),
		"The line actions sit on the Lines heading's row")
	var input: TextInputDialog = dialog._on_rename_pressed()
	(input.get_node("%TextField") as LineEdit).text = "Harbour"
	input.confirm()
	await tree.process_frame
	var row: TreeItem = (list.get_node("%LinesTable") as Tree).get_root().get_child(0)
	check(ring.line_name == "Harbour" and DataTable.first_line(row.get_text(0)) == "Harbour", "Renaming shows in the open list")
	check(list.selected_line() == ring, "The renamed line stays selected")
	menu.get_popup().id_pressed.emit(LinesDialog.MENU_REMOVE)
	check(lines.get_by_num(ring.num) != null and dialog.menu_text(LinesDialog.MENU_REMOVE) == LinesDialog.CONFIRM_TEXT, "The first pick only asks")
	menu.get_popup().id_pressed.emit(LinesDialog.MENU_REMOVE)
	check(lines.get_by_num(ring.num) == null and car.line_num == 0 and car.plan_execution.running,
		"The second pick removes the line; its car keeps driving")
	check(menu.disabled and dialog.menu_text(LinesDialog.MENU_REMOVE) == LinesDialog.REMOVE_TEXT,
		"With the line gone, the menu is disabled again and back to Remove line")
	viewport.free()
	car.free()
	return true


## A plan of node points `indices` on road 100.
func _nodes_plan(indices: Array[int]) -> RoutePlan:
	var plan := RoutePlan.new()
	for index: int in indices:
		plan.points.append(_node_point(index))
	return plan

## Changing a line's route (Line Manager steps 1 and 2): checked against its vehicles, stored, and
## handed over at once; a driving car carries on to where it was heading, a parked one just gets it.
func test_line_route_update() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var driving: RoadVehicle3D = _car()
	var parked: RoadVehicle3D = _car()
	LineAssignment.assign(driving, ring)
	LineAssignment.assign(parked, ring)
	parked.plan_execution.stop(parked)
	check(driving.plan_execution.running and driving.plan_execution.current_point == 0, "The driving car heads for node 1 first")
	ring.departures[0] = 12.0
	ring.lap_seconds = 90.0

	check(LineRouteUpdate.validate(ring, _nodes_plan([1])) != "", "A one-point route is refused")
	check(LineRouteUpdate.apply(ring, _nodes_plan([1])).begins_with(StopEraser.vehicle_name(driving)) and ring.plan.points.size() == 3,
		"The refusal names the vehicle and the line keeps its route")

	var reordered: RoutePlan = _nodes_plan([2, 1, 3])
	var changed: Array = []
	var listener := func(line: TransitLine) -> void: changed.append(line)
	lines.line_changed.connect(listener)
	check(LineRouteUpdate.apply(ring, reordered) == "", "The new route is accepted")
	lines.line_changed.disconnect(listener)
	check(ring.plan != reordered and RoutePoint.same_place(ring.plan.points[0], reordered.points[0]), "The line stores a copy of it")
	check(changed == [ring], "Lists hear that the line changed")
	check(ring.departures.is_empty() and ring.lap_seconds == 0.0, "The spacing log starts afresh")
	check(driving.plan_execution.running and driving.plan_execution.current_point == 1,
		"The driving car carries on to node 1, now point 2: %d" % driving.plan_execution.current_point)
	check(driving.route_plan.points.size() == 3 and RoutePoint.same_place(driving.route_plan.points[0], _node_point(2)), "It drives the new route")
	check(not parked.plan_execution.running and RoutePoint.same_place(parked.route_plan.points[0], _node_point(2)),
		"The parked car gets the new route without being started")

	# Node 1 leaves the route: the car goes on to the next of its old places still on it, node 3.
	check(LineRouteUpdate.apply(ring, _nodes_plan([2, 3])) == "", "A shorter route is accepted")
	check(driving.plan_execution.current_point == 1 and RoutePoint.same_place(driving.plan_execution.plan_point(1), _node_point(3)),
		"Its target gone, the car heads for node 3, the next old place still on the route")

	var empty: TransitLine = _road_line("Empty")
	check(LineRouteUpdate.validate(empty, _nodes_plan([1, 3])) == "", "Without vehicles the route is checked against all roads")
	check(LineRouteUpdate.validate(empty, _nodes_plan([1])) != "", "and still refused when too short")
	driving.free()
	parked.free()
	return true

## "Edit route…" in the Lines dialog opens the route dialog on the line; saving there changes it.
func test_line_route_dialog() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var car: RoadVehicle3D = _car()
	LineAssignment.assign(car, ring)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var lines_dialog := LinesDialog.create()
	viewport.add_child(lines_dialog)
	var edit: Button = lines_dialog.get_node("%EditRoute")
	check(edit.disabled, "Nothing selected, no route to edit")
	(lines_dialog.get_node("%LineList") as LineList).select_line(ring)
	check(not edit.disabled, "A selected line's route can be edited")
	var dialog: RouteDialog = lines_dialog._on_edit_route_pressed()
	check(dialog != null and dialog.line == ring and dialog.vehicle == null, "The route dialog opens on the line")
	if dialog != null:
		check(not (dialog.get_node("%LineRow") as Control).visible and not (dialog.get_node("%StartButton") as Control).visible,
			"No Runs on and no Start for a line")
		check(dialog.title_text == "Line route · Ring", "Its title names the line: %s" % dialog.title_text)
		check(dialog.plan != ring.plan and dialog.plan.points.size() == 3, "It edits a draft of the line's route")
		dialog.plan.points.remove_at(0)
		check(ring.plan.points.size() == 3, "Editing the draft leaves the line alone")
		dialog._save()
		await tree.process_frame
		check(ring.plan.points.size() == 2 and car.route_plan.points.size() == 2, "Save changes the line and hands the route to its car")
		check(not is_instance_valid(dialog), "and closes the route dialog")
	check(is_instance_valid(lines_dialog), "The Lines dialog stays open")
	viewport.free()
	car.free()
	return true


## "New line…" in the Lines dialog: name and kind, the line is made and selected, and its route opens.
func test_new_line() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var lines_dialog := LinesDialog.create()
	viewport.add_child(lines_dialog)
	check(not (lines_dialog.get_node("%NewLine") as Button).disabled, "A new line can be made at any time")
	var asking: NewLineDialog = lines_dialog._on_new_line_pressed()
	check(asking != null and asking.picked_kind() == EnumInfrDomain.ROAD, "It asks, road first")
	if asking == null:
		viewport.free()
		return true
	(asking.get_node("%LineName") as LineEdit).text = "Harbour"
	asking.select_kind(EnumInfrDomain.TRAM)
	asking.confirm()
	await tree.process_frame
	var made: TransitLine = asking.created if is_instance_valid(asking) else lines.get_all().back()
	check(lines.size() == 1 and made != null and made.line_name == "Harbour" and made.mode == EnumInfrDomain.TRAM,
		"Create makes the tram line Harbour")
	check(made != null and made.plan.points.is_empty(), "It starts without stops")
	check((lines_dialog.get_node("%LineList") as LineList).selected_line() == made, "The new line is selected")
	var route: RouteDialog = null
	for child: Node in tree.root.get_children():
		if child is RouteDialog:
			route = child
	check(route != null and route.line == made, "Its route dialog opens straight away")
	if route != null:
		route.free()

	var duplicate: NewLineDialog = NewLineDialog.create(lines)
	viewport.add_child(duplicate)
	(duplicate.get_node("%LineName") as LineEdit).text = "harbour"
	check(duplicate.submit() != "" and lines.size() == 1, "A name another line has is refused")
	(duplicate.get_node("%LineName") as LineEdit).text = "  "
	check(duplicate.submit() == "" and duplicate.created.display_name() == "Line 2", "Left empty, the line goes by its number")
	viewport.free()
	return true


## The vehicles panel in the Lines dialog: the selected line's vehicles, "Add vehicle…" with its
## picker (vehicles of the kind not on the line), and "Take off line".
func test_line_vehicles() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var harbour: TransitLine = _road_line("Harbour")
	var empty: TransitLine = lines.create(EnumInfrDomain.ROAD, null, "Empty")
	var on_ring: RoadVehicle3D = _car()
	var own: RoadVehicle3D = _car()
	var on_harbour: RoadVehicle3D = _car()
	LineAssignment.assign(on_ring, ring)
	LineAssignment.assign(on_harbour, harbour)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 800)
	tree.root.add_child(viewport)
	var dialog := LinesDialog.create()
	viewport.add_child(dialog)
	var panel: VehicleList = dialog.get_node("%LineVehicles")
	var add: Button = dialog.get_node("%AddVehicle")
	var take_off: Button = dialog.get_node("%TakeOff")
	var rows := func() -> int: return (panel.get_node("%VehiclesTable") as Tree).get_root().get_child_count()
	check(add.disabled and take_off.disabled and rows.call() == 0, "Without a selected line the panel is empty")
	(dialog.get_node("%LineList") as LineList).select_line(ring)
	check(not add.disabled and take_off.disabled, "A selected line can get vehicles; none is selected to take off")
	check((dialog.get_node("%VehiclesHeader") as SectionHeader).title == "Vehicles on Ring" and rows.call() == 1, "The panel lists Ring's car")

	var candidates: Array[Node] = VehiclePickerDialog.candidates(ring)
	check(candidates.has(own) and candidates.has(on_harbour) and not candidates.has(on_ring), "The picker offers the other road vehicles")
	var picker: VehiclePickerDialog = dialog._on_add_vehicle_pressed()
	var picker_list: VehicleList = picker.get_node("%PickerList")
	check((picker.get_node("%OkButton") as Button).disabled, "Nothing picked, nothing to put on the line")
	picker_list.select_vehicle(own)
	check(not (picker.get_node("%OkButton") as Button).disabled, "A picked vehicle can go on the line")
	picker.confirm()
	await tree.process_frame
	check(own.line_num == ring.num and own.plan_execution.running, "Put on line: the car runs on Ring")
	check(rows.call() == 2, "The panel lists both cars")

	var refused := VehiclePickerDialog.create(empty)
	viewport.add_child(refused)
	(refused.get_node("%PickerList") as VehicleList).select_vehicle(on_harbour)
	check(refused.submit() != "" and on_harbour.line_num == harbour.num, "A line without a route takes nobody; the car stays where it was")
	refused.free()

	panel.select_vehicle(on_ring)
	check(not take_off.disabled, "A listed car can be taken off")
	take_off.pressed.emit()
	check(on_ring.line_num == 0 and on_ring.plan_execution.running, "Taken off, the car keeps driving on its own")
	check(rows.call() == 1 and take_off.disabled, "It leaves the panel")
	viewport.free()
	for car: RoadVehicle3D in [on_ring, own, on_harbour]:
		car.free()
	return true


## The colour button in the Lines dialog: shows the selected line's colour, offers the generated
## colours as presets, and picking stores the colour and redraws the swatch.
func test_line_color() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 800)
	tree.root.add_child(viewport)
	var dialog := LinesDialog.create()
	viewport.add_child(dialog)
	var button: ColorPickerButton = dialog.get_node("%LineColor")
	check(button.disabled, "Nothing selected, no colour to pick")
	var list: LineList = dialog.get_node("%LineList")
	list.select_line(ring)
	check(not button.disabled and button.color.is_equal_approx(ring.color), "The button shows Ring's colour")
	check(button.get_picker().get_presets().has(LineColors.for_number(2)), "The generated line colours are presets")
	var picked := Color(0.3, 0.8, 0.5)
	button.color_changed.emit(picked)
	check(ring.color.is_equal_approx(picked), "Picking stores the colour on the line")
	var row: TreeItem = (list.get_node("%LinesTable") as Tree).get_root().get_child(0)
	check(row.get_icon(LineList.Column.NAME) == LineColors.swatch(picked), "The list shows the new swatch")
	check(list.selected_line() == ring, "Ring stays selected")
	viewport.free()
	return true


## "Set line" from inside the vehicle (lines 6g): the picker lists the lines the car can join, puts it
## on the picked one, and offers "Take off" once it runs on a line.
func test_line_picker() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var harbour: TransitLine = _road_line("Harbour")
	var trams: TransitLine = lines.create(EnumInfrDomain.TRAM, null, "Tram 1")
	var car: RoadVehicle3D = _car()
	check(LinePickerDialog.joinable(ring, EnumInfrDomain.ROAD, 0) and not LinePickerDialog.joinable(trams, EnumInfrDomain.ROAD, 0)
		and not LinePickerDialog.joinable(ring, EnumInfrDomain.ROAD, ring.num), "A car may join road lines, not tram lines or its own line")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 800)
	tree.root.add_child(viewport)

	var picker := LinePickerDialog.create(car)
	viewport.add_child(picker)
	var list: LineList = picker.get_node("%PickerList")
	var rows: int = (list.get_node("%LinesTable") as Tree).get_root().get_child_count()
	check(rows == 2, "The picker lists the two road lines, not the tram line: %d" % rows)
	check((list.get_node("%LinesTable") as Tree).columns == 3, "It leaves out the money")
	check(not (picker.get_node("%LeaveButton") as Button).visible, "A car on no line has nothing to take off")
	check((picker.get_node("%OkButton") as Button).disabled, "Nothing picked, nothing to join")
	list.select_line(ring)
	picker.confirm()
	await tree.process_frame
	check(car.line_num == ring.num and car.plan_execution.running, "Put on line: the car runs on Ring")

	var again := LinePickerDialog.create(car)
	viewport.add_child(again)
	var leave: Button = again.get_node("%LeaveButton")
	rows = ((again.get_node("%PickerList") as LineList).get_node("%LinesTable") as Tree).get_root().get_child_count()
	check(leave.visible and leave.text == "Take off Ring" and rows == 1, "On Ring, the picker offers Harbour and taking it off Ring")
	leave.pressed.emit()
	await tree.process_frame
	check(car.line_num == 0 and not car.plan_execution.running, "Taken off: the empty car is the player's own again")
	viewport.free()
	car.free()
	return true
