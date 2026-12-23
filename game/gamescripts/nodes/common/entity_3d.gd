## View-class for GameEntityData
##
## A view that reacts to clicks in the world defines `func on_click() -> bool` itself (Residence3D,
## RailStop3D, ...). There is deliberately no on_click() here: ClickableCollider passes a click to the
## first node that has one, so with one in this class every view would count as clickable.
@tool
class_name GameEntity3D extends Node3D

@export var entity: GameEntityData


func _init() -> void:
	if Engine.is_editor_hint():
		child_order_changed.connect(update_configuration_warnings)


## The game entity this node shows. Views that can't extend GameEntity3D (RoadVehicle3D is a
## VehicleBody3D) answer the same method, so callers ask any owner alike, e.g. for its type
## (EnumEntityType) when deciding what an inventory belongs to.
func get_entity_data() -> GameEntityData:
	return entity


func _get_configuration_warnings() -> PackedStringArray:
	return Constructable.missing_warning(self) if _requires_constructable() else PackedStringArray()


func _requires_constructable() -> bool:
	return false
