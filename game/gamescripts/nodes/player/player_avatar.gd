@icon("res://assets/icons/nodes_3d/icon_player_avatar.svg")
class_name PlayerAvatar extends InventoryEntity3D

var company := CompanyData.new()

@export var walking_body: BasicFpsPlayer
@export var walking_camera: Camera3D
@export var control: PlayerControl
## The torch on the walking camera (F while walking); hidden while walking is suspended.
@export var flashlight: PlayerFlashlight

var _station_overlaps: Dictionary[RailStation3D, int] = {}
var _walking_suspensions: Array[Node] = []
var _walking_process_mode: Node.ProcessMode


## The player is a game entity too (EnumEntityType.PLAYER), like the vehicles and stops it trades
## goods with, so its inventory says what it belongs to the same way theirs do.
func _init() -> void:
	super()
	if entity == null:
		entity = GameEntityData.new(EnumEntityType.PLAYER)


## The player's bag in inventory lists.
func inventory_label() -> String:
	return "Player"


func _enter_tree() -> void:
	GlobalState.player = self
	GlobalState.active_cam = walking_camera
	SignalBus.player_entered_station.connect(_on_station_entered)
	SignalBus.player_exited_station.connect(_on_station_exited)


func _ready() -> void:
	super._ready()
	## The game's walking pace, not the FPS addon's default (see GameConstants.PLAYER_WALK_SPEED).
	## The addon re-reads SPEED every physics frame on the ground, so setting it once is enough.
	if is_instance_valid(walking_body):
		walking_body.SPEED = GameConstants.PLAYER_WALK_SPEED
		## Collision is applied here rather than in player.tscn so it comes from CollisionLayers.
		## PlayerControl later saves and restores exactly these values around driving.
		walking_body.collision_layer = CollisionLayers.PLAYER
		walking_body.collision_mask = CollisionLayers.PLAYER_MASK


func _exit_tree() -> void:
	SignalBus.player_entered_station.disconnect(_on_station_entered)
	SignalBus.player_exited_station.disconnect(_on_station_exited)
	_station_overlaps.clear()
	if GlobalState.player == self:
		GlobalState.player = null
		GlobalState.active_cam = null


func place_at(world_position: Vector3) -> void:
	walking_body.global_position = world_position
	walking_body.velocity = Vector3.ZERO


## Where the walking body is. It stays behind while the player drives: see current_position().
func walking_position() -> Vector3:
	return walking_body.global_position


## Where the player is now: on foot, or in the vehicle they are driving or riding in.
func current_position() -> Vector3:
	return control.interaction_anchor().global_position


func suspend_walking(owner: Node) -> void:
	if _walking_suspensions.has(owner):
		return
	if _walking_suspensions.is_empty():
		_walking_process_mode = walking_body.process_mode
	_walking_suspensions.append(owner)
	walking_body.process_mode = Node.PROCESS_MODE_DISABLED
	if is_instance_valid(flashlight):
		flashlight.suspended = true


func resume_walking(owner: Node) -> void:
	if not _walking_suspensions.has(owner):
		return
	_walking_suspensions.erase(owner)
	if _walking_suspensions.is_empty():
		walking_body.process_mode = _walking_process_mode
		if is_instance_valid(flashlight):
			flashlight.suspended = false


func current_station() -> RailStation3D:
	var closest: RailStation3D
	var closest_distance: float = INF
	for station: RailStation3D in _station_overlaps:
		if is_instance_valid(station) and station.is_inside_tree():
			var distance := station.global_position.distance_squared_to(walking_position())
			if distance < closest_distance:
				closest = station
				closest_distance = distance
	return closest


func _on_station_entered(station: RailStation3D) -> void:
	if is_instance_valid(station):
		_station_overlaps[station] = _station_overlaps.get(station, 0) + 1


func _on_station_exited(station: RailStation3D) -> void:
	var remaining: int = _station_overlaps.get(station, 0) - 1
	if remaining > 0:
		_station_overlaps[station] = remaining
	else:
		_station_overlaps.erase(station)
