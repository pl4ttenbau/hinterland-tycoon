## Discover nearby inventory components, independently of the transfer dialog and row widgets.
class_name InventorySelectionService extends RefCounted

var _items: Array[InventoryEndpoint] = []
var _seen: Dictionary = {}
var _origin: Vector3

## The inventories the player can trade with now, for the transfer dialog, in this order:
## 1. what the player is in or carries: the occupied vehicle, the player's own bag, the rail station
##    they stand in. Always offered, reach measured from the player, so the dialog opens on them;
## 2. every other inventory access point within reach (the InventoryContainer.GROUP Godot group),
##    nearest first. No list of entity kinds here: whatever has an InventoryContainer is found, and
##    names and places itself (InventoryEndpoint.from_node()).
## Several stops showing one interchange's shared stock make one row, at the nearest of them.
func discover() -> Array[InventoryEndpoint]:
	_items.clear()
	_seen.clear()
	if not is_instance_valid(GlobalState.player):
		return _items
	var player := GlobalState.player
	var access := player.control.interaction_anchor()
	_origin = access.global_position
	# 1. What the player is in or carries.
	var road_vehicle := player.control.current_road_vehicle()
	if is_instance_valid(road_vehicle):
		_offer(road_vehicle, access)
	var occupied_train := player.control.current_train()
	if is_instance_valid(occupied_train):
		_offer(occupied_train, access)
	_offer(player, access)
	var current: RailStation3D = player.current_station()
	if is_instance_valid(current):
		_offer(current, null, "%s (rail stop)" % current.station.get_display_name())
	# 2. Everything else with goods nearby, nearest first.
	var nearby: Array[Array] = []
	for component: Node in player.get_tree().get_nodes_in_group(InventoryContainer.GROUP):
		var owner: Node = component.get_parent()
		var point: Node3D = InventoryEndpoint.access_point_of(owner)
		if point == null or not point.is_inside_tree():
			continue
		var distance: float = point.global_position.distance_to(_origin)
		if distance <= InventoryTransferService.REACH_METRES:
			nearby.append([distance, owner])
	nearby.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry: Array in nearby:
		_offer(entry[1])
	return _items

## Offer `owner`'s inventory, reached at `access` (null: where the owner says) and named `title` ("":
## as the owner says). What it is (vehicle, stop, …) comes from the owner's own game entity
## (InventoryEndpoint.entity_type), not from the caller.
func _offer(owner: Node, access: Node3D = null, title: String = "") -> void:
	var endpoint: InventoryEndpoint = InventoryEndpoint.from_node(owner, title, access)
	if endpoint == null or not endpoint.available():
		return
	var id: int = endpoint.inventory().get_instance_id()
	if _seen.has(id):
		# Several physical stops can expose the same stock. Use the closest one
		# for manual reach checks while keeping just one row for the inventory.
		var index: int = _seen[id]
		if endpoint.position().distance_squared_to(_origin) < _items[index].position().distance_squared_to(_origin):
			_items[index] = endpoint
		return
	_seen[id] = _items.size()
	_items.append(endpoint)
