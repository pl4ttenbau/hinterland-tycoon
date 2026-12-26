## A town's figures on the town screen (lines plan 7d-2c), as label and value pairs: population
## (everyone in its houses), how many of them have a station in reach (TownData.connected_share(); low means a stop is
## missing somewhere), how many passengers were picked up at its stations, how many gave up waiting, and what
## follows for transport (TownData.satisfaction(): picked up out of both). Then how much of the goods they want the
## residents get (TownData.supply), and their happiness, the average of both (TownData.happiness()).
##
## The passenger counts live only in the session (TownSatisfaction counts them, nothing saves them),
## so the scene says "since the map was loaded" below. The TownDialog calls refresh() whenever the
## station list redraws, so the figures move with the waiting numbers on one clock.
class_name TownFigures extends GridContainer

## The row labels, in order; values() gives the values in the same order.
const LABELS: Array[String] = ["Population", "With a station", "Picked up", "Gave up", "Transport", "Supply", "Happiness"]

## The town whose figures are shown (null: none). Call refresh() after setting it.
var town: TownData = null
## The value label of each row, in LABELS order.
var _values: Array[Label] = []


func _ready() -> void:
	columns = 2
	add_theme_constant_override(&"h_separation", 24)
	for label_text: String in LABELS:
		var label := Label.new()
		label.text = label_text
		label.theme_type_variation = &"MutedLabel"
		add_child(label)
		var value := Label.new()
		add_child(value)
		_values.append(value)
	refresh()


## Show the town's current figures.
func refresh() -> void:
	var shown: PackedStringArray = values(town)
	for index: int in range(_values.size()):
		_values[index].text = shown[index]


## The values for `town`, in LABELS order: "1240", "62%", "57", "12", "83%", "41%", "62%". Dashes without
## a town; transport is a dash too while nobody was picked up or gave up (nothing to judge yet), and the share
## with a station in a town without houses.
static func values(shown: TownData) -> PackedStringArray:
	if shown == null:
		return PackedStringArray(["—", "—", "—", "—", "—", "—", "—"])
	return PackedStringArray([str(shown.population()), percent(shown.connected_share()), str(shown.picked_up), str(shown.gave_up), percent(shown.satisfaction()),
		percent(shown.supply.share()), percent(shown.happiness())])


## The supply good by good: "Bread 80% · Fish 0%". Empty without a town or while nobody wants anything.
static func supply_text(shown: TownData) -> String:
	var parts: PackedStringArray = []
	if shown != null:
		for good: StringName in shown.supply.goods():
			parts.append("%s %s" % [String(good).capitalize(), percent(shown.supply.share_of(good))])
	return " · ".join(parts)


## A share from 0 to 1 as whole percent ("83%"); "—" for a negative share (TownData: nothing counted).
static func percent(share: float) -> String:
	return "%d%%" % roundi(share * 100.0) if share >= 0.0 else "—"
