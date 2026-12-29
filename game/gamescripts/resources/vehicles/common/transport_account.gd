## What a vehicle or a line has earned for the company, what its cargo cost and how much it carried, in the last 7 game days
## and in total. Earned are fares and goods sold when unloading, spent is what the goods cost when loading. One per vehicle,
## train and line (`account`); not saved. TransportBooking writes into them.
##
## A line has one of its own instead of adding up its vehicles: it keeps what a vehicle earned there after that is scrapped
## or moved to another line, and doesn't get what it earned elsewhere before.
##
## Always the last 7 days, not the week on the calendar: a new week would start with nothing. And not the last day either
## (user 2026-12-29): with a day of 12 real minutes and long trips it jumps too much to say anything.
##
## What it can't know: goods that lie at a stop until someone buys them are paid to the company then, and nobody knows any
## more who brought them. And cargo one vehicle puts down and another takes on costs the first, but pays the second.
## A fare goes to the last vehicle of the trip, on purpose (user 2026-12-29): feeders are worth something without earning,
## as in real life; TransportSums.passengers_changed shows it. There are no running costs yet.
class_name TransportAccount extends RefCounted

const DAYS: int = 7
const WEEK_MINUTES: float = DAYS * GameClock.MINUTES_PER_DAY
## Bookings within one game hour are kept as one, so a busy bus has at most 168 of them and not thousands.
const MINUTES_KEPT_TOGETHER: float = 60.0

## What was booked in one game hour.
class Hour extends TransportSums:
	## The hour on the game clock, counted from Day 1, 00:00.
	var number: int

	func _init(hour_number: int) -> void:
		number = hour_number

## Since the vehicle was bought or the line made. Only to be read; booked are both this and the hour.
var total := TransportSums.new()
## The last 7 days, oldest first; hours without a booking are left out.
var _hours: Array[Hour] = []


## The account of `endpoint`'s vehicle, or null if that is no vehicle: a stop, an industry, the player's bag.
static func of(endpoint: InventoryEndpoint) -> TransportAccount:
	var component: InventoryContainer = endpoint.component() if endpoint != null else null
	if not is_instance_valid(component) or component.get_parent() == null:
		return null
	return component.get_parent().get(&"account") as TransportAccount


## Earned: `money` DM at minute `now` (GoodsWaiting.now_minutes()).
func earn(money: float, now: float) -> void:
	if money <= 0.0:
		return
	var sums := TransportSums.new()
	sums.income = money
	_book(sums, now)


## The company paid `money` DM for cargo at minute `now`.
func spend(money: float, now: float) -> void:
	if money <= 0.0:
		return
	var sums := TransportSums.new()
	sums.cost = money
	_book(sums, now)


## Brought `count` passengers to a stop: `arrived` where they wanted to go, else to change there.
func carried_passengers(count: int, arrived: bool, now: float) -> void:
	if count <= 0:
		return
	var sums := TransportSums.new()
	if arrived:
		sums.passengers_arrived = count
	else:
		sums.passengers_changed = count
	_book(sums, now)


## Brought `units` of cargo somewhere.
func carried_cargo(units: float, now: float) -> void:
	if units <= GoodsOwners.NOTHING:
		return
	var sums := TransportSums.new()
	sums.cargo = units
	_book(sums, now)


## The 7 days before minute `now`, exact to an hour.
func week(now: float) -> TransportSums:
	_forget_old(now)
	var sums := TransportSums.new()
	for hour: Hour in _hours:
		sums.add(hour)
	return sums


func _book(sums: TransportSums, now: float) -> void:
	_forget_old(now)
	var number: int = floori(now / MINUTES_KEPT_TOGETHER)
	if _hours.is_empty() or _hours[-1].number != number:
		_hours.append(Hour.new(number))
	_hours[-1].add(sums)
	total.add(sums)


func _forget_old(now: float) -> void:
	while not _hours.is_empty() and now - _hours[0].number * MINUTES_KEPT_TOGETHER >= WEEK_MINUTES:
		_hours.remove_at(0)
