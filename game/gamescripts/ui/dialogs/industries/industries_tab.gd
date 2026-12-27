## The Industries tab of the WorldDialog: every industry in one list (IndustryList), and below it the possible
## sources and targets of the selected one (ConnectionList), headed with where its own truck is, if one is under way. A click on an industry's name opens its
## IndustryDialog on top; closing it returns here. A click on a partner below selects it above.
class_name IndustriesTab extends VBoxContainer

@onready var _list: IndustryList = %IndustryList
@onready var _header: SectionHeader = %ConnectionsHeader
@onready var _connections: ConnectionList = %ConnectionList


func _ready() -> void:
	_list.industry_selected.connect(_on_industry_selected)
	_list.industry_opened.connect(show_industry)
	# The same tick redraws both, so a mine built meanwhile shows up below as well.
	_list.refreshed.connect(_on_list_refreshed)
	_connections.partner_picked.connect(_list.select_industry)
	_on_industry_selected(null)


func _on_industry_selected(view: Industry3D) -> void:
	_header.title = title_for(view)
	_connections.show_industry(view.industry if view != null else null)


func _on_list_refreshed() -> void:
	# Its truck may have left or arrived.
	_header.title = title_for(_list.selected_entry())
	_connections.refresh()


## "Connections of Sawmill", and with a truck under way "Connections of Sawmill · Truck to Yard: 12 Boards".
static func title_for(view: Industry3D) -> String:
	if view == null:
		return "Connections"
	var title: String = "Connections of %s" % IndustryList.name_of(view.industry)
	var truck: IndustryTruckRun = IndustryTruckRun.sent_by(view)
	if truck == null:
		truck = IndustryTruckRun.ordered_by(view)
	return "%s · %s" % [title, truck.describe()] if truck != null else title


## Open `view`'s window on top of the dialog. Added directly, not with GameDialog.open(), which refuses while
## a dialog is open.
func show_industry(view: Industry3D) -> IndustryDialog:
	var dialog := IndustryDialog.create(view)
	get_tree().root.add_child(dialog)
	return dialog
