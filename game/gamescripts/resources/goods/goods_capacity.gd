@icon("res://assets/icons/inventory/goods_capacity.svg")
class_name GoodsCapacity extends Resource

@export var goods_cat: GoodsType.ResourceCategory

@export var amount: int

static func of(_amount: int, _cat: GoodsType.ResourceCategory) -> GoodsCapacity:
	var inst := GoodsCapacity.new()
	inst.amount = _amount
	inst.goods_cat = _cat
	return inst
	
static func of_json(_capacity_dict: Dictionary) -> GoodsCapacity:
	var _amount: int = _capacity_dict.get("amount") as int
	var cat_str: String = _capacity_dict.get("cat")
	return GoodsCapacity.of(_amount, GoodsType.res_cat_str_to_enum(cat_str))
