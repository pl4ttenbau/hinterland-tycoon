extends RefCounted
## Town list (lines plan 7d-1a): TownStationsFinder counts a town's interchanges and the passengers waiting
## there; TownList shows one row per town and redraws on its refresh timer. M opens the
## WorldDialog, whose Towns tab (TownsTab) shows the session's towns. 7d-2a: "Show town…" or activating a row opens the
## TownDialog on top. 7d-2b: the town screen lists the town's stations (TownStationList). 7d-2c: and
## shows its figures (TownFigures), refreshed on the station list's tick. Activating a station opens its
## StationInfoDialog on top.
##
## No map: towns and interchanges are made here and given to the list (use_given). Only test_dialog
## sets GlobalState.towns, as the dialog's list reads the session, and puts the old list back.

var passed: int = 0
var failures: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	for test: StringName in [&"test_town_stations", &"test_rows", &"test_list", &"test_sorting", &"test_calm_redraw", &"test_wheel", &"test_key", &"test_dialog", &"test_open_town", &"test_station_rows", &"test_station_list", &"test_figure_values", &"test_connected_share", &"test_figures_on_screen", &"test_open_station", &"test_pick_stop"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)
	print("Town list tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _town(town_name: String) -> TownData:
	var town := TownData.new()
	town.town_name = town_name
	return town

## An interchange of `town` (null: of no town) with `waiting` passengers, all bound for interchange 900.
func _interchange(town: TownData, waiting: int) -> InterchangeData:
	var interchange := InterchangeData.new()
	interchange.connected_town = town
	if waiting > 0:
		check(interchange.inventory.change_stack(&"passenger", 900, waiting), "%d passengers wait" % waiting)
	return interchange
#endregion

func test_town_stations() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var korsakov: TownData = _town("Korsakov")
	var station: InterchangeData = _interchange(js, 3)
	# Passengers bound for two places still count as one total.
	check(station.inventory.change_stack(&"passenger", 901, 2), "Two more wait for elsewhere")
	var depot: InterchangeData = _interchange(js, 0)
	var nowhere: InterchangeData = _interchange(null, 7)
	var all: Array[InterchangeData] = [station, nowhere, depot]

	check(TownStationsFinder.of(js, all) == ([station, depot] as Array[InterchangeData]), "JS has its two stations, in order")
	check(TownStationsFinder.of(korsakov, all).is_empty() and TownStationsFinder.of(null, all).is_empty(), "Korsakov and no town have none")
	check(TownStationsFinder.waiting(station) == 5, "Five wait at the station: %d" % TownStationsFinder.waiting(station))
	check(TownStationsFinder.waiting(depot) == 0 and TownStationsFinder.waiting(null) == 0, "Nobody waits at an empty or missing one")
	check(TownStationsFinder.waiting_in(js, all) == 5, "Five wait in JS; the 7 at no town's station don't count")
	check(TownStationsFinder.waiting_in(korsakov, all) == 0, "Nobody waits in Korsakov")
	return true

func test_rows() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var all: Array[InterchangeData] = [_interchange(js, 4), _interchange(js, 0)]
	check(TownList.row(js, all) == PackedStringArray(["Jushno-Sachalinsk", "2", "4", "—"]), "Row: %s" % [TownList.row(js, all)])
	check(TownList.row(_town("Dolinsk"), all) == PackedStringArray(["Dolinsk", "0", "0", "—"]), "A town without stations")

	var names: Array[String] = []
	var towns: Array[TownData] = [_town("town 10"), null, _town("Korsakov"), _town("Town 2"), _town("aniva")]
	for town: TownData in TownList.sorted(towns):
		names.append(town.town_name)
	check(names == ["aniva", "Korsakov", "Town 2", "town 10"], "Sorted by name, case and numbers as read: %s" % [names])
	return true

func test_list() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var korsakov: TownData = _town("Korsakov")
	var station: InterchangeData = _interchange(js, 3)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	tree.root.add_child(viewport)
	var list: TownList = (load("res://scenes/ui/dialogs/towns/town_list.tscn") as PackedScene).instantiate()
	list.use_given = true
	list.towns = [korsakov, js] as Array[TownData]
	list.interchanges = [station, _interchange(korsakov, 0)] as Array[InterchangeData]
	viewport.add_child(list)
	await tree.process_frame

	var table: Tree = list.get_node("%TownsTable")
	var timer: Timer = list.get_node("%RefreshTimer")
	var rows: Array[TreeItem] = table.get_root().get_children()
	check(rows.size() == 2, "One row per town: %d" % rows.size())
	check(rows[0].get_text(TownList.Column.NAME) == "Jushno-Sachalinsk" and rows[0].get_text(TownList.Column.STATIONS) == "1"
		and rows[0].get_text(TownList.Column.WAITING) == "3", "JS first: 1 station, 3 waiting")
	check(rows[1].get_text(TownList.Column.NAME) == "Korsakov" and rows[1].get_text(TownList.Column.WAITING) == "0", "Then Korsakov, nobody waiting")
	check(not list.get_node("%NoTowns").visible, "No empty note with towns")
	check(is_equal_approx(timer.wait_time, TownList.REFRESH_SECONDS) and not timer.is_stopped(), "Refresh timer runs while shown")

	var picked: Array[TownData] = []
	list.town_selected.connect(func(town: TownData) -> void: picked.append(town))
	list.select_town(js)
	check(list.selected_town() == js and picked == ([js] as Array[TownData]), "Selecting JS reports it")

	# More passengers arrive; the next tick shows them and keeps JS selected without a new report.
	check(station.inventory.change_stack(&"passenger", 900, 5), "Five more arrive")
	check(table.get_root().get_child(0).get_text(TownList.Column.WAITING) == "3", "Not shown before the tick")
	timer.timeout.emit()
	var first: TreeItem = table.get_root().get_child(0)
	check(first.get_text(TownList.Column.WAITING) == "8", "The tick shows 8 waiting: %s" % first.get_text(TownList.Column.WAITING))
	check(table.get_selected() == first and picked.size() == 1, "JS stays selected, no new report")

	# The map changes: JS is gone, so the selection is lost and reported.
	list.towns = [korsakov] as Array[TownData]
	list.refresh()
	check(list.selected_town() == null and picked.back() == null, "Losing JS reports no selection")

	list.hide()
	check(timer.is_stopped(), "Hidden, the list stops counting")
	list.towns = [] as Array[TownData]
	list.show()
	check(not timer.is_stopped() and list.get_node("%NoTowns").visible and not table.visible, "Shown again: counts, and says there are no towns")

	viewport.queue_free()
	await tree.process_frame
	return true

# A click on a column header sorts (DataTable): numbers highest first, then turned around, then the list's
# own order again. Equal rows stay in the list's order; the selection and the order survive a redraw.
func test_sorting() -> bool:
	var aniva: TownData = _town("Aniva")
	var korsakov: TownData = _town("Korsakov")
	var nevelsk: TownData = _town("Nevelsk")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	tree.root.add_child(viewport)
	var list: TownList = (load("res://scenes/ui/dialogs/towns/town_list.tscn") as PackedScene).instantiate()
	list.use_given = true
	list.towns = [nevelsk, korsakov, aniva, _town("Dolinsk")] as Array[TownData]
	list.interchanges = [_interchange(korsakov, 9), _interchange(nevelsk, 10)] as Array[InterchangeData]
	viewport.add_child(list)
	await tree.process_frame

	var table: Tree = list.get_node("%TownsTable")
	var names := func() -> Array[String]:
		var shown: Array[String] = []
		for item: TreeItem in table.get_root().get_children():
			shown.append(item.get_text(TownList.Column.NAME))
		return shown
	var by_name: Array[String] = ["Aniva", "Dolinsk", "Korsakov", "Nevelsk"]
	list.select_town(korsakov)
	table.column_title_clicked.emit(TownList.Column.WAITING, MOUSE_BUTTON_LEFT)
	check(names.call() == (["Nevelsk", "Korsakov", "Aniva", "Dolinsk"] as Array[String]), "Most waiting first, 10 before 9: %s" % [names.call()])
	check(table.get_column_title(TownList.Column.WAITING) == "Waiting ↓", "The header shows the order")
	list.refresh()
	check(names.call()[0] == "Nevelsk" and list.selected_town() == korsakov and table.get_selected().get_text(0) == "Korsakov",
		"A redraw keeps the order and the selection")
	table.column_title_clicked.emit(TownList.Column.WAITING, MOUSE_BUTTON_LEFT)
	check(names.call() == (["Aniva", "Dolinsk", "Korsakov", "Nevelsk"] as Array[String]), "Turned around: fewest first: %s" % [names.call()])
	table.column_title_clicked.emit(TownList.Column.WAITING, MOUSE_BUTTON_LEFT)
	check(names.call() == by_name and table.get_column_title(TownList.Column.WAITING) == "Waiting", "The third click goes back to the list's order")
	table.column_title_clicked.emit(TownList.Column.NAME, MOUSE_BUTTON_LEFT)
	check(names.call() == by_name, "Names start with A")
	table.column_title_clicked.emit(TownList.Column.NAME, MOUSE_BUTTON_LEFT)
	check(names.call()[0] == "Nevelsk", "and turn around to Z")
	table.column_title_clicked.emit(TownList.Column.STATIONS, MOUSE_BUTTON_RIGHT)
	check(names.call()[0] == "Nevelsk" and table.get_column_title(TownList.Column.STATIONS) == "Stations", "Only the left button sorts")
	viewport.free()
	return true

# A redraw keeps the rows and only changes them (DataTable). Under the mouse they also keep their places.
func test_calm_redraw() -> bool:
	var aniva: TownData = _town("Aniva")
	var korsakov: TownData = _town("Korsakov")
	var nevelsk: TownData = _town("Nevelsk")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	tree.root.add_child(viewport)
	var list: TownList = (load("res://scenes/ui/dialogs/towns/town_list.tscn") as PackedScene).instantiate()
	list.use_given = true
	var at_aniva: InterchangeData = _interchange(aniva, 2)
	list.towns = [aniva, korsakov, nevelsk] as Array[TownData]
	list.interchanges = [at_aniva, _interchange(korsakov, 5)] as Array[InterchangeData]
	viewport.add_child(list)
	await tree.process_frame

	var table: Tree = list.get_node("%TownsTable")
	var timer: Timer = list.get_node("%RefreshTimer")
	var names := func() -> Array[String]:
		var shown: Array[String] = []
		for item: TreeItem in table.get_root().get_children():
			shown.append(item.get_text(TownList.Column.NAME))
		return shown
	table.column_title_clicked.emit(TownList.Column.WAITING, MOUSE_BUTTON_LEFT)
	check(names.call() == (["Korsakov", "Aniva", "Nevelsk"] as Array[String]), "Most waiting first: %s" % [names.call()])
	var row: TreeItem = table.get_root().get_child(1)
	list.select_town(aniva)

	table.mouse_entered.emit()
	check(at_aniva.inventory.change_stack(&"passenger", 900, 7), "Seven more arrive in Aniva")
	list.towns.append(_town("Dolinsk"))
	timer.timeout.emit()
	check(names.call() == (["Korsakov", "Aniva", "Nevelsk", "Dolinsk"] as Array[String]), "Under the mouse no row moves, new ones come last: %s" % [names.call()])
	check(is_instance_valid(row) and row == table.get_root().get_child(1) and row.get_text(TownList.Column.WAITING) == "9", "The same row shows the new number")

	table.mouse_exited.emit()
	timer.timeout.emit()
	check(names.call()[0] == "Aniva" and table.get_root().get_child(0) == row, "Without the mouse the row moves to its place: %s" % [names.call()])
	check(table.get_selected() == row and list.selected_town() == aniva, "and stays selected")

	list.towns.erase(korsakov)
	list.refresh()
	check(not names.call().has("Korsakov") and table.get_root().get_child_count() == 3, "A town that is gone loses its row: %s" % [names.call()])
	check(is_instance_valid(row) and table.get_selected() == row, "The others keep theirs")
	viewport.free()
	return true

# The mouse wheel glides (DataTable): not there at once, but after GLIDE_SECONDS; clicks add up.
func test_wheel() -> bool:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	tree.root.add_child(viewport)
	var list: TownList = (load("res://scenes/ui/dialogs/towns/town_list.tscn") as PackedScene).instantiate()
	list.use_given = true
	for num: int in range(100):
		list.towns.append(_town("Town %d" % num))
	viewport.add_child(list)
	list.size = Vector2(700, 400)
	for frame: int in range(3):
		await tree.process_frame

	var table: Tree = list.get_node("%TownsTable")
	var bar: VScrollBar = list._scroll_bar()
	check(bar != null and bar.visible and bar.max_value > bar.page, "A hundred towns need scrolling")
	if bar == null:
		viewport.free()
		return true
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_WHEEL_DOWN
	click.pressed = true
	var step: float = bar.page * DataTable.WHEEL_PART
	table.gui_input.emit(click)
	check(bar.value < step, "It does not jump: %f" % bar.value)
	table.gui_input.emit(click)
	await tree.create_timer(DataTable.GLIDE_SECONDS + 0.2).timeout
	check(absf(bar.value - 2.0 * step) < 1.0, "Two clicks go two steps: %f, expected %f" % [bar.value, 2.0 * step])

	click.button_index = MOUSE_BUTTON_WHEEL_UP
	for turn: int in range(5):
		table.gui_input.emit(click)
	await tree.create_timer(DataTable.GLIDE_SECONDS + 0.2).timeout
	check(is_zero_approx(bar.value), "Back up it stops at the top: %f" % bar.value)
	viewport.free()
	return true

# M opens the WorldDialog, whose first tab is the town list, and no other action listens to it.
func test_key() -> bool:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_M
	key.pressed = true
	check(key.is_action(&"show_world"), "M opens the world dialog")
	var others: Array[StringName] = []
	for action: StringName in InputMap.get_actions():
		if action != &"show_world" and not str(action).begins_with("ui_") and key.is_action(action):
			others.append(action)
	check(others.is_empty(), "No other game action uses M: %s" % [others])
	return true

# The Towns tab shows the session's towns (GlobalState.towns) in its list.
func test_dialog() -> bool:
	var old_towns: Array[TownData] = GlobalState.towns
	GlobalState.towns = [_town("Korsakov"), _town("Jushno-Sachalinsk")] as Array[TownData]
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	await tree.process_frame
	var tab: TownsTab = dialog.get_node("%Towns")
	var list: TownList = tab.get_node("%TownList")
	var rows: Array[TreeItem] = list.get_node("%TownsTable").get_root().get_children()
	check((dialog.get_node("%Pages") as TabContainer).get_current_tab_control() == tab and (dialog.get_node("%Tabs") as CategoryTabs).current_tab == 0, "The dialog opens on Towns")
	check(rows.size() == 2, "The dialog lists the session's two towns: %d" % rows.size())
	if rows.size() == 2:
		check(rows[0].get_text(TownList.Column.NAME) == "Jushno-Sachalinsk" and rows[1].get_text(TownList.Column.NAME) == "Korsakov",
			"Sorted by name: %s, %s" % [rows[0].get_text(0), rows[1].get_text(0)])
	check(not list.get_node("%RefreshTimer").is_stopped(), "The open dialog keeps the numbers fresh")
	viewport.free()
	GlobalState.towns = old_towns
	return true

# 7d-2a: "Show town…" waits for a selection, then opens the town's screen on top of the list; so does
# activating a row (double-click or Enter). Closing the screen returns to the list.
func test_open_town() -> bool:
	var old_towns: Array[TownData] = GlobalState.towns
	var korsakov: TownData = _town("Korsakov")
	GlobalState.towns = [korsakov, _town("Jushno-Sachalinsk")] as Array[TownData]
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	await tree.process_frame
	var tab: TownsTab = dialog.get_node("%Towns")
	var list: TownList = tab.get_node("%TownList")
	var button: Button = tab.get_node("%ShowTown")
	check(button.disabled, "Show town waits for a selection")

	list.select_town(korsakov)
	check(not button.disabled, "Selecting Korsakov enables Show town")
	button.pressed.emit()
	var screen: TownDialog = UiState.current_diag as TownDialog
	check(screen != null and screen.town == korsakov, "Show town opens Korsakov's screen on top")
	if screen != null:
		await tree.process_frame
		check(screen.get_node("%Headline").text == "Korsakov", "The screen is headed with the town's name")
		screen.close_all()
		await tree.process_frame
	check(UiState.current_diag == dialog, "Closing the screen returns to the list")

	(list.get_node("%TownsTable") as Tree).item_activated.emit()
	screen = UiState.current_diag as TownDialog
	check(screen != null and screen.town == korsakov, "Activating the row opens the screen too")
	if screen != null:
		screen.free()
	check(tab.show_town(null) == null, "No town, no screen")
	viewport.free()
	GlobalState.towns = old_towns
	return true

## A named station of `town` with `waiting` passengers and one stop per domain in `kinds`.
func _station(town: TownData, station_name: String, waiting: int, kinds: Array[StringName]) -> InterchangeData:
	var station: InterchangeData = _interchange(town, waiting)
	station.interchange_name = station_name
	for kind: StringName in kinds:
		station.stops.append(RailStationData.new() if kind == EnumInfrDomain.RAIL else RoadStationData.new())
	return station

# 7d-2b: a station's row: own name without the town, kinds of stops rail first, waiting passengers.
func test_station_rows() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var hbf: InterchangeData = _station(js, "HBF", 12, [EnumInfrDomain.ROAD, EnumInfrDomain.RAIL, EnumInfrDomain.ROAD])
	check(TownStationList.row(hbf) == PackedStringArray(["HBF", "Rail, Road", "12"]), "Row: %s" % [TownStationList.row(hbf)])
	var bare: InterchangeData = _station(js, "", 0, [])
	check(TownStationList.row(bare) == PackedStringArray(["Station", "—", "0"]), "Nameless, without stops: %s" % [TownStationList.row(bare)])

	var names: Array[String] = []
	var stations: Array[InterchangeData] = [_station(js, "Halt 10", 0, []), _station(js, "hbf", 0, []), _station(js, "Halt 2", 0, [])]
	for station: InterchangeData in TownStationList.sorted(stations):
		names.append(TownStationList.name_of(station))
	check(names == ["Halt 2", "Halt 10", "hbf"], "Sorted by name as read: %s" % [names])
	return true

# 7d-2b: the town screen lists only that town's stations, keeps the waiting numbers fresh, and says so
# when the town has none.
func test_station_list() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var korsakov: TownData = _town("Korsakov")
	var hbf: InterchangeData = _station(js, "HBF", 4, [EnumInfrDomain.RAIL])
	var all: Array[InterchangeData] = [hbf, _station(js, "Market", 1, [EnumInfrDomain.ROAD]), _station(korsakov, "Port", 9, [EnumInfrDomain.ROAD])]
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var screen := TownDialog.create(js)
	var list: TownStationList = screen.get_node("%Stations")
	list.use_given = true
	list.interchanges = all
	viewport.add_child(screen)
	await tree.process_frame

	var table: Tree = list.get_node("%StationsTable")
	var timer: Timer = list.get_node("%RefreshTimer")
	var rows: Array[TreeItem] = table.get_root().get_children()
	check(rows.size() == 2, "JS has two stations; Korsakov's port is not listed: %d" % rows.size())
	if rows.size() == 2:
		check(rows[0].get_text(TownStationList.Column.NAME) == "HBF" and rows[0].get_text(TownStationList.Column.STOPS) == "Rail"
			and rows[0].get_text(TownStationList.Column.WAITING) == "4", "HBF first: rail, 4 waiting")
		check(rows[1].get_text(TownStationList.Column.NAME) == "Market" and rows[1].get_text(TownStationList.Column.WAITING) == "1",
			"Then the market stop, 1 waiting")
	check(not timer.is_stopped() and not list.get_node("%NoStations").visible, "Counting while shown, no empty note")

	check(hbf.inventory.change_stack(&"passenger", 900, 3), "Three more arrive at HBF")
	timer.timeout.emit()
	check(table.get_root().get_child(0).get_text(TownStationList.Column.WAITING) == "7", "The tick shows 7 waiting at HBF")

	list.town = _town("Dolinsk")
	list.refresh()
	check(list.get_node("%NoStations").visible and not table.visible, "A town without stations says so")
	viewport.free()
	return true

# 7d-2c: population, picked up, gave up and satisfaction as shown; dashes where there is nothing to say.
func test_figure_values() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	check(TownFigures.values(js) == PackedStringArray(["0", "—", "0", "0", "—", "—", "—"]), "Nobody counted yet: no satisfaction: %s" % [TownFigures.values(js)])
	js.picked_up = 5
	js.gave_up = 1
	check(TownFigures.values(js) == PackedStringArray(["0", "—", "5", "1", "83%", "—", "83%"]), "5 of 6 picked up: %s" % [TownFigures.values(js)])
	check(TownFigures.values(null) == PackedStringArray(["—", "—", "—", "—", "—", "—", "—"]), "No town, only dashes")
	check(TownFigures.percent(1.0) == "100%" and TownFigures.percent(0.0) == "0%" and TownFigures.percent(-1.0) == "—",
		"Whole percent, dash for nothing counted")
	return true

# A town's population is the people in its houses, and the share of them with a station in reach. Houses
# without data are left out.
func test_connected_share() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	check(js.population() == 0 and js.connected_share() == -1.0, "A town without houses has no people and no share")
	var station := InterchangeData.new()
	var houses: Array[Residence3D] = [_house(js, 6, station), _house(js, 10, null), Residence3D.new()]
	js.res_bld_containers.assign(houses)
	check(js.population() == 16, "Everyone in its houses: %d" % js.population())
	check(is_equal_approx(js.connected_share(), 0.375), "6 of 16 people: %f" % js.connected_share())
	check(TownFigures.values(js)[1] == "38%", "Shown as whole percent: %s" % TownFigures.values(js)[1])
	houses[0].res_bld_obj.connected_interchange = null
	check(TownFigures.values(js)[1] == "0%", "Nobody has a station")
	for house: Residence3D in houses:
		house.free()
	return true

## A house of `town` with `people` in it, using `station` (null: none in reach).
func _house(town: TownData, people: int, station: InterchangeData) -> Residence3D:
	var type := ResBldType.new("test_house", "House", people)
	type.pops = [people, 0] as Array[int]
	var data := ResidenceBuildingData.new(town.num, type)
	# The constructor registers every house in the session; this one is only for the test.
	GlobalState.res_blds.erase(data)
	data.connected_interchange = station
	var house := Residence3D.new()
	house.res_bld_obj = data
	return house

# 7d-2c: the town screen shows the figures and updates them on the station list's tick.
func test_figures_on_screen() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var home: Residence3D = _house(js, 300, null)
	js.res_bld_containers.append(home)
	js.picked_up = 3
	js.gave_up = 1
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var screen := TownDialog.create(js)
	var stations: TownStationList = screen.get_node("%Stations")
	stations.use_given = true
	viewport.add_child(screen)
	await tree.process_frame

	var figures: TownFigures = screen.get_node("%Figures")
	check(_figure_texts(figures) == ["Population", "300", "With a station", "0%", "Picked up", "3", "Gave up", "1", "Transport", "75%", "Supply", "—", "Happiness", "75%"],
		"Figures shown: %s" % [_figure_texts(figures)])
	js.picked_up = 9
	stations.get_node("%RefreshTimer").timeout.emit()
	check(_figure_texts(figures)[5] == "9" and _figure_texts(figures)[9] == "90%", "The tick shows the new counts: %s" % [_figure_texts(figures)])
	# 8e: next to them the town's money. 300 residents: rich from 1,500 DM.
	var budget: TownBudgetTable = screen.get_node("%Budget")
	js.earn(120.0, TownBudget.SHOPS)
	stations.get_node("%RefreshTimer").timeout.emit()
	var money: Array[String] = []
	for child: Node in budget.get_children():
		money.append((child as Label).text)
	check(money == ["Wealth", "120 DM", "Rich from", "1,500 DM", "Last 24 hours", "", "Taxes", "0 DM", "From shops", "120 DM", "Total", "120 DM"], "The money shown: %s" % [money])
	home.free()
	viewport.free()
	return true

func _figure_texts(figures: TownFigures) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in figures.get_children():
		texts.append((child as Label).text)
	return texts


# Activating a station on the town screen opens its StationInfoDialog on top, at its first stop; closing
# it returns to the town screen. The selection survives the list's redraw. A station without stops opens
# nothing.
func test_open_station() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var hbf: InterchangeData = _station(js, "HBF", 2, [EnumInfrDomain.RAIL, EnumInfrDomain.ROAD])
	for stop: AbstractStation in hbf.stops:
		stop.interchange = hbf
	var empty: InterchangeData = _station(js, "Empty", 0, [])
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	var screen := TownDialog.create(js)
	var list: TownStationList = screen.get_node("%Stations")
	list.use_given = true
	list.interchanges = [hbf, empty] as Array[InterchangeData]
	viewport.add_child(screen)
	await tree.process_frame

	var table: Tree = list.get_node("%StationsTable")
	var empty_row: TreeItem = table.get_root().get_child(0)
	var hbf_row: TreeItem = table.get_root().get_child(1)
	check(empty_row.get_text(TownStationList.Column.NAME) == "Empty" and hbf_row.get_text(TownStationList.Column.NAME) == "HBF",
		"Rows: Empty, HBF")
	hbf_row.select(TownStationList.Column.NAME)
	list.refresh()
	var selected: TreeItem = table.get_selected()
	check(selected != null and selected.get_metadata(TownStationList.Column.NAME) == hbf, "HBF stays selected after a redraw")

	table.item_activated.emit()
	var dialog := UiState.current_diag as StationInfoDialog
	check(dialog != null and dialog.stop == hbf.stops[0], "Activating HBF opens its dialog at its first stop")
	if dialog != null:
		dialog.close_all()
		await tree.process_frame
	check(UiState.current_diag == screen, "Closing the station dialog returns to the town screen")
	check(screen.show_station(empty) == null and UiState.current_diag == screen, "A station without stops opens nothing")
	check(screen.show_station(null) == null, "No station, no dialog")
	viewport.free()
	return true


# In the station dialog's Stops tab, clicking another stop makes it the current one: it moves to the top
# as "This stop", and a pending removal confirmation is dropped. The current stop cannot be picked.
func test_pick_stop() -> bool:
	var js: TownData = _town("Jushno-Sachalinsk")
	var hbf: InterchangeData = _station(js, "HBF", 0, [EnumInfrDomain.RAIL, EnumInfrDomain.ROAD])
	for stop: AbstractStation in hbf.stops:
		stop.interchange = hbf
	var rail: AbstractStation = hbf.stops[0]
	var road: AbstractStation = hbf.stops[1]
	var dialog := StationInfoDialog.create(rail)
	tree.root.add_child(dialog)
	await tree.process_frame
	var list: StationStopsList = dialog.get_node("%Stops")
	check(list.item_count == 2 and list.get_item_metadata(0) == rail and list.get_item_metadata(1) == road,
		"The clicked rail stop first, then the road stop")
	check(not list.is_item_selectable(0) and list.is_item_selectable(1), "Only the other stop can be picked")

	dialog._confirming = true
	list.select(1)
	list.item_selected.emit(1)
	check(dialog.stop == road, "Picking the road stop makes it the current stop")
	check(list.get_item_metadata(0) == road and list.get_item_metadata(1) == rail, "It moves to the top")
	check(not dialog._confirming and (dialog.get_node("%RemoveStop") as Button).text == "Remove this stop",
		"A pending removal confirmation is dropped")
	dialog.free()
	return true
