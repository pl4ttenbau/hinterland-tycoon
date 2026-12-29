## One place that has an icon on the minimap: which icon, and where in the world it is.
class_name MinimapPlace extends RefCounted

var icon: Texture2D
## World x and z, like everything in MinimapView.
var place: Vector2


static func of(shown_icon: Texture2D, world_position: Vector3) -> MinimapPlace:
	var result := MinimapPlace.new()
	result.icon = shown_icon
	result.place = Vector2(world_position.x, world_position.z)
	return result
