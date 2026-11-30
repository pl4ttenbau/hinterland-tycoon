## Asks for one line of text: a headline, a text field and a confirm button next to Cancel, e.g.
## "Rename line". The work is the caller's: on_submit gets the text and returns an error to show
## (the dialog stays open), or "" to close. Enter in the field confirms too.
class_name TextInputDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/common/text_input_dialog.tscn"

## Called with the entered text on confirm; returns an error or "".
var on_text: Callable

@onready var _field: LineEdit = %TextField


static func create(heading: String, text: String, confirm_text: String, handler: Callable) -> TextInputDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as TextInputDialog
	dialog.title_text = heading
	dialog.on_text = handler
	dialog.get_node("%TextField").text = text
	dialog.get_node("%OkButton").text = confirm_text
	return dialog


func _ready() -> void:
	_field.text_submitted.connect(confirm.unbind(1))
	# The current text, selected, so typing replaces it.
	_field.grab_focus()
	_field.select_all()


## The text as entered.
func text() -> String:
	return _field.text


func submit() -> String:
	return on_text.call(_field.text) if on_text.is_valid() else ""
