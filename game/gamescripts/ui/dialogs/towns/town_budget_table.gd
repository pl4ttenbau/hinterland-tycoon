## A town's money on the town screen, next to its figures: what it has, from when on it counts as rich
## (TownData.RICH_PER_RESIDENT), and what it took in over the last 24 hours, from taxes and from the shops (TownBudget).
## Towns have no expenses yet, so there is no row for them.
##
## The TownDialog calls refresh() together with the figures.
class_name TownBudgetTable extends GridContainer

## The row labels, in order; values() gives the values in the same order. "Last 24 hours" is a heading without a value.
const LABELS: Array[String] = ["Wealth", "Rich from", "Last 24 hours", "Taxes", "From shops", "Total"]
const HEADING: String = "Last 24 hours"

## The town whose money is shown (null: none). Call refresh() after setting it.
var town: TownData = null
## The value label of each row, in LABELS order.
var _values: Array[Label] = []


func _ready() -> void:
	columns = 2
	add_theme_constant_override(&"h_separation", 24)
	for label_text: String in LABELS:
		var label := Label.new()
		label.text = label_text
		if label_text != HEADING:
			label.theme_type_variation = &"MutedLabel"
		add_child(label)
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(value)
		_values.append(value)
	refresh()


## Show the town's money at the moment.
func refresh() -> void:
	var shown: PackedStringArray = values(town, GoodsWaiting.now_minutes())
	for index: int in range(_values.size()):
		_values[index].text = shown[index]


## The values for `shown` at minute `now`, in LABELS order: "620 DM", "1,500 DM", "", "27 DM", "80 DM", "107 DM". Dashes
## without a town; a town without residents can't be rich.
static func values(shown: TownData, now: float) -> PackedStringArray:
	if shown == null:
		return PackedStringArray(["—", "—", "", "—", "—", "—"])
	# Rounded first, so that the total is the sum of what is shown.
	var taxes: float = roundf(shown.budget.last_day(TownBudget.TAXES, now))
	var shops: float = roundf(shown.budget.last_day(TownBudget.SHOPS, now))
	var rich_from: float = shown.population() * TownData.RICH_PER_RESIDENT
	return PackedStringArray([
		DecimalStringHelper.money(shown.wealth),
		DecimalStringHelper.money(rich_from) if rich_from > 0.0 else "—",
		"",
		DecimalStringHelper.money(taxes),
		DecimalStringHelper.money(shops),
		DecimalStringHelper.money(taxes + shops),
	])
