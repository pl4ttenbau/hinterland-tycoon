## One place on the minimap: where in the world it is, its icon and the name below it, if any.
class_name MinimapPlace extends RefCounted

var icon: Texture2D
## World x and z, like everything in MinimapView.
var place: Vector2
## Written below the icon by MinimapLabels; "" for none.
var label: String = ""
## Pixels from the place down to its name: half of what is drawn there.
var label_gap: float = MinimapIcons.ICON_SIZE / 2.0 - 1.0


static func of(shown_icon: Texture2D, world_position: Vector3, name_below: String = "") -> MinimapPlace:
	var result := MinimapPlace.new()
	result.icon = shown_icon
	result.place = MinimapView.seen_from_above(world_position)
	result.label = name_below
	return result
