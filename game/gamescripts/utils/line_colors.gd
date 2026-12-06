## Colours for transit lines (Line Manager step 5): one per line number, generated, so a new line
## gets a colour that fits the dark brown panels and stands apart from the lines before it.
##
## Made in OKLCH, a colour space where equal lightness also *looks* equally light (unlike HSV, where
## yellow glares and blue sinks at the same "value"). Lightness and chroma are fixed and tuned for the
## dark enamel of the UI; only the hue changes, by the golden angle (137.5°) per line number. That
## spreads any run of consecutive lines evenly round the wheel and never comes back to the same hue,
## so line 1 and line 2 are always far apart, and line 9 doesn't repeat line 1.
##
## Hues that can't reach the chroma in sRGB (deep blues, some greens) get the most chroma that fits.
## Swatches for lists (swatch()) are small round textures, cached per colour.
class_name LineColors extends RefCounted

## Perceived lightness of every line colour, 0..1: light enough to read on the dark panels.
const LIGHTNESS: float = 0.76
## Colourfulness aimed at; lowered per hue until the colour fits in sRGB.
const CHROMA: float = 0.13
## Hue of line 1, in degrees: a warm red, the classic first line.
const FIRST_HUE: float = 25.0
## Hue step per line number, in degrees: 360° divided by the golden ratio squared.
const GOLDEN_ANGLE: float = 137.50776
## Size of a list swatch in pixels.
const SWATCH_SIZE: int = 14

static var _swatches: Dictionary = {}


## The colour of line `num` (from 1).
static func for_number(num: int) -> Color:
	return from_oklch(LIGHTNESS, CHROMA, fposmod(FIRST_HUE + (num - 1) * GOLDEN_ANGLE, 360.0))


## The sRGB colour of OKLCH (`lightness` 0..1, `chroma`, `hue` in degrees), with the chroma lowered
## step by step until it fits in sRGB.
static func from_oklch(lightness: float, chroma: float, hue: float) -> Color:
	var wanted: float = chroma
	while wanted > 0.0:
		var linear: Vector3 = _oklch_to_linear(lightness, wanted, hue)
		if _in_gamut(linear):
			return Color(linear.x, linear.y, linear.z).linear_to_srgb()
		wanted -= 0.005
	var grey: Vector3 = _oklch_to_linear(lightness, 0.0, hue)
	return Color(grey.x, grey.y, grey.z).linear_to_srgb()


## A small filled circle in `colour`, for line rows in lists. Cached per colour.
static func swatch(colour: Color) -> Texture2D:
	var key: String = colour.to_html(false)
	if _swatches.has(key):
		return _swatches[key]
	var image := Image.create(SWATCH_SIZE, SWATCH_SIZE, false, Image.FORMAT_RGBA8)
	var centre: float = (SWATCH_SIZE - 1) * 0.5
	var radius: float = SWATCH_SIZE * 0.5 - 0.5
	for y: int in SWATCH_SIZE:
		for x: int in SWATCH_SIZE:
			# Soft edge: full inside, fading over the last pixel.
			var cover: float = clampf(radius - Vector2(x - centre, y - centre).length() + 0.5, 0.0, 1.0)
			image.set_pixel(x, y, Color(colour, cover))
	var texture := ImageTexture.create_from_image(image)
	_swatches[key] = texture
	return texture


## OKLCH to linear sRGB (Björn Ottosson's OKLab matrices).
static func _oklch_to_linear(lightness: float, chroma: float, hue: float) -> Vector3:
	var a: float = chroma * cos(deg_to_rad(hue))
	var b: float = chroma * sin(deg_to_rad(hue))
	var l_: float = lightness + 0.3963377774 * a + 0.2158037573 * b
	var m_: float = lightness - 0.1055613458 * a - 0.0638541728 * b
	var s_: float = lightness - 0.0894841775 * a - 1.2914855480 * b
	var l: float = l_ * l_ * l_
	var m: float = m_ * m_ * m_
	var s: float = s_ * s_ * s_
	return Vector3(
		4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
		-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
		-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)


static func _in_gamut(linear: Vector3) -> bool:
	const EPSILON := 0.0001
	return linear.x >= -EPSILON and linear.x <= 1.0 + EPSILON and linear.y >= -EPSILON and linear.y <= 1.0 + EPSILON \
		and linear.z >= -EPSILON and linear.z <= 1.0 + EPSILON
