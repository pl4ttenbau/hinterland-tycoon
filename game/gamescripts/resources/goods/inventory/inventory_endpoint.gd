## Lightweight UI/service reference to a live inventory component and its access position.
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

static func from_node(owner: Node, title: String = "", access: Node3D = null) -> InventoryEndpoint:
	var component: InventoryContainer = InventoryContainer.find_on(owner)
	if component == null:
		return null
	var endpoint := InventoryEndpoint.new()
	endpoint._component = weakref(component)
	# The node holding the component is the owner: its game entity says what the inventory is.
	endpoint.entity_type = InventoryRoles.entity_type_of(component.get_parent())
	endpoint._anchor = weakref(access if access != null else owner)
	endpoint.label = title if not title.is_empty() else (component.display_name if not component.display_name.is_empty() else str(owner.name))
	return endpoint

## A vehicle's inventory, reached at the vehicle body: a road vehicle itself, a train (tram) at its
## leading vehicle. The Train3D root stays at the world origin while its vehicles move, so measuring
## reach from the root would put every train "too far" from any stop.
static func of_vehicle(vehicle: Node) -> InventoryEndpoint:
	var access: Node3D = null
	if vehicle is Train3D and is_instance_valid(vehicle.locomotive):
		access = vehicle.locomotive
	return InventoryEndpoint.from_node(vehicle, "", access)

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
