@icon("res://assets/icons/icon_good_white.png")
class_name GoodsTypesLoader extends AbstractGameTypeLoader

## Every good the game knows, one row each: {"key": "milk", "category": "LIQUID", "price": 250}. Passengers have no
## price, they pay fares (PassengerFares).
## Until 2026-12-07 the list was hard-coded here; a JSON catalog leaves room for more fields per good
## (a value for cargo pay, a wagon category) without touching code.
const CATALOG_PATH = "res://game/jsondata/goods.json"

## Keys end up in recipes, save files and icon file names (assets/icons/goods/generated/48/<key>.png),
## so they stay plain lowercase words joined by underscores.
const KEY_PATTERN = "^[a-z][a-z0-9_]*$"

## Override for alternate goods catalogs or isolated tests.
var catalog_path: String = CATALOG_PATH

func load_types() -> Error:
	var file: FileAccess = FileAccess.open(self.catalog_path, FileAccess.READ)
	if file == null:
		return self.fail("Cannot open the goods catalog %s." % self.catalog_path, FileAccess.get_open_error())
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return self.fail("Goods catalog %s, line %d: %s" % [self.catalog_path, parser.get_error_line(), parser.get_error_message()])
	if not parser.data is Array or parser.data.is_empty():
		return self.fail("Goods catalog %s must be a nonempty array of goods." % self.catalog_path)

	var key_pattern := RegEx.create_from_string(KEY_PATTERN)
	var definitions: Array[BaseGoodsType] = []
	for index: int in parser.data.size():
		var row: Variant = parser.data[index]
		var problem: String = _row_problem(row, key_pattern)
		if not problem.is_empty():
			return self.fail("Goods catalog %s, entry %d: %s" % [self.catalog_path, index + 1, problem])
		var category: BaseGoodsType.ResourceCategory = BaseGoodsType.ResourceCategory[row.category]
		definitions.append(BaseGoodsType.new(StringName(row.key), category, float(row.get("price", 0.0))))
	if validate_keys(definitions) != OK:
		return self.fail("Goods catalog %s lists a good twice." % self.catalog_path)

	# Publish only after the complete catalog has passed validation; the dictionary keeps file order.
	var by_key: Dictionary = {}
	for definition: BaseGoodsType in definitions:
		by_key[definition.key] = definition
	GameTypes.resource_types = by_key
	self.loading_finished.emit()
	return OK

## Why a catalog row cannot become a good, or "" when it can. Categories must be spelled exactly:
## BaseGoodsType.res_cat_str_to_enum() would quietly turn a typo into FREIGHT.
static func _row_problem(row: Variant, key_pattern: RegEx) -> String:
	if not row is Dictionary:
		return "expected an object like {\"key\": \"milk\", \"category\": \"LIQUID\"}."
	var key: Variant = row.get("key")
	if not key is String or key_pattern.search(key) == null:
		return "key must be a lowercase word like \"rail_tracks\"."
	var category: Variant = row.get("category")
	if not category is String or not BaseGoodsType.ResourceCategory.has(category):
		return "%s has category %s; use one of %s." % [key, category, ", ".join(BaseGoodsType.ResourceCategory.keys())]
	var price: Variant = row.get("price")
	if category == "PASSENGER":
		return "" if price == null else "%s is a passenger and can't have a price." % key
	if not (price is float or price is int) or not is_finite(float(price)) or float(price) <= 0.0:
		return "%s needs a price above 0." % key
	return ""
