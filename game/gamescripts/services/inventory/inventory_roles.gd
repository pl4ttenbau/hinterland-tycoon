## What each kind of inventory owner may do with goods: the one place that says who carries goods
## around, whose unloading earns money, and where an unload counts as a delivery.
##
## The kind of an owner is its game entity's type (EnumEntityType), read through the owner's
## get_entity_data(): every inventory owner is a game entity or a view of one (a vehicle, a train, a
## stop, an industry, the player). There is no second list of inventory kinds to keep in step; until
## 2026-12-01 InventoryEndpoint.Kind repeated the entity types and was guessed from node classes, so a
## new owner type (a ship, a harbour) silently became "other" and its deliveries went unpaid.
##
## A new owner type gets its roles here, by adding its entity type to the lists below; nothing else
## needs to know about it. The rules ask the named questions (is_carrier(), counts_as_delivery(), …)
## rather than comparing types themselves, so each rule reads as what it means.
class_name InventoryRoles extends RefCounted

## Carriers move goods from place to place, so they remember where their cargo was loaded
## (CargoOrigins): cargo they unload where it came from is put back, not delivered. The player's bag
## counts, so a detour through it can't launder cargo into a delivery.
const CARRIERS: Array[StringName] = [EnumEntityType.VEHICLE, EnumEntityType.TRAIN, EnumEntityType.PLAYER]

## Deliverers are the company's vehicles: their unloading can earn money, cargo at a receiver and
## passengers at their destination. Trains include trams (a tram is a Train3D). The player is a carrier
## but no deliverer: goods carried by hand are a convenience, not transport the company is paid for.
const DELIVERERS: Array[StringName] = [EnumEntityType.VEHICLE, EnumEntityType.TRAIN]

## Receivers are where unloaded cargo counts as delivered (an industry there that needs it buys it at once, see
## InventoryTransferService.transfer()): stops (road stops and rail platforms) and industries. A stop
## that belongs to an interchange shows the interchange's shared stock, which its linked industries
## use too; the endpoint is still the stop (STOP), as vehicles stand at stops, never at an
## interchange, so INTERCHANGE needs no role here.
const RECEIVERS: Array[StringName] = [EnumEntityType.STOP, EnumEntityType.INDUSTRY]


## The entity type of the inventory owner `owner` (EnumEntityType), or &"" when it is no game entity
## (plain test nodes, which set InventoryEndpoint.entity_type themselves).
static func entity_type_of(owner: Node) -> StringName:
	if not is_instance_valid(owner) or not owner.has_method(&"get_entity_data"):
		return &""
	var data: GameEntityData = owner.get_entity_data()
	return data.type if data != null else &""


## Whether owners of entity type `type` carry goods around and remember where cargo was loaded.
static func is_carrier(type: StringName) -> bool:
	return type in CARRIERS


## Whether unloading by owners of entity type `type` can earn money (passenger fares, cargo deliveries).
static func is_deliverer(type: StringName) -> bool:
	return type in DELIVERERS


## Whether cargo unloaded by an owner of type `source` into one of type `target` counts as delivered
## (paid if an industry there needs it): a company vehicle unloading at a stop or an industry. How much of
## it counts is still up to where it was loaded (CargoOrigins).
static func counts_as_delivery(source: StringName, target: StringName) -> bool:
	return is_deliverer(source) and target in RECEIVERS


## Whether owners of entity type `type` are stops (road stops, rail platforms): the usual partner when
## loading or unloading by hand, which the transfer dialog offers first.
static func is_stop(type: StringName) -> bool:
	return type == EnumEntityType.STOP
