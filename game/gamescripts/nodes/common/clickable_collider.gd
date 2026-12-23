## A solid body the player can click in the world. It passes the click up to the thing it belongs to: the
## first node with an `on_click()`, starting with itself and going up through its parents. So a house, a
## depot or a station decides what a click on it does, and the body needs to know nothing about it.
##
## To make something clickable: put this body under it (or let the thing itself be the body, like
## SurveyMarker3D) and give it `func on_click() -> bool`, which returns whether the click did something.
##
## On collision layer 1 the body is solid too; on layer 20 (CollisionLayers.CLICK_TARGETS, mask 0) it only
## catches clicks and everything passes through it. See doc/world-clicks.md.
##
## Use it as it is. A subclass per kind of thing isn't needed for clicks; VehicleCollider exists because
## StationArea recognises trains by it.
@icon("res://assets/icons/nodes_3d/icon_clickable_collider.svg")
class_name ClickableCollider extends StaticBody3D


## Pass a click on to its owner; returns whether it did something.
func click() -> bool:
	var target: Node = click_owner()
	return target != null and target.on_click()


## The thing a click on this body goes to; null when nothing above it takes clicks.
func click_owner() -> Node:
	var node: Node = self
	while node != null and not node.has_method(&"on_click"):
		node = node.get_parent()
	return node
