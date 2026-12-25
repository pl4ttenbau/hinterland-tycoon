## The Goods tab of the WorldDialog: every possible delivery on the map (GoodsList), with a choice of one good to see
## only that. A click on an industry's name opens its IndustryDialog on top; closing it returns here.
class_name GoodsTab extends VBoxContainer

@onready var _filter: OptionButton = %GoodFilter
@onready var _list: GoodsList = %GoodsList


func _ready() -> void:
	_fill_filter()
	_filter.item_selected.connect(func(index: int) -> void: _list.good = _filter.get_item_metadata(index))
	_list.industry_opened.connect(open_industry)


## Open the window of `industry` on top of the dialog; returns it (null if its building is gone).
func open_industry(industry: IndustryData) -> IndustryDialog:
	for view: Industry3D in IndustryList.placed_industries():
		if is_instance_valid(view) and view.industry == industry:
			var dialog := IndustryDialog.create(view)
			get_tree().root.add_child(dialog)
			return dialog
	return null


## Filled once: no industry is built while the dialog is open. Only goods that have a row, so no choice leads to an
## empty table.
func _fill_filter() -> void:
	_filter.clear()
	_filter.add_item("All goods")
	_filter.set_item_metadata(0, &"")
	for good: StringName in GoodsList.goods_on_map():
		_filter.add_item(String(good).capitalize())
		_filter.set_item_metadata(_filter.item_count - 1, good)
	_filter.select(0)
