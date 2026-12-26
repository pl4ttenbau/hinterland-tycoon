## What the company pays for loading cargo: the goods of the industries that make them there cost what those want at the
## moment (IndustryPrices). What the company unloaded there itself is still its own, is loaded first and costs nothing.
## So are goods that nobody there makes, such as those an industry's own truck has brought.
##
## Whatever is on a vehicle or in the player's bag belongs to the company, so only the way out of a storage costs money,
## not from one vehicle to another. The bag pays too, or goods could be carried to the truck for free.
class_name CargoPurchase extends RefCounted

## Halvings in affordable(): exact to a millionth of the load.
const STEPS: int = 20

## Units that are bought; the rest of the load was the company's already.
var bought: float = 0.0
## For all of them, in DM.
var cost: float = 0.0


## The purchase in loading `amount` of `key` from `source` into `target`; an empty one where nothing is bought.
static func of(source: InventoryEndpoint, target: InventoryEndpoint, key: StringName, amount: float) -> CargoPurchase:
	var purchase := CargoPurchase.new()
	var good: BaseGoodsType = GameTypes.resource_types.get(key)
	if good == null or not good.is_cargo() or InventoryRoles.is_carrier(source.entity_type) or not InventoryRoles.is_carrier(target.entity_type):
		return purchase
	var stock: GoodsInventory = source.inventory()
	var own: float = minf(amount, stock.deliveries.delivered_amount(key))
	purchase.bought = amount - own
	if purchase.bought > 0.0:
		purchase.cost = maxf(0.0, IndustryPrices.wanted_for_load(stock, key, purchase.bought, own))
	return purchase


## The most of `amount` that `money` is enough for, in tenths of a unit beyond what is the company's own. A company short
## of money still loads a part, so its vehicles can earn some again.
static func affordable(source: InventoryEndpoint, target: InventoryEndpoint, key: StringName, amount: float, money: float) -> float:
	var whole: CargoPurchase = of(source, target, key, amount)
	if whole.cost <= maxf(0.0, money):
		return amount
	var own: float = amount - whole.bought
	var enough: float = own
	var too_much: float = amount
	for step: int in STEPS:
		var middle: float = (enough + too_much) / 2.0
		if of(source, target, key, middle).cost <= money:
			enough = middle
		else:
			too_much = middle
	return own + floorf((enough - own) * 10.0) / 10.0
