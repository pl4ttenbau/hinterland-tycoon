## VehicleLamp3D: one lamp on a vehicle model, placed by hand at the centre of the lamp's glass.
##
## The lamps live in the vehicle model scenes (model_*.tscn), not on the Train3D, because on a train
## each one must move with its own carriage through the curves. They sit together in the model's
## VehicleLamps node, which tells each lamp what its end of the vehicle shows (an EndState: dark,
## leading or trailing). The lamp itself decides what that means for it (see `kind`).
##
## Orientation: a lamp shines out of its `end` of the vehicle. FRONT is the model's −Z end, the
## direction a vehicle drives when nothing is reversed (Godot's forward, as for every model here);
## REAR is +Z. The script turns its glow and beam itself, so the node can stay unrotated in the scene
## and only `end` says which way it points.
##
## Placing one (see doc/vehicle-import-workflow.md): add a VehicleLamp3D inside the model's
## VehicleLamps node (right below the model root; add one if the model has none), move it onto the
## lamp glass, set `end` and `diameter`. Lamps anywhere else never light up, and say so in the editor.
## In the editor every lamp shows its glow (white, or red for TAIL), so you can see whether it sits
## right on the glass.
@tool
@icon("res://assets/icons/nodes_3d/icon_vehicle_lamp.svg")
class_name VehicleLamp3D extends Node3D

## What a lamp may show.
## Real locomotives (the DR V100, most diesels) use one lamp for both: white when its end leads,
## red when it trails. Wagons only carry red tail lamps; some old engines only white head lamps.
enum Kind {
	## White when its end leads, dark otherwise.
	HEAD,
	## Red when its end trails, dark otherwise.
	TAIL,
	## White when its end leads, red when it trails.
	HEAD_AND_TAIL,
}

## What the lamp shows right now; also what tests check.
enum Glow { DARK, WHITE, RED }

const HEAD_COLOR := Color(1.0, 0.93, 0.78)
const TAIL_COLOR := Color(1.0, 0.06, 0.03)
## Emission energy of the glass. Above 1 so the glow post-process (if the environment has it on)
## blooms a little around the lamp; the glass itself is what you see from afar.
const GLASS_ENERGY: float = 4.0
## The glass is a thin disc (or plate, see `height`), just in front of the modelled glass so it does not flicker against it.
const GLASS_THICKNESS: float = 0.01
const GLASS_OFFSET: float = 0.01
## The beam: one SpotLight3D per lamp that has `beam` on, white only. No shadows and a distance fade,
## since several trains may drive at night at once and every light costs on each lit pixel.
const BEAM_RANGE: float = 60.0
const BEAM_ANGLE: float = 22.0
const BEAM_ENERGY: float = 4.0
const BEAM_FADE_BEGIN: float = 120.0
const BEAM_FADE_LENGTH: float = 30.0

@export var kind: Kind = Kind.HEAD_AND_TAIL:
	set(value):
		kind = value
		_refresh()
## Which end of the vehicle model the lamp sits on and shines out of: FRONT (−Z) or REAR (+Z),
## see EnumVehicleEnd. Stored as text in the scene, like RailVehicleCamera3D.end.
@export_enum("FRONT", "REAR") var end: String = "FRONT":
	set(value):
		end = value
		_refresh()
## Whether this lamp also lights the track ahead. One beam lamp per end is enough (lights are costly).
@export var beam: bool = false:
	set(value):
		beam = value
		_refresh()
## Diameter of the lamp glass in metres; its width when the glass is rectangular (see `height`).
@export_range(0.05, 1.0, 0.01, "suffix:m") var diameter: float = 0.3:
	set(value):
		diameter = value
		_refresh()
## Height of a rectangular glass in metres, e.g. the ET50's roof lamps. 0 means a round glass.
@export_range(0.0, 1.0, 0.01, "suffix:m") var height: float = 0.0:
	set(value):
		height = value
		_refresh()

var _state: VehicleLamps.EndState = VehicleLamps.EndState.DARK
var _glass: MeshInstance3D
var _beam_light: SpotLight3D
## Editor only: a cone in front of the glass pointing the way the lamp shines (see `end`).
var _arrow: MeshInstance3D

## Shared glass materials, one per colour: every lamp of that colour uses the same one.
static var _materials: Dictionary[int, StandardMaterial3D] = {}


func _ready() -> void:
	_refresh()


## Warns in the editor when the lamp is not in the model's VehicleLamps node: it would never light up.
func _get_configuration_warnings() -> PackedStringArray:
	if get_parent() is VehicleLamps:
		return PackedStringArray()
	return PackedStringArray(["Move this lamp into the model's VehicleLamps node (right below the model root), or it never lights up."])


## Called by VehicleLamps whenever the lights or the direction change.
func show_state(state: VehicleLamps.EndState) -> void:
	_state = state
	_refresh()


## What a lamp of this kind shows, as a pure rule so tests can check it without a scene.
static func glow_for(lamp_kind: Kind, state: VehicleLamps.EndState) -> Glow:
	match state:
		VehicleLamps.EndState.LEADING:
			return Glow.DARK if lamp_kind == Kind.TAIL else Glow.WHITE
		VehicleLamps.EndState.TRAILING:
			return Glow.DARK if lamp_kind == Kind.HEAD else Glow.RED
	return Glow.DARK


## What this lamp shows now. In the editor it always shows its main colour, to help placing it.
func current_glow() -> Glow:
	if Engine.is_editor_hint():
		return Glow.RED if kind == Kind.TAIL else Glow.WHITE
	return glow_for(kind, _state)


func _refresh() -> void:
	if not is_inside_tree():
		return
	var glow := current_glow()
	_update_glass(glow)
	_update_beam(glow)
	if Engine.is_editor_hint():
		_update_arrow(glow)


func _update_glass(glow: Glow) -> void:
	if _glass == null:
		_glass = MeshInstance3D.new()
		_glass.name = "Glass"
		_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_glass.layers = RenderLayers.VEHICLES
		## Created in code and never saved into the model scene.
		add_child(_glass, false, Node.INTERNAL_MODE_FRONT)
	if height > 0.0:
		_shape_rectangular_glass()
	else:
		_shape_round_glass()
	## Push it just out of the lamp's end.
	_glass.position = Vector3(0.0, 0.0, -GLASS_OFFSET if end == EnumVehicleEnd.FRONT else GLASS_OFFSET)
	_glass.visible = glow != Glow.DARK
	if glow != Glow.DARK:
		_glass.material_override = _material_for(glow)


## A disc. The cylinder's axis is Y, so it is tipped onto Z. The mesh is only replaced when the shape
## changed (`height` set or cleared in the editor).
func _shape_round_glass() -> void:
	var disc := _glass.mesh as CylinderMesh
	if disc == null:
		disc = CylinderMesh.new()
		_glass.mesh = disc
	disc.top_radius = diameter * 0.5
	disc.bottom_radius = diameter * 0.5
	disc.height = GLASS_THICKNESS
	disc.radial_segments = 16
	disc.rings = 1
	_glass.basis = Basis(Vector3.RIGHT, PI * 0.5)


## A flat plate, `diameter` wide and `height` high. A box already faces along Z, so it is not turned.
func _shape_rectangular_glass() -> void:
	var plate := _glass.mesh as BoxMesh
	if plate == null:
		plate = BoxMesh.new()
		_glass.mesh = plate
	plate.size = Vector3(diameter, height, GLASS_THICKNESS)
	_glass.basis = Basis.IDENTITY


func _update_beam(glow: Glow) -> void:
	var wants_beam := beam and glow == Glow.WHITE and not Engine.is_editor_hint()
	if not wants_beam:
		if _beam_light != null:
			_beam_light.visible = false
		return
	if _beam_light == null:
		_beam_light = SpotLight3D.new()
		_beam_light.name = "Beam"
		_beam_light.light_color = HEAD_COLOR
		_beam_light.light_energy = BEAM_ENERGY
		_beam_light.spot_range = BEAM_RANGE
		_beam_light.spot_angle = BEAM_ANGLE
		_beam_light.spot_attenuation = 1.2
		_beam_light.shadow_enabled = false
		_beam_light.distance_fade_enabled = true
		_beam_light.distance_fade_begin = BEAM_FADE_BEGIN
		_beam_light.distance_fade_length = BEAM_FADE_LENGTH
		add_child(_beam_light, false, Node.INTERNAL_MODE_FRONT)
	## A spotlight shines along its −Z: as is for FRONT, turned round for REAR.
	_beam_light.basis = Basis.IDENTITY if end == EnumVehicleEnd.FRONT else Basis(Vector3.UP, PI)
	_beam_light.visible = true


## The direction arrow, only in the editor: a lamp node is never rotated, so without it nothing shows
## which way a lamp shines. A cone as long as the glass is wide, its tip pointing out of the lamp's end,
## in the glass colour. Internal, so it is never saved into the model.
func _update_arrow(glow: Glow) -> void:
	if _arrow == null:
		_arrow = MeshInstance3D.new()
		_arrow.name = "DirectionArrow"
		_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arrow.mesh = CylinderMesh.new()
		add_child(_arrow, false, Node.INTERNAL_MODE_FRONT)
	var cone := _arrow.mesh as CylinderMesh
	cone.top_radius = 0.0
	cone.bottom_radius = diameter * 0.25
	cone.height = diameter
	cone.radial_segments = 12
	cone.rings = 1
	## The cylinder's tip (its top) points along +Y; tip it onto −Z for FRONT, +Z for REAR, and start it
	## just in front of the glass.
	var outward := -1.0 if end == EnumVehicleEnd.FRONT else 1.0
	_arrow.basis = Basis(Vector3.RIGHT, PI * 0.5 * outward)
	_arrow.position = Vector3(0.0, 0.0, outward * (GLASS_OFFSET + diameter * 0.5 + 0.02))
	_arrow.material_override = _material_for(glow)


static func _material_for(glow: Glow) -> StandardMaterial3D:
	if not _materials.has(glow):
		var material := StandardMaterial3D.new()
		var color := HEAD_COLOR if glow == Glow.WHITE else TAIL_COLOR
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = GLASS_ENERGY
		_materials[glow] = material
	return _materials[glow]
