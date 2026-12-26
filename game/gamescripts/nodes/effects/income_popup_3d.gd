## One "+DM 300" above a vehicle or industry that just earned money: it rises a little, holds, then
## fades out and frees itself. Made and placed by IncomePopups, which also adds further payments at
## the same place into an open popup (add()), so a busy stop shows one growing sum, not a swarm.
##
## Animated in advance() rather than with a Tween, so tests can step it frame by frame. PlaceNote3D
## reuses the look and the animation for short words to the player ("3 off · 5 on").
class_name IncomePopup3D extends Label3D

## How far the text rises over its life, in metres.
const RISE_METRES: float = 2.0
## Seconds from appearing to gone.
const LIFETIME: float = 2.6
## Share of the lifetime after which the text starts fading out.
const FADE_FROM: float = 0.55
## Seconds of the little swell when a further payment is added.
const BUMP_SECONDS: float = 0.2
## How much bigger the text is at the start of a swell.
const BUMP_SCALE: float = 0.3
## Gold for income, a soft red for costs.
const INCOME_COLOUR := Color("ffd34d")
const COST_COLOUR := Color("ff8a70")
const OUTLINE_COLOUR := Color(0.12, 0.08, 0.0)

## The sum shown, in DM; negative for costs.
var amount: float = 0.0
## Seconds since the popup appeared.
var age: float = 0.0
## Seconds from appearing to gone: LIFETIME for money, longer for notes, which have words to read.
var lifetime: float = LIFETIME
var _start_height: float = 0.0
var _bump: float = 0.0


## A popup showing `value`, not yet in the tree.
static func create(value: float) -> IncomePopup3D:
	var popup := IncomePopup3D.new()
	popup.amount = value
	popup.text = text_for(value)
	style(popup, INCOME_COLOUR if value >= 0.0 else COST_COLOUR)
	return popup


## Give `popup` the floating-text look in `colour`: always facing the camera, drawn over everything,
## with a dark outline.
static func style(popup: Label3D, colour: Color) -> void:
	popup.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Readable over roofs and vehicles: the point is to see it, not to hide it behind the bus.
	popup.no_depth_test = true
	popup.render_priority = 10
	popup.outline_render_priority = 9
	popup.font_size = 72
	popup.outline_size = 14
	popup.pixel_size = 0.01
	popup.modulate = colour
	popup.outline_modulate = OUTLINE_COLOUR
	popup.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## "+DM 1,200" or "−DM 1,200": whole marks, like the fares themselves.
static func text_for(value: float) -> String:
	return ("+" if value >= 0.0 else "−") + CompanyData.format_cash(roundf(absf(value))).trim_suffix(".00")


func _ready() -> void:
	_start_height = position.y


func _process(delta: float) -> void:
	advance(delta)


## Add a further payment at the same place: the sum grows and the text swells briefly.
func add(value: float) -> void:
	amount += value
	text = text_for(amount)
	_bump = BUMP_SECONDS


## Step the animation by `delta` seconds: rise easing out, fade over the last part, swell after add().
func advance(delta: float) -> void:
	age += delta
	if age >= lifetime:
		queue_free()
		return
	var life: float = age / lifetime
	# Ease out: quick at first, settling towards the top.
	position.y = _start_height + RISE_METRES * (1.0 - (1.0 - life) * (1.0 - life))
	var alpha: float = 1.0 if life < FADE_FROM else 1.0 - (life - FADE_FROM) / (1.0 - FADE_FROM)
	modulate.a = alpha
	outline_modulate.a = alpha
	_bump = maxf(0.0, _bump - delta)
	scale = Vector3.ONE * (1.0 + BUMP_SCALE * _bump / BUMP_SECONDS)
