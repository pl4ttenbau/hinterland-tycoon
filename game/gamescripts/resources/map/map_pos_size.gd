class_name MapSizeAndPosData extends Resource

const ProjectedBounds = preload("res://game/gamescripts/resources/map/map_projected_bounds.gd")

@export var long_lat: MapLongLat
## When present, this takes precedence over long_lat for coordinate conversion.
@export var projected_bounds: ProjectedBounds

@export var raster_size: Array[int]
@export var raster_offset: Array[int]

var raster_width: float: 
	get(): return raster_size[0]

var raster_height: float:
	get(): return raster_size[1]

#region Convert From Dict
static func of_dict(size_and_pos_dict: Dictionary) -> MapSizeAndPosData:
	var inst: MapSizeAndPosData = MapSizeAndPosData.new()
	# longLat
	if size_and_pos_dict.get("longLat") is Dictionary:
		var longLatDict: Dictionary = size_and_pos_dict.get("longLat")
		var longLatDto: MapLongLat = MapLongLat.new()
		longLatDto.topLeft = arr_to_2_float_arr(longLatDict.get("topLeft"))
		longLatDto.bottomRight = arr_to_2_float_arr(longLatDict.get("bottomRight"))
		inst.long_lat = longLatDto
	# A present but invalid projection must not silently fall back to longLat.
	if size_and_pos_dict.has("projectedBounds"):
		inst.projected_bounds = ProjectedBounds.new()
		inst.projected_bounds.load_dict(size_and_pos_dict.get("projectedBounds"))
	# rasterSize
	if size_and_pos_dict.has("rasterSize"):
		inst.raster_size = arr_to_2_int_arr(size_and_pos_dict.get("rasterSize"))
	# rasterOffset
	if size_and_pos_dict.has("rasterOffset"):
		inst.raster_offset = arr_to_2_int_arr(size_and_pos_dict.get("rasterOffset"))
	return inst
#endregion

#region Typed Array Conversion
static func arr_to_2_float_arr(any_arr: Variant) -> Array[float]:
	if not any_arr is Array or any_arr.size() != 2:
		return []
	for value: Variant in any_arr:
		if not (value is float or value is int):
			return []
	return [float(any_arr[0]), float(any_arr[1])]

static func arr_to_2_int_arr(any_arr: Variant) -> Array[int]:
	var values := arr_to_2_float_arr(any_arr)
	if values.size() != 2 or not is_finite(values[0]) or not is_finite(values[1]):
		return []
	return [int(values[0]), int(values[1])]
#endregion
