## Counts, per town, how its stops serve their passengers (lines plan step 7c): who was picked up there
## and who gave up waiting there (TownData.picked_up / gave_up, TownData.satisfaction()). The town
## screen (lines 7d, later) shows them.
##
## Listens to two SignalBus signals, wired by WorldServicesCoordinator for the session:
## - passengers_boarded: a carrier took passengers from a stop's stock (InventoryTransferService);
## - passengers_gave_up: waiting passengers went home (StationGoodsSpawner.send_home()).
## A stop's town is its interchange's connected_town. Interchanges without a town count nowhere.
##
## Why "picked up" and not "arrived": a passenger row only knows where it is going, not where it came
## from, so an arrival can't be credited to the home town. Boarding and giving up both happen at the
## stop the passenger waits at, so the two numbers compare the same people.
##
## Static, like the other operation services: the numbers live on the TownData, nothing here.
class_name TownSatisfaction extends RefCounted


## `amount` passengers boarded from `stock`, the shared inventory of one interchange.
static func count_boarded(stock: GoodsInventory, amount: int) -> void:
	var town: TownData = town_of_stock(stock, _interchanges())
	if town != null and amount > 0:
		town.picked_up += amount


## `amount` passengers waiting at `interchange` gave up.
static func count_gave_up(interchange: InterchangeData, _target_num: int, amount: int) -> void:
	var town: TownData = interchange.connected_town if interchange != null else null
	if town != null and amount > 0:
		town.gave_up += amount


## The town of the interchange whose shared stock is `stock`, or null. Stops have no stock of their
## own (every stop of an interchange uses the interchange's), so the stock identifies the interchange.
## A plain search: tens of interchanges, and only on boarding.
static func town_of_stock(stock: GoodsInventory, interchanges: Array[InterchangeData]) -> TownData:
	if stock == null:
		return null
	for interchange: InterchangeData in interchanges:
		if interchange != null and interchange.inventory == stock:
			return interchange.connected_town
	return null


static func _interchanges() -> Array[InterchangeData]:
	if is_instance_valid(Managers.interchanges):
		return Managers.interchanges.interchanges
	return []
