extends RefCounted
## ResidenceDialog: clicking a house shows its kind, town, residents and its station with the stops in
## reach. The other way round, a station's Coverage tab shows how many people live in its homes. No map: a town, houses and a station are made here; GlobalState is put back afterwards.

var tree: SceneTree
var passed: int = 0
var failed: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(context: SceneTree) -> int:
	tree = context
	GameTypes.ensure_initialized()
	var old_towns: Array[TownData] = GlobalState.towns
	var old_mode: Enums.UiMode = UiState.ui_mode
	for test: Callable in [_test_population, _test_connected, _test_unconnected, _test_open_station, _test_station_residents, _test_click]:
		if await test.call() != true:
			check(false, "%s aborted" % test.get_method())
	GlobalState.towns = old_towns
	UiState.ui_mode = old_mode
	print("Residence dialog tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1


#region Fixture
## A house of 6 + 2 people in a new town "Dolinsk", the only town of the session.
func _house() -> ResidenceBuildingData:
	var town := TownData.new()
	town.town_name = "Dolinsk"
	GlobalState.towns = [town] as Array[TownData]
	var type := ResBldType.new("test_house", "Village House", 6)
	type.pops = [6, 2] as Array[int]
	var house := ResidenceBuildingData.new(town.num, type)
	# The constructor registers every house in the session; this one is only for the test.
	GlobalState.res_blds.erase(house)
	return house

## Station "Dolinsk-HBF" with a rail and a road stop, both in reach of `house`.
func _connect(house: ResidenceBuildingData) -> InterchangeData:
	var station := InterchangeData.new()
	station.town_name = "Dolinsk"
	station.interchange_name = "HBF"
	for stop: AbstractStation in [RailStationData.new(), RoadStationData.new()]:
		stop.interchange = station
		station.stops.append(stop)
	house.connected_interchange = station
	house.reachable_stops.assign(station.stops)
	return station
#endregion


## Both population groups count; a house without a type is empty.
func _test_population() -> bool:
	var house := _house()
	check(house.population() == 8, "6 + 2 people: %d" % house.population())
	house.bld_type = null
	check(house.population() == 0, "Nobody lives in a house without a type")
	return true


func _test_connected() -> bool:
	var house := _house()
	var station := _connect(house)
	var dialog := ResidenceDialog.create(house)
	tree.root.add_child(dialog)
	await tree.process_frame
	check((dialog.get_node("%Headline") as Label).text == "Village House", "Headed with the kind of house")
	check((dialog.get_node("%TownValue") as Label).text == "Dolinsk", "Its town")
	check((dialog.get_node("%ResidentsValue") as Label).text == "8", "Its residents")
	check((dialog.get_node("%StationName") as Label).text == "Dolinsk-HBF", "Its station")
	var stops: ItemList = dialog.get_node("%ReachableStops")
	check(stops.item_count == 2, "Both stops in reach: %d" % stops.item_count)
	if stops.item_count == 2:
		check(stops.get_item_text(0) == StationStopsList.describe(station.stops[0])
			and stops.get_item_text(0).contains("rail"), "The rail stop first: %s" % stops.get_item_text(0))
		check(stops.get_item_text(1).begins_with("Road stop"), "Then the road stop: %s" % stops.get_item_text(1))
	check(not (dialog.get_node("%NoStation") as Label).visible, "No note about a missing station")
	dialog.free()
	return true


func _test_unconnected() -> bool:
	var house := _house()
	GlobalState.towns = [] as Array[TownData]
	var dialog := ResidenceDialog.create(house)
	tree.root.add_child(dialog)
	await tree.process_frame
	check((dialog.get_node("%NoStation") as Label).visible, "Says that no station is in reach")
	check(not (dialog.get_node("%ReachableStops") as ItemList).visible
		and not (dialog.get_node("%StationName") as Label).visible, "No empty station or list")
	check((dialog.get_node("%ShowStation") as Button).disabled and dialog.chosen_stop() == null,
		"Without a station there is nothing to open")
	check((dialog.get_node("%TownValue") as Label).text == "—", "A dash for an unknown town")
	dialog.free()
	return true


## A double-click on a stop, or "Show station…", opens the station dialog on top; closing it returns
## here with the station read again, as a stop may have been removed there.
func _test_open_station() -> bool:
	var house := _house()
	var station := _connect(house)
	var dialog := ResidenceDialog.create(house)
	tree.root.add_child(dialog)
	await tree.process_frame
	var stops: ItemList = dialog.get_node("%ReachableStops")
	var button: Button = dialog.get_node("%ShowStation")

	check(not button.disabled, "The station can be opened")
	button.pressed.emit()
	var opened := UiState.current_diag as StationInfoDialog
	check(opened != null and opened.stop == station.stops[0], "Nothing selected: opens at the nearest stop")
	if opened != null:
		opened.close_all()
		await tree.process_frame
	check(UiState.current_diag == dialog, "Closing it returns to the house")

	stops.select(1)
	check(dialog.chosen_stop() == station.stops[1], "The button follows the selected stop")
	stops.item_activated.emit(1)
	opened = UiState.current_diag as StationInfoDialog
	check(opened != null and opened.stop == station.stops[1], "A double-click opens that stop")
	# As if the player had removed the station there.
	house.connected_interchange = null
	house.reachable_stops.clear()
	if opened != null:
		opened.close_all()
		await tree.process_frame
	check((dialog.get_node("%NoStation") as Label).visible and button.disabled, "A removed station is gone from the house")
	dialog.free()
	return true


## The Coverage tab of the station dialog adds up the residents of the connected homes.
func _test_station_residents() -> bool:
	check(StationCoverageList.homes_label(12, 340) == "12 homes · 340 residents", "Homes and residents")
	check(StationCoverageList.homes_label(1, 1) == "1 home · 1 resident", "One of each")
	check(StationCoverageList.homes_label(0, 0) == "No connected homes", "None at all")

	var house := _house()
	var station := _connect(house)
	var views: Array[Residence3D] = []
	for index: int in range(3):
		var view := Residence3D.new()
		# The third home has no data yet: it counts as a home, but nobody lives there.
		if index < 2:
			view.res_bld_obj = house
		views.append(view)
		station.connections.connect_house(view)
	check(station.connections.residents() == 16, "Two homes of 8 people: %d" % station.connections.residents())
	var dialog := StationInfoDialog.create(station.stops[0])
	tree.root.add_child(dialog)
	await tree.process_frame
	var coverage: ItemList = dialog.get_node("%Coverage")
	check(coverage.get_item_text(0) == "3 homes · 16 residents", "The tab shows both: %s" % coverage.get_item_text(0))
	dialog.free()
	for view: Residence3D in views:
		view.free()
	return true


## A click on the house's body opens its dialog, but not while building tracks or roads.
func _test_click() -> bool:
	var view := Residence3D.new()
	view.res_bld_obj = _house()
	var body := ClickableCollider.new()
	view.add_child(body)
	tree.root.add_child(view)
	var handler := BaseEntityClickHandler.new()
	tree.root.add_child(handler)

	UiState.ui_mode = Enums.UiMode.BUILD_INFR
	handler.handle_click(body)
	check(UiState.current_diag == null, "No dialog while building")

	for mode: Enums.UiMode in Enums.UiMode.values():
		if mode != Enums.UiMode.BUILD_INFR:
			UiState.ui_mode = mode
			break
	check(handler.handle_click(body), "The click is handled")
	var dialog := UiState.current_diag as ResidenceDialog
	check(dialog != null and dialog.residence == view.res_bld_obj, "It opens the dialog of that house")
	check(not handler.handle_click(body), "No second dialog on top")
	if dialog != null:
		dialog.free()

	view.res_bld_obj = null
	check(not handler.handle_click(body) and UiState.current_diag == null, "A house without data opens nothing")
	handler.free()
	view.free()
	return true
