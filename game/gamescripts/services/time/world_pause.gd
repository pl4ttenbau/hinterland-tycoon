## Pausing the world, not the player (economy plan 1d). While paused, vehicles, trains, industries,
## passengers and the game clock stand still; the player can still walk, fly, look around, open
## dialogs and build.
##
## How: Godot's own pause (SceneTree.paused) stops every node whose process mode lets it pause. By
## default that would be everything, so it is turned round:
##   1. keep_running_by_default() sets the tree's root to PROCESS_MODE_ALWAYS. Every node inherits
##      that unless told otherwise: player, input, UI, dialogs (added to the root), building tools,
##      the map scene and Terrain3D (whose collision follows the camera) all keep running.
##   2. mark_simulation() sets the simulation's nodes to PROCESS_MODE_PAUSABLE: WorldServicesCoordinator
##      lists them in one place. Their children (each vehicle, train, industry) inherit it.
## Godot's pause also switches the physics server off. The world pause spike test showed that the
## player's CharacterBody3D still walks and collides then, raycasts still hit, and paused vehicles
## keep their speed for when the world runs again.
##
## Anything that counts time with _process()/_physics_process() deltas or Timers under a pausable
## node pauses by itself; GameClock and LineSpacing need nothing extra.
class_name WorldPause extends RefCounted


## Make every node keep running while the world is paused unless it is marked as simulation.
## GameSession calls this once.
static func keep_running_by_default(tree: SceneTree) -> void:
	tree.root.process_mode = Node.PROCESS_MODE_ALWAYS


## Mark `nodes` (and so their children) as part of the simulation: they stop while the world is
## paused. Invalid entries are skipped.
static func mark_simulation(nodes: Array[Node]) -> void:
	for node: Node in nodes:
		if is_instance_valid(node):
			node.process_mode = Node.PROCESS_MODE_PAUSABLE


## Whether the world is paused.
static func is_paused(tree: SceneTree) -> bool:
	return tree.paused


## Pause the world (true) or let it run (false), announcing a change with
## SignalBus.world_pause_changed.
static func set_paused(tree: SceneTree, paused: bool) -> void:
	if tree.paused == paused:
		return
	tree.paused = paused
	SignalBus.world_pause_changed.emit(paused)


## Pause a running world, or let a paused one run.
static func toggle(tree: SceneTree) -> void:
	set_paused(tree, not tree.paused)
