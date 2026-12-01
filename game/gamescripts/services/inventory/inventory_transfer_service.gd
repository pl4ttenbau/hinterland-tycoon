## Shared transactions for manual transfers and automatic route actions.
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
	if target.component().free_capacity() + 0.00001 < amount:
		return "There is not enough free capacity."
	return ""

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
	var good: BaseGoodsType = GameTypes.resource_types.get(stack.good_key)
	if good == null or (not good.is_passenger() and stack.destination_interchange != -1) or stack.destination_interchange < -1:
		return "Invalid resource or passenger destination."
	if good.is_passenger() and not is_equal_approx(amount, roundf(amount)):
		return "Passengers must be transferred in whole numbers."
	if source.inventory().stack_amount(stack.good_key, stack.destination_interchange) < amount:
		return "There is not enough stock in that group."
	return ""

## Keep the carriers' CargoOrigins in step with `amount` of cargo `key` moving from `source` to
## `target`. Returns how much of it came from the target's own inventory: cargo put back where it
## was loaded.
static func _track_origins(source: InventoryEndpoint, target: InventoryEndpoint, key: StringName, amount: float) -> float:
	var target_id: int = target.inventory().get_instance_id()
	var parts: Dictionary
	# Carriers (InventoryRoles.CARRIERS) remember where their cargo came from; hand those records on.
	if InventoryRoles.is_carrier(source.entity_type):
		parts = source.inventory().cargo_origins.take(key, amount, target_id)
	else:
		# Out of a stop or an industry: that is where it was loaded.
		parts = {source.inventory().get_instance_id(): amount}
	if InventoryRoles.is_carrier(target.entity_type):
		target.inventory().cargo_origins.add(key, parts)
	return float(parts.get(target_id, 0.0))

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
	var amount: float = source.inventory().stack_amount(stack.good_key, stack.destination_interchange)
	if not completes_passenger_trip(target, stack):
		amount = minf(amount, target.component().free_capacity())
	var good: BaseGoodsType = GameTypes.resource_types.get(stack.good_key)
	if good != null and good.is_passenger():
		amount = floorf(amount)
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

## Synchronous mutation, then signals: every observer sees both sides after the transfer.
static func transfer(source: InventoryEndpoint, target: InventoryEndpoint, stack: InventoryStack, amount: float) -> String:
	var error: String = validate(source, target, stack, amount)
	if not error.is_empty():
		return error
	var from: GoodsInventory = source.inventory()
	var company := CompanyData.current()
	if completes_passenger_trip(target, stack):
		if not from.change_stack(stack.good_key, stack.destination_interchange, -amount, false):
			return "Passenger stock changed before arrival."
		# Fares are paid for passengers a company vehicle brings, not for ones the player walks over.
		if company != null and InventoryRoles.is_deliverer(source.entity_type):
			company.record_delivery(0.0, roundi(amount), source.anchor())
		from.goods_change.emit()
		return ""
	var to: GoodsInventory = target.inventory()
	var pending_cargo: float = from.delivered_cargo.get(stack.good_key, 0.0)
	if not from.change_stack(stack.good_key, stack.destination_interchange, -amount, false):
		return "Source inventory changed; select the resource again."
	if not to.change_stack(stack.good_key, stack.destination_interchange, amount, false):
		from.change_stack(stack.good_key, stack.destination_interchange, amount, false)
		if pending_cargo > 0.0:
			from.delivered_cargo[stack.good_key] = pending_cargo
		return "The destination rejected the transfer."
	var good: BaseGoodsType = GameTypes.resource_types[stack.good_key]
	var put_back: float = _track_origins(source, target, stack.good_key, amount) if good.is_cargo() else 0.0
	var moved_delivery: float = minf(amount, pending_cargo)
	# A company vehicle unloading at a stop or an industry delivers (InventoryRoles.counts_as_delivery).
	if company != null and good.is_cargo() and InventoryRoles.counts_as_delivery(source.entity_type, target.entity_type):
		# Only what didn't come from this very place is delivered; the rest is just put back.
		moved_delivery = maxf(0.0, amount - put_back)
	if moved_delivery > 0.0:
		to.delivered_cargo[stack.good_key] = to.delivered_cargo.get(stack.good_key, 0.0) + moved_delivery
	from.goods_change.emit()
	to.goods_change.emit()
	return ""
