## Converts unclaimed mouse input into world actions.
class_name WorldInteraction extends Node

signal pick_requested(screen_position: Vector2)
signal terrain_clicked(position: Vector3)

@export var entity_click_handler: BaseEntityClickHandler


func _unhandled_input(event: InputEvent) -> void:
	if UiState.is_world_input_blocked() or not event is InputEventMouseButton or event.pressed:
		return
	if UiState.build_plan != null and UiState.build_plan.wants_clicks() and event.button_index != MOUSE_BUTTON_LEFT:
		return
	pick_requested.emit(event.position)
	SignalBus.mouse_click.emit(event)


func _on_world_picked(collider: Node3D, position: Vector3) -> void:
	if collider is Terrain3D:
		terrain_clicked.emit(position)
		get_viewport().set_input_as_handled()
		return
	if UiState.build_plan != null and UiState.build_plan.wants_clicks() and _is_road(collider) \
			and UiState.build_plan.on_road_clicked(position):
		get_viewport().set_input_as_handled()
		return
	if entity_click_handler.handle_click(collider):
		get_viewport().set_input_as_handled()
		return
	SignalBus.unhandled_collider_click.emit(collider)


## Whether `collider` belongs to a road or to the piece between roads at a corner or crossing. It sits below their mesh.
static func _is_road(collider: Node) -> bool:
	var mesh: Node = collider.get_parent() if collider != null else null
	var view: Node = mesh.get_parent() if mesh != null else null
	return view is RoadWay3D or view is RoadCorner3D or view is RoadCrossing3D
