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
	_industry("Carpenter", TransformedGood.of_dict({"lumber": 2}), TransformedGood.of_dict({"boards": 1}), 45.0)
	_industry("Sawmill", TransformedGood.of_dict({"lumber": 1}), TransformedGood.of_dict({"boards": 1, "bread": 1}), 6.0)
	for view: Industry3D in views:
		spawner.storage.add_container(view)

	for test: StringName in [&"test_rows", &"test_list", &"test_links", &"test_transport_credit", &"test_connections"]:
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

func _industry(industry_name: String, requires: Array[TransformedGood], produces: Array[TransformedGood], stock: float) -> void:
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
	var cells: PackedStringArray = IndustryList.row(carpenter, views[0].get_inventory())
	check(cells == PackedStringArray(["VEB Holz", "Carpenter", "320", "25 %", "75 %"]), "Row: %s" % [cells])
	cells = IndustryList.row(views[1].industry, null)
	check(cells == PackedStringArray(["Sawmill", "Sawmill", "0", "—", "—"]), "Nothing made yet, no storage: %s" % [cells])
	carpenter.ind_name = "Carpenter"
	carpenter.produced_total = 0.0
	carpenter.transported_total = 0.0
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
## Goods nobody there makes, and cargo put back where it was loaded, credit no one.
func test_transport_credit() -> bool:
	var carpenter: IndustryData = views[0].industry
	var sawmill: IndustryData = views[1].industry
	var shared: InterchangeData = interchanges[0]
	shared.connections.connect_industry(sawmill)
	var storage_id: int = shared.inventory.get_instance_id()
	carpenter.produced_total = 30.0
	sawmill.produced_total = 10.0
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
	return true

func _site(industry_name: String, real_km: float, requires: Array[TransformedGood], produces: Array[TransformedGood]) -> IndustryData:
	var position := Vector3(real_km * 1000.0 * GameConstants.MAP_DISTANCE_SCALE, 0, 0)
	return IndustryData.new(industry_name, position, IndustryType.new(industry_name, industry_name, null, 0, requires, produces))

## A bakery between farms and shops: its sources and targets, nearest first, in real kilometres; goods the taker can
## do without are optional, and industries with nothing in common don't appear.
func test_connections() -> bool:
	var needs: Array[TransformedGood] = TransformedGood.of_dict({"grains": 2})
	needs.append(TransformedGood.new("milk", 1.0, 0.5))
	var bakery: IndustryData = _site("Bakery", 0.0, needs, TransformedGood.of_dict({"bread": 1}))
	var far_farm: IndustryData = _site("Far farm", 5.0, TransformedGood.of_dict({}), TransformedGood.of_dict({"grains": 1}))
	var near_farm: IndustryData = _site("Near farm", 2.0, TransformedGood.of_dict({}), TransformedGood.of_dict({"milk": 1, "grains": 1}))
	var shop: IndustryData = _site("Shop", 3.0, TransformedGood.of_dict({"bread": 1}), TransformedGood.of_dict({}))
	var mine: IndustryData = _site("Mine", 1.0, TransformedGood.of_dict({}), TransformedGood.of_dict({"coal": 1}))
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
