## One good in a recipe and how much of it: an input or output of an industry, or a material a building is made of.
## Called TransformedGood until 2026-12-27.
@tool
@icon("res://assets/icons/inventory/recipe_item.svg")
class_name RecipeItem extends Resource

## The good's key, as in goods.json.
@export var good: String
## Units per batch; for a shop's demand, what its customers use up in the time asked for.
@export var amount: float
## 0 for an ordinary input or output. Above 0 the item is an optional input, a boost: the industry
## runs without it, and a batch that finds it in stock uses it and makes (1 + boost) times its
## outputs (0.5 = 50 % more). Several boosts in stock add up. Since 2026-12-07 (economy 9, 5c).
@export var boost: float = 0.0

func _init(_good: String, _amount: float, _boost: float = 0.0):
	self.good = _good
	self.amount = _amount
	self.boost = _boost

func is_boost() -> bool:
	return boost > 0.0

func _to_string() -> String:
	if is_boost():
		return "<RecipeItem::%s %f boost %f>" % [self.good, self.amount, self.boost]
	return "<RecipeItem::%s %f>" % [self.good, self.amount]

## Items from {"grains": 2, "milk": 1}, in that order: a short way to write a recipe in code.
## Until 2026-12-07 recipes in code were strings like "2xgrains"; there was no room for more per item.
static func of_dict(amounts: Dictionary) -> Array[RecipeItem]:
	var items: Array[RecipeItem] = []
	for key: Variant in amounts:
		items.append(RecipeItem.new(String(key), float(amounts[key])))
	return items
