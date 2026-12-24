## The Industries tab of the WorldDialog: every industry in one list (IndustryList). A click on an industry's
## name opens its IndustryDialog on top; closing it returns here.
class_name IndustriesTab extends VBoxContainer

@onready var _list: IndustryList = %IndustryList


func _ready() -> void:
	_list.industry_opened.connect(show_industry)


## Open `view`'s window on top of the dialog. Added directly, not with GameDialog.open(), which refuses while
## a dialog is open.
func show_industry(view: Industry3D) -> IndustryDialog:
	var dialog := IndustryDialog.create(view)
	get_tree().root.add_child(dialog)
	return dialog
