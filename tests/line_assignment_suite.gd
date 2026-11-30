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
	for test: StringName in [&"test_assign", &"test_refused", &"test_release", &"test_remove_line", &"test_freed_vehicle", &"test_route_dialog", &"test_lines_dialog", &"test_vehicles_dialog", &"test_scrap", &"test_scrap_confirmation", &"test_scrap_from_list", &"test_line_actions"]:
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

## The route dialog's "Runs on": make a line from the own route, start on it, reopen, go back.
func test_route_dialog() -> bool:
	var car: RoadVehicle3D = _car()
	car.route_plan.points.assign([_node_point(1), _node_point(2), _node_point(3)])
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := RouteDialog.create(car)
	viewport.add_child(dialog)
	var picker: OptionButton = dialog.get_node("%Line")
	var editor: RoutePointsEditor = dialog.get_node("%Route points")
	check((dialog.get_node("%LineRow") as Control).visible and picker.get_item_text(0) == "Own route", "A car is offered 'Own route'")
	var before: int = lines.size()
	(dialog.get_node("%NewLine") as Button).pressed.emit()
	check(lines.size() == before + 1 and dialog.picked_line() != null, "New line from route makes a line and picks it")
	var line: TransitLine = dialog.picked_line()
	check(line.plan.points.size() == 3 and line.mode == EnumInfrDomain.ROAD, "The line takes the route and the car's kind")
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
		check(rows[0].get_text(0) == "Ring" and rows[0].get_text(1) == "Buses and trucks" and rows[0].get_text(3) == "1",
			"The bus line shows its kind and its car")
		check(rows[1].get_text(0) == "Harbour" and rows[1].get_text(1) == "Trams" and rows[1].get_text(2) == "0",
			"The tram line shows its kind and no stops")
	store.remove(ring.num)
	check(table.get_root().get_child_count() == 1, "A removed line drops out of the open dialog")
	check(LineList.row(ring, 3)[2] == "0" and LineList.row(ring, 3)[3] == "3", "Node points are no stops; the vehicle count is shown")
	viewport.free()
	car.free()
	return true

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
		check(rows[0].get_text(0) == StopEraser.vehicle_name(on_line) and rows[0].get_text(1) in ["Bus", "Truck"],
			"A row names the vehicle and its kind: %s, %s" % [rows[0].get_text(0), rows[0].get_text(1)])
		check(rows[0].get_text(2) == "Ring" and rows[0].get_text(3) == on_line.plan_execution.status,
			"A car on a line shows the line and its route status")
		check(rows[1].get_text(2) == "Own route" and rows[1].get_text(3) == "Driven by you", "A car the player drives says so")
	own.set_player_driving(false)
	own.free()
	list.refresh()
	check(table.get_root().get_child_count() == 1, "A sold car drops out on the next refresh")
	viewport.free()
	on_line.free()
	return true

## Scrapping stops the car, takes it off its line, tells listeners and removes it.
func test_scrap() -> bool:
	lines = LineStore.new()
	Managers.lines = lines
	var ring: TransitLine = _road_line("Ring")
	var car: RoadVehicle3D = _car()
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
	var rename: Button = dialog.get_node("%RenameLine")
	var remove: Button = dialog.get_node("%RemoveLine")
	check(rename.disabled and remove.disabled, "Nothing selected, no actions")
	list.select_line(ring)
	check(not rename.disabled and not remove.disabled, "A selected line can be renamed and removed")
	var input: TextInputDialog = dialog._on_rename_pressed()
	(input.get_node("%TextField") as LineEdit).text = "Harbour"
	input.confirm()
	await tree.process_frame
	var row: TreeItem = (list.get_node("%LinesTable") as Tree).get_root().get_child(0)
	check(ring.line_name == "Harbour" and row.get_text(0) == "Harbour", "Renaming shows in the open list")
	check(list.selected_line() == ring, "The renamed line stays selected")
	remove.pressed.emit()
	check(lines.get_by_num(ring.num) != null and remove.text == LinesDialog.CONFIRM_TEXT, "The first press only asks")
	remove.pressed.emit()
	check(lines.get_by_num(ring.num) == null and car.line_num == 0 and car.plan_execution.running,
		"The second press removes the line; its car keeps driving")
	check(remove.disabled, "With the line gone, the buttons are disabled again")
	viewport.free()
	car.free()
	return true
