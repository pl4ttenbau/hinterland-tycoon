## Finds and removes painted wetness on a map's Terrain3D regions.
##
##   tools/terrain/wetness.sh --map harzmountains                  report only
##   tools/terrain/wetness.sh --map harzmountains --write          reset wet pixels, keeping .bak- copies
##   tools/terrain/wetness.sh --map harzmountains --threshold 0.4  only count clearly wet pixels
##
## Why: Terrain3D's Wetness brush stores a roughness modifier in the alpha channel of each region's
## colour map. 0.5 is neutral; lower is wetter, i.e. smoother and shinier. Wet patches look flooded
## from a distance, and they are hard to find and undo by hand, since the brush paints them softly.
##
## The report lists every region with wet pixels (alpha below --threshold, default 0.48): how many,
## the wettest value and the area they cover in world coordinates, so you can fly there and look.
## --write sets exactly those pixels back to neutral 0.5 and leaves the colour (RGB) and all other
## maps alone. Each changed region file is copied to <file>.bak-<time> first; git keeps history too.
##
## Self-contained on purpose: it only needs the Terrain3D extension, no project autoloads, so it runs
## as a plain --script. Map regions live in res://world/<map>/heightdata/*.res.
extends SceneTree

const NEUTRAL := 0.5
const DEFAULT_THRESHOLD := 0.48


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var map_key: String = _option(args, "--map", "")
	if map_key.is_empty():
		printerr("Usage: tools/terrain/wetness.sh --map <map_key> [--write] [--threshold 0.48]")
		quit(2)
		return
	var threshold: float = float(_option(args, "--threshold", str(DEFAULT_THRESHOLD)))
	var write: bool = args.has("--write")
	var dir_path: String = "res://world/%s/heightdata" % map_key
	var files: PackedStringArray = DirAccess.get_files_at(dir_path)
	if files.is_empty():
		printerr("No region files in %s." % dir_path)
		quit(1)
		return
	var wet_regions: int = 0
	var wet_total: int = 0
	for file: String in files:
		if not file.ends_with(".res"):
			continue
		var path: String = dir_path.path_join(file)
		var region: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if region == null or not region.has_method("get_color_map"):
			printerr("%s: not a Terrain3D region, skipped." % file)
			continue
		var found: Dictionary = _scan(region, threshold, _location_from_file(file))
		if found.count == 0:
			continue
		wet_regions += 1
		wet_total += found.count
		print("%s  wet pixels %d (%.1f %%)  wettest %.2f  world x %.0f..%.0f  z %.0f..%.0f" % [
			file, found.count, 100.0 * found.count / found.pixels, found.wettest,
			found.world_min.x, found.world_max.x, found.world_min.y, found.world_max.y])
		if write:
			_reset(region, path, threshold)
	if wet_regions == 0:
		print("No painted wetness below %.2f in %s." % [threshold, map_key])
	else:
		print("%d wet pixels in %d regions%s." % [wet_total, wet_regions, ", reset to neutral" if write else " (report only; add --write to reset)"])
	quit(0)


## Counts the pixels whose colour-map alpha is below `threshold`, with the wettest value and the world
## area they cover: {count, pixels, wettest, world_min: Vector2, world_max: Vector2}. `location` is
## the region's grid position, from its file name.
func _scan(region: Resource, threshold: float, location: Vector2i) -> Dictionary:
	var image: Image = _base_image(region)
	var data: PackedByteArray = image.get_data()
	var width: int = image.get_width()
	var limit: int = int(threshold * 255.0)
	var count: int = 0
	var wettest: int = 255
	var min_px := Vector2i(width, image.get_height())
	var max_px := Vector2i(-1, -1)
	for index: int in range(3, data.size(), 4):
		var alpha: int = data[index]
		if alpha >= limit:
			continue
		count += 1
		wettest = mini(wettest, alpha)
		var pixel: int = index / 4
		var px := Vector2i(pixel % width, pixel / width)
		min_px = Vector2i(mini(min_px.x, px.x), mini(min_px.y, px.y))
		max_px = Vector2i(maxi(max_px.x, px.x), maxi(max_px.y, px.y))
	# World position of a pixel: (region location * region size + pixel) * vertex spacing. The size is
	# the image's own: the region's region_size may be unset on a file loaded on its own.
	var spacing: float = float(region.get("vertex_spacing")) if region.get("vertex_spacing") != null else 1.0
	var origin := Vector2(location * width)
	return {
		"count": count, "pixels": data.size() / 4, "wettest": wettest / 255.0,
		"world_min": (origin + Vector2(min_px)) * spacing, "world_max": (origin + Vector2(max_px)) * spacing,
	}


## Sets every pixel below `threshold` back to neutral and saves the region, after a backup copy.
func _reset(region: Resource, path: String, threshold: float) -> void:
	var original: Image = region.get_color_map()
	var format: Image.Format = original.get_format()
	var image: Image = _base_image(region)
	var data: PackedByteArray = image.get_data()
	var limit: int = int(threshold * 255.0)
	var neutral: int = int(round(NEUTRAL * 255.0))
	for index: int in range(3, data.size(), 4):
		if data[index] < limit:
			data[index] = neutral
	var fixed := Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, data)
	if format != Image.FORMAT_RGBA8:
		fixed.convert(format)
	# Rebuild the smaller levels from the fixed base, so distant terrain loses the wetness too.
	if original.has_mipmaps():
		fixed.generate_mipmaps()
	region.set_color_map(fixed)
	var absolute: String = ProjectSettings.globalize_path(path)
	var backup: String = "%s.bak-%s" % [absolute, Time.get_datetime_string_from_system().replace(":", "-")]
	if DirAccess.copy_absolute(absolute, backup) != OK:
		printerr("%s: backup failed, region left unchanged." % path.get_file())
		return
	var error: Error = ResourceSaver.save(region, path, ResourceSaver.FLAG_COMPRESS)
	print("  %s %s" % ["saved" if error == OK else "SAVE FAILED (%s)" % error_string(error), path.get_file()])


## A copy of the region's colour map as plain RGBA8 without mipmaps: one byte per channel, and the
## pixel data is only the full-size image, so pixel index -> (x, y) is plain arithmetic.
static func _base_image(region: Resource) -> Image:
	var image: Image = (region.get_color_map() as Image).duplicate()
	if image.has_mipmaps():
		image.clear_mipmaps()
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


## The region's grid position from Terrain3D's file name: terrain3d_12_05 -> (12, 5); a minus instead
## of the underscore marks a negative coordinate (terrain3d-01_05 -> (-1, 5)).
static func _location_from_file(file: String) -> Vector2i:
	var parts := RegEx.create_from_string("terrain3d([_-])(\\d+)([_-])(\\d+)").search(file)
	if parts == null:
		return Vector2i.ZERO
	var x: int = int(parts.get_string(2)) * (-1 if parts.get_string(1) == "-" else 1)
	var z: int = int(parts.get_string(4)) * (-1 if parts.get_string(3) == "-" else 1)
	return Vector2i(x, z)


## The value after `name` in `args`, or `fallback`.
static func _option(args: PackedStringArray, name: String, fallback: String) -> String:
	var at: int = args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else fallback
