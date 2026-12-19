@tool
extends Node3D
## One shared shader material; brightness belongs to this signal's mesh instance.
## Independent sliders also support fades and flashing via Tween or AnimationPlayer.

enum Aspect { OFF, STOP, CAUTION, CLEAR, ALL_ON }

const SIGNAL_MATERIAL: ShaderMaterial = preload("res://assets/meshes/infr/rail/soviet_signal/soviet_signal_material.tres")

@export_range(0.0, 1.0, 0.01) var red_level: float = 1.0:
    set(value):
        red_level = clampf(value, 0.0, 1.0)
        _apply_lamps()
@export_range(0.0, 1.0, 0.01) var amber_level: float = 0.0:
    set(value):
        amber_level = clampf(value, 0.0, 1.0)
        _apply_lamps()
@export_range(0.0, 1.0, 0.01) var green_level: float = 0.0:
    set(value):
        green_level = clampf(value, 0.0, 1.0)
        _apply_lamps()

var _visual: MeshInstance3D

func _ready() -> void:
    _visual = _find_mesh($Model)
    if _visual == null:
        push_error("Soviet signal: imported model has no mesh.")
        return
    _visual.material_override = SIGNAL_MATERIAL
    _apply_lamps()

func set_lamps(red: float, amber: float, green: float) -> void:
    red_level = red
    amber_level = amber
    green_level = green

func set_aspect(aspect: int) -> void:
    match aspect:
        Aspect.OFF:
            set_lamps(0.0, 0.0, 0.0)
        Aspect.STOP:
            set_lamps(1.0, 0.0, 0.0)
        Aspect.CAUTION:
            set_lamps(0.0, 1.0, 0.0)
        Aspect.CLEAR:
            set_lamps(0.0, 0.0, 1.0)
        Aspect.ALL_ON:
            set_lamps(1.0, 1.0, 1.0)
        _:
            push_warning("Soviet signal: unknown aspect; falling back to stop.")
            set_lamps(1.0, 0.0, 0.0)

func _apply_lamps() -> void:
    if not is_instance_valid(_visual):
        return
    _visual.set_instance_shader_parameter(&"red_level", red_level)
    _visual.set_instance_shader_parameter(&"amber_level", amber_level)
    _visual.set_instance_shader_parameter(&"green_level", green_level)

func _find_mesh(node: Node) -> MeshInstance3D:
    if node is MeshInstance3D:
        return node as MeshInstance3D
    for child: Node in node.get_children():
        var found: MeshInstance3D = _find_mesh(child)
        if found != null:
            return found
    return null
