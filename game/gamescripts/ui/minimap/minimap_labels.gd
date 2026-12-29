## Names of towns and vehicles on the minimap, written like on a printed map: dark brown letters with a rim of paper colour, so
## they can be read on roads and water too. Always upright, whichever way the map is turned.
##
## Only places on the map get their name, those at the edge have no room for it. A name that would run into the rim fades
## away, and one that would cover another is left out.
class_name MinimapLabels extends Control

const FONT_SIZE: int = 13
const INK := Color("3a2a1a")
const PAPER := Color("efe4c4")
const PAPER_WIDTH: int = 5
## Pixels before the edge of the map over which a name fades away.
const FADE_PIXELS: float = 10.0

## What to label, the most important first: where two names collide, the first one is written.
var places: Array[MinimapPlace] = []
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
		var box: Rect2 = label_box(_view.to_map(shown.place), text_size, shown.label_gap)
		var strength: float = visibility(box, _view.radius())
		if strength <= 0.0 or written.any(func(other: Rect2) -> bool: return other.intersects(box)):
			continue
		written.append(box)
		var start: Vector2 = size / 2.0 + box.position + Vector2(0.0, font.get_ascent(FONT_SIZE))
		draw_string_outline(font, start, shown.label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, PAPER_WIDTH, Color(PAPER, strength))
		draw_string(font, start, shown.label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(INK, strength))


## Where a name goes, `gap` below what is drawn at `middle`: in pixels from the middle of the map.
static func label_box(middle: Vector2, text_size: Vector2, gap: float) -> Rect2:
	return Rect2(middle + Vector2(-text_size.x / 2.0, gap), text_size)


## 1 for a name well inside the round map, 0 as soon as one of its corners would be outside.
static func visibility(box: Rect2, map_radius: float) -> float:
	# The corner farthest from the middle of the map.
	var farthest := Vector2(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.y), absf(box.end.y)))
	return clampf((map_radius - farthest.length()) / FADE_PIXELS, 0.0, 1.0)
