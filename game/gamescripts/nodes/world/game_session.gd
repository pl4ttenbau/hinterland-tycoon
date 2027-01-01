@icon("res://assets/icons/nodes_3d/icon_game_session.svg")
class_name GameSession extends Node3D

signal scene_root_ready()

@onready var player: PlayerAvatar = get_node_or_null("PlayerAvatar")
@onready var world_interaction: WorldInteraction = get_node_or_null("Input/WorldInteraction")
@onready var world_services: WorldServicesCoordinator = $WorldServices


func _exit_tree() -> void:
	UiState.set_cinematic_mode(false)


func _ready() -> void:
	# Pausing stops only the simulation (WorldPause): everything else keeps running by default.
	WorldPause.keep_running_by_default(get_tree())
	var menu := get_node_or_null("GameWindow/OuterRadialMenu") as RadialActionMenu
	var actions := get_node_or_null("Input/ActionHandler") as ActionHandler
	if menu != null and actions != null:
		menu.action_requested.connect(actions._on_action_triggered)
	if player != null:
		player.control.camera_changed.connect(_on_player_camera_changed)
		SignalBus.map_spawned.connect(_on_map_spawned)
	world_services.map_loading_failed.connect(_on_map_loading_failed)
	if GameTypes.is_initialized:
		self._on_types_initialized()
		return
	SignalBus.all_types_initialized.connect(self._on_types_initialized, CONNECT_ONE_SHOT)
	if GameTypes.is_initializing:
		return
	var error: Error = GameTypes.ensure_initialized()
	if error != OK:
		SignalBus.all_types_initialized.disconnect(self._on_types_initialized)
		push_error("Game session cannot start: type initialization failed (%s)" % error_string(error))

## A map that can't start leaves the player in the empty placeholder world, floating or falling, which
## looks like a terrain bug. So say what is wrong, on screen and not only in the log.
func _on_map_loading_failed(map_data: MapData, reason: String) -> void:
	# push_error() alone lands in the editor's Errors tab; this line is in the normal output.
	Loggie.error("Map \"%s\" can't start: %s" % [map_data.key, reason])
	# The start menu is closing right now and captures the mouse at the end of this frame. Opened
	# before that, the dialog would have no mouse pointer.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var quit := func() -> String:
		get_tree().quit()
		return ""
	get_tree().root.add_child(MessageConfirmDialog.create("%s can't start" % map_data.name, reason, "Quit game", quit))


func _on_map_spawned(world: WorldMapScene) -> void:
	if world != world_services.map_spawner.terrain_container:
		return
	var map := GlobalState.loaded_map
	if map != null and map.start_pos_xz != Vector2.ZERO and is_instance_valid(world.terrain):
		var start := Vector3(map.start_pos_xz.x, 0, map.start_pos_xz.y)
		var position := world.get_pos_at_height(start)
		if position.is_finite():
			player.place_at(position + Vector3.UP)
	_on_player_camera_changed(player.control.active_camera())


func _on_player_camera_changed(camera: Camera3D) -> void:
	if not is_instance_valid(world_services) or not is_instance_valid(world_services.map_spawner):
		return
	var world := world_services.map_spawner.terrain_container
	if is_instance_valid(world) and is_instance_valid(world.terrain):
		world.terrain.set_camera(camera)


func _on_types_initialized() -> void:
	if self.world_services == null:
		push_error("Game session requires a WorldServices coordinator")
		return
	if self.world_services.is_initialized:
		self._on_services_initialized()
		return
	self.world_services.services_initialized.connect(self._on_services_initialized, CONNECT_ONE_SHOT)
	var error: Error = self.world_services.initialize()
	if error != OK:
		self.world_services.services_initialized.disconnect(self._on_services_initialized)
		push_error("Game session cannot start: service initialization failed (%s)" % error_string(error))

func _on_services_initialized() -> void:
	if world_interaction != null:
		world_interaction.terrain_clicked.connect(_on_terrain_clicked)
	self.scene_root_ready.emit()
	SignalBus.scene_root_ready.emit()


## A click on the ground belongs to what the player is building; without a plan it means nothing.
func _on_terrain_clicked(position: Vector3) -> void:
	if UiState.build_plan != null:
		UiState.build_plan.on_terrain_clicked(position)
