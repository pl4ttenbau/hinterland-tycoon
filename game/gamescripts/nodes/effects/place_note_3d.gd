## A short note to the player floating up at a place, like the "+DM" income popups: "3 off · 5 on"
## above a bus whose doors the player opened (lines plan 6f), or why nothing happened there.
## Same look and animation as IncomePopup3D, in its own colour and with more time to read.
## Made and placed by IncomePopups.show_note() (SignalBus.place_note).
class_name PlaceNote3D extends IncomePopup3D

## Plain information.
const INFO_COLOUR := Color("f2ecd8")
## Something the player asked for could not be done.
const REFUSAL_COLOUR := Color("ff8a70")
## Words take longer to read than a sum.
const NOTE_LIFETIME: float = 4.0


## A note showing `note`, refused (in REFUSAL_COLOUR) or not, not yet in the tree.
static func of_text(note: String, refused: bool = false) -> PlaceNote3D:
	var popup := PlaceNote3D.new()
	popup.text = note
	popup.lifetime = NOTE_LIFETIME
	IncomePopup3D.style(popup, REFUSAL_COLOUR if refused else INFO_COLOUR)
	# Sentences are longer than sums: a little smaller, so a refusal fits over a small car.
	popup.font_size = 56
	return popup


## A note has no sum to add to.
func add(_value: float) -> void:
	pass
