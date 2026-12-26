## Shared formatting/assets for inventory widgets; no inventory mutation lives here.
class_name InventoryPresentation extends RefCounted

static var _icons: Dictionary = {}

static func quantity(amount: float) -> String:
	return str(int(amount)) if is_equal_approx(amount, roundf(amount)) else "%.1f" % amount

## "403 DM", without pfennigs.
static func price(amount: float) -> String:
	return CompanyData.format_cash(roundf(amount)).trim_suffix(".00").trim_prefix("DM ") + " DM"

## Each recipe line shows the quantity per batch and the stock available now, and with `industry` what one more unit
## costs there: "pays 403 DM", "wants 210 DM", and since when it has been waiting.
static func fill_recipe_list(list: ItemList, rows: Array[TransformedGood], inventory: GoodsInventory, inputs: bool, period: String = "batch",
		industry: IndustryData = null) -> void:
	list.clear()
	for row: TransformedGood in rows:
		var stock: String = "unavailable"
		if inventory != null:
			var amount: float = inventory.stack_amount(row.res_key) if inputs else inventory.get_amount(row.res_key)
			stock = "%s in stock" % quantity(amount)
		var batch_amount: String = ("%.3f" % row.res_modifier).rstrip("0").rstrip(".") if row.res_modifier < 1.0 else quantity(row.res_modifier)
		var label: String = "%s × %s per %s · %s" % [batch_amount, row.res_key.capitalize(), period, stock]
		label += _price_note(industry, inventory, row.res_key, inputs)
		if row.is_boost():
			# Optional input: shown with what it adds, e.g. "optional, +50 % output".
			label += " · optional, +%d %% output" % roundi(row.boost * 100.0)
		list.add_item(label, null, false)
	if rows.is_empty():
		list.add_item("None", null, false)

static func _price_note(industry: IndustryData, inventory: GoodsInventory, good: StringName, inputs: bool) -> String:
	if industry == null:
		return ""
	var amount: float = IndustryPrices.paid(industry, inventory, good) if inputs else IndustryPrices.wanted(industry, inventory, good)
	# Passengers, such as the soldiers of a barracks, have no price.
	if amount < 0.0:
		return ""
	var note: String = " · %s %s" % ["pays" if inputs else "wants", price(amount)]
	var days: int = floori(industry.waiting.days(good, GoodsWaiting.now_minutes()))
	if days > 0:
		note += ", waiting %d %s" % [days, "day" if days == 1 else "days"]
	return note

static func destination(interchange_id: int) -> String:
	if interchange_id < 0:
		return "Unassigned"
	if is_instance_valid(Managers.interchanges):
		var interchange: InterchangeData = Managers.interchanges.by_num.get(interchange_id)
		if interchange != null:
			return interchange_label(interchange)
	return "Interchange #%d" % interchange_id

## The interchange's name as the GUI shows it, "Town-Station" (see StationNames).
static func interchange_label(interchange: InterchangeData) -> String:
	return interchange.display_name()

static func icon(key: StringName) -> Texture2D:
	if not _icons.has(key):
		var path: String = "res://assets/icons/goods/generated/48/%s.png" % key
		if not ResourceLoader.exists(path):
			var good: BaseGoodsType = GameTypes.resource_types.get(key)
			var category: String = BaseGoodsType.ResourceCategory.keys()[good.res_cat] if good != null else "FREIGHT"
			path = BaseGoodsType.get_cat_image_path(category)
		_icons[key] = load(path) as Texture2D
	return _icons[key]
