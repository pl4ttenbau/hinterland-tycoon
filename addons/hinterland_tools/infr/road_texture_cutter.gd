## Cuts the roadway (and shoulder) textures for generated roads out of the old road atlases.
##
##   tools/roads/textures.sh                      plan: print what would be cut, write nothing
##   tools/roads/textures.sh --write              cut all entries of game/jsondata/road_textures.json
##   tools/roads/textures.sh --write mud_road     cut only these entries
##
## Why: generated roads lay one texture across the drivable width and repeat it along the road in
## metres. The old atlases hold the roadway next to grass edges, gravel and other pieces, so they can't
## repeat. Each entry in game/jsondata/road_textures.json names the UV rectangle of the roadway in its atlas, measured
## from the old tile mesh: exactly one tile length along the road, so the cut repeats seamlessly there.
## The tiles are gone; their atlases live on in assets/textures/roads/_source/ with the other sources.
##
## For every map it writes res://assets/textures/roads/<entry>/<entry>_<map>.png (d albedo, n normal,
## r roughness, ao ambient occlusion), scaled to _size [width, height] (roadways
## 1024 across x 2048 along), or to the entry's own "size" (the shoulder bands: 256 x 1024). The
## entry's "metres" keeps the real size on the road, so a non-square cut squeezed into the square is
## stretched back when laid on the road. Entries with "rotate" have the road running sideways in the
## atlas; the cut is turned upright, and the normal map's x/y are turned with it, so lighting stays
## right. Entries without "uv" use the whole image: seamless sources kept in _source/ (a .gdignore
## folder, so Godot doesn't import the large originals).
##
## A map's file may end in a channel choice, for packed sources such as the Terrain3D textures in
## assets/textures/terrain_new/packed (albedo + height in one file, normal + roughness in another):
## "grass_dh.png:rgb" keeps only the colour (drops the height in alpha), "grass_nr.png:a" turns the
## alpha into a grey map (the roughness). Without a suffix the file is used as it is.
##
## Self-contained on purpose (only Image and JSON), so it runs as a plain --script without autoloads.
extends SceneTree

const CONFIG_PATH := "res://game/jsondata/road_textures.json"
const OUTPUT_DIR := "res://assets/textures/roads"
const DEFAULT_SIZE := Vector2i(1024, 2048)
const WHOLE_IMAGE: Array = [0.0, 1.0, 0.0, 1.0]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var write: bool = args.has("--write")
	var only: Array[String] = []
	for arg: String in args:
		if arg.begins_with("--"):
			if arg != "--write":
				printerr("Unknown argument: %s\nUsage: tools/roads/textures.sh [--write] [entry ...]" % arg)
				quit(2)
				return
		else:
			only.append(arg)
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if not config is Dictionary:
		printerr("Cannot read %s." % CONFIG_PATH)
		quit(1)
		return
	for name: String in only:
		if not (config as Dictionary).has(name):
			printerr("No entry %s in %s." % [name, CONFIG_PATH])
			quit(2)
			return
	var size: Vector2i = _size_of(config.get("_size"), DEFAULT_SIZE)
	var failed: int = 0
	for name: String in config:
		if name.begins_with("_") or (not only.is_empty() and not only.has(name)):
			continue
		var entry: Dictionary = config[name]
		# An entry may ask for its own [width, height], e.g. the narrow shoulder bands.
		failed += _cut_entry(name, entry, _size_of(entry.get("size"), size), write)
	print("Done%s." % ("" if write else " (plan only; add --write to cut)"))
	quit(1 if failed > 0 else 0)


## Cuts every map of one entry; returns the number of maps that failed.
func _cut_entry(name: String, entry: Dictionary, size: Vector2i, write: bool) -> int:
	var uv: Array = entry.get("uv", WHOLE_IMAGE)
	var rotate: bool = entry.get("rotate", false)
	var out_dir: String = OUTPUT_DIR.path_join(name)
	if write:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var failed: int = 0
	for map: String in entry.maps:
		var file: String = entry.maps[map]
		var channels: String = ""
		if file.contains(":"):
			channels = file.get_slice(":", 1)
			file = file.get_slice(":", 0)
		var source: String = str(entry.atlas).path_join(file)
		var atlas: Image = Image.load_from_file(ProjectSettings.globalize_path(source))
		if atlas == null or atlas.is_empty():
			printerr("  %s: cannot load %s" % [name, source])
			failed += 1
			continue
		if not channels.is_empty():
			atlas = pick_channels(atlas, channels)
			if atlas == null:
				printerr("  %s: unknown channel choice :%s for %s (use :rgb or :a)" % [name, channels, source])
				failed += 1
				continue
		var rect: Rect2i = pixel_rect(uv, atlas.get_size())
		var cut: Image = cut_map(atlas, rect, rotate, map == "n")
		var cut_size: Vector2i = cut.get_size()
		cut.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
		var target: String = out_dir.path_join("%s_%s.png" % [name, map])
		print("%s %-2s %s %s, %dx%d px -> %s (%dx%d px for %.2f x %.2f m)" % [name, map, source.get_file(), rect,
			cut_size.x, cut_size.y, target.get_file(), size.x, size.y, entry.metres[0], entry.metres[1]])
		if write:
			var error: Error = cut.save_png(ProjectSettings.globalize_path(target))
			if error != OK:
				printerr("  save failed: %s" % error_string(error))
				failed += 1
			else:
				write_import_settings(target, map == "n")
	return failed


## Give a new output `path` the import settings road textures need, unless it already has a .import
## (whose settings, uid and imported data are then kept as they are). Without this Godot imports a
## new PNG with its 2D defaults: lossless, no mipmaps, so roads shimmer in the distance and use far
## more video memory. Here: VRAM compressed, with mipmaps, and a `normal_map` read as a normal map.
## Godot fills in the rest (uid, imported paths) on its next import.
static func write_import_settings(path: String, normal_map: bool) -> void:
	var settings: String = ProjectSettings.globalize_path(path + ".import")
	if FileAccess.file_exists(settings):
		return
	var file := FileAccess.open(settings, FileAccess.WRITE)
	if file == null:
		printerr("  cannot write %s" % settings)
		return
	file.store_string("\n".join([
		"[remap]", "", "importer=\"texture\"", "type=\"CompressedTexture2D\"", "",
		"[params]", "",
		"compress/mode=2",
		"compress/normal_map=%d" % (1 if normal_map else 0),
		"mipmaps/generate=true",
		"detect_3d/compress_to=0", "",
	]))
	print("  import settings: %s" % settings.get_file())


## `image` reduced to the `channels` named after the map's file: "rgb" drops the alpha (RGB8), "a"
## makes the alpha a grey map (L8). null for any other choice.
static func pick_channels(image: Image, channels: String) -> Image:
	var picked: Image = image.duplicate()
	if picked.is_compressed():
		picked.decompress()
	if picked.has_mipmaps():
		picked.clear_mipmaps()
	match channels:
		"rgb":
			picked.convert(Image.FORMAT_RGB8)
		"a":
			picked.convert(Image.FORMAT_RGBA8)
			var grey := Image.create_empty(picked.get_width(), picked.get_height(), false, Image.FORMAT_L8)
			for y: int in picked.get_height():
				for x: int in picked.get_width():
					var value: float = picked.get_pixel(x, y).a
					grey.set_pixel(x, y, Color(value, value, value))
			picked = grey
		_:
			return null
	return picked


## [width, height] from the config as pixels, or `fallback` when missing or malformed.
static func _size_of(value: Variant, fallback: Vector2i) -> Vector2i:
	if value is Array and (value as Array).size() == 2:
		return Vector2i(int(value[0]), int(value[1]))
	return fallback


## Pixel rectangle of [u_min, u_max, v_min, v_max] (OBJ convention, v up) in an image of `size`.
static func pixel_rect(uv: Array, size: Vector2i) -> Rect2i:
	var left: int = roundi(float(uv[0]) * size.x)
	var right: int = roundi(float(uv[1]) * size.x)
	# v points up in the OBJ, image rows go down.
	var top: int = roundi((1.0 - float(uv[3])) * size.y)
	var bottom: int = roundi((1.0 - float(uv[2])) * size.y)
	return Rect2i(left, top, right - left, bottom - top)


## The cut without mipmaps, in the source's channels; turned upright when `rotate`. A turned normal map gets its
## x/y turned too: what pointed right in the atlas points down now, what pointed up points right.
static func cut_map(atlas: Image, rect: Rect2i, rotate: bool, is_normal: bool) -> Image:
	var image: Image = atlas.duplicate()
	if image.is_compressed():
		image.decompress()
	if image.has_mipmaps():
		image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	var cut: Image = image.get_region(rect)
	if rotate:
		cut.rotate_90(CLOCKWISE)
		if is_normal:
			for y: int in cut.get_height():
				for x: int in cut.get_width():
					var c: Color = cut.get_pixel(x, y)
					cut.set_pixel(x, y, Color(c.g, 1.0 - c.r, c.b, c.a))
	# Back to the source's channels: grey maps (roughness, AO, displacement) stay one channel, and
	# maps without alpha don't grow one. Only plain 8-bit formats; anything else stays RGBA8.
	if atlas.get_format() in [Image.FORMAT_L8, Image.FORMAT_RGB8]:
		cut.convert(atlas.get_format())
	return cut
