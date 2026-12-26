## Someone who can own things and has money: the player's company, an industry, later a city (user, 2026-12-25).
##
## These three have no fitting base class in common, and GDScript has no interfaces, so each of them HAS one of these
## (`as_owner`) instead of being one. Whatever belongs to someone points to this object; two things have the same owner
## when it is the same object.
##
## Knows neither whose it is nor what it owns: a list of possessions here could drift apart from what the possessions
## say themselves.
class_name OwnerData extends Resource

## EnumOwnerKind.
@export_storage var kind: StringName
## For the player to read: "Sawmill Altenpleen".
@export_storage var owner_name: String = ""
## In DM.
@export_storage var money: float = 0.0


static func of(_kind: StringName, _name: String, _money: float) -> OwnerData:
	var made := OwnerData.new()
	made.kind = _kind
	made.owner_name = _name
	made.money = _money
	return made


func is_player() -> bool:
	return kind == EnumOwnerKind.PLAYER


func can_afford(amount: float) -> bool:
	return money >= amount


func earn(amount: float) -> void:
	money += maxf(0.0, amount)


## Pay `amount`. False, with nothing paid, when there isn't enough or the amount is negative.
func spend(amount: float) -> bool:
	if amount < 0.0 or not can_afford(amount):
		return false
	money -= amount
	return true
