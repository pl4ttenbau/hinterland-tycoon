## Asks the player to confirm one thing in plain words: a headline, a message and a confirm button
## next to Cancel, e.g. "Scrap IFA H6B?". The work is the caller's: it sets on_submit (see
## ConfirmDialog), which returns an error to show, or "" to close.
##
## `danger` paints the confirm button oxide red (DangerButton) for things that can't be undone.
class_name MessageConfirmDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/common/message_confirm_dialog.tscn"


static func create(heading: String, message: String, confirm_text: String, handler: Callable, danger: bool = false) -> MessageConfirmDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as MessageConfirmDialog
	dialog.title_text = heading
	dialog.on_submit = handler
	dialog.get_node("%Message").text = message
	var ok: Button = dialog.get_node("%OkButton")
	ok.text = confirm_text
	ok.visible = true
	if danger:
		ok.theme_type_variation = &"DangerButton"
	return dialog


func _ready() -> void:
	# Cancel has the focus, so a stray Enter never does the irreversible thing.
	%CancelButton.grab_focus()
