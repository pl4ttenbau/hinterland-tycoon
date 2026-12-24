## What there is in the world and where transport is missing; opened with M. One tab each: the towns (TownsTab),
## the industries (IndustriesTab) and the passengers nobody took along (PassengersTab). The lists that belong to the company (lines, vehicles) keep their own dialogs.
##
## Each page is a scene of its own and fills itself, so this dialog only holds them together. The tabs are the
## wide ones of the transfer dialog (CategoryTabs). The TabContainer behind them only switches the pages: its own
## tabs are hidden and it draws no panel, which would be one frame too many around the tables.
class_name WorldDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/world/world_dialog.tscn"

@onready var _tabs: CategoryTabs = %Tabs
@onready var _pages: TabContainer = %Pages


static func create() -> WorldDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as WorldDialog


func _ready() -> void:
	# In the order of the pages in the scene.
	_tabs.add_tab("Towns", preload("res://assets/icons/icon_town_white.png"), "Stations and waiting passengers")
	_tabs.add_tab("Industries", preload("res://assets/icons/icon_industry_white.png"), "Production and transport")
	_tabs.add_tab("Passengers", preload("res://assets/icons/icon_passenger_white.png"), "Unserved trips")
	_tabs.tab_changed.connect(func(index: int) -> void: _pages.current_tab = index)
	%CancelButton.grab_focus()
