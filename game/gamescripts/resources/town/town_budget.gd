@tool
## What a town took in over the last 24 hours, by where it came from, for its window (TownBudgetTable). One per town
## (TownData.budget); not saved. The money itself is TownData.wealth; TownData.earn() keeps both in step.
##
## Towns don't spend anything yet. When they do, expenses can be one more source here, with negative amounts.
## A tool script because TownData, which makes one, is one too.
class_name TownBudget extends RefCounted

## The sources.
const TAXES: StringName = &"taxes"
const SHOPS: StringName = &"shops"

## One payment.
class Entry extends RefCounted:
	## On the game clock.
	var minute: float
	var source: StringName
	## In DM.
	var amount: float

	func _init(at_minute: float, from: StringName, money: float) -> void:
		minute = at_minute
		source = from
		amount = money

var _entries: Array[Entry] = []


## `amount` DM came in from `source` at minute `now`.
func note(source: StringName, amount: float, now: float) -> void:
	_forget_old(now)
	if not is_zero_approx(amount):
		_entries.append(Entry.new(now, source, amount))


## What came from `source` in the 24 hours before minute `now`, in DM.
func last_day(source: StringName, now: float) -> float:
	_forget_old(now)
	var sum: float = 0.0
	for entry: Entry in _entries:
		if entry.source == source:
			sum += entry.amount
	return sum


func _forget_old(now: float) -> void:
	while not _entries.is_empty() and now - _entries[0].minute >= GameClock.MINUTES_PER_DAY:
		_entries.remove_at(0)
