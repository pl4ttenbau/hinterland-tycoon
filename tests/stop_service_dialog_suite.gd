extends RefCounted
## The stop service dialog and its parts: StationChecklist, StopGoodsTable (rows, columns,
## destination lines),
## StopServicePresentation and StopServiceDialog.
##
## Fixture as in stop_service_rules_suite: stop 1 at a farm (no inputs), stop 2 at a bakery taking
## grains and milk, in interchange 20 "Barth-Bakery", stop 3 at a sawmill taking lumber. The plan
## drives 1 -> 2 on AUTO, so AUTO loads grains and milk at the farm.

const GRAINS := &"grains"
const MILK := &"milk"
const LUMBER := &"lumber"
const PASSENGER := &"passenger"
const CHECKLIST_SCENE := "res://scenes/ui/dialogs/common/station_checklist.tscn"
const TABLE_SCENE := "res://scenes/ui/dialogs/route/stop_goods_table.tscn"

var failures: int = 0
var passed: int = 0
var tree: SceneTree
var viewport: SubViewport
var stops: Dictionary = {}
var industries: Array[IndustryData] = []
var old_industries: IndustrySpawner
var spawner: IndustrySpawner
## Stops hold their interchange weakly, so the suite keeps it alive.
var interchange: InterchangeData

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	_setup()
	for test: StringName in [&"test_checklist", &"test_table_goods", &"test_column_merge", &"test_table_round_trip", &"test_relevance", &"test_table_sections",
			&"test_table_travellers", &"test_table_scroll",
			&"test_dialog_sections", &"test_targets_summary",
			&"test_summary", &"test_dialog_auto", &"test_dialog_custom_from_auto", &"test_dialog_validation",
			&"test_dialog_pass_through", &"test_dialog_keeps_custom", &"test_lamp_selector", &"test_check_theme", &"test_lamp_key"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)
	_teardown()
	print("Stop service dialog tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

#region Fixture
func _setup() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(1280, 900)
	tree.root.add_child(viewport)
	old_industries = Managers.industries
	spawner = IndustrySpawner.new()
	tree.root.add_child(spawner)
	Managers.industries = spawner
	_stop(1, _industry("test_farm", TransformedGood.of_dict({}), TransformedGood.of_dict({"grains": 1})))
	var bakery_stop: RoadStationData = _stop(2, _industry("test_bakery", TransformedGood.of_dict({"grains": 2, "milk": 1}), TransformedGood.of_dict({"bread": 1})))
	interchange = InterchangeData.new()
	interchange.num = 20
	interchange.interchange_name = "Bakery"
	interchange.town_name = "Barth"
	interchange.connections.connect_industry(bakery_stop.connections.industries[0].industry)
	bakery_stop.interchange = interchange
	interchange.stops.append(bakery_stop)
	_stop(3, _industry("test_sawmill", TransformedGood.of_dict({"lumber": 1}), TransformedGood.of_dict({"boards": 1})))

func _teardown() -> void:
	for industry: IndustryData in industries:
		GlobalState.industries.erase(industry)
	Managers.industries = old_industries
	spawner.free()
	viewport.free()

func _industry(key: String, requires: Array[TransformedGood], produces: Array[TransformedGood]) -> IndustryData:
	var industry := IndustryData.new(key, Vector3.ZERO, IndustryType.new(key, key, null, 0, requires, produces))
	industries.append(industry)
	return industry

func _stop(id: int, industry: IndustryData) -> RoadStationData:
	var stop := RoadStationData.new(id, "Stop %d" % id)
	stop.connections.connect_industry(industry)
	stops[id] = stop
	return stop

func _auto_plan() -> RoutePlan:
	var plan := RoutePlan.new()
	plan.repeat_route = true
	for id: int in [1, 2]:
		var point := RoutePoint.new()
		point.kind = RoutePoint.Kind.STOP
		point.target_num = id
		point.service = EnumStopService.AUTO
		plan.points.append(point)
	return plan

func _action(kind: RouteAction.Kind, goods: Array[StringName], targets: Array[int] = []) -> RouteAction:
	var action := RouteAction.new()
	action.kind = kind
	action.goods = goods
	action.passenger_interchange_targets = targets
	return action

func _table() -> StopGoodsTable:
	var table: StopGoodsTable = (load(TABLE_SCENE) as PackedScene).instantiate()
	viewport.add_child(table)
	return table

## The dialog's column of `kind`.
func _column(dialog: StopServiceDialog, kind: RouteAction.Kind) -> StopTransferColumn:
	return (dialog.get_node("%Goods") as StopGoodsTable).column(kind)

## Opens the dialog for point `index` and collects what it closes with into `results`.
func _open(plan: RoutePlan, index: int, capacity: GoodsCapacity, results: Array) -> StopServiceDialog:
	var dialog := StopServiceDialog.create(plan, index, stops, capacity)
	dialog.closed.connect(func(result: Variant) -> void: results.append(result))
	viewport.add_child(dialog)
	return dialog

## Press the mode's button, as a click would.
func _choose_mode(dialog: StopServiceDialog, mode: StringName) -> void:
	(dialog.get_node("%Mode") as LampSelector).option_button(mode).button_pressed = true
#endregion

func test_checklist() -> bool:
	var checklist: StationChecklist = (load(CHECKLIST_SCENE) as PackedScene).instantiate()
	viewport.add_child(checklist)
	var changes: Array[int] = [0]
	checklist.selection_changed.connect(func() -> void: changes[0] += 1)
	var choices: Dictionary[int, String] = {1: "Barth-Bakery", 2: "Anklam-HBF", 3: "Elend-Ort"}
	checklist.set_choices(choices, [2])
	check(checklist.selected() == [2], "The checklist starts with the given ticks")
	var search: LineEdit = checklist.get_node("%Search")
	search.text = "elend"
	search.text_changed.emit(search.text)
	check(checklist.first_shown() != null and checklist.first_shown().text == "Elend-Ort", "Searching ranks the match on top")
	search.text_submitted.emit(search.text)
	check(checklist.selected() == [2, 3], "Enter ticks the best match; the result keeps the choices' order: %s" % [checklist.selected()])
	check(changes[0] == 1, "Each tick is reported once")
	checklist.free()
	return true

## Only goods the vehicle carries are offered, one row each with a key per direction.
func test_table_goods() -> bool:
	var table := _table()
	table.setup(GoodsCapacity.of(10, BaseGoodsType.ResourceCategory.AGGREGATE), {})
	var unload: StopTransferColumn = table.column(RouteAction.Kind.UNLOAD)
	check(unload.has_good(GRAINS) and not unload.has_good(MILK) and not unload.has_good(PASSENGER),
		"A bulk vehicle sees bulk goods only: %s" % [unload.offered()])
	check(table.column(RouteAction.Kind.LOAD).offered() == unload.offered(), "Both directions offer the same goods")
	var grains: StopGoodsRow = table.row(GRAINS)
	check(grains != null and grains.key_for(RouteAction.Kind.UNLOAD) == unload.key_for(GRAINS)
		and grains.key_for(RouteAction.Kind.LOAD) == table.column(RouteAction.Kind.LOAD).key_for(GRAINS),
		"Each good is one row holding its Unload and Load key")
	check(grains.unload_key.custom_minimum_size.x == (table.get_node("%UnloadHeading") as Control).custom_minimum_size.x,
		"Keys are as wide as their heading, so the columns line up")
	table.setup(null, {})
	check(table.column(RouteAction.Kind.UNLOAD).has_good(MILK) and table.column(RouteAction.Kind.UNLOAD).has_good(PASSENGER)
		and table.column(RouteAction.Kind.UNLOAD).has_good(&"tourist") and table.column(RouteAction.Kind.UNLOAD).has_good(&"soldier"),
		"An unknown vehicle sees every good, all passenger kinds included")
	check(not is_instance_valid(grains) and table.row(GRAINS) != null, "A new setup rebuilds the rows")
	table.free()
	return true

## The interchange decides what is listed first: its industries' inputs and outputs, its stock, the
## Auto guess, the point's own actions, and travellers of every kind.
func test_relevance() -> bool:
	var bakery: RoadStationData = stops[2]
	var found: Array[StringName] = StopGoodsRelevance.relevant(bakery, null, null)
	check(found.has(GRAINS) and found.has(MILK) and found.has(&"bread"), "Inputs and outputs of the interchange's industries: %s" % [found])
	check(found.has(PASSENGER) and found.has(&"tourist") and found.has(&"soldier"), "Every passenger kind counts")
	check(not found.has(LUMBER), "Goods nobody here uses are not relevant")
	interchange.inventory.add(LUMBER, 5.0)
	check(StopGoodsRelevance.relevant(bakery, null, null).has(LUMBER), "Goods in the interchange's storage are relevant")
	interchange.inventory.remove(LUMBER, 5.0)
	var point := RoutePoint.new()
	point.actions = [_action(RouteAction.Kind.LOAD, [&"sugar"])]
	var guess := StopServiceRules.Service.new()
	guess.actions = [_action(RouteAction.Kind.UNLOAD, [&"gravel"])]
	var with_actions: Array[StringName] = StopGoodsRelevance.relevant(stops[3], point, guess)
	check(with_actions.has(&"sugar") and with_actions.has(&"gravel"), "The point's own actions and the guess are relevant: %s" % [with_actions])
	check(StopGoodsRelevance.relevant(null, null, null).has(PASSENGER), "A missing stop still lists travellers")
	return true

## Relevant goods first, the rest under a collapsed "Other goods"; ticked goods never stay hidden.
func test_table_sections() -> bool:
	var table := _table()
	var relevant: Array[StringName] = [GRAINS]
	table.setup(null, {}, relevant)
	var toggle: Button = table.get_node("%OtherToggle")
	var other_rows: Control = table.get_node("%OtherRows")
	check(not table.is_other(GRAINS) and table.is_other(MILK), "Relevant goods come first, the rest under Other goods")
	check(toggle.visible and toggle.text.begins_with("▸ Other goods (") and not other_rows.visible, "Other goods start collapsed with their count: %s" % toggle.text)
	check((table.get_node("%GoodsHeading") as Label).text == "For this stop", "The first section is headed For this stop")
	toggle.button_pressed = true
	check(other_rows.visible and toggle.text.begins_with("▾"), "The toggle opens Other goods")
	toggle.button_pressed = false
	table.show_actions([_action(RouteAction.Kind.LOAD, [MILK])])
	check(not table.is_other(MILK), "A ticked good moves up, so a saved setup is never hidden")
	var first: VBoxContainer = table.get_node("%RelevantRows")
	check((first.get_child(0) as StopGoodsRow).good == GRAINS and (first.get_child(1) as StopGoodsRow).good == MILK, "Moved rows keep name order")
	table.column(RouteAction.Kind.LOAD).key_for(LUMBER).button_pressed = true
	check(table.is_other(LUMBER), "A good ticked by hand stays where it is, no jumping rows")
	var none: Array[StringName] = []
	table.setup(null, {}, none)
	check((table.get_node("%OtherRows") as Control).visible, "With nothing relevant, Other goods start open")
	table.setup(null, {})
	check(not toggle.visible and not table.is_other(MILK) and (table.get_node("%GoodsHeading") as Label).text == "Goods",
		"Without a relevance list everything is one plain list")
	table.free()
	return true

## Passenger, tourist and soldier get their own section, with the destination lines under them.
func test_table_travellers() -> bool:
	var table := _table()
	var relevant: Array[StringName] = [GRAINS]
	table.setup(null, {}, relevant)
	var traveller_rows: Node = table.get_node("%TravellerRows")
	for kind: StringName in [PASSENGER, &"tourist", &"soldier"]:
		check(table.row(kind) != null and table.row(kind).get_parent() == traveller_rows, "%s is listed under Travellers" % kind)
	check(table.row(GRAINS).get_parent() != traveller_rows, "Goods stay out of the Travellers section")
	check((table.get_node("%TravellersHeading") as Control).visible and (table.get_node("%GoodsScroll") as Control).visible,
		"Goods and travellers each show their section")
	table.setup(GoodsCapacity.of(40, BaseGoodsType.ResourceCategory.PASSENGER), {}, relevant)
	check(not (table.get_node("%GoodsScroll") as Control).visible and not (table.get_node("%TravellersHeading") as Control).visible
		and (table.get_node("%GoodsHeading") as Label).text == "Travellers", "A bus shows only travellers, under the table heading")
	table.setup(GoodsCapacity.of(10, BaseGoodsType.ResourceCategory.FREIGHT), {}, relevant)
	check(traveller_rows.get_child_count() == 0 and not (table.get_node("%TravellersMargin") as Control).visible,
		"A truck has no Travellers section")
	var gap: float = (table.get_node("%GoodsScroll") as ScrollContainer).get_v_scroll_bar().get_combined_minimum_size().x
	check((table.get_node("%TravellersMargin") as MarginContainer).get_theme_constant(&"margin_right") == int(gap),
		"Travellers keep the scroll bar's gap, so their keys line up with the goods'")
	table.free()
	return true

## Long goods lists scroll instead of growing the dialog; short ones take only their own height.
func test_table_scroll() -> bool:
	var table := _table()
	var scroll: ScrollContainer = table.get_node("%GoodsScroll")
	var none: Array[StringName] = []
	table.setup(null, {}, none)
	check(is_equal_approx(scroll.custom_minimum_size.y, StopGoodsTable.MAX_GOODS_HEIGHT),
		"All goods open: the list is capped and scrolls (%.0f px)" % scroll.custom_minimum_size.y)
	check(scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_RESERVE, "The scroll bar's room is always reserved")
	var relevant: Array[StringName] = [GRAINS]
	table.setup(null, {}, relevant)
	check(scroll.custom_minimum_size.y > 0.0 and scroll.custom_minimum_size.y < StopGoodsTable.MAX_GOODS_HEIGHT,
		"One good and a collapsed toggle take only their own height (%.0f px)" % scroll.custom_minimum_size.y)
	var collapsed: float = scroll.custom_minimum_size.y
	(table.get_node("%OtherToggle") as Button).button_pressed = true
	check(scroll.custom_minimum_size.y > collapsed, "Opening Other goods grows the list, up to the cap")
	table.free()
	return true

## The dialog asks StopGoodsRelevance: at the farm, grains (produced, and Auto loads them) come first.
func test_dialog_sections() -> bool:
	var results: Array = []
	var dialog := _open(_auto_plan(), 0, null, results)
	var table: StopGoodsTable = dialog.get_node("%Goods")
	check(not table.is_other(GRAINS) and not table.is_other(PASSENGER), "The farm's grains and the travellers come first")
	check(table.is_other(LUMBER), "Lumber, unused at the farm, waits under Other goods")
	(dialog.get_node("%CancelButton") as Button).pressed.emit()
	await tree.process_frame
	return true

func test_column_merge() -> bool:
	var actions: Array[RouteAction] = [_action(RouteAction.Kind.UNLOAD, [GRAINS]), _action(RouteAction.Kind.LOAD, [MILK]),
		_action(RouteAction.Kind.UNLOAD, [&"sugar", GRAINS], [20])]
	var merged: Dictionary = StopTransferColumn.merge(actions, RouteAction.Kind.UNLOAD)
	check(merged.goods == [GRAINS, &"sugar"] and merged.targets == [20], "Unload actions merge into one: %s" % merged)
	check(StopTransferColumn.merge(actions, RouteAction.Kind.LOAD).goods == [MILK], "Load actions stay apart")
	return true

## Actions in, the same actions out; passengers open their direction's destination line.
func test_table_round_trip() -> bool:
	var table := _table()
	var destinations: Dictionary[int, String] = {20: "Barth-Bakery", 21: "Anklam-HBF"}
	table.setup(null, destinations)
	var column: StopTransferColumn = table.column(RouteAction.Kind.LOAD)
	var line: StopTargetsLine = table.get_node("%LoadTargets")
	var other_line: StopTargetsLine = table.get_node("%UnloadTargets")
	check(not line.visible and not other_line.visible, "No destination line while no passenger good is ticked")
	table.show_actions([_action(RouteAction.Kind.LOAD, [GRAINS, PASSENGER], [20]), _action(RouteAction.Kind.UNLOAD, [MILK])])
	check(line.visible and not other_line.visible, "A ticked passenger good shows its own direction's destinations")
	check(column.key_for(PASSENGER).is_lit() and not column.key_for(MILK).is_lit()
		and table.column(RouteAction.Kind.UNLOAD).key_for(MILK).is_lit(), "Keys are lit while ticked, per direction")
	var actions: Array[RouteAction] = table.to_actions()
	check(actions.size() == 2 and actions[0].kind == RouteAction.Kind.UNLOAD and actions[0].goods == [MILK]
		and actions[1].kind == RouteAction.Kind.LOAD and actions[1].goods.has(GRAINS) and actions[1].goods.has(PASSENGER)
		and not actions[1].goods.has(MILK) and actions[1].passenger_interchange_targets == [20],
		"The table hands back unloading first, then loading")
	check(line.summary_text() == "↑ Going to: Barth-Bakery", "The line names the chosen destination: %s" % line.summary_text())
	# The picker hands back its choice; Cancel (null) keeps the old one.
	var changes: Array[int] = [0]
	table.changed.connect(func() -> void: changes[0] += 1)
	var picker: StationPickerDialog = column.choose_targets()
	picker.close_with([21, 20])
	await tree.process_frame
	check(column.targets() == [20, 21] and changes[0] == 1, "The picker's choice replaces the destinations, in list order: %s" % [column.targets()])
	check(line.summary_text() == "↑ Going to: all 2 stations", "All destinations are summed up: %s" % line.summary_text())
	column.choose_targets().close_all()
	await tree.process_frame
	check(column.targets() == [20, 21] and changes[0] == 1, "Cancelling the picker keeps the destinations")
	(line.get_node("%Choose") as Button).pressed.emit()
	var opened: Array[Node] = tree.root.get_children().filter(func(node: Node) -> bool:
		return node is StationPickerDialog and not node.is_queued_for_deletion())
	check(opened.size() == 1, "Choose… opens the station picker")
	for picker_node: Node in opened:
		(picker_node as StationPickerDialog).close_all()
	await tree.process_frame
	column.key_for(PASSENGER).button_pressed = false
	check(not line.visible and column.to_action().passenger_interchange_targets.is_empty(), "Unticking passengers drops their destinations")
	column.key_for(GRAINS).button_pressed = false
	check(column.to_action() == null, "Nothing ticked, no action")
	table.free()
	return true

func test_targets_summary() -> bool:
	var names: Array[String] = ["Knieper", "Hauptbahnhof", "Triebseer", "Frankenvorstadt"]
	check(StopTransferColumn.targets_summary([], 4) == "no station chosen yet", "No destination says so")
	check(StopTransferColumn.targets_summary(names.slice(0, 1), 4) == "Knieper", "One destination is named")
	check(StopTransferColumn.targets_summary(names.slice(0, 3), 4) == "Knieper, Hauptbahnhof +1", "More than two are cut off with +N")
	check(StopTransferColumn.targets_summary(names, 4) == "all 4 stations", "All destinations are counted")
	return true

func test_summary() -> bool:
	var service := StopServiceRules.Service.new()
	check(StopServicePresentation.summary(service) == "nothing to do here", "An empty service says so")
	service.actions = [_action(RouteAction.Kind.UNLOAD, [GRAINS, MILK]), _action(RouteAction.Kind.LOAD, [LUMBER])]
	service.serve_passengers = true
	check(StopServicePresentation.summary(service) == "↓ grains, milk · ↑ lumber · passengers", "Summary: %s" % StopServicePresentation.summary(service))
	service.actions = [_action(RouteAction.Kind.LOAD, [PASSENGER], [20, 21])]
	service.serve_passengers = false
	check(StopServicePresentation.summary(service) == "↑ passenger (to 2 stations)", "Passenger targets are counted: %s" % StopServicePresentation.summary(service))
	return true

## An AUTO stop shows the guess and keeps AUTO on Save; the plan itself is left alone.
func test_dialog_auto() -> bool:
	var plan := _auto_plan()
	var results: Array = []
	var dialog := _open(plan, 0, null, results)
	check(dialog.mode() == EnumStopService.AUTO, "The dialog opens in the point's mode")
	check(dialog.title_text == "Stop 1", "The title names the stop: %s" % dialog.title_text)
	check((dialog.get_node("%AutoPreview") as Label).text == "Auto would do: ↑ grains, milk", "The guess is shown: %s" % (dialog.get_node("%AutoPreview") as Label).text)
	check(not (dialog.get_node("%Custom") as Control).visible, "Custom settings are hidden on Auto")
	dialog.confirm()
	check(results.size() == 1 and results[0] is RoutePoint and results[0].service == EnumStopService.AUTO, "Save hands back the point on Auto")
	check(results.size() == 1 and results[0] != plan.points[0], "The dialog hands back a copy, not the plan's point")
	await tree.process_frame
	return true

## Choosing Custom on an untouched stop starts from the guess; the player trims it.
func test_dialog_custom_from_auto() -> bool:
	var results: Array = []
	var dialog := _open(_auto_plan(), 0, null, results)
	_choose_mode(dialog, EnumStopService.CUSTOM)
	var load_panel: StopTransferColumn = _column(dialog, RouteAction.Kind.LOAD)
	check((dialog.get_node("%Custom") as Control).visible, "Custom settings show on Custom")
	check(load_panel.goods() == [GRAINS, MILK], "Custom starts from the guess: %s" % [load_panel.goods()])
	load_panel.key_for(MILK).button_pressed = false
	dialog.confirm()
	var point: RoutePoint = results[0] if results.size() == 1 else null
	check(point != null and point.service == EnumStopService.CUSTOM and point.actions.size() == 1
		and point.actions[0].kind == RouteAction.Kind.LOAD and point.actions[0].goods == [GRAINS], "Save writes the trimmed custom setup")
	await tree.process_frame
	return true

## A custom setup the route would refuse keeps the dialog open with the reason.
func test_dialog_validation() -> bool:
	var results: Array = []
	var dialog := _open(_auto_plan(), 0, null, results)
	_choose_mode(dialog, EnumStopService.CUSTOM)
	var load_panel: StopTransferColumn = _column(dialog, RouteAction.Kind.LOAD)
	load_panel.key_for(PASSENGER).button_pressed = true
	dialog.confirm()
	var status: Label = dialog.get_node("%Status")
	check(results.is_empty() and not dialog.is_queued_for_deletion(), "An invalid setup is not saved")
	check(status.visible and status.text.contains("destination"), "The reason is shown: %s" % status.text)
	(dialog.get_node("%CancelButton") as Button).pressed.emit()
	check(results.size() == 1 and results[0] == null, "Cancel closes without a result")
	await tree.process_frame
	return true

func test_dialog_pass_through() -> bool:
	var results: Array = []
	var dialog := _open(_auto_plan(), 1, null, results)
	_choose_mode(dialog, EnumStopService.PASS_THROUGH)
	check((dialog.get_node("%PassThroughHint") as Control).visible and not (dialog.get_node("%Custom") as Control).visible,
		"Pass through explains itself and hides the custom settings")
	dialog.confirm()
	check(results.size() == 1 and results[0].service == EnumStopService.PASS_THROUGH, "Save keeps pass through")
	await tree.process_frame
	return true

## A stop with custom actions opens with them, merged, and doesn't get overwritten by the guess.
func test_dialog_keeps_custom() -> bool:
	var plan := _auto_plan()
	var point: RoutePoint = plan.points[0]
	point.service = EnumStopService.CUSTOM
	point.actions = [_action(RouteAction.Kind.LOAD, [LUMBER]), _action(RouteAction.Kind.LOAD, [GRAINS])]
	var results: Array = []
	var dialog := _open(plan, 0, GoodsCapacity.of(10, BaseGoodsType.ResourceCategory.FREIGHT), results)
	var load_panel: StopTransferColumn = _column(dialog, RouteAction.Kind.LOAD)
	check(load_panel.goods() == [LUMBER], "A freight truck's panel shows the lumber it may carry: %s" % [load_panel.goods()])
	_choose_mode(dialog, EnumStopService.AUTO)
	_choose_mode(dialog, EnumStopService.CUSTOM)
	check(load_panel.goods() == [LUMBER], "Switching modes keeps the player's own setup")
	check(not (dialog.get_node("%ServePassengers") as Control).visible, "No passenger checkbox for a truck")
	(dialog.get_node("%CancelButton") as Button).pressed.emit()
	check(point.actions.size() == 2, "Cancel leaves the plan's point untouched")
	await tree.process_frame
	return true

func test_lamp_selector() -> bool:
	var selector := LampSelector.new()
	viewport.add_child(selector)
	var reported: Array[StringName] = []
	selector.selected.connect(func(key: StringName) -> void: reported.append(key))
	selector.add_option(&"ONE", "One", "1")
	selector.add_option(&"TWO", "Two", "2", "", LampSelector.LAMP_AMBER)
	check(selector.selected_key() == &"ONE" and selector.option_button(&"ONE").button_pressed, "The first option starts selected")
	selector.option_button(&"TWO").button_pressed = true
	check(selector.selected_key() == &"TWO" and reported == [&"TWO"], "Pressing an option selects it and reports it once")
	check(not selector.option_button(&"ONE").button_pressed, "The other option is released")
	var lamp: TextureRect = selector.get_child(1).get_node("%Lamp")
	check(lamp.texture == LampSelector.LAMP_AMBER, "The selected option's lamp lights in its colour")
	check(selector.get_child(0).get_node("%Lamp").texture == LampSelectorOption.LAMP_OFF, "The other lamp is dark")
	selector.select(&"ONE")
	check(selector.selected_key() == &"ONE" and reported.size() == 1, "select() changes the switch without reporting")
	selector.free()
	return true

## Ticked and unticked checks must look alike apart from their icon. A state the theme leaves out
## falls back to Button's bakelite style, which gave ticked boxes under the mouse a button frame.
func test_check_theme() -> bool:
	var theme: Theme = load("res://assets/ui/theme/hinterland_theme.tres")
	for type: StringName in [&"CheckBox", &"CheckButton"]:
		for state: StringName in [&"normal", &"pressed", &"hover", &"hover_pressed"]:
			check(theme.has_stylebox(state, type), "%s has its own %s style" % [type, state])
		check(theme.get_stylebox(&"pressed", type) == theme.get_stylebox(&"normal", type)
			and theme.get_stylebox(&"hover_pressed", type) == theme.get_stylebox(&"hover", type),
			"%s looks the same ticked and unticked" % type)
	return true

## The illuminated key: a toggle button whose strip lamp follows its state.
func test_lamp_key() -> bool:
	var key := LampKey.create("Coal")
	viewport.add_child(key)
	check(key.toggle_mode and key.theme_type_variation == &"LampKey" and not key.is_lit(), "A new key is an unlit toggle in the LampKey style")
	var toggles: Array[bool] = []
	key.toggled.connect(func(on: bool) -> void: toggles.append(on))
	key.button_pressed = true
	check(key.is_lit() and toggles == [true], "Pressing the key lights its lamp and reports it")
	key.set_on(false)
	check(not key.is_lit() and toggles.size() == 1, "set_on() switches the lamp without reporting")
	var theme: Theme = load("res://assets/ui/theme/hinterland_theme.tres")
	check(theme.get_type_variation_base(&"LampKey") == &"Button", "LampKey is a Button variation")
	for state: StringName in [&"normal", &"pressed", &"hover", &"hover_pressed", &"disabled"]:
		check(theme.has_stylebox(state, &"LampKey") and theme.get_stylebox(state, &"LampKey").content_margin_bottom
			>= LampKey.LAMP_SIZE.y + LampKey.LAMP_BOTTOM_GAP, "The LampKey %s style leaves room for the lamp" % state)
	key.free()
	return true
