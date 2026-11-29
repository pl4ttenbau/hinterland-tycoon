## Every transit line of the company in one list (LineList). Opened with L, or with "Show lines" in
## the company dialog, on top of it. Read-only for now (ledger plan); the Line Manager will grow
## from here.
class_name LinesDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/lines_dialog.tscn"


static func create() -> LinesDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as LinesDialog


func _ready() -> void:
	%CancelButton.grab_focus()
