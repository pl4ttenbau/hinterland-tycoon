## What there is in the world and where transport is missing; opened with M. One tab each: the towns (TownsTab),
## the industries (IndustriesTab), the goods they could deliver to each other (GoodsTab), the passengers nobody
## took along (PassengersTab), and how the player's company is doing (CompanyTab). The company's lines and vehicles
## keep their own dialogs; the Company tab opens them on top.
##
## Each page is a scene of its own and fills itself, so this dialog only holds them together. The tabs are the
## wide ones of the transfer dialog (CategoryTabs). The TabContainer behind them only switches the pages: its own
## tabs are hidden and it draws no panel, which would be one frame too many around the tables.
class_name WorldDialog extends ModalGameDialog

## The tabs, in the order of the pages in the scene.
enum Page { TOWNS, INDUSTRIES, GOODS, PASSENGERS, COMPANY }

const SCENE_PATH = "res://scenes/ui/dialogs/world/world_dialog.tscn"

@onready var _tabs: CategoryTabs = %Tabs
@onready var _pages: TabContainer = %Pages


static func create() -> WorldDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as WorldDialog


## Open the dialog on one page, e.g. Page.COMPANY from the circular menu.
static func open_on(page: Page) -> WorldDialog:
	var dialog := create()
	(Engine.get_main_loop() as SceneTree).root.add_child(dialog)
	dialog._tabs.current_tab = page
	return dialog


## Show the trips from and to `town` that nobody served. Asked for in a town's window, which mostly lies on top of an
## open WorldDialog: that one is used again, so windows don't pile up (world, town, world, town ...).
static func show_unserved_trips(town: TownData) -> WorldDialog:
	var dialog := UiState.find_dialog(WorldDialog) as WorldDialog
	if dialog == null:
		dialog = create()
		(Engine.get_main_loop() as SceneTree).root.add_child(dialog)
	dialog._tabs.current_tab = Page.PASSENGERS
	(dialog.get_node("%Passengers") as PassengersTab).filter_by(town)
	return dialog


func _ready() -> void:
	# In the order of Page. Subtitles stay short: a tab is only some 230 px wide and does not clip them.
	_tabs.add_tab("Towns", preload("res://assets/icons/icon_town_white.png"), "Stations")
	_tabs.add_tab("Industries", preload("res://assets/icons/icon_industry_white.png"), "Production")
	_tabs.add_tab("Goods", preload("res://assets/icons/icon_good_white.png"), "Supply & Demand")
	_tabs.add_tab("Passengers", preload("res://assets/icons/icon_passenger_white.png"), "Unserved trips")
	_tabs.add_tab("Company", preload("res://assets/icons/icon_company_white.png"), "Money")
	_tabs.tab_changed.connect(func(index: int) -> void: _pages.current_tab = index)
	%CancelButton.grab_focus()
