## Holds a map's decoration: everything placed under it in the map scene, such as fences (PathDeco3D),
## houses or carts. A map has one, directly below its WorldMapScene; find it with find() or ensure(), not
## by its node name.
@tool
@icon("res://assets/icons/icon_deco_white.png")
class_name WorldDeco extends Node

## Only the name a newly created node gets; nothing looks it up.
const DEFAULT_NAME := "Deco"

## The decoration node of a map, or null if the map has none.
static func find(world: Node) -> WorldDeco:
	for child: Node in world.get_children():
		if child is WorldDeco:
			return child as WorldDeco
	return null

## The same, but a map without one gets it, saved with the map.
static func ensure(world: Node) -> WorldDeco:
	var deco: WorldDeco = find(world)
	if deco == null:
		deco = WorldDeco.new()
		deco.name = DEFAULT_NAME
		world.add_child(deco, true)
		deco.owner = world
	return deco
