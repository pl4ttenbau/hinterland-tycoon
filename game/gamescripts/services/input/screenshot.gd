## Saves what the main viewport shows as a PNG. Bound to O (action "screenshot") in UiState.
class_name Screenshot extends RefCounted

## Lives in the user data folder, e.g. ~/.local/share/godot/app_userdata/HinterlandTycoon/screenshots on Linux.
const FOLDER := "user://screenshots"


## Returns the saved file path, or an empty string if saving failed.
static func capture(viewport: Viewport) -> String:
	var image := viewport.get_texture().get_image()
	if image == null:
		Loggie.error("Screenshot: viewport returned no image")
		return ""
	# HDR 2D exposes linear pixels; PNG needs the same sRGB conversion as the display.
	if viewport.use_hdr_2d:
		image.convert(Image.FORMAT_RGBA8)
		image.linear_to_srgb()
	var err := DirAccess.make_dir_recursive_absolute(FOLDER)
	if err != OK:
		Loggie.error("Screenshot: cannot create %s (%s)" % [FOLDER, error_string(err)])
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "%s/screenshot_%s_%03d.png" % [FOLDER, stamp, Time.get_ticks_msec() % 1000]
	err = image.save_png(path)
	if err != OK:
		Loggie.error("Screenshot: cannot save %s (%s)" % [path, error_string(err)])
		return ""
	Loggie.info("Screenshot saved: %s" % ProjectSettings.globalize_path(path))
	return path
