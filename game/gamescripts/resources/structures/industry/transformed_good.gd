@tool
class_name TransformedGood extends Resource

@export var res_key: String
@export var res_modifier: float
## 0 for an ordinary input or output. Above 0 the row is an optional input, a boost: the industry
## runs without it, and a batch that finds it in stock uses it and makes (1 + boost) times its
## outputs (0.5 = 50 % more). Several boosts in stock add up. Since 2026-12-07 (economy 9, 5c).
@export var boost: float = 0.0

func _init(_key: String, _modifier: float, _boost: float = 0.0):
	self.res_key = _key
	self.res_modifier = _modifier
	self.boost = _boost

func is_boost() -> bool:
	return boost > 0.0

func _to_string() -> String:
	if is_boost():
		return "<TransformedGood::%s %f boost %f>" % [self.res_key, self.res_modifier, self.boost]
	return "<TransformedGood::%s %f>" % [self.res_key, self.res_modifier]

## Rows from {"grains": 2, "milk": 1}, in that order: a short way to write a recipe in code.
## Until 2026-12-07 recipes in code were strings like "2xgrains"; there was no room for more per row.
static func of_dict(amounts: Dictionary) -> Array[TransformedGood]:
	var rows: Array[TransformedGood] = []
	for key: Variant in amounts:
		rows.append(TransformedGood.new(String(key), float(amounts[key])))
	return rows
