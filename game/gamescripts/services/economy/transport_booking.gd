## Books what a vehicle earns, spends and carries: on its own account and on that of the line it runs on at that moment
## (TransportAccount). `vehicle_end` is the vehicle's side of the move; nothing is booked if that is no vehicle, such as
## the player's bag.
class_name TransportBooking extends RefCounted


static func earn(vehicle_end: InventoryEndpoint, money: float) -> void:
	for account: TransportAccount in accounts_of(vehicle_end):
		account.earn(money, GoodsWaiting.now_minutes())


static func spend(vehicle_end: InventoryEndpoint, money: float) -> void:
	for account: TransportAccount in accounts_of(vehicle_end):
		account.spend(money, GoodsWaiting.now_minutes())


## `arrived`: where they wanted to go, else to change to another vehicle.
static func carried_passengers(vehicle_end: InventoryEndpoint, count: int, arrived: bool) -> void:
	for account: TransportAccount in accounts_of(vehicle_end):
		account.carried_passengers(count, arrived, GoodsWaiting.now_minutes())


static func carried_cargo(vehicle_end: InventoryEndpoint, units: float) -> void:
	for account: TransportAccount in accounts_of(vehicle_end):
		account.carried_cargo(units, GoodsWaiting.now_minutes())


## The vehicle's account, and its line's if it runs on one.
static func accounts_of(vehicle_end: InventoryEndpoint) -> Array[TransportAccount]:
	var accounts: Array[TransportAccount] = []
	var own: TransportAccount = TransportAccount.of(vehicle_end)
	if own == null:
		return accounts
	accounts.append(own)
	var line: TransitLine = LineAssignment.line_of(vehicle_end.component().get_parent())
	if line != null:
		accounts.append(line.account)
	return accounts
