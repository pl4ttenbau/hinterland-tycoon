## Lightweight UI/service reference to a live inventory component and its access position.
@icon("res://assets/icons/inventory/inventory_endpoint.svg")
class_name InventoryEndpoint extends RefCounted

## What the inventory belongs to: its owner's game entity type (EnumEntityType: VEHICLE, TRAIN,
## STOP, INDUSTRY, PLAYER, …), read from the owner in from_node(). InventoryRoles turns it into
## what the owner may do (carry goods, earn money by unloading, receive deliveries). &"" when the owner
## is no game entity; tests with plain nodes set it themselves. Until 2026-12-01 an own Kind enum
## repeated these types and was guessed from node classes.
var entity_type: StringName = &""
var label: String
var _component: WeakRef
var _anchor: WeakRef

## The endpoint of `owner`'s inventory (its direct InventoryContainer), or null without one.
## - `title`: the name to show; "" asks the owner (inventory_label(), e.g. "Train 3"), then the
##   component's display_name, then the node name.
## - `access`: where reach is measured from; null asks the owner (access_point_of()). The selection
##   service passes the player for what the player sits in or carries.
static func from_node(owner: Node, title: String = "", access: Node3D = null) -> InventoryEndpoint:
	var component: InventoryContainer = InventoryContainer.find_on(owner)
	if component == null:
		return null
	var endpoint := InventoryEndpoint.new()
	endpoint._component = weakref(component)
	# The node holding the component is the owner: its game entity says what the inventory is.
	endpoint.entity_type = InventoryRoles.entity_type_of(component.get_parent())
	endpoint._anchor = weakref(access if access != null else InventoryEndpoint.access_point_of(owner))
	endpoint.label = title if not title.is_empty() else InventoryEndpoint.label_of(owner, component)
	return endpoint

## Where an owner's inventory is reached: what its inventory_access_point() names (a Train3D answers
## with its leading vehicle, as its root stays at the world origin while the vehicles move), else the
## owner itself.
static func access_point_of(owner: Node) -> Node3D:
	if is_instance_valid(owner) and owner.has_method(&"inventory_access_point"):
		var point: Node3D = owner.inventory_access_point()
		if is_instance_valid(point):
			return point
	return owner as Node3D

## The name an owner's inventory goes by in lists: its inventory_label() ("Train 3", "Market · stop
## 201"), else the component's display_name, else the node name.
static func label_of(owner: Node, component: InventoryContainer) -> String:
	if owner.has_method(&"inventory_label"):
		var named: String = owner.inventory_label()
		if not named.is_empty():
			return named
	return component.display_name if not component.display_name.is_empty() else str(owner.name)

## A vehicle's inventory, reached at the vehicle body (from_node() asks the vehicle where that is).
static func of_vehicle(vehicle: Node) -> InventoryEndpoint:
	return InventoryEndpoint.from_node(vehicle)

func component() -> InventoryContainer:
	return _component.get_ref() as InventoryContainer if _component != null else null

func available() -> bool:
	var node: InventoryContainer = component()
	return is_instance_valid(node) and node.is_inside_tree()

func inventory() -> GoodsInventory:
	return component().get_inventory() if available() else null

## The node the inventory is reached at (a vehicle body, a stop, an industry), or null when gone.
func anchor() -> Node3D:
	var node: Node3D = _anchor.get_ref() as Node3D if _anchor != null else null
	return node if is_instance_valid(node) else null

func position() -> Vector3:
	var node: Node3D = _anchor.get_ref() as Node3D if _anchor != null else null
	return node.global_position if is_instance_valid(node) and node.is_inside_tree() else Vector3.INF
