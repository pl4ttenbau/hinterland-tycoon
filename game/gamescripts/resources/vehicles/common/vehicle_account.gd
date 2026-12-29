## What a vehicle has earned for the company and what its cargo cost, in the last 7 game days and in total: fares and sold
## goods on one side, goods bought for loading on the other. One per vehicle or train (`account`); not saved.
##
## Always the last 7 days, not the week on the calendar: a new week would start with nothing. And not the last day either
## (user 2026-12-29): with a day of 12 real minutes and long trips it jumps too much to say anything.
##
## What it can't know: goods that lie at a stop until someone buys them are paid to the company then, and nobody knows any
## more who brought them. And cargo one vehicle puts down and another takes on costs the first, but pays the second.
## There are no running costs yet.
class_name VehicleAccount extends RefCounted

const DAYS: int = 7
const WEEK_MINUTES: float = DAYS * GameClock.MINUTES_PER_DAY
## Bookings within one game hour are kept as one, so a busy bus has at most 168 of them and not thousands.
const MINUTES_KEPT_TOGETHER: float = 60.0

## What was booked in one game hour.
class Hour extends RefCounted:
	## The hour on the game clock, counted from Day 1, 00:00.
	var number: int
	## In DM.
	var income: float = 0.0
	var cost: float = 0.0

	func _init(hour_number: int) -> void:
		number = hour_number

## In DM, since the vehicle was bought.
var total_income: float = 0.0
var total_cost: float = 0.0
## The last 7 days, oldest first; hours without a booking are left out.
var _hours: Array[Hour] = []


## The account of `endpoint`'s vehicle, or null if that is no vehicle: a stop, an industry, the player's bag.
static func of(endpoint: InventoryEndpoint) -> VehicleAccount:
	var component: InventoryContainer = endpoint.component() if endpoint != null else null
	if not is_instance_valid(component) or component.get_parent() == null:
		return null
	return component.get_parent().get(&"account") as VehicleAccount


## The vehicle earned `money` DM at minute `now` (GoodsWaiting.now_minutes()).
func earn(money: float, now: float) -> void:
	if money <= 0.0:
		return
	total_income += money
	_hour_at(now).income += money


## The company paid `money` DM for the vehicle's cargo at minute `now`.
func spend(money: float, now: float) -> void:
	if money <= 0.0:
		return
	total_cost += money
	_hour_at(now).cost += money


func total_profit() -> float:
	return total_income - total_cost


## Earned in the 7 days before minute `now`, exact to an hour.
func week_income(now: float) -> float:
	_forget_old(now)
	var sum: float = 0.0
	for hour: Hour in _hours:
		sum += hour.income
	return sum


func week_cost(now: float) -> float:
	_forget_old(now)
	var sum: float = 0.0
	for hour: Hour in _hours:
		sum += hour.cost
	return sum


func week_profit(now: float) -> float:
	return week_income(now) - week_cost(now)


func _hour_at(now: float) -> Hour:
	_forget_old(now)
	var number: int = floori(now / MINUTES_KEPT_TOGETHER)
	if _hours.is_empty() or _hours[-1].number != number:
		_hours.append(Hour.new(number))
	return _hours[-1]


func _forget_old(now: float) -> void:
	while not _hours.is_empty() and now - _hours[0].number * MINUTES_KEPT_TOGETHER >= WEEK_MINUTES:
		_hours.remove_at(0)
