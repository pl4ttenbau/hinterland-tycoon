## What there is in the world, one tab per kind of place; opened with M. For now the towns (TownsTab);
## industries follow. The lists that belong to the company (lines, vehicles) keep their own dialogs.
##
## Each tab is a scene of its own and fills itself, so this dialog only holds them together. A tab's name in
## the scene is its title.
class_name WorldDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/world/world_dialog.tscn"


static func create() -> WorldDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as WorldDialog


func _ready() -> void:
	%CancelButton.grab_focus()
