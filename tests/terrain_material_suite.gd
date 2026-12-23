extends RefCounted
## Every map's terrain material still has its own settings: the macro variation colours and noise scales.
##
## Why: on 2026-12-23 saving Tumauzd's terrain in the editor also saved Franzburger's material, which had
## been open earlier, and emptied its _shader_parameters. The map still loads then, only its ground
## silently falls back to Terrain3D's defaults. If this fails, look at `git diff -- world` and restore the
## material from git before committing.
##
## Only the materials are loaded, not the maps. The default map keeps its material inside its scene.

const DEFAULT_SCENE := "res://world/default/mapscenes/terrain_default.tscn"
## Settings every map sets itself; "null" in the file means the shader's default, which counts as missing.
const SETTINGS: Array[StringName] = [&"macro_variation1", &"macro_variation2", &"noise1_scale", &"noise2_scale"]

var passed: int = 0
var failed: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(_context: SceneTree) -> int:
	for test: Callable in [_test_empty_is_noticed, _test_map_materials, _test_default_map]:
		if test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Terrain material tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1

## The settings `material` lacks. Reads what is stored, without a terrain: once a terrain uses the material,
## Terrain3D may fill in defaults and hide the loss.
func _missing(material: Terrain3DMaterial) -> Array[StringName]:
	var stored: Variant = material.get("_shader_parameters")
	var missing: Array[StringName] = []
	for setting: StringName in SETTINGS:
		if not stored is Dictionary or (stored as Dictionary).get(setting) == null:
			missing.append(setting)
	return missing

## Without this the checks below could pass on an emptied material.
func _test_empty_is_noticed() -> bool:
	check(_missing(Terrain3DMaterial.new()) == SETTINGS, "An empty material lacks every setting")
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
