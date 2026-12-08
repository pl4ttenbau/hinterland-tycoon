## One arm of a junction: a track endpoint that belongs to the physical switch `junction`.
## The switch setting lives only on the junction (RailJunctionData); arms hold no setting state.
@icon("res://assets/icons/icon_fork_white.png")
class_name RailJunctionArm extends GameEntityData

static var _last_fork_num = -1

## Other tracks meeting at this junction, as loaded from the map and kept up to date on erasure.
@export var connective_tracks: Array[int] = []

## The switch's root: the always-connected single track on one side. Set by ForkMapper from
## connective_tracks (two or more listed = root). In a junction of only two tracks it does not matter:
## those are always connected.
@export var static_track: bool = false

# later-set properties
@export var railNode: RailNodeData

## The physical junction this leg belongs to; set when the fork loader connects the leg.
## Not exported: the junction already lists its legs, and saving both directions would form a cycle.
var junction: RailJunctionData

@export var position: Vector3:
	get(): return railNode.position

@export_storage var track: RailTrackData:
	get(): return self.railNode.parent_line
	set(value): pass

#region Initialization
func _init():
	super(EnumEntityType.FORK)
	self.num = RailJunctionArm._next_fork_num()

static func _next_fork_num() -> int:
	RailJunctionArm._last_fork_num += 1
	return RailJunctionArm._last_fork_num
#endregion
