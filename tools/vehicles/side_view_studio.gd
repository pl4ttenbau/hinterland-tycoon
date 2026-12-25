## Photographs rail vehicles exactly from the side, with a transparent background, and saves each picture as
## sideview.png in the vehicle's folder, next to its preview.png. Put end to end, the pictures make a whole train.
##
## Run it with tools/vehicles/side_views.sh, or open this scene in the editor and press F6. Without arguments it
## photographs the vehicles that have no sideview.png yet. It needs a window: Godot draws nothing with --headless.
##
## All pictures have the same scale (PIXELS_PER_METRE) and height, with the wheels on the lower edge, and are as wide as
## the vehicle is long. The camera is orthogonal, so there is no perspective. The front (the model's −Z end,
## EnumVehicleEnd) points left.
##
## To change the light, edit the Sun and the WorldEnvironment in this scene.
extends Control

const CATALOG_PATH: String = "res://game/jsondata/rail_vehicle_types.json"
const PICTURE_PATH_FORMAT: String = "res://assets/meshes/vehicles/rail/%s/sideview.png"

const PIXELS_PER_METRE: float = 48.0
## What the picture shows from the wheels upwards, in metres. Higher than every vehicle.
const HEIGHT_METRES: float = 5.0
## How far the camera stands from the vehicle's middle, in metres. Changes nothing in the picture, as there is no perspective.
const CAMERA_DISTANCE: float = 20.0
## Frames to wait before the photo: textures and shaders of a new model are not ready in the first one.
const FRAMES_PER_PHOTO: int = 10

@onready var _viewport: SubViewport = %Viewport
@onready var _subject: Node3D = %Subject
@onready var _camera: Camera3D = %Camera


func _ready() -> void:
	(%Photo as TextureRect).texture = _viewport.get_texture()
	get_tree().quit(await _photograph_all(OS.get_cmdline_user_args()))


## Returns the exit code: 0 if every photo worked.
func _photograph_all(arguments: PackedStringArray) -> int:
	var models: Dictionary[String, String] = _models_by_key()
	var keys: Array[String] = []
	var failed: int = 0
	for argument: String in arguments:
		if argument.begins_with("--"):
			continue
		if models.has(argument):
			keys.append(argument)
		else:
			printerr("Unknown rail vehicle: %s" % argument)
			failed += 1
	if keys.is_empty() and failed == 0:
		for key: String in models:
			if arguments.has("--all") or not FileAccess.file_exists(PICTURE_PATH_FORMAT % key):
				keys.append(key)

	for index: int in range(keys.size()):
		(%Caption as Label).text = "%d of %d: %s" % [index + 1, keys.size(), keys[index]]
		var error: String = await _photograph(keys[index], models[keys[index]])
		if error.is_empty():
			print("OK     %s" % keys[index])
		else:
			printerr("FAILED %s: %s" % [keys[index], error])
			failed += 1
	print("%d side views, %d failed" % [keys.size(), failed] if keys.size() + failed > 0
		else "Every vehicle has a side view already. Use --all to take them again.")
	return 0 if failed == 0 else 1


## Vehicle key → its model scene, as in the catalogue.
func _models_by_key() -> Dictionary[String, String]:
	var models: Dictionary[String, String] = {}
	for entry: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH)):
		models[entry.key] = entry.model_scene_path
	return models


## Photograph one vehicle. Returns what went wrong, or "".
func _photograph(key: String, model_path: String) -> String:
	var scene := load(model_path) as PackedScene
	if scene == null:
		return "cannot load %s" % model_path
	var vehicle: Node = scene.instantiate()
	_keep_only_looks(vehicle)
	_subject.add_child(vehicle)
	var bounds: AABB = _bounds_of(vehicle)
	if not bounds.has_volume():
		vehicle.free()
		return "nothing to see in %s" % model_path
	if bounds.size.y > HEIGHT_METRES:
		push_warning("%s is %.1f m high, its top is cut off. Raise HEIGHT_METRES." % [key, bounds.size.y])

	_aim_at(bounds)
	for frame: int in range(FRAMES_PER_PHOTO):
		await RenderingServer.frame_post_draw
	var picture: Image = _viewport.get_texture().get_image()
	vehicle.free()
	if picture == null or picture.is_empty():
		return "no picture; it needs a window, not --headless"
	picture.convert(Image.FORMAT_RGBA8)
	if picture.is_invisible():
		return "the picture is empty"
	# Transparent pixels are black. Give them the colour of their neighbours, or the edges get dark when the
	# picture is shown smaller.
	picture.fix_alpha_edges()
	var error: Error = picture.save_png(ProjectSettings.globalize_path(PICTURE_PATH_FORMAT % key))
	return "" if error == OK else "cannot save: %s" % error_string(error)


## Take off everything that is not the vehicle's body. Done before it enters the tree, so no gameplay script ever
## starts: they expect a train, a map and a player. Of models with several levels of detail only the finest stays.
func _keep_only_looks(vehicle: Node) -> void:
	var nodes: Array[Node] = [vehicle]
	nodes.append_array(vehicle.find_children("*", "", true, false))
	for node: Node in nodes:
		node.set_script(null)
		if node is Light3D or node is GPUParticles3D or node is CPUParticles3D:
			(node as Node3D).visible = false
		elif node is Camera3D:
			(node as Camera3D).current = false
		elif node is GeometryInstance3D:
			var shape := node as GeometryInstance3D
			if shape.visibility_range_begin > 0.0:
				shape.visible = false
			shape.visibility_range_end = 0.0


## The box around everything visible, in metres.
func _bounds_of(vehicle: Node) -> AABB:
	var bounds := AABB()
	var nodes: Array[Node] = [vehicle]
	nodes.append_array(vehicle.find_children("*", "GeometryInstance3D", true, false))
	for node: Node in nodes:
		var shape := node as GeometryInstance3D
		if shape == null or not shape.is_visible_in_tree():
			continue
		var box: AABB = shape.global_transform * shape.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	return bounds


## Fit the picture to the vehicle's length and stand beside it, on its −X side: from there −Z, the front, is on the left.
func _aim_at(bounds: AABB) -> void:
	_viewport.size = Vector2i(ceili(bounds.size.z * PIXELS_PER_METRE), roundi(HEIGHT_METRES * PIXELS_PER_METRE))
	_camera.size = HEIGHT_METRES
	var middle: Vector3 = bounds.get_center()
	middle.y = bounds.position.y + HEIGHT_METRES * 0.5
	_camera.look_at_from_position(middle + Vector3.LEFT * CAMERA_DISTANCE, middle)
