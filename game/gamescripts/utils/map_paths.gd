@tool
## Where map data lives on disk. Every path into a map folder is built here, so the folder layout is
## written down once instead of as a "res://world/%s/..." template in each loader.
##
## Tests that need a throwaway map point `root` at TEST_ROOT (inside the git-ignored tmp/ folder, which
## the test runner empties on every full run) and back with use_default_root(). A test that crashes
## halfway then leaves its fixture in tmp/, never in world/.
class_name MapPaths extends RefCounted

## The real maps: one sub-folder per map key (world/<map>/jsondata, world/<map>/mapscenes, ...).
const DEFAULT_ROOT := "res://world"
## Throwaway maps written by tests.
const TEST_ROOT := "res://tmp/test_worlds"

## Folder holding one sub-folder per map. Only tests change it.
static var root: String = DEFAULT_ROOT

#region Root
static func use_test_root() -> void:
	root = TEST_ROOT

static func use_default_root() -> void:
	root = DEFAULT_ROOT
#endregion

#region Paths
## world/<map>
static func map_dir(map_key: String) -> String:
	return root.path_join(map_key)

## world/<map>/jsondata: the map's authored data (tracks, roads, interchanges, towns, ...).
static func json_dir(map_key: String) -> String:
	return map_dir(map_key).path_join("jsondata")

## world/<map>/jsondata/<stem>.json, e.g. json("mpsb", "tracks").
static func json(map_key: String, stem: String) -> String:
	return json_dir(map_key).path_join(stem + ".json")

## world/<map>/mapscenes/<file>, e.g. mapscene("mpsb", "world_mpsb.tscn").
static func mapscene(map_key: String, file: String) -> String:
	return map_dir(map_key).path_join("mapscenes").path_join(file)
#endregion
