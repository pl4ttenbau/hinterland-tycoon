## What moves on the rim of the minimap: N, E, S and W and the marks between them go round, so the map is a compass too. The
## letters stay upright; N is amber. The rim itself is a picture below this (gauge_frame.svg): green enamel, screws and a
## metal collar like the panels of the theme, whose lettering and colours are used here too.
class_name MinimapRim extends Control

## The enamel from the outer edge to the metal collar, in pixels.
const WIDTH: float = 24.0
const LETTER := Color("eee6ce")
const MARK := Color(LETTER, 0.55)
## Brighter than the amber of the theme, to be found at a glance.
const NORTH := Color("ffc45c")
const FONT_SIZE: int = 20
## The letters and where they lie in the world (x, z).
const DIRECTIONS: Dictionary[String, Vector2] = {
	"N": Vector2(0, -1), "E": Vector2(1, 0), "S": Vector2(0, 1), "W": Vector2(-1, 0),
}
## Marks between the letters.
const MARKS: int = 12

## Smallest turn (radians, about 0.06°) worth drawing the rim anew.
const REDRAW_ANGLE: float = 0.001

## The lettering of the name plates (TGL 0-1451).
@export var font: Font

## Where the player looks (MinimapView.heading).
var heading: float = 0.0:
	set(value):
		if absf(angle_difference(heading, value)) < REDRAW_ANGLE:
			return
		heading = value
		queue_redraw()


func show_view(view: MinimapView) -> void:
	heading = view.heading


func _draw() -> void:
	var middle: Vector2 = size / 2.0
	var outer: float = size.x / 2.0
	for mark: int in MARKS:
		# Every third one is a letter.
		if mark % 3 == 0:
			continue
		var way: Vector2 = MinimapView.turned(Vector2.UP.rotated(TAU * mark / MARKS), heading)
		draw_line(middle + way * (outer - WIDTH + 8.0), middle + way * (outer - 8.0), MARK, 1.5, true)
	var drop: float = (font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) / 2.0
	for letter: String in DIRECTIONS:
		var width: float = font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		draw_string(font, letter_place(letter) + Vector2(-width / 2.0, drop), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE,
			NORTH if letter == "N" else LETTER)


## The middle of a letter on the rim, in this control's pixels.
func letter_place(letter: String) -> Vector2:
	return size / 2.0 + MinimapView.turned(DIRECTIONS[letter], heading) * (size.x - WIDTH) / 2.0
