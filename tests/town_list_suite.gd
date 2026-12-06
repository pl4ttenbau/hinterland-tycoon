extends RefCounted
## Town list (lines plan 7d-1a): TownStationsFinder counts a town's interchanges and the passengers waiting
## there; TownList shows one row per town and redraws on its refresh timer.
##
## No map: towns and interchanges are made here and given to the list (use_given), so neither
## GlobalState.towns nor Managers.interchanges is touched.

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
	for test: StringName in [&"test_town_stations", &"test_rows", &"test_list"]:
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
	check(TownList.row(js, all) == PackedStringArray(["Jushno-Sachalinsk", "2", "4"]), "Row: %s" % [TownList.row(js, all)])
	check(TownList.row(_town("Dolinsk"), all) == PackedStringArray(["Dolinsk", "0", "0"]), "A town without stations")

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
