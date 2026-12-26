## The local player's company and its totals for the current game.
class_name CompanyData extends Resource

const STARTING_CASH: float = 1_000_000.0
const STOP_COST: int = 5_000
const TRACK_SEGMENT_COST: int = 500
const CARGO_UNIT_REWARD: int = 250

## The company as an owner, with its money.
@export_storage var as_owner: OwnerData = OwnerData.of(EnumOwnerKind.PLAYER, "Your company", STARTING_CASH)
## The money of as_owner, under the name the company's accounts use.
var cash: float:
	set(value): as_owner.money = value
	get(): return as_owner.money
@export_storage var cargo_delivered: float = 0.0
@export_storage var passengers_delivered: int = 0
@export_storage var transport_income: float = 0.0
@export_storage var spending: int = 0


static func current() -> CompanyData:
	var player := GlobalState.player
	return player.company if is_instance_valid(player) else null


static func format_cash(amount: float) -> String:
	var parts: PackedStringArray = String.num(amount, 2).pad_decimals(2).split(".")
	var whole: String = parts[0]
	for index: int in range(whole.length() - 3, 0, -3):
		whole = whole.insert(index, ",")
	return "DM %s.%s" % [whole, parts[1]]


func spending_error(cost: int) -> String:
	if not as_owner.can_afford(cost):
		return "Insufficient funds. This costs %s." % format_cash(cost)
	return ""


func spend(cost: int) -> bool:
	if not as_owner.spend(cost):
		return false
	spending += cost
	emit_changed()
	return true


## Pay for a delivery and return the reward: `cargo` units at CARGO_UNIT_REWARD, and `passengers`
## brought to their destination for `passenger_fares` in all (by trip length, PassengerFares).
## `site` is where it happened: the vehicle that brought the passengers, or the industry that used the
## delivered cargo (null when unknown). The payment is announced with SignalBus.income_earned, so the
## world can show it there (IncomePopups).
func record_delivery(cargo: float, passengers: int, passenger_fares: float = 0.0, site: Node3D = null) -> float:
	if cargo <= 0.0 and passengers <= 0:
		return 0.0
	cargo_delivered += cargo
	passengers_delivered += passengers
	var reward: float = cargo * CARGO_UNIT_REWARD + maxf(0.0, passenger_fares)
	as_owner.earn(reward)
	transport_income += reward
	emit_changed()
	SignalBus.income_earned.emit(reward, site)
	return reward
