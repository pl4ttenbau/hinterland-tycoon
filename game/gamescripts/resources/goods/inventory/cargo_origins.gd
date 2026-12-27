## Where the cargo a carrier holds was loaded: good → origin inventory → amount. Carriers are
## vehicles and the player's bag (InventoryTransferService.CARRIERS); the origin is the inventory it
## came out of, a stop's or an industry's, which for a linked industry is its interchange's shared
## inventory, so a stop and the industries it serves count as one place.
##
## Lets the transfer service pay only real deliveries: cargo unloaded where it was loaded is just
## put back, not delivered (until 2026-12-01, loading at a stop and unloading there again was paid).
## The origins travel with the cargo from carrier to carrier, so a detour through the player's bag
## changes nothing.
##
## Runtime only, like the rest of the session: origins are inventory instance ids.
@icon("res://assets/icons/inventory/cargo_origins.svg")
class_name CargoOrigins extends RefCounted

## Good → {origin inventory instance id → amount}.
var _by_good: Dictionary = {}


## `parts` (origin id → amount) of `key` arrived in the carrier.
func add(key: StringName, parts: Dictionary) -> void:
	var origins: Dictionary = _by_good.get(key, {})
	for origin: int in parts:
		if float(parts[origin]) > 0.0:
			origins[origin] = float(origins.get(origin, 0.0)) + float(parts[origin])
	if not origins.is_empty():
		_by_good[key] = origins


## `amount` of `key` leaves the carrier: take it from the records, from `prefer` first (the place it
## is unloaded at, so cargo put back there is matched first), then from the others. Returns what was
## taken per origin; cargo with no record (loaded before records existed, or made in the carrier)
## isn't in it.
func take(key: StringName, amount: float, prefer: int = 0) -> Dictionary:
	var taken: Dictionary = {}
	var origins: Dictionary = _by_good.get(key, {})
	var left: float = amount
	var order: Array = origins.keys()
	if origins.has(prefer):
		order.erase(prefer)
		order.push_front(prefer)
	for origin: int in order:
		if left <= 0.0:
			break
		var part: float = minf(left, float(origins[origin]))
		taken[origin] = part
		left -= part
		var remaining: float = float(origins[origin]) - part
		if remaining > 0.00001:
			origins[origin] = remaining
		else:
			origins.erase(origin)
	if origins.is_empty():
		_by_good.erase(key)
	return taken


## How much of `key` in the carrier came from `origin`.
func amount_from(key: StringName, origin: int) -> float:
	return float(_by_good.get(key, {}).get(origin, 0.0))


## Fold `other`'s records in (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: CargoOrigins) -> void:
	for key: StringName in other._by_good:
		add(key, other._by_good[key])
