extends RefCounted
## Every map's terrain material still has its own settings: the macro variation colours and noise scales.
##
## Why: when a material file changes on disk while the editor is open, Godot reloads it silently and
## Terrain3D 1.1.0 loses its settings; the next save writes that to the file (doc/terrain3d.md). Seen in two
## forms on 2026-12-23: Franzburger's settings were gone, Tumauzd's were overwritten with Terrain3D's
## defaults. The map still loads, its ground is only brighter and flatter. If this fails, look at
## `git diff -- world` and restore the material from git before committing.
##
## Only the materials are loaded, not the maps. The default map keeps its material inside its scene.

## Written by the save test; tmp/ is not in git.
const SAVED_PATH := "res://tmp/terrain_material_save_test.tres"
const DEFAULT_SCENE := "res://world/default/mapscenes/terrain_default.tscn"
## Settings every map sets itself, with Terrain3D's defaults: white colours, so no variation at all. A map
## at a default has lost its setting, just like one without it ("null" in the file).
const DEFAULTS: Dictionary[StringName, Variant] = {
	&"macro_variation1": Color.WHITE,
	&"macro_variation2": Color.WHITE,
	&"noise1_scale": 0.04,
	&"noise2_scale": 0.076,
}

var passed: int = 0
var failed: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(_context: SceneTree) -> int:
	for test: Callable in [_test_loss_is_noticed, _test_save_without_terrain, _test_map_materials, _test_default_map]:
		if test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Terrain material tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1

## The settings `material` lost.
func _missing(material: Terrain3DMaterial) -> Array[StringName]:
	var stored: Variant = material.get("_shader_parameters")
	return _lost(stored if stored is Dictionary else {})

## The settings that are absent, null or at Terrain3D's default in `stored`, a material's _shader_parameters.
func _lost(stored: Dictionary) -> Array[StringName]:
	var lost: Array[StringName] = []
	for setting: StringName in DEFAULTS:
		var value: Variant = stored.get(setting)
		if value == null or _is_default(value, DEFAULTS[setting]):
			lost.append(setting)
	return lost

func _is_default(value: Variant, default: Variant) -> bool:
	if value is Color and default is Color:
		return (value as Color).is_equal_approx(default)
	return value is float and default is float and is_equal_approx(value, default)

## Both forms of the loss, and a healthy material. Without this the checks below could pass on a broken one.
func _test_loss_is_noticed() -> bool:
	check(_missing(Terrain3DMaterial.new()) == DEFAULTS.keys(), "An empty material lacks every setting")
	check(_lost(DEFAULTS) == DEFAULTS.keys(), "Terrain3D's defaults count as lost")
	var healthy: Dictionary = {&"macro_variation1": Color(0.84, 0.89, 0.83), &"macro_variation2": Color(1, 0.93, 0.8),
		&"noise1_scale": 0.12, &"noise2_scale": 0.36}
	check(_lost(healthy).is_empty(), "Our own settings are fine: %s" % [_lost(healthy)])
	return true

## A map in an editor tab that was never shown is saved like this: its material has no terrain and no shader yet.
## The official 1.1.0 library then throws all settings away; ours has terrain3d-hidden-tab-save.patch.
## The log shows 'Parameter "shader" is null' here: expected, that is the missing shader.
func _test_save_without_terrain() -> bool:
	DirAccess.make_dir_recursive_absolute(SAVED_PATH.get_base_dir())
	var material := Terrain3DMaterial.new()
	material.set("_shader_parameters", {&"macro_variation1": Color(0.84, 0.89, 0.83),
		&"macro_variation2": Color(1, 0.93, 0.8), &"noise1_scale": 0.12, &"noise2_scale": 0.36})
	check(material.save(SAVED_PATH) == OK, "A material can be saved without a terrain")
	# From the file, not the cached material.
	var saved := ResourceLoader.load(SAVED_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as Terrain3DMaterial
	check(saved != null and _missing(saved).is_empty(),
		"Saving a map that was never shown keeps its settings. If not, Terrain3D's library lacks our patch: doc/terrain3d.md")
	DirAccess.remove_absolute(SAVED_PATH)
	return true

func _test_map_materials() -> bool:
	var found: int = 0
	for map_key: String in DirAccess.get_directories_at("res://world"):
		var folder: String = "res://world/%s/mapscenes/terrain" % map_key
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for file: String in DirAccess.get_files_at(folder):
			# Exact endings: editor saves and tools leave copies such as .res.depren or .bak- beside them.
			if not file.begins_with("terrain_mat_") or file.get_extension() not in ["tres", "res"]:
				continue
			found += 1
			var material := load(folder.path_join(file)) as Terrain3DMaterial
			check(material != null, "%s is a terrain material" % file)
			if material != null:
				check(_missing(material).is_empty(), "%s lost its settings: %s" % [file, _missing(material)])
	check(found >= 6, "The maps' terrain materials are found: %d" % found)
	return true

func _test_default_map() -> bool:
	var scene := load(DEFAULT_SCENE) as PackedScene
	var state: SceneState = scene.get_state()
	for node: int in range(state.get_node_count()):
		if state.get_node_type(node) != &"Terrain3D":
			continue
		for property: int in range(state.get_node_property_count(node)):
			if state.get_node_property_name(node, property) == &"material":
				var material := state.get_node_property_value(node, property) as Terrain3DMaterial
				check(material != null and _missing(material).is_empty(), "The default map's material keeps its settings")
				return true
	check(false, "The default map's terrain has a material")
	return true
