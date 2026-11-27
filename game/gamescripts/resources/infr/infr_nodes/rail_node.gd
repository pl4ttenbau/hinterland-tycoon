@icon("res://assets/icons/icon_infr_node_white.png")
class_name RailNodeData extends AbstractInfrNode

@export var fork: RailJunctionArm

static func of(_index: int, _pos: Vector3, _track: RailTrackData) -> RailNodeData:
	var instance := RailNodeData.new()
	instance.parent_line = _track
	instance.index = _index
	instance.position = _pos
	return instance

## The junction this node is an arm of, or null at an open end (or after the network was released).
func junction() -> RailJunctionData:
	return self.fork.junction if self.fork != null else null
