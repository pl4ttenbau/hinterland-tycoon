## Who buys at a shop at the moment, by the town they live in. What the shop sells and what it pays to the towns is split
## between those towns by their number of customers: a shop between two towns serves both.
##
## Counted anew for every sale (PopulationConsumptionManager.customers_by_town()).
@icon("res://assets/icons/inventory/shop_customers.svg")
class_name ShopCustomers extends RefCounted

## How many people in all.
var count: int = 0
## Number of the town → customers who live there.
var by_town: Dictionary[int, int] = {}


static func of(_by_town: Dictionary[int, int]) -> ShopCustomers:
	var made := ShopCustomers.new()
	made.by_town = _by_town
	for town_num: int in _by_town:
		made.count += _by_town[town_num]
	return made


## They bought `units` of `good`. When goods are short, everyone gets the same part.
func note_sold(good: StringName, units: float) -> void:
	if units <= 0.0:
		return
	for town: TownData in _towns():
		town.supply.note_sold(good, units * _share_of(town))


## Give `amount` DM to their towns. Returns how much that was in all: less when a town isn't on the map any more.
func pay_towns(amount: float) -> float:
	var given: float = 0.0
	for town: TownData in _towns():
		var part: float = maxf(0.0, amount) * _share_of(town)
		town.earn(part, TownBudget.SHOPS)
		given += part
	return given


## How rich they are on average, 0 to 1: that of their towns, each counted by its customers.
func prosperity() -> float:
	var average: float = 0.0
	for town: TownData in _towns():
		average += town.prosperity() * _share_of(town)
	return average


func _towns() -> Array[TownData]:
	var found: Array[TownData] = []
	for town: TownData in GlobalState.towns:
		if town != null and by_town.has(town.num):
			found.append(town)
	return found


func _share_of(town: TownData) -> float:
	return float(by_town[town.num]) / count if count > 0 else 0.0
