@icon("res://assets/icons/icon_infr_node_white.png")
## One node of a tram track. For a track over a whole road it mirrors the host road's node at the same
## index, so stops and positions can use the same node + offset anchors as on roads and rails.
class_name TramNode extends AbstractInfrNode

static func of(_index: int, _pos: Vector3, _track: TramTrackData) -> TramNode:
	var instance: TramNode = TramNode.new()
	instance.parent_line = _track
	instance.index = _index
	instance.position = _pos
	return instance
