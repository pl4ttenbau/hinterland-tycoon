@tool
class_name TransformedGood extends Resource

@export var res_key: String
@export var res_modifier: float

func _init(_key: String, _modifier: float):
	self.res_key = _key
	self.res_modifier = _modifier
	
func _to_string() -> String:
	return "<TransformedGood::%s %f>" % [self.res_key, self.res_modifier]

## Rows from {"grains": 2, "milk": 1}, in that order: a short way to write a recipe in code.
## Until 2026-12-07 recipes in code were strings like "2xgrains"; there was no room for more per row.
static func of_dict(amounts: Dictionary) -> Array[TransformedGood]:
	var rows: Array[TransformedGood] = []
	for key: Variant in amounts:
		rows.append(TransformedGood.new(String(key), float(amounts[key])))
	return rows
