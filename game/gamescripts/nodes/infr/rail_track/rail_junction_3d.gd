@icon("res://assets/icons/nodes_3d/icon_fork.svg")
## The view of a switch: a switch-signal post and an arrow showing where the switch is set. The glass of the post's
## lantern glows (tex_switch_signal_1_e.svg), so switches are found at night; it lights nothing around it, as a map
## has far too many switches for real lights. Clicking
## it flips the switch (on_click()). Used for rail switches and for tram switches alike: it
## only reads the junction and its arms, never a track store, so it works for any domain.
class_name RailJunction3D extends GameEntity3D

const SCENE_PATH = "res://scenes/subscenes/infr/fork_3d/rail_fork_3d.tscn"

signal fork_obj_set(set_fork_obj: RailJunctionData)

@export var fork_obj: RailJunctionData:
	get(): return self.entity as RailJunctionData
	set(value): 
		self.entity = value
		fork_obj_set.emit(value)

@export var fork_mesh: MeshInstance3D
@export var fork_arrow_mesh: MeshInstance3D

## How far down the set branch the arrow aims. Far enough that the branches have visibly split
## (tram curves start nearly parallel), close enough to stay on the branch's first curve.
const ARROW_AIM_DISTANCE: float = 12.0

#region Initializations
func _init() -> void:
	self.fork_obj_set.connect(Callable(self, "_on_fork_obj_set"))

## A view of `junction`, linked both ways (junction.fork3d). Add it to the tree, then call
## adjust_rotation() (deferred is fine) once the junction's tracks exist.
static func of(junction: RailJunctionData) -> RailJunction3D:
	var view: RailJunction3D = preload(SCENE_PATH).instantiate()
	view.fork_obj = junction
	junction.fork3d = view
	return view
#endregion

func adjust_rotation() -> void:
	if not is_inside_tree() or fork_obj.connected_tracks.is_empty():
		return
	var next_static_node_pos: Vector3 = self._get_pos_of_next_static_track_node()
	self.look_at(next_static_node_pos)
	self.rotate_y(GameConstants.NINETY_DEG_IN_RAD)
	# reset arrow rotation back to initial
	self.adjust_fork_arrow_rotation()

func adjust_fork_arrow_rotation():
	if self.fork_obj.setting.current == null:
		return
	var target: Vector3 = self.fork_obj.setting.get_connected_node_at_distance(ARROW_AIM_DISTANCE).position
	$ForkArrow.look_at(target)

## The position of the static track's node next to the junction, so the post lines up with that
## track. Read through the junction's own arm, not a track store: track numbers are only unique
## within a domain, and the arm already holds the track.
func _get_pos_of_next_static_track_node() -> Vector3:
	var arm: RailJunctionArm = self.fork_obj.get_node_fork(self.fork_obj.get_static_track_num())
	var static_track: RailTrackData = arm.track
	var next_static_node_i: int = 1 if arm.railNode.is_first() else static_track.nodes.size() - 2
	return static_track.get_rail_node(next_static_node_i).position

#region Callbacks
func _on_fork_obj_set(set_fork_obj: RailJunctionData):
	# rename
	self.name = "Fork3D_%d_%d" % [set_fork_obj.num, set_fork_obj.connected_tracks[0]]
	# set pos
	self.position = set_fork_obj.pos
	# connect so signals
	set_fork_obj.switched.connect(Callable(self, "_on_fork_switched"))
	set_fork_obj.setting_initialized.connect(Callable(self, "_on_setting_initialized"))

func _on_setting_initialized(_fork_setting: RailJunctionSetting):
	self.refresh_switch_view()

## Show the post and arrow only where the switch can actually be set, pointing the arrow at the set
## branch. Junctions whose setting was initialised before this view existed (tram switches are
## built with their network) call this once after spawning.
func refresh_switch_view() -> void:
	var can_switch: bool = self.fork_obj.setting.settable_tracks.size() > 1
	self.fork_mesh.visible = can_switch
	self.fork_arrow_mesh.visible = can_switch
	if can_switch:
		self.adjust_fork_arrow_rotation()

func _on_fork_switched(new_setting: CurrentJunctionSetting):
	if new_setting != null:
		self.adjust_fork_arrow_rotation()
#endregion

## Clicked in the world (ClickableCollider): flip the switch.
func on_click() -> bool:
	if fork_obj == null:
		return false
	fork_obj.switch()
	return true
