## A see-where-it-goes preview: the building follows the mouse over the terrain, can be turned, and is green where it may
## stand and red where it may not, with the reason below. Whoever opens it (MinePlacement) gets the chosen placement as
## diag_result: a Transform3D with the position and the turn.
class_name BuildPreview extends ModalGameDialog

## The building was moved to `position` (not sent for turning alone).
signal site_changed(position: Vector3)

const FREE_COLOR := Color("#39c962")
const BLOCKED_COLOR := Color("#ff5555")
## Degrees per notch of the mouse wheel, fine enough to line up with a track at any angle; with Shift for the last bit.
const WHEEL_DEGREES: float = 5.0
const FINE_DEGREES: float = 1.0
## Degrees per press of R (turn_building), for turning quickly.
const KEY_DEGREES: float = 45.0

var terrain: Terrain3D
var construction: ConstructionManager
var model: Node3D
## Takes the placement (Transform3D), returns why the building cannot stand there or "". Asked on every move and turn.
var validate_site: Callable
## How far the building is turned, in degrees.
var turn: float = 0.0
var _anchor: Node3D
var _site_detail: Label
var _problem: Label
## Shared by all parts of the preview model, so one colour change shows on all of it.
var _tint: StandardMaterial3D


func _ready() -> void:
	dialog_key = "BuildPreview"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var footer := VBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -100
	footer.offset_bottom = -12
	_problem = _add_footer_label(footer, "")
	_problem.add_theme_color_override(&"font_color", BLOCKED_COLOR)
	_site_detail = _add_footer_label(footer, "")
	_add_footer_label(footer, "Move over terrain · Mouse wheel or R to turn · Enter to select site · Esc to cancel")

	# Move the anchor while keeping the model's authored offset and scale.
	_anchor = Node3D.new()
	_anchor.hide()
	add_child(_anchor)
	_tint = tint_model(model)
	_anchor.add_child(model)


func _process(_delta: float) -> void:
	if not is_instance_valid(terrain) or not is_instance_valid(construction):
		close_all()
		return
	_update_preview(get_viewport().get_mouse_position())


func _update_preview(cursor: Vector2) -> void:
	var hit: Vector3 = construction.terrain_hit(terrain, get_viewport().get_camera_3d(), cursor)
	if not hit.is_finite():
		_anchor.hide()
		_site_detail.hide()
		_problem.text = ""
		return
	var moved: bool = not _anchor.visible or not _anchor.global_position.is_equal_approx(hit)
	_anchor.global_position = hit
	_anchor.show()
	_site_detail.show()
	if moved:
		site_changed.emit(hit)
		_check_site()


## Where the building stands now: its position and turn.
func placement() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(turn)), _anchor.global_position)


func _turn_by(degrees: float) -> void:
	turn = wrapf(turn + degrees, 0.0, 360.0)
	_anchor.basis = Basis(Vector3.UP, deg_to_rad(turn))
	if _anchor.visible:
		_check_site()


## Shows whether the building may stand here, by colour and in words. Returns whether it may.
func _check_site() -> bool:
	_problem.text = validate_site.call(placement()) if validate_site.is_valid() else ""
	var free: bool = _problem.text.is_empty()
	_tint.albedo_color = FREE_COLOR if free else BLOCKED_COLOR
	return free


func _input(event: InputEvent) -> void:
	if UiState.current_diag != self:
		return
	if event.is_action_pressed(&"ui_enter"):
		get_viewport().set_input_as_handled()
		if not _anchor.visible or _closing:
			return
		if not _check_site():
			return
		diag_result = placement()
		close_all()
	elif event.is_action_pressed(&"turn_building"):
		get_viewport().set_input_as_handled()
		_turn_by(KEY_DEGREES)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		get_viewport().set_input_as_handled()
		var step: float = FINE_DEGREES if event.shift_pressed else WHEEL_DEGREES
		_turn_by(step if event.button_index == MOUSE_BUTTON_WHEEL_UP else -step)
	else:
		super._input(event)


func set_site_detail(message: String) -> void:
	_site_detail.text = message


func _add_footer_label(footer: VBoxContainer, caption: String) -> Label:
	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(label)
	return label


## Paints `model` in one plain colour and returns the material, for changing the colour later.
static func tint_model(model: Node3D) -> StandardMaterial3D:
	# Apply the tint to the preview instances. Other users of the model keep their materials.
	var material := StandardMaterial3D.new()
	material.albedo_color = FREE_COLOR
	var geometry: Array[Node] = model.find_children("*", "GeometryInstance3D", true, false)
	if model is GeometryInstance3D:
		geometry.append(model)
	for part: GeometryInstance3D in geometry:
		part.material_override = material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return material
