## Links the real normal maps in every map's Terrain3D texture list.
##
##   tools/terrain/normals.sh            report only
##   tools/terrain/normals.sh --write    link them, keeping .bak- copies
##
## Why: for a texture without a normal map, Terrain3D generates a flat 1024 px image and saves it inside
## the texture list, with new IDs on every save. So the lists changed in git each time, and the ground
## had no relief. See "Normal maps of the ground textures" in doc/terrain3d.md.
##
## The normal map is found by name, beside the colour texture: gravel_dh_1024.png -> gravel_nr_1024.png.
## Textures that already link a file are left alone, and so are strength, roughness, scale and meshes.
## The default map keeps its list as text inside its scene, so it is not handled here.
##
## Close the editor first: it would keep the old lists in memory and write them back.
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var write: bool = OS.get_cmdline_user_args().has("--write")
	var lists: int = 0
	var failures: int = 0
	for map_key: String in DirAccess.get_directories_at("res://world"):
		var path: String = "res://world/%s/mapscenes/terrain/terrain_assets_%s.tres" % [map_key, map_key]
		if not FileAccess.file_exists(path):
			continue
		lists += 1
		if not _link(map_key, path, write):
			failures += 1
	print("%d texture lists checked, %d problems%s." % [lists, failures, "" if write else " (report only; add --write to link)"])
	quit(0 if lists > 0 and failures == 0 else 1)


## Links the missing normal maps of one list. Saves only if every texture could be solved: Terrain3D shows
## no textures at all when sizes or formats are mixed, so half a list would be worse than none.
func _link(map_key: String, path: String, write: bool) -> bool:
	var assets := load(path) as Terrain3DAssets
	if assets == null:
		printerr("%s: not a Terrain3D texture list." % path)
		return false
	var linked: PackedStringArray = []
	var expected: String = ""
	for index: int in range(assets.get_texture_count()):
		var asset: Terrain3DTextureAsset = assets.get_texture_asset(index)
		if asset == null:
			continue
		var normal: Texture2D = asset.normal_texture
		# A texture saved inside the list has no path of its own, or one like "list.tres::ImageTexture_x".
		if normal == null or normal.resource_path.is_empty() or normal.is_built_in():
			var normal_path: String = _normal_path(asset.albedo_texture)
			if normal_path.is_empty() or not ResourceLoader.exists(normal_path):
				printerr("%s: no normal map for \"%s\" (%s)." % [map_key, asset.name, normal_path])
				return false
			normal = load(normal_path) as Texture2D
			if normal == null:
				printerr("%s: %s could not be loaded." % [map_key, normal_path])
				return false
			asset.normal_texture = normal
			linked.append("%s -> %s" % [asset.name, normal_path.get_file()])
		var layout: String = _layout(normal)
		if expected.is_empty():
			expected = layout
		if layout.is_empty() or layout != expected:
			printerr("%s: \"%s\" has the layout %s, the others %s." % [map_key, asset.name, layout, expected])
			return false
	print("%s: %d of %d normal maps to link (%s)" % [map_key, linked.size(), assets.get_texture_count(), expected])
	for line: String in linked:
		print("  ", line)
	if linked.is_empty() or not write:
		return true
	var absolute: String = ProjectSettings.globalize_path(path)
	var backup: String = "%s.bak-%s" % [absolute, Time.get_datetime_string_from_system().replace(":", "-")]
	if DirAccess.copy_absolute(absolute, backup) != OK:
		printerr("%s: backup failed, list left unchanged." % map_key)
		return false
	# Outside the editor, saving drops the file's UID. The map scenes link the list by it, so put it back.
	var uid: int = ResourceLoader.get_resource_uid(path)
	var error: Error = ResourceSaver.save(assets, path)
	if error == OK and uid != ResourceUID.INVALID_ID:
		error = ResourceSaver.set_uid(path, uid)
	print("  %s" % ("saved" if error == OK else "SAVE FAILED: " + error_string(error)))
	return error == OK


## The normal map that belongs to a colour texture, by name; empty if the name does not follow the pattern.
static func _normal_path(albedo: Texture2D) -> String:
	if albedo == null or not albedo.resource_path.get_file().contains("_dh"):
		return ""
	var file: String = albedo.resource_path.get_file().replace("_dh", "_nr")
	return albedo.resource_path.get_base_dir().path_join(file)


## Size, format and mipmaps: what Terrain3D needs to be identical in all normal maps. Empty if unreadable.
static func _layout(texture: Texture2D) -> String:
	var image: Image = texture.get_image()
	if image == null:
		return ""
	return "%dx%d, format %d, mipmaps %s" % [image.get_width(), image.get_height(), image.get_format(), image.has_mipmaps()]
