class_name ForkMapper extends RefCounted

## A fork lists the tracks meeting at a track end (connectiveTracks). Junctions choose their own initial
## setting; maps no longer store one.
##
## Which arm of a switch is static (its root, the single track on one side) follows from those lists:
## from the root a train can go on into every branch, so its end lists two or more tracks; from a branch
## it can only go on into the root, so a branch lists one. RailForkGenerator writes the lists that way
## from the track geometry on every rail save. A two-track joint lists one track at each end and has no
## root: RailJunctionSetting treats any junction of two tracks as a fixed connection.
## Until 2026-12-08 maps set "static": true by hand; the key is ignored now (Harz had none at all, so
## the game guessed the first track, and Franzburger had it on branches).
static func node_fork_from_dict(node_fork_dict: Dictionary, parent_node: RailNodeData) -> RailJunctionArm:
	var node_fork_data := RailJunctionArm.new()
	node_fork_data.railNode = parent_node
	# connective tracks
	var _connective_tracks = node_fork_dict.get("connectiveTracks") as Array
	for connective_track in _connective_tracks:
		if not node_fork_data.connective_tracks.has(int(connective_track)):
			node_fork_data.connective_tracks.append(int(connective_track))
	node_fork_data.static_track = node_fork_data.connective_tracks.size() >= 2
	return node_fork_data
