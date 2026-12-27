## In-game menu: quit the game, or go back to it.
class_name GameMenuDialog extends ModalGameDialog

func _ready() -> void:
	%OkButton.pressed.connect(_quit)
	# There is no saving yet, so say so before someone loses a long game.
	show_status("The game can't be saved yet: when you quit, this one is gone.")
	# Back to the game has the focus, so a stray Enter doesn't quit.
	%CancelButton.grab_focus()


func _quit() -> void:
	get_tree().quit()
