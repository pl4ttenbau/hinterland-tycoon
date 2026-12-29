## What was earned, spent and carried in some time: an hour, a week, or since a vehicle was bought (TransportAccount).
class_name TransportSums extends RefCounted

## In DM.
var income: float = 0.0
var cost: float = 0.0
## Passengers brought to where they wanted to go: their whole fare is in `income`.
var passengers_arrived: int = 0
## Passengers brought to a stop where they go on with another vehicle. That one gets the fare, but wouldn't have them
## without this one: the worth of a feeder, which its money doesn't show (user 2026-12-29).
var passengers_changed: int = 0
## Cargo brought somewhere else, sold there or not, in units.
var cargo: float = 0.0


func profit() -> float:
	return income - cost


func passengers() -> int:
	return passengers_arrived + passengers_changed


func add(other: TransportSums) -> void:
	income += other.income
	cost += other.cost
	passengers_arrived += other.passengers_arrived
	passengers_changed += other.passengers_changed
	cargo += other.cargo
