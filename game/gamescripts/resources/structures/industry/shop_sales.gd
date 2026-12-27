## What a shop has sold in the last game day, for its window (IndustryDialog): how much the residents paid, and what the
## shop keeps of that after what the goods cost and the towns' half of the profit. One per industry (IndustryData.sales), empty for all but shops; not saved.
##
## Always the last 24 hours, not the day on the calendar: just after midnight the shop would seem to earn nothing.
@icon("res://assets/icons/inventory/shop_sales.svg")
class_name ShopSales extends RefCounted

## One batch of the shop (IndustryProduction), about one per game hour.
class Sale extends RefCounted:
	## On the game clock (GoodsWaiting.now_minutes()).
	var minute: float
	## In DM. The cost is all the shop has to pay from that income.
	var income: float
	var cost: float

	func _init(at_minute: float, paid_by_residents: float, costs: float) -> void:
		minute = at_minute
		income = paid_by_residents
		cost = costs

var _sales: Array[Sale] = []


## Residents paid `income` DM at minute `now`. `cost`: what the goods cost the shop, and the towns' part of its profit.
func note(income: float, cost: float, now: float) -> void:
	_forget_old(now)
	_sales.append(Sale.new(now, income, cost))


## What residents paid in the day before minute `now`, in DM.
func income(now: float) -> float:
	_forget_old(now)
	var sum: float = 0.0
	for sale: Sale in _sales:
		sum += sale.income
	return sum


## What the shop earned with that, in DM. The rent for goods it had fetched is part of their cost (IndustryTruckRun).
func earned(now: float) -> float:
	var sum: float = income(now)
	for sale: Sale in _sales:
		sum -= sale.cost
	return sum


func _forget_old(now: float) -> void:
	while not _sales.is_empty() and now - _sales[0].minute >= GameClock.MINUTES_PER_DAY:
		_sales.remove_at(0)
