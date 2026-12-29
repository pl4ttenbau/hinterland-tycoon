## What the company buys and sells when cargo moves from one inventory to another, worked out before anything moves:
##     var trade := GoodsTrade.of(source, target, &"coal", 12)   # trade.cost, trade.income
##     trade.add_changes(transaction)                            # who owns what afterwards
##     trade.book(origins)                                       # inside the transaction: the money
## The InventoryTransferService moves the goods, this knows whose they are and who pays.
##
## - Loading: the goods of the industries that make them there cost what those want at the moment (IndustryPrices). What
##   the company put down there itself is still its own, is loaded first and costs nothing. So are goods that nobody
##   there makes.
## - Unloading: whoever needs the goods there buys them at once. What nobody needs stays the company's, and so does what
##   is put back where it came from, or what a shop has no money for. The shop can still sell that later, and pays for it
##   then (IndustryProduction).
##
## Whatever is on a vehicle or in the player's bag belongs to the company, so nothing is paid between two vehicles. The
## bag pays when loading too, or goods could be carried to the truck for free. But nothing is sold out of it.
@icon("res://assets/icons/inventory/goods_trade.svg")
class_name GoodsTrade extends RefCounted

## Halvings in affordable(): exact to a millionth of the load.
const STEPS: int = 20

var source: InventoryEndpoint
var target: InventoryEndpoint
var key: StringName
var amount: float
## Null without a player, as in some tests: then nothing is paid.
var company: CompanyData

## Units out of a storage that were the company's already.
var own: float = 0.0
## Units the company buys, and what they cost in DM.
var bought: float = 0.0
var cost: float = 0.0
## Units the company sells, to whom, and what they bring in DM.
var sold: float = 0.0
var buyer: IndustryData = null
var income: float = 0.0
## Units a shop there needs but has no money for.
var unpaid: float = 0.0


## The trade in moving `amount` of `good` from `from` to `to`. Passengers aren't traded: nothing is bought or sold then.
static func of(from: InventoryEndpoint, to: InventoryEndpoint, good: StringName, units: float) -> GoodsTrade:
	var trade := GoodsTrade.new()
	trade.source = from
	trade.target = to
	trade.key = good
	trade.amount = units
	trade.company = CompanyData.current()
	var type: GoodsType = GameTypes.resource_types.get(good)
	if type == null or not type.is_cargo():
		return trade
	if InventoryRoles.is_carrier(from.entity_type):
		trade._work_out_sale()
	else:
		trade._work_out_purchase()
	return trade


## The most of `units` that `money` is enough for, in tenths of a unit beyond what is the company's own. A company short
## of money still loads a part, so its vehicles can earn some again.
static func affordable(from: InventoryEndpoint, to: InventoryEndpoint, good: StringName, units: float, money: float) -> float:
	var whole: GoodsTrade = of(from, to, good, units)
	if whole.cost <= maxf(0.0, money):
		return units
	var enough: float = whole.own
	var too_much: float = units
	for step: int in STEPS:
		var middle: float = (enough + too_much) / 2.0
		if of(from, to, good, middle).cost <= money:
			enough = middle
		else:
			too_much = middle
	return whole.own + floorf((enough - whole.own) * 10.0) / 10.0


## Add the move to `transaction`, with the owners on both sides.
func add_changes(transaction: GoodsTransaction) -> void:
	var from: GoodsInventory = source.inventory()
	var to: GoodsInventory = target.inventory()
	var from_carrier: bool = InventoryRoles.is_carrier(source.entity_type)
	if from_carrier:
		_change(transaction, from, -amount, null)
	else:
		_change(transaction, from, -own, _company_owner())
		_change(transaction, from, own - amount, null)
	if InventoryRoles.is_carrier(target.entity_type):
		_change(transaction, to, amount, null)
		return
	if buyer != null:
		_change(transaction, to, sold, buyer.as_owner, income)
	# What the company puts down unsold stays its own.
	var companys: float = amount - sold if from_carrier else own
	_change(transaction, to, companys, _company_owner())
	_change(transaction, to, amount - sold - companys, null)


## Pay and count, once the goods have moved. `origins` says where the cargo was loaded (CargoOrigins).
func book(origins: Dictionary) -> void:
	if _is_delivery():
		TransportCredit.credit(key, origins, target.inventory().get_instance_id())
		if buyer != null:
			buyer.pay(income)
			company.record_delivery(sold, 0, income, target.anchor())
			var seller: VehicleAccount = VehicleAccount.of(source)
			if seller != null:
				seller.earn(income, GoodsWaiting.now_minutes())
	if bought > 0.0:
		var storage_id: int = source.inventory().get_instance_id()
		if company != null and cost > 0.0:
			company.spend(cost)
			# None for the player's bag, which buys too.
			var loader: VehicleAccount = VehicleAccount.of(target)
			if loader != null:
				loader.spend(cost, GoodsWaiting.now_minutes())
			TransportCredit.pay_makers(storage_id, key, cost)
			SignalBus.goods_bought.emit(cost, target.anchor())
		TransportCredit.note_fetched(storage_id, key)


func _work_out_purchase() -> void:
	var stock: GoodsInventory = source.inventory()
	own = minf(amount, stock.owners.amount_of(key, _company_owner()))
	if not InventoryRoles.is_carrier(target.entity_type):
		return
	bought = amount - own
	if bought > 0.0:
		cost = maxf(0.0, IndustryPrices.wanted_for_load(stock, key, bought, own))


func _work_out_sale() -> void:
	if not _is_delivery():
		return
	var stock: GoodsInventory = target.inventory()
	# What was loaded here is only put back.
	var put_back: float = minf(amount, source.inventory().origins.amount_from(key, stock.get_instance_id()))
	var brought: float = amount - put_back
	if brought <= GoodsOwners.NOTHING:
		return
	buyer = IndustryPrices.buyer_of_load(stock, key, brought, put_back)
	if buyer == null:
		return
	sold = IndustryPrices.affordable(buyer, stock, key, brought, put_back)
	unpaid = brought - sold
	if sold <= GoodsOwners.NOTHING:
		buyer = null
		sold = 0.0
		return
	income = IndustryPrices.paid(buyer, stock, key, sold, put_back)


## A company vehicle unloading at a stop or an industry.
func _is_delivery() -> bool:
	return company != null and InventoryRoles.counts_as_delivery(source.entity_type, target.entity_type)


func _company_owner() -> OwnerData:
	return company.as_owner if company != null else null


func _change(transaction: GoodsTransaction, inventory: GoodsInventory, delta: float, owner: OwnerData, paid: float = 0.0) -> void:
	if not is_zero_approx(delta):
		transaction.change(inventory, key, -1, delta, owner, paid)
