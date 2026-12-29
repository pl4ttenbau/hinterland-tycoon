@tool
extends Resource

## Optional axis-aligned projected raster bounds, in [easting, northing] metres.
## Only outer sample centres are supported, matching the legacy GPS convention.
const UtmProjection = preload("res://game/gamescripts/utils/utm_projection.gd")

@export var crs: String
@export var top_left: Array[float]
@export var bottom_right: Array[float]
@export var pixel_reference: String

func load_dict(raw: Variant) -> void:
	if not raw is Dictionary:
		return
	if raw.get("crs") is String:
		crs = raw["crs"]
	if raw.get("pixelReference") is String:
		pixel_reference = raw["pixelReference"]
	top_left = _read_pair(raw.get("topLeft"))
	bottom_right = _read_pair(raw.get("bottomRight"))

func validation_error() -> String:
	if not UtmProjection.supports_crs(crs):
		return "unsupported or missing projected CRS"
	if pixel_reference != "sampleCenters":
		return "projected bounds must refer to sample centres"
	if top_left.size() != 2 or bottom_right.size() != 2:
		return "incomplete projected bounds"
	for value: float in top_left + bottom_right:
		if not is_finite(value):
			return "non-finite projected bounds"
	if top_left[0] >= bottom_right[0] or top_left[1] <= bottom_right[1]:
		return "invalid projected bounds"
	return ""

static func _read_pair(raw: Variant) -> Array[float]:
	if not raw is Array or raw.size() != 2:
		return []
	for value: Variant in raw:
		if not (value is float or value is int):
			return []
	return [float(raw[0]), float(raw[1])]
