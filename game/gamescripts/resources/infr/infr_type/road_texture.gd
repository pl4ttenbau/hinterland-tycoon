## A tileable surface for generated roads: a roadway (asphalt, cobbles, mud) or a shoulder band beside
## it. An entry of game/jsondata/road_textures.json; the images are made from it by
## tools/roads/textures.sh into res://assets/textures/roads/<key>/<key>_<map>.png.
##
## Maps by suffix: d albedo, n normal, r roughness, ao ambient occlusion. Only d is required; the
## others are used when present.
##
## How it lies on the road: `metres` is the size of one image on the road, x across and y along. A
## directional texture (wheel ruts, wear streaks, the cut road stripes) runs along the road and goes
## once across it; one that is not (cobblestone_large) repeats every `metres` in both directions and
## may lie at any angle, e.g. on a junction.
class_name RoadTexture extends Resource

const DIR := "res://assets/textures/roads"
const ALBEDO := "d"
const NORMAL := "n"
const ROUGHNESS := "r"
const OCCLUSION := "ao"

var key: String
## Size of one image on the road, in metres: x across, y along.
var metres: Vector2
## Runs along the road and goes once across it (see above).
var directional: bool
## Multiplies the image's colour, to match the road to the terrain without editing the image: below 1
## darker, per channel also a colour shift (a pale grass made greener). White leaves it as it is.
## "tint" in the config: one number (grey) or [r, g, b].
var tint: Color = Color.WHITE

static func of(texture_key: String, size_metres: Vector2, is_directional: bool) -> RoadTexture:
	var texture := RoadTexture.new()
	texture.key = texture_key
	texture.metres = size_metres
	texture.directional = is_directional
	return texture

## res://assets/textures/roads/<key>/<key>_<suffix>.png
func map_path(suffix: String) -> String:
	return DIR.path_join(self.key).path_join("%s_%s.png" % [self.key, suffix])

## Whether that map exists (imported) in the project.
func has_map(suffix: String) -> bool:
	return ResourceLoader.exists(self.map_path(suffix))

func _to_string() -> String:
	return "RoadTexture(%s, %.2f x %.2f m%s)" % [self.key, self.metres.x, self.metres.y, ", directional" if self.directional else ""]
