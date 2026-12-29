## Shared transactions for manual transfers and automatic route actions. Moves the goods; what is bought and sold on the
## way is up to GoodsTrade.
@icon("res://assets/icons/inventory/inventory_transfer_service.svg")
class_name InventoryTransferService extends RefCounted

const REACH_METRES: float = 20.0

static func validate(source: InventoryEndpoint, target: InventoryEndpoint, stack: InventoryStack, amount: float) -> String:
	var error: String = validate_access(source, target)
	if not error.is_empty():
		return error
	error = _validate_stock(source, stack, amount)
	if not error.is_empty():
		return error
	if completes_passenger_trip(target, stack):
		return ""
	if not target.component().accepts(stack.good_key):
		return "The destination cannot carry this resource category."
	if target.component().free_capacity(stack.good_key) + 0.00001 < amount:
		return "There is not enough free capacity."
	var company := CompanyData.current()
	var cost: float = GoodsTrade.of(source, target, stack.good_key, amount).cost
	# What costs nothing always works, even with an empty account.
	return company.spending_error(cost) if company != null and cost > 0.0 else ""

## Physical access is also required for disembarking passengers, even though
## their completed trip does not consume any destination inventory capacity.
static func validate_access(source: InventoryEndpoint, target: InventoryEndpoint) -> String:
	if source == null or target == null or not source.available() or not target.available():
		return "Choose two available inventories."
	if source.inventory() == target.inventory():
		return "Choose two different inventories."
	if not source.position().is_finite() or not target.position().is_finite():
		return "An inventory access point is no longer available."
	if source.position().distance_to(target.position()) > REACH_METRES:
		return "Inventories are too far apart (maximum 20 m)."
	return ""

static func _validate_stock(source: InventoryEndpoint, stack: InventoryStack, amount: float) -> String:
	if stack == null or not is_finite(amount) or amount <= 0:
		return "Choose a resource and a positive quantity."
	var good: GoodsType = GameTypes.resource_types.get(stack.good_key)
	if good == null or (not good.is_passenger() and stack.destination_interchange != -1) or stack.destination_interchange < -1:
		return "Invalid resource or passenger destination."
	if good.is_passenger() and not is_equal_approx(amount, roundf(amount)):
		return "Passengers must be transferred in whole numbers."
	if source.inventory().stack_amount(stack.good_key, stack.destination_interchange) < amount:
		return "There is not enough stock in that group."
	if loadable(source.inventory(), stack) < amount:
		return "Already sold to the industries here."
	return ""

## How much of a stock row may be taken away: all but what the industries there have bought (GoodsOwners).
static func loadable(stock: GoodsInventory, stack: InventoryStack) -> float:
	if stack.destination_interchange >= 0:
		return stock.stack_amount(stack.good_key, stack.destination_interchange)
	var company := CompanyData.current()
	var companys: float = stock.owners.amount_of(stack.good_key, company.as_owner) if company != null else 0.0
	return stock.unowned_amount(stack.good_key) + companys

## Keep the carriers' CargoOrigins in step with `amount` of cargo `key` moving from `source` to
## `target`. Returns where it was loaded: origin inventory instance id → amount.
static func _track_origins(source: InventoryEndpoint, target: InventoryEndpoint, key: StringName, amount: float) -> Dictionary:
	var target_id: int = target.inventory().get_instance_id()
	var parts: Dictionary
	# Carriers (InventoryRoles.CARRIERS) remember where their cargo came from; hand those records on.
	if InventoryRoles.is_carrier(source.entity_type):
		parts = source.inventory().origins.take(key, amount, target_id)
	else:
		# Out of a stop or an industry: that is where it was loaded.
		parts = {source.inventory().get_instance_id(): amount}
	if InventoryRoles.is_carrier(target.entity_type):
		target.inventory().origins.add(key, parts)
	return parts

## Keep the passengers' origins (where they first boarded, for their fare: PassengerFares) in step
## with `amount` passengers of `key` for `destination` moving from `source` to `target`. Unlike cargo,
## stops keep them too, so a change of vehicles keeps the origin. Passengers without a record start
## their trip at the source; carriers hand on only what they recorded.
## Records of passengers who leave a stop without boarding (out of patience) stay behind; they only
## shift which of the same group's origins later boarders get. Returns where they first boarded, like _track_origins().
static func _track_passenger_origins(source: InventoryEndpoint, target: InventoryEndpoint, key: StringName,
		destination: int, amount: float) -> Dictionary:
	var origin_key: StringName = PassengerFares.origin_key(key, destination)
	var parts: Dictionary = source.inventory().origins.take(origin_key, amount)
	if not InventoryRoles.is_carrier(source.entity_type):
		var recorded: float = 0.0
		for origin: int in parts:
			recorded += float(parts[origin])
		if recorded < amount:
			var source_id: int = source.inventory().get_instance_id()
			parts[source_id] = float(parts.get(source_id, 0.0)) + amount - recorded
	target.inventory().origins.add(origin_key, parts)
	return parts

## Count on the vehicle's account what it brought to a stop or an industry. `parts` says where that came from: what was
## taken on right here is only put back. Passengers who arrive don't come through here, so these change vehicles.
static func _count_carried(source: InventoryEndpoint, target: InventoryEndpoint, good: GoodsType, parts: Dictionary, amount: float) -> void:
	if not InventoryRoles.counts_as_delivery(source.entity_type, target.entity_type):
		return
	var account: VehicleAccount = VehicleAccount.of(source)
	if account == null:
		return
	var brought: float = amount - float(parts.get(target.inventory().get_instance_id(), 0.0))
	if good.is_passenger():
		account.carried_passengers(roundi(brought), false, GoodsWaiting.now_minutes())
	else:
		account.carried_cargo(brought, GoodsWaiting.now_minutes())

## Compare the actual shared stock so every access point at the destination
## completes the trip, regardless of which physical stop the vehicle reached.
static func completes_passenger_trip(target: InventoryEndpoint, stack: InventoryStack) -> bool:
	if target == null or stack == null or stack.destination_interchange < 0 or not is_instance_valid(Managers.interchanges):
		return false
	var destination: InterchangeData = Managers.interchanges.by_num.get(stack.destination_interchange)
	return destination != null and destination.inventory != null and target.inventory() == destination.inventory

static func maximum(source: InventoryEndpoint, target: InventoryEndpoint, stack: InventoryStack) -> float:
	if source == null or target == null or stack == null or not source.available() or not target.available():
		return 0
	var amount: float = loadable(source.inventory(), stack)
	if not completes_passenger_trip(target, stack):
		amount = minf(amount, target.component().free_capacity(stack.good_key))
	var good: GoodsType = GameTypes.resource_types.get(stack.good_key)
	if good != null and good.is_passenger():
		amount = floorf(amount)
	var company := CompanyData.current()
	if company != null and amount > 0.0:
		amount = GoodsTrade.affordable(source, target, stack.good_key, amount, company.cash)
	return amount if validate(source, target, stack, amount).is_empty() else 0.0

## Move as much of one stock row as the target takes, as automatic services do (route stops,
## passenger service): no quantity to choose, and a full target or an empty row is no error, just
## nothing moved. An error means the move cannot happen at all: no access between the two
## inventories, or a target that never takes this good. Arriving passengers always fit (they leave
## the simulation), see completes_passenger_trip().
static func transfer_maximum(source: InventoryEndpoint, target: InventoryEndpoint, stack: InventoryStack) -> InventoryTransferOutcome:
	var outcome := InventoryTransferOutcome.new()
	outcome.error = validate_access(source, target)
	if not outcome.error.is_empty():
		return outcome
	outcome.completes_trip = completes_passenger_trip(target, stack)
	if not outcome.completes_trip and not target.component().accepts(stack.good_key):
		outcome.error = "The destination cannot carry %s." % stack.good_key
		return outcome
	var amount: float = maximum(source, target, stack)
	if amount <= 0:
		return outcome
	outcome.error = transfer(source, target, stack, amount)
	if outcome.error.is_empty():
		outcome.moved = amount
	return outcome

## Move `amount` of one stock row from `source` to `target` as one GoodsTransaction: both sides change
## together or not at all, and each side announces once, after the bookkeeping is done too. Returns
## "" or why nothing moved.
static func transfer(source: InventoryEndpoint, target: InventoryEndpoint, stack: InventoryStack, amount: float) -> String:
	var error: String = validate(source, target, stack, amount)
	if not error.is_empty():
		return error
	var from: GoodsInventory = source.inventory()
	var company := CompanyData.current()
	var key: StringName = stack.good_key
	var destination: int = stack.destination_interchange
	var transaction := GoodsTransaction.new()

	if completes_passenger_trip(target, stack):
		# Arriving passengers leave the simulation: they only come out of the vehicle.
		transaction.change(from, key, destination, -amount)
		var pay_fare := func() -> void:
			# Their origin records leave with them, paid or not.
			var origins: Dictionary = from.origins.take(PassengerFares.origin_key(key, destination), amount)
			# Fares are paid for passengers a company vehicle brings, not for ones the player walks over.
			if company != null and InventoryRoles.is_deliverer(source.entity_type):
				var fares: float = PassengerFares.total(origins, amount, Managers.interchanges.by_num.get(destination))
				company.record_delivery(0.0, roundi(amount), fares, source.anchor())
				var account: VehicleAccount = VehicleAccount.of(source)
				if account != null:
					account.earn(fares, GoodsWaiting.now_minutes())
					account.carried_passengers(roundi(amount), true, GoodsWaiting.now_minutes())
		return "" if transaction.transact(pay_fare) else "Passenger stock changed before arrival."

	var good: GoodsType = GameTypes.resource_types[key]
	# The prices depend on the stock before the move, so the trade is worked out first.
	var trade: GoodsTrade = GoodsTrade.of(source, target, key, amount) if good.is_cargo() else null
	if trade != null:
		trade.add_changes(transaction)
	else:
		transaction.change(from, key, destination, -amount).change(target.inventory(), key, destination, amount)
	var bookkeeping := func() -> void:
		if trade != null:
			var loaded_at: Dictionary = _track_origins(source, target, key, amount)
			trade.book(loaded_at)
			_count_carried(source, target, good, loaded_at, amount)
		# Passengers taken on from a stop count as picked up for its town (lines 7c, TownSatisfaction).
		if good.is_passenger() and destination >= 0:
			_count_carried(source, target, good, _track_passenger_origins(source, target, key, destination, amount), amount)
		if good.is_passenger() and InventoryRoles.is_stop(source.entity_type) and InventoryRoles.is_carrier(target.entity_type):
			SignalBus.passengers_boarded.emit(from, roundi(amount))
	if transaction.transact(bookkeeping):
		return ""
	return "Source inventory changed; select the resource again." if transaction.changes[transaction.failed_at].inventory == from \
		else "The destination rejected the transfer."
