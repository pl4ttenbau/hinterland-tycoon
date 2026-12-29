extends RefCounted
## The Industries tab of the WorldDialog: IndustryList's rows (type, total production, how much was transported,
## how full the storage is), sorting by fullness, and the link: a click on the name opens the IndustryDialog on
## top of the WorldDialog. TransportCredit: which industries a delivery is credited to. IndustryConnectionFinder:
## the possible sources and targets of an industry.
##
## No map: two industries are made here, each at its own interchange with 60 units of room.

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var viewport: SubViewport
var views: Array[Industry3D] = []
## Industries hold their connection weakly, so the suite keeps the interchanges alive.
var interchanges: Array[InterchangeData] = []

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	var old_industries: IndustrySpawner = Managers.industries
	var spawner := IndustrySpawner.new()
	tree.root.add_child(spawner)
	Managers.industries = spawner
	viewport = SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	# A carpenter three quarters full, and a sawmill, nearly empty.
	_industry("Carpenter", RecipeItem.of_dict({"lumber": 2}), RecipeItem.of_dict({"boards": 1}), 45.0)
	_industry("Sawmill", RecipeItem.of_dict({"lumber": 1}), RecipeItem.of_dict({"boards": 1, "bread": 1}), 6.0)
	for view: Industry3D in views:
		spawner.storage.add_container(view)

	for test: StringName in [&"test_rows", &"test_list", &"test_links", &"test_transport_credit", &"test_connections", &"test_all_connections", &"test_connection_list", &"test_goods_tab", &"test_small_screen", &"test_distance"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)

	for view: Industry3D in views:
		spawner.storage.remove_runtime_industry(view)
		view.free()
	Managers.industries = old_industries
	spawner.free()
	viewport.free()
	print("Industry list tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

func _industry(industry_name: String, requires: Array[RecipeItem], produces: Array[RecipeItem], stock: float) -> void:
	var industry := IndustryData.new(industry_name, Vector3.ZERO, IndustryType.new(industry_name, industry_name, null, 0, requires, produces))
	var interchange := InterchangeData.new()
	interchange.connections.connect_industry(industry)
	interchange.inventory.amount_max = 60.0
	check(interchange.inventory.add(&"lumber", stock), "%s has stock" % industry_name)
	interchanges.append(interchange)
	var view := Industry3D.new()
	view.industry = industry
	views.append(view)

func test_rows() -> bool:
	var carpenter: IndustryData = views[0].industry
	carpenter.ind_name = "VEB Holz"
	carpenter.produced_total = 319.6
	carpenter.transported_total = 79.9
	carpenter.own_transported_total = 32.0
	carpenter.wealth = 1234.4
	var cells: PackedStringArray = IndustryList.row(carpenter, views[0].get_inventory())
	check(cells == PackedStringArray(["VEB Holz", "Carpenter", "320", "25 %", "10 %", "1,234 DM", "75 %", "—"]), "Row: %s" % [cells])
	cells = IndustryList.row(views[1].industry, null)
	check(cells == PackedStringArray(["Sawmill", "Sawmill", "0", "—", "—", "1,000 DM", "—", "—"]), "Nothing made yet, no storage: %s" % [cells])
	carpenter.ind_name = "Carpenter"
	carpenter.produced_total = 0.0
	carpenter.transported_total = 0.0
	carpenter.own_transported_total = 0.0
	carpenter.wealth = IndustryData.STARTING_WEALTH
	return true

func test_list() -> bool:
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	await tree.process_frame
	var tabs: CategoryTabs = dialog.get_node("%Tabs")
	var list: IndustryList = dialog.get_node("%Industries").get_node("%IndustryList")
	var table: Tree = list.get_node("%IndustriesTable")
	var timer: Timer = list.get_node("%RefreshTimer")
	check(not list.is_visible_in_tree() and timer.is_stopped(), "Behind the Towns tab the list doesn't count")
	tabs.current_tab = 1
	await tree.process_frame
	check(list.is_visible_in_tree() and not timer.is_stopped(), "The Industries tab shows it, and it redraws itself")
	var first := func() -> String: return table.get_root().get_child(0).get_text(IndustryList.Column.NAME)
	check(table.get_root().get_child_count() == 2 and first.call() == "Carpenter", "One entry per industry, by name")

	# Else a title wraps when it gets its sort arrow, and the header row jumps.
	for column: int in range(IndustryList.TITLES.size()):
		var needed: int = list._header_width(IndustryList.TITLES[column])
		check(table.get_column_width(column) >= needed, "%s has room for its arrow: %d of %d px" % [IndustryList.TITLES[column], table.get_column_width(column), needed])

	views[1].industry.wealth = 20_000.0
	table.column_title_clicked.emit(IndustryList.Column.WEALTH, MOUSE_BUTTON_LEFT)
	check(first.call() == "Sawmill", "By wealth, 20,000 comes before 1,000")
	views[1].industry.wealth = IndustryData.STARTING_WEALTH
	table.column_title_clicked.emit(IndustryList.Column.FULL, MOUSE_BUTTON_LEFT)
	check(first.call() == "Carpenter", "75 % comes before 10 %")
	check(views[1].get_inventory().add(&"lumber", 54.0), "The sawmill's storage fills up")
	timer.timeout.emit()
	check(first.call() == "Sawmill" and table.get_root().get_child(0).get_text(IndustryList.Column.FULL) == "100 %", "The full one comes first now")
	viewport.remove_child(dialog)
	dialog.free()
	return true

func test_links() -> bool:
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	(dialog.get_node("%Tabs") as CategoryTabs).current_tab = 1
	await tree.process_frame
	var list: IndustryList = dialog.get_node("%Industries").get_node("%IndustryList")
	var rows: Array[TreeItem] = (list.get_node("%IndustriesTable") as Tree).get_root().get_children()

	list._click_cell(rows[0], IndustryList.Column.NAME)
	var industry: IndustryDialog = UiState.current_diag as IndustryDialog
	check(industry != null and industry.industry_view == views[0], "A click on the industry opens its window")
	if industry != null:
		industry.close_all()
		await tree.process_frame

	list._click_cell(rows[0], IndustryList.Column.TYPE)
	check(UiState.current_diag == dialog, "Closing it returns to the list; other cells open nothing")
	viewport.remove_child(dialog)
	dialog.free()
	return true

## Boards from a storage that two industries share are credited by what each has made, and never beyond that.
## Goods nobody there makes, and cargo put back where it was loaded, credit no one. What the company pays for a
## load is split the same way.
func test_transport_credit() -> bool:
	var carpenter: IndustryData = views[0].industry
	var sawmill: IndustryData = views[1].industry
	var shared: InterchangeData = interchanges[0]
	shared.connections.connect_industry(sawmill)
	var storage_id: int = shared.inventory.get_instance_id()
	carpenter.produced_total = 30.0
	sawmill.produced_total = 10.0
	var start: float = IndustryData.STARTING_WEALTH
	check(carpenter.wealth == start and sawmill.wealth == start, "Every industry starts with the same wealth")
	TransportCredit.credit(&"boards", {storage_id: 20.0}, 0)
	check(is_equal_approx(carpenter.transported_total, 15.0) and is_equal_approx(sawmill.transported_total, 5.0),
		"20 boards, split 3 : 1: %.1f and %.1f" % [carpenter.transported_total, sawmill.transported_total])
	TransportCredit.credit(&"bread", {storage_id: 2.0}, 0)
	check(is_equal_approx(carpenter.transported_total, 15.0) and is_equal_approx(sawmill.transported_total, 7.0), "Only the sawmill makes bread")
	TransportCredit.credit(&"lumber", {storage_id: 5.0}, 0)
	TransportCredit.credit(&"boards", {storage_id: 5.0}, storage_id)
	check(is_equal_approx(carpenter.transported_total, 15.0), "Goods they don't make and cargo put back count for nobody")
	TransportCredit.credit(&"boards", {storage_id: 500.0}, 0)
	check(carpenter.transported_share() == 1.0 and sawmill.transported_share() == 1.0, "Never more than was made")
	check(carpenter.wealth == start and sawmill.wealth == start, "They are paid when their goods are loaded, not here")
	TransportCredit.pay_makers(storage_id, &"boards", 400.0)
	check(is_equal_approx(carpenter.wealth, start + 300.0) and is_equal_approx(sawmill.wealth, start + 100.0),
		"400 DM for boards, split 3 : 1: %.0f and %.0f" % [carpenter.wealth, sawmill.wealth])
	TransportCredit.pay_makers(storage_id, &"bread", 50.0)
	check(is_equal_approx(carpenter.wealth, start + 300.0) and is_equal_approx(sawmill.wealth, start + 150.0), "The bread is the sawmill's alone")
	return true

func _site(industry_name: String, km: float, requires: Array[RecipeItem], produces: Array[RecipeItem]) -> IndustryData:
	var position := Vector3(km * 1000.0, 0, 0)
	return IndustryData.new(industry_name, position, IndustryType.new(industry_name, industry_name, null, 0, requires, produces))

## A bakery between farms and shops: its sources and targets, nearest first, in kilometres; goods the taker can
## do without are optional, and industries with nothing in common don't appear.
func test_connections() -> bool:
	var needs: Array[RecipeItem] = RecipeItem.of_dict({"grains": 2})
	needs.append(RecipeItem.new("milk", 1.0, 0.5))
	var bakery: IndustryData = _site("Bakery", 0.0, needs, RecipeItem.of_dict({"bread": 1}))
	var far_farm: IndustryData = _site("Far farm", 5.0, RecipeItem.of_dict({}), RecipeItem.of_dict({"grains": 1}))
	var near_farm: IndustryData = _site("Near farm", 2.0, RecipeItem.of_dict({}), RecipeItem.of_dict({"milk": 1, "grains": 1}))
	var shop: IndustryData = _site("Shop", 3.0, RecipeItem.of_dict({"bread": 1}), RecipeItem.of_dict({}))
	var mine: IndustryData = _site("Mine", 1.0, RecipeItem.of_dict({}), RecipeItem.of_dict({"coal": 1}))
	var all: Array[IndustryData] = [far_farm, bakery, shop, mine, near_farm]

	var sources: Array[PossibleIndustryConnection] = IndustryConnectionFinder.sources_of(bakery, all)
	var seen: Array[String] = []
	for source: PossibleIndustryConnection in sources:
		seen.append("%s %s %.1f %s" % [source.good, source.partner.ind_name, source.distance_km, source.optional])
	check(seen == (["grains Near farm 2.0 false", "milk Near farm 2.0 true", "grains Far farm 5.0 false"] as Array[String]), "Sources: %s" % [seen])
	var targets: Array[PossibleIndustryConnection] = IndustryConnectionFinder.targets_of(bakery, all)
	check(targets.size() == 1 and targets[0].partner == shop and targets[0].good == &"bread"
		and targets[0].direction == PossibleIndustryConnection.Direction.TO, "The shop is the only target")
	var from_farm: Array[PossibleIndustryConnection] = IndustryConnectionFinder.targets_of(near_farm, all)
	check(from_farm.size() == 2 and from_farm[1].good == &"milk" and from_farm[1].optional, "Seen from the farm, the bakery's milk is optional too")
	check(IndustryConnectionFinder.sources_of(mine, all).is_empty() and IndustryConnectionFinder.targets_of(mine, all).is_empty(), "Nobody here needs coal")
	for industry: IndustryData in all:
		GlobalState.industries.erase(industry)
	return true

## Every producer with every taker of the map: the most waiting at the producer first, then the nearest. A sawmill's
## yard at the forest's own station shares its storage, so nothing has to be carried there.
func test_all_connections() -> bool:
	var before: int = views.size()
	var none: Array[RecipeItem] = RecipeItem.of_dict({})
	var for_shop: Array[RecipeItem] = RecipeItem.of_dict({"boards": 1})
	for_shop.append(RecipeItem.new("lumber", 1.0, 0.5))
	_industry("Forest", none, RecipeItem.of_dict({"lumber": 1}), 40.0)
	_industry("Mill", RecipeItem.of_dict({"lumber": 1}), RecipeItem.of_dict({"boards": 1}), 1.0)
	_industry("Kiosk", for_shop, none, 1.0)
	_industry("Yard", RecipeItem.of_dict({"lumber": 1}), none, 1.0)
	var all: Array[Industry3D] = views.slice(before)
	all[1].industry.pos = Vector3(4000.0, 0, 0)
	all[2].industry.pos = Vector3(1000.0, 0, 0)
	interchanges[before].connections.connect_industry(all[3].industry)

	var seen := func() -> Array[String]:
		var texts: Array[String] = []
		for connection: PossibleIndustryConnection in IndustryConnectionFinder.all_between(all):
			texts.append("%s %s-%s %.1f km %.0f %s" % [connection.good, connection.industry.ind_name, connection.partner.ind_name,
				connection.distance_km, connection.waiting, connection.optional])
		return texts
	var expected: Array[String] = ["lumber Forest-Kiosk 1.0 km 40 true", "lumber Forest-Mill 4.0 km 40 false", "boards Mill-Kiosk 3.0 km 0 false"]
	check(seen.call() == expected, "Pairs: %s" % [seen.call()])
	check(all[1].get_inventory().add(&"boards", 50.0), "The mill has made boards")
	check(seen.call()[0] == "boards Mill-Kiosk 3.0 km 50 false", "Now its boards come first: %s" % [seen.call()])

	for view: Industry3D in all:
		GlobalState.industries.erase(view.industry)
		views.erase(view)
		view.free()
	interchanges.resize(before)
	return true

## Below the industries, the selected one's connections; a click on a partner selects it above and shows its own.
## Runs last: it adds a shop, two kilometres away, that buys boards.
func test_connection_list() -> bool:
	_industry("Shop", RecipeItem.of_dict({"boards": 1}), RecipeItem.of_dict({}), 1.0)
	var shop: IndustryData = views[2].industry
	shop.pos = Vector3(2000.0, 0, 0)
	Managers.industries.storage.add_container(views[2])
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	(dialog.get_node("%Tabs") as CategoryTabs).current_tab = 1
	await tree.process_frame
	var tab: IndustriesTab = dialog.get_node("%Industries")
	var list: IndustryList = tab.get_node("%IndustryList")
	var header: SectionHeader = tab.get_node("%ConnectionsHeader")
	var connections: ConnectionList = tab.get_node("%ConnectionList")
	var table: Tree = connections.get_node("%ConnectionsTable")
	var note: Label = connections.get_node("%NoConnections")
	check(note.visible and note.text == ConnectionList.NOTHING_SELECTED and not table.visible, "Without a selection it says what to do")

	list.select_industry(views[1].industry)
	var rows: Array[TreeItem] = table.get_root().get_children()
	check(header.title == "Connections of Sawmill" and rows.size() == 1, "The sawmill has one connection: %d" % rows.size())
	if rows.size() == 1:
		var texts: Array[String] = []
		for column: int in range(ConnectionList.TITLES.size()):
			texts.append(rows[0].get_text(column))
		check(texts == (["Boards", "to", "Shop", "2.0 km"] as Array[String]), "Its boards could go to the shop: %s" % [texts])
		connections._click_cell(rows[0], ConnectionList.Column.PARTNER)
	check(list.selected_entry() == views[2] and header.title == "Connections of Shop", "A click on the shop selects it above")
	rows = table.get_root().get_children()
	check(rows.size() == 2 and rows[0].get_text(ConnectionList.Column.DIRECTION) == "from", "The shop has two sources: %d" % rows.size())

	Managers.industries.storage.remove_runtime_industry(views[0])
	list.refresh()
	check(table.get_root().get_child_count() == 1, "A closed industry drops out on the next redraw")
	Managers.industries.storage.add_container(views[0])
	viewport.remove_child(dialog)
	dialog.free()
	return true

## The Goods tab: every pair on the map, filtered by good; a click on either industry opens its window. The shop from
## the test before is here too, and buys boards from the sawmill and the carpenter, who share a storage.
func test_goods_tab() -> bool:
	_industry("Forest", RecipeItem.of_dict({}), RecipeItem.of_dict({"lumber": 1}), 50.0)
	var forest: Industry3D = views[3]
	forest.industry.pos = Vector3(-1000.0, 0, 0)
	Managers.industries.storage.add_container(forest)
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	(dialog.get_node("%Tabs") as CategoryTabs).current_tab = WorldDialog.Page.GOODS
	await tree.process_frame
	var tab: GoodsTab = dialog.get_node("%Goods")
	check((dialog.get_node("%Pages") as TabContainer).get_current_tab_control() == tab, "The third tab shows the goods")
	var filter: OptionButton = tab.get_node("%GoodFilter")
	var list: GoodsList = tab.get_node("%GoodsList")
	var table: Tree = list.get_node("%GoodsTable")
	var timer: Timer = list.get_node("%RefreshTimer")
	var texts := func(index: int) -> Array[String]:
		var cells: Array[String] = []
		for column: int in range(GoodsList.TITLES.size()):
			cells.append(table.get_root().get_child(index).get_text(column))
		return cells
	check(table.get_root().get_child_count() == 4, "Lumber to two, boards from two: %d" % table.get_root().get_child_count())
	check(texts.call(0) == (["Lumber", "Forest", "Carpenter", "1.0 km", "50"] as Array[String]), "The waiting lumber first: %s" % [texts.call(0)])

	var choices: Array[String] = []
	for index: int in range(filter.item_count):
		choices.append(filter.get_item_text(index))
	check(choices == (["All goods", "Boards", "Lumber"] as Array[String]), "Only goods that have a taker: %s" % [choices])
	filter.select(1)
	filter.item_selected.emit(1)
	check(table.get_root().get_child_count() == 2 and texts.call(0)[GoodsList.Column.TO] == "Shop", "Only the boards")
	filter.select(0)
	filter.item_selected.emit(0)
	check(table.get_root().get_child_count() == 4, "All goods again")

	check(not timer.is_stopped() and forest.get_inventory().add(&"lumber", 5.0), "The forest goes on working")
	timer.timeout.emit()
	check(texts.call(0)[GoodsList.Column.WAITING] == "55", "The tick shows it: %s" % [texts.call(0)])

	for column: int in [GoodsList.Column.FROM, GoodsList.Column.TO]:
		list._click_cell(table.get_root().get_child(0), column)
		var window: IndustryDialog = UiState.current_diag as IndustryDialog
		var expected: Industry3D = forest if column == GoodsList.Column.FROM else views[0]
		check(window != null and window.industry_view == expected, "A click on %s opens its window" % expected.industry.ind_name)
		if window != null:
			window.close_all()
			await tree.process_frame
	check(UiState.current_diag == dialog, "Closing it returns to the list")

	viewport.remove_child(dialog)
	dialog.free()
	Managers.industries.storage.remove_runtime_industry(forest)
	views.pop_back()
	interchanges.pop_back()
	forest.free()
	return true

## The dialog has its preferred height where there is room, and on a small screen gets lower instead of sticking out,
## so that the Close button stays in reach. The connections are open here: the tallest page.
func test_small_screen() -> bool:
	var dialog := WorldDialog.create()
	viewport.add_child(dialog)
	(dialog.get_node("%Tabs") as CategoryTabs).current_tab = 1
	var panel: Control = dialog.get_node("Panel")
	var button: Control = dialog.get_node("%CancelButton")
	(dialog.get_node("%Industries/%IndustryList") as IndustryList).select_industry(views[2].industry)
	for height: int in [1080, 768, 720, 600]:
		viewport.size = Vector2i(1280, height)
		for frame: int in range(3):
			await tree.process_frame
		var wanted: float = minf(dialog.preferred_height, height - GameDialog.SCREEN_MARGIN)
		check(is_equal_approx(panel.size.y, wanted), "On a screen %d high the dialog is %.0f high: %.0f" % [height, wanted, panel.size.y])
		check(panel.global_position.y >= 0.0 and button.get_global_rect().end.y <= height, "Title and Close button are visible at %d" % height)
	viewport.size = Vector2i(1280, 720)
	viewport.remove_child(dialog)
	dialog.free()
	return true

## Towns and industries show how far they are from the player, in game world kilometres with one decimal; sorted by it,
## the nearest comes first.
func test_distance() -> bool:
	var km: float = 1000.0
	var old_player: PlayerAvatar = GlobalState.player
	var player := PlayerAvatar.new()
	player.control = PlayerControl.new()
	player.control.avatar = player
	player.walking_camera = Camera3D.new()
	viewport.add_child(player.walking_camera)
	# 300 m up in the air: height must not count.
	player.walking_camera.global_position = Vector3(3.0 * km, 300.0, 0)
	GlobalState.player = player
	var town := TownData.new()
	town.town_name = "Dolinsk"
	town.pos_xz = Vector2(3.0 * km, 4.26 * km)
	check(TownList.row(town, [])[TownList.Column.DISTANCE] == "4.3 km", "The town: %s" % [TownList.row(town, [])])

	# The shop is at 2 km, the two others at 0.
	var list: IndustryList = load("res://scenes/ui/dialogs/industries/industry_list.tscn").instantiate()
	viewport.add_child(list)
	var table: Tree = list.get_node("%IndustriesTable")
	table.column_title_clicked.emit(IndustryList.Column.DISTANCE, MOUSE_BUTTON_LEFT)
	var texts: Array[String] = []
	for item: TreeItem in table.get_root().get_children():
		texts.append(item.get_text(IndustryList.Column.DISTANCE))
	check(texts == (["1.0 km", "3.0 km", "3.0 km"] as Array[String]), "Nearest first: %s" % [texts])

	GlobalState.player = old_player
	list.free()
	player.walking_camera.free()
	player.control.free()
	player.free()
	return true
