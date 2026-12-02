## A section's heading with its actions on the same row: "Lines  [New line…] [Edit route…] [⋯]".
## The buttons sit next to what they act on, instead of piling up in the dialog's footer.
##
## Put the action buttons in the scene as ordinary children; the title label is an internal child in
## front of them (like LampKey's lamp), so it is never saved into a scene and needs no wiring:
##
##   [node name="LinesHeader" type="HBoxContainer" parent="..."]
##   script = ExtResource("section_header.gd")
##   title = "Lines"
##   [node name="NewLine" type="Button" parent="../LinesHeader"]
##
## A tool script, so the editor shows the title too.
@tool
class_name SectionHeader extends HBoxContainer

## The heading text.
@export var title: String = "":
	set(value):
		title = value
		if _label != null:
			_label.text = value

var _label: Label


func _init() -> void:
	add_theme_constant_override(&"separation", 8)
	_label = Label.new()
	_label.name = "Title"
	_label.theme_type_variation = &"HeadingLabel"
	# The title takes the free width, so the actions line up on the right.
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_label, false, Node.INTERNAL_MODE_FRONT)


func _ready() -> void:
	_label.text = title
