## Hands a click in the world to the thing that was clicked. What the click does is up to that thing, in its
## own `on_click()`: a house or a station opens its dialog, a switch flips, a vehicle is boarded, a depot
## opens its buy dialog. So this handler doesn't change when something new becomes clickable.
##
## The clicked body is usually a ClickableCollider, which looks up its owner. A road vehicle is its own
## physics body and is asked directly.
@icon("res://assets/icons/icon_click_handler_white.svg")
class_name BaseEntityClickHandler extends Node


## Returns whether the click did something; if not, WorldInteraction passes it on.
func handle_click(entity_collider: Node3D) -> bool:
	if entity_collider is ClickableCollider:
		return entity_collider.click()
	if entity_collider.has_method(&"on_click"):
		return entity_collider.on_click()
	return false
