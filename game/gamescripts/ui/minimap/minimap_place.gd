## One place that has an icon on the minimap: which icon, where in the world it is, and the name below it, if any.
class_name MinimapPlace extends RefCounted

var icon: Texture2D
## World x and z, like everything in MinimapView.
var place: Vector2
## Written below the icon by MinimapLabels; "" for none.
var label: String = ""


static func of(shown_icon: Texture2D, world_position: Vector3, name_below: String = "") -> MinimapPlace:
	var result := MinimapPlace.new()
	result.icon = shown_icon
	result.place = Vector2(world_position.x, world_position.z)
	result.label = name_below
	return result
