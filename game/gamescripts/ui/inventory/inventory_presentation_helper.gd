## Puts goods into words and pictures for every window that shows them: amounts, recipe lines with prices, destinations, icons.
## Only static functions; it never changes an inventory.
@icon("res://assets/icons/inventory/inventory_presentation.svg")
class_name InventoryPresentationHelper extends RefCounted

## A price less than this far from the base price, in percent, is neither good nor bad (tint_price()).
const NORMAL_PERCENT: int = 10

static var _icons: Dictionary = {}

static func quantity(amount: float) -> String:
	return DecimalStringHelper.trimmed(amount, 1)

## What a vehicle has on board: "12 Boards, 3 Passengers", or `empty`.
static func load_text(inventory: GoodsInventory, empty: String = "Nothing") -> String:
	if inventory == null:
		return empty
	# Added up per good: passengers have a stack for each destination.
	var amounts: Dictionary[StringName, float] = {}
	for stack: InventoryStack in inventory.stacks(false) + inventory.stacks(true):
		amounts[stack.good_key] = amounts.get(stack.good_key, 0.0) + stack.amount
	var parts: PackedStringArray = []
	for key: StringName in amounts:
		if amounts[key] > 0.0:
			var good: GoodsType = GameTypes.resource_types.get(key)
			parts.append("%s %s" % [quantity(amounts[key]), good.get_display_text() if good != null else String(key)])
	return ", ".join(parts) if not parts.is_empty() else empty

## Each recipe line shows the quantity per batch and the stock available now, and with `industry` what one more unit
## costs there: "pays 403 DM (+15 %)", "wants 210 DM (−40 %)", and since when it has been waiting. The colour says whether
## that is a good price for the carrier (tint_price()).
static func fill_recipe_list(list: ItemList, rows: Array[RecipeItem], inventory: GoodsInventory, inputs: bool, period: String = "batch",
		industry: IndustryData = null) -> void:
	list.clear()
	for row: RecipeItem in rows:
		var stock: String = "unavailable"
		if inventory != null:
			var amount: float = inventory.get_amount(row.good)
			if inputs:
				amount = industry.usable_stock(inventory, row.good) if industry != null else inventory.stack_amount(row.good)
			stock = "%s in stock" % quantity(amount)
		var batch_amount: String = DecimalStringHelper.trimmed(row.amount, 3 if row.amount < 1.0 else 2)
		var label: String = "%s × %s per %s · %s" % [batch_amount, row.good.capitalize(), period, stock]
		label += _price_note(industry, inventory, row.good, inputs)
		if row.is_boost():
			# Optional input: shown with what it adds, e.g. "optional, +50 % output".
			label += " · optional, +%d %% output" % roundi(row.boost * 100.0)
		var index: int = list.add_item(label, null, false)
		var price: float = _price(industry, inventory, row.good, inputs)
		# A good price is no use when the industry can't pay it.
		if price >= 0.0 and (not inputs or IndustryPrices.affordable(industry, inventory, row.good, 1.0) >= 1.0):
			tint_price(list, index, row.good, price, inputs)
	if rows.is_empty():
		list.add_item("None", null, false)

static func _price_note(industry: IndustryData, inventory: GoodsInventory, good: StringName, inputs: bool) -> String:
	if industry == null:
		return ""
	var amount: float = _price(industry, inventory, good, inputs)
	if amount < 0.0:
		return ""
	var note: String = " · %s %s" % ["pays" if inputs else "wants", price_text(good, amount)]
	if inputs and IndustryPrices.affordable(industry, inventory, good, 1.0) < 1.0:
		note += ", but is short of money"
	var days: int = floori(industry.waiting.days(good, GoodsWaiting.now_minutes()))
	if days > 0:
		note += ", waiting %d %s" % [days, "day" if days == 1 else "days"]
	return note

## What one more unit costs at `industry`; -1 without one, and for passengers, such as the soldiers of a barracks.
static func _price(industry: IndustryData, inventory: GoodsInventory, good: StringName, inputs: bool) -> float:
	if industry == null:
		return -1.0
	return IndustryPrices.paid(industry, inventory, good) if inputs else IndustryPrices.wanted(industry, inventory, good)

## The price of one unit and how far it is from the good's base price: "403 DM (+15 %)", "210 DM (−40 %)".
static func price_text(good: StringName, price: float) -> String:
	var percent: int = _percent_from_base(good, price)
	var sign_text: String = "+" if percent > 0 else ("−" if percent < 0 else "±")
	return "%s (%s%d %%)" % [DecimalStringHelper.money(price), sign_text, absi(percent)]

## Colours a line with a price: green when it is good for the carrier, red when it is bad. Selling is good above the base
## price, buying below it. Near the base price (NORMAL_PERCENT) the line keeps its colour.
static func tint_price(list: ItemList, index: int, good: StringName, price: float, selling: bool) -> void:
	var gain: int = _percent_from_base(good, price) * (1 if selling else -1)
	if absi(gain) < NORMAL_PERCENT:
		return
	# The same colours as the status line of the dialogs (GameDialog.STATUS_STYLES).
	list.set_item_custom_fg_color(index, list.get_theme_color(&"font_color", &"SuccessLabel" if gain > 0 else &"ErrorLabel"))

static func _percent_from_base(good: StringName, price: float) -> int:
	var type: GoodsType = GoodsType.get_by_key(good)
	if type == null or type.price <= 0.0:
		return 0
	# Snapped first: 18.5 may be stored as 18.4999…, which would become 18.
	return roundi(snappedf((price / type.price - 1.0) * 100.0, 0.01))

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
			var good: GoodsType = GameTypes.resource_types.get(key)
			var category: String = GoodsType.ResourceCategory.keys()[good.res_cat] if good != null else "FREIGHT"
			path = GoodsType.get_cat_image_path(category)
		_icons[key] = load(path) as Texture2D
	return _icons[key]
