extends RefCounted
## Every ground texture of every map links a real normal map file, and all of a map's fit together.
##
## Why: for a texture without one, Terrain3D generates a flat image and saves it inside the texture list,
## with new IDs on every save. The ground then has no relief and the file changes in git each time. Sizes,
## formats and mipmaps must match, or Terrain3D shows no ground textures at all (doc/terrain3d.md).
## If this fails after adding a texture: put <name>_nr beside its <name>_dh and run
## tools/terrain/normals.sh --write with the editor closed.

const DEFAULT_SCENE := "res://world/default/mapscenes/terrain_default.tscn"

var passed: int = 0
var failed: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(_context: SceneTree) -> int:
	for test: Callable in [_test_map_lists, _test_default_map]:
		if test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Terrain texture tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1

func _test_map_lists() -> bool:
	var found: int = 0
	for map_key: String in DirAccess.get_directories_at("res://world"):
		var path: String = "res://world/%s/mapscenes/terrain/terrain_assets_%s.tres" % [map_key, map_key]
		if not FileAccess.file_exists(path):
			continue
		found += 1
		_check_list(map_key, load(path) as Terrain3DAssets)
	check(found >= 6, "The maps' texture lists are found: %d" % found)
	return true

func _test_default_map() -> bool:
	var state: SceneState = (load(DEFAULT_SCENE) as PackedScene).get_state()
	for node: int in range(state.get_node_count()):
		if state.get_node_type(node) != &"Terrain3D":
			continue
		for property: int in range(state.get_node_property_count(node)):
			if state.get_node_property_name(node, property) == &"assets":
				_check_list("default", state.get_node_property_value(node, property) as Terrain3DAssets)
				return true
	check(false, "The default map's terrain has a texture list")
	return true

func _check_list(map_key: String, assets: Terrain3DAssets) -> void:
	check(assets != null and assets.get_texture_count() > 0, "%s has ground textures" % map_key)
	if assets == null:
		return
	var expected: Array = []
	for index: int in range(assets.get_texture_count()):
		var asset: Terrain3DTextureAsset = assets.get_texture_asset(index)
		var normal: Texture2D = asset.normal_texture
		# A texture saved inside the list has no path of its own, or one like "list.tres::ImageTexture_x".
		var is_file: bool = normal != null and not normal.resource_path.is_empty() and not normal.is_built_in()
		check(is_file, "%s: \"%s\" links no normal map file" % [map_key, asset.name])
		if not is_file:
			continue
		var image: Image = normal.get_image()
		check(image != null, "%s: the normal map of \"%s\" is readable" % [map_key, asset.name])
		if image == null:
			continue
		var layout: Array = [image.get_size(), image.get_format(), image.has_mipmaps()]
		if expected.is_empty():
			expected = layout
		check(layout == expected, "%s: \"%s\" has %s, the others %s" % [map_key, asset.name, layout, expected])
