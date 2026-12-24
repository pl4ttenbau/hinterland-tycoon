extends RefCounted
## The Passengers tab of the WorldDialog: UnservedTripList's rows (from, to, passengers, why), their order, the town
## filter, the redraw on the timer, the links to the towns and the way back from a town's window. How failed trips are counted is tested in
## passenger_spawning_suite.gd.
##
## No map: three towns and their failed trips are made here and put into the session for the run.

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var viewport: SubViewport
var barth: TownData = TownData.of("Barth", Vector2.ZERO)
var velgast: TownData = TownData.of("Velgast", Vector2.ZERO)
var aniva: TownData = TownData.of("Aniva", Vector2.ZERO)

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	var old_towns: Array[TownData] = GlobalState.towns
	var old_trips: UnservedTrips = Managers.unserved_trips
	GlobalState.towns = [velgast, barth, aniva] as Array[TownData]
	viewport = SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	for test: StringName in [&"test_rows", &"test_order", &"test_tab", &"test_links", &"test_town_button", &"test_no_session"]:
		Managers.unserved_trips = UnservedTrips.new()
		if await call(test) != true:
			check(false, "%s aborted" % test)
	viewport.free()
	Managers.unserved_trips = old_trips
	GlobalState.towns = old_towns
	print("Unserved trip list tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## The WorldDialog, opened on its Passengers tab.
func _open_dialog() -> WorldDialog:
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	(dialog.get_node("%Tabs") as CategoryTabs).current_tab = WorldDialog.Page.PASSENGERS
	return dialog

func test_rows() -> bool:
	var trip := UnservedTrip.new(barth, velgast, UnservedTrip.Reason.NO_LINE)
	trip.by_day = {1: 4, 2: 8}
	check(UnservedTripList.row(trip) == PackedStringArray(["Barth", "Velgast", "12", "No line goes there"]), "Row: %s" % [UnservedTripList.row(trip)])
	for reason: UnservedTrip.Reason in UnservedTrip.Reason.values():
		check(reason == UnservedTrip.Reason.NONE or UnservedTripList.REASONS.has(reason), "Reason %d has a text" % reason)
	return true

## Most passengers first, equal ones by name, whatever order they were counted in.
func test_order() -> bool:
	var trips: UnservedTrips = Managers.unserved_trips
	trips.record(velgast, barth, UnservedTrip.Reason.WAITED, 1)
	trips.record(barth, velgast, UnservedTrip.Reason.WAITED, 1)
	trips.record(barth, aniva, UnservedTrip.Reason.WAITED, 1)
	trips.record(velgast, aniva, UnservedTrip.Reason.WAITED, 2)
	var names: Array[String] = []
	for trip: UnservedTrip in trips.get_all():
		names.append("%s-%s" % [trip.from.town_name, trip.to.town_name])
	check(names == (["Velgast-Aniva", "Barth-Aniva", "Barth-Velgast", "Velgast-Barth"] as Array[String]), "Order: %s" % [names])
	return true

func test_tab() -> bool:
	var trips: UnservedTrips = Managers.unserved_trips
	trips.record(barth, velgast, UnservedTrip.Reason.NO_LINE, 3)
	trips.record(aniva, barth, UnservedTrip.Reason.NO_STATION_FROM, 5)
	var dialog: WorldDialog = _open_dialog()
	await tree.process_frame
	var tab: PassengersTab = dialog.get_node("%Passengers")
	check((dialog.get_node("%Pages") as TabContainer).get_current_tab_control() == tab, "The third tab shows the passengers")
	var filter: OptionButton = tab.get_node("%TownFilter")
	var list: UnservedTripList = tab.get_node("%UnservedTripList")
	var table: Tree = list.get_node("%TripsTable")
	var note: Label = list.get_node("%NoTrips")
	var timer: Timer = list.get_node("%RefreshTimer")
	var first := func() -> String: return table.get_root().get_child(0).get_text(UnservedTripList.Column.FROM)
	check(table.get_root().get_child_count() == 2 and first.call() == "Aniva", "Both trips, the five from Aniva first")

	var choices: Array[String] = []
	for index: int in range(filter.item_count):
		choices.append(filter.get_item_text(index))
	check(choices == (["All towns", "Aniva", "Barth", "Velgast"] as Array[String]), "The filter offers the towns by name: %s" % [choices])
	filter.select(3)
	filter.item_selected.emit(3)
	check(table.get_root().get_child_count() == 1 and first.call() == "Barth", "Velgast: only the trip that goes there")
	tab.filter_by(barth)
	check(filter.selected == 2 and table.get_root().get_child_count() == 2, "Barth: one trip from it, one to it")
	tab.filter_by(null)
	check(filter.selected == 0 and table.get_root().get_child_count() == 2, "All towns again")

	check(not timer.is_stopped(), "While shown it redraws itself")
	trips.record(barth, velgast, UnservedTrip.Reason.NO_LINE, 4)
	timer.timeout.emit()
	check(first.call() == "Barth", "Seven now want to go from Barth to Velgast: they move to the top")

	Managers.unserved_trips = UnservedTrips.new()
	tab.filter_by(velgast)
	check(note.visible and not table.visible and note.text == "No unserved trips from or to Velgast in the last 3 days.", "Nothing to show: %s" % note.text)
	viewport.remove_child(dialog)
	dialog.free()
	return true

func test_links() -> bool:
	Managers.unserved_trips.record(barth, velgast, UnservedTrip.Reason.WAITED, 1)
	var dialog: WorldDialog = _open_dialog()
	await tree.process_frame
	var list: UnservedTripList = dialog.get_node("%Passengers").get_node("%UnservedTripList")
	var row: TreeItem = (list.get_node("%TripsTable") as Tree).get_root().get_child(0)
	for column: int in [UnservedTripList.Column.FROM, UnservedTripList.Column.TO]:
		list._click_cell(row, column)
		var screen: TownDialog = UiState.current_diag as TownDialog
		var expected: TownData = barth if column == UnservedTripList.Column.FROM else velgast
		check(screen != null and screen.town == expected, "A click on %s opens its screen" % expected.town_name)
		if screen != null:
			screen.close_all()
			await tree.process_frame
	list._click_cell(row, UnservedTripList.Column.REASON)
	check(UiState.current_diag == dialog, "Closing it returns to the list; other cells open nothing")
	viewport.remove_child(dialog)
	dialog.free()
	return true

## "Unserved trips…" in a town's window closes it and shows the tab, filtered to that town: in the WorldDialog
## underneath if there is one, else in a new one.
func test_town_button() -> bool:
	Managers.unserved_trips.record(barth, velgast, UnservedTrip.Reason.WAITED, 1)
	Managers.unserved_trips.record(barth, aniva, UnservedTrip.Reason.WAITED, 1)
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	var screen: TownDialog = (dialog.get_node("%Towns") as TownsTab).show_town(velgast)
	(screen.get_node("%UnservedTrips") as Button).pressed.emit()
	await tree.process_frame
	check(not is_instance_valid(screen) and UiState.current_diag == dialog, "The town's window closes, the same world dialog is back")
	_check_filtered(dialog)
	viewport.remove_child(dialog)
	dialog.free()

	screen = TownDialog.create(velgast)
	viewport.add_child(screen)
	(screen.get_node("%UnservedTrips") as Button).pressed.emit()
	await tree.process_frame
	dialog = UiState.current_diag as WorldDialog
	check(dialog != null, "Without a world dialog, one opens")
	if dialog != null:
		_check_filtered(dialog)
		dialog.free()
	return true

func _check_filtered(dialog: WorldDialog) -> void:
	var tab: PassengersTab = dialog.get_node("%Passengers")
	var table: Tree = tab.get_node("%UnservedTripList").get_node("%TripsTable")
	check((dialog.get_node("%Pages") as TabContainer).get_current_tab_control() == tab, "It shows the Passengers tab")
	check((tab.get_node("%TownFilter") as OptionButton).text == "Velgast" and table.get_root().get_child_count() == 1, "with only Velgast's trip")

func test_no_session() -> bool:
	Managers.unserved_trips = null
	var dialog: WorldDialog = _open_dialog()
	await tree.process_frame
	check(dialog.get_node("%Passengers/%UnservedTripList/%NoTrips").visible, "Without a session the list is empty")
	viewport.remove_child(dialog)
	dialog.free()
	return true
