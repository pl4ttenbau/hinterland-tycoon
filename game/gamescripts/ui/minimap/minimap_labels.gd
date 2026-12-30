## Names of towns and vehicles on the minimap, written like on a printed map: dark brown letters with a light rim, so
## they can be read on roads and water too. Always upright, whichever way the map is turned.
##
## Only places on the map get their name, those at the edge have no room for it. A name that would run into the rim moves
## towards the middle; if that is not enough it fades away. One that would cover another is left out.
##
## The name of a town is below its icon, or above it where it covers clearly less of the other icons. "Clearly", because
## the map turns with the player: otherwise names would hop up and down all the time while looking around.
class_name MinimapLabels extends Control

const FONT_SIZE: int = 13
const INK := Color("3a2a1a")
const HALO := Color("f6f2dc")
const HALO_WIDTH: int = 5
## Pixels before the edge of the map over which a name fades away.
const FADE_PIXELS: float = 10.0
## How much less of a name has to be in the way on the other side of the icon for the name to go there, as a share of the
## name.
const WORTH_MOVING: float = 0.15

## What to label, the most important first: where two names collide, the first one is written.
var places: Array[MinimapPlace] = []
## What names should not cover: the icons, in pixels from the middle of the map.
var keep_clear: Array[Rect2] = []
## The names that are above their icon now. By name, because MinimapPlaces makes new places every second.
var _above: Dictionary[String, bool] = {}
var _view := MinimapView.new()


func show_view(view: MinimapView) -> void:
	_view = view
	queue_redraw()


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var written: Array[Rect2] = []
	for shown: MinimapPlace in places:
		if shown.label.is_empty() or MinimapIcons.metres_beyond(_view, shown.place) > 0.0:
			continue
		var text_size: Vector2 = font.get_string_size(shown.label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
		var middle: Vector2 = _view.to_map(shown.place)
		var box: Rect2 = moved_inside(label_box(middle, text_size, shown.label_gap), _view.radius())
		# Vehicles have no icon but a dot that moves; their names always stay below it.
		if shown.icon != null:
			var higher: Rect2 = moved_inside(label_box_above(middle, text_size, shown.label_gap), _view.radius())
			var above: bool = goes_above(_in_the_way(box, written), _in_the_way(higher, written), _above.get(shown.label, false))
			_above[shown.label] = above
			if above:
				box = higher
		var strength: float = visibility(box, _view.radius())
		if strength <= 0.0 or written.any(func(other: Rect2) -> bool: return other.intersects(box)):
			continue
		written.append(box)
		var start: Vector2 = size / 2.0 + box.position + Vector2(0.0, font.get_ascent(FONT_SIZE))
		draw_string_outline(font, start, shown.label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, HALO_WIDTH, Color(HALO, strength))
		draw_string(font, start, shown.label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(INK, strength))


## Where a name goes, `gap` below what is drawn at `middle`: in pixels from the middle of the map.
static func label_box(middle: Vector2, text_size: Vector2, gap: float) -> Rect2:
	return Rect2(middle + Vector2(-text_size.x / 2.0, gap), text_size)


## The same above it.
static func label_box_above(middle: Vector2, text_size: Vector2, gap: float) -> Rect2:
	return Rect2(middle + Vector2(-text_size.x / 2.0, -gap - text_size.y), text_size)


## Whether a name goes above its icon, by how much is in its way below and above. It stays where it is (`is_above`) unless
## the other side is clearly better.
static func goes_above(below: float, above: float, is_above: bool) -> bool:
	if is_above:
		return below > above - WORTH_MOVING
	return above < below - WORTH_MOVING


## How much of `box` lies on `others`, as a share of it: 0 for nothing, more than 1 where several lie on each other.
static func covered(box: Rect2, others: Array[Rect2]) -> float:
	var area: float = 0.0
	for other: Rect2 in others:
		area += box.intersection(other).get_area()
	return area / box.get_area()


## What speaks against writing a name in `box`: icons it covers, being faded near the rim, and most of all another name,
## as it would not be written at all then.
func _in_the_way(box: Rect2, written: Array[Rect2]) -> float:
	var hidden: float = 1.0 - visibility(box, _view.radius())
	if written.any(func(other: Rect2) -> bool: return other.intersects(box)):
		hidden = 1.0
	return covered(box, keep_clear) + hidden * 10.0


## `box` moved sideways until it is well inside the round map, but at most by half its width: the place it belongs to stays
## above it.
static func moved_inside(box: Rect2, map_radius: float) -> Rect2:
	var inner: float = map_radius - FADE_PIXELS
	# How much room there is left and right of the middle at the height of the name.
	var height: float = maxf(absf(box.position.y), absf(box.end.y))
	var room: float = sqrt(maxf(0.0, inner * inner - height * height))
	var shift: float = minf(0.0, room - box.end.x) + maxf(0.0, -room - box.position.x)
	box.position.x += clampf(shift, -box.size.x / 2.0, box.size.x / 2.0)
	return box


## 1 for a name well inside the round map, 0 as soon as one of its corners would be outside.
static func visibility(box: Rect2, map_radius: float) -> float:
	# The corner farthest from the middle of the map.
	var farthest := Vector2(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.y), absf(box.end.y)))
	return clampf((map_radius - farthest.length()) / FADE_PIXELS, 0.0, 1.0)
