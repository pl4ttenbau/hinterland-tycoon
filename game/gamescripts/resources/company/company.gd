## The local player's company and its totals for the current game.
class_name CompanyData extends Resource

const STARTING_CASH: float = 1_000_000.0
## A rail platform. Road stops have their price in road_stop_types.json (StopBuilder.cost()).
const STOP_COST: int = 5_000
const TRACK_SEGMENT_COST: int = 500
## For now the same for every kind of road.
const ROAD_METRE_COST: int = 20

## The company as an owner, with its money.
@export_storage var as_owner: OwnerData = OwnerData.of(EnumOwnerKind.PLAYER, "Your company", STARTING_CASH)
## The money of as_owner, under the name the company's accounts use.
var cash: float:
	set(value): as_owner.money = value
	get(): return as_owner.money
@export_storage var cargo_delivered: float = 0.0
@export_storage var passengers_delivered: int = 0
@export_storage var transport_income: float = 0.0
@export_storage var spending: float = 0.0


static func current() -> CompanyData:
	var player := GlobalState.player
	return player.company if is_instance_valid(player) else null


func spending_error(cost: float) -> String:
	if not as_owner.can_afford(cost):
		return "Insufficient funds. This costs %s." % DecimalStringHelper.money_exact(cost)
	return ""


func spend(cost: float) -> bool:
	if not as_owner.spend(cost):
		return false
	spending += cost
	emit_changed()
	return true


## Book a delivery and return the reward: `cargo` units and `passengers` brought to their destination, for `income` DM
## in all (IndustryPrices for cargo, PassengerFares by trip length).
## `site` is where it happened: the vehicle that brought the passengers, or where the cargo was sold (null when
## unknown). The payment is announced with SignalBus.income_earned, so the
## world can show it there (IncomePopups).
func record_delivery(cargo: float, passengers: int, income: float = 0.0, site: Node3D = null) -> float:
	if cargo <= 0.0 and passengers <= 0:
		return 0.0
	cargo_delivered += cargo
	passengers_delivered += passengers
	var reward: float = maxf(0.0, income)
	as_owner.earn(reward)
	transport_income += reward
	emit_changed()
	SignalBus.income_earned.emit(reward, site)
	return reward
