@tool
extends RefCounted

## UTM conversion for map rasters. All angles are decimal degrees in [lat, lon]
## order; projected coordinates are [easting, northing] in metres.
## Keep coordinates/series in scalar floats (64-bit), not Vector2 (usually 32-bit).
## The fourth-order Krüger transverse Mercator series is accurate to well below
## a millimetre in and near a UTM zone.
const SEMI_MAJOR_AXIS := 6378137.0
const SCALE_FACTOR := 0.9996
const FALSE_EASTING := 500000.0
const SOUTH_FALSE_NORTHING := 10000000.0

## ETRS89 uses GRS80; as in the usual epoch-independent WGS84/ETRS89
## transformation, their geographic coordinates are treated as equivalent.
## This does not model plate motion or a survey-specific coordinate epoch.
static func _parameters(crs: String) -> Array[float]:
	if not crs.begins_with("EPSG:") or not crs.substr(5).is_valid_int():
		return []
	var code := crs.substr(5).to_int()
	if code >= 25828 and code <= 25837:
		return [float(code - 25800), 0.0, 1.0 / 298.257222101]
	if code >= 32601 and code <= 32660:
		return [float(code - 32600), 0.0, 1.0 / 298.257223563]
	if code >= 32701 and code <= 32760:
		return [float(code - 32700), SOUTH_FALSE_NORTHING, 1.0 / 298.257223563]
	return []

static func supports_crs(crs: String) -> bool:
	return not _parameters(crs).is_empty()

static func _rectifying_radius(n: float) -> float:
	var n2 := n * n
	return SEMI_MAJOR_AXIS / (1.0 + n) * (1.0 + n2 / 4.0 + n2 * n2 / 64.0)

static func _alpha(n: float) -> Array[float]:
	var n2 := n * n
	var n3 := n2 * n
	var n4 := n2 * n2
	return [
		n / 2.0 - 2.0 * n2 / 3.0 + 5.0 * n3 / 16.0 + 41.0 * n4 / 180.0,
		13.0 * n2 / 48.0 - 3.0 * n3 / 5.0 + 557.0 * n4 / 1440.0,
		61.0 * n3 / 240.0 - 103.0 * n4 / 140.0,
		49561.0 * n4 / 161280.0
	]

static func _beta(n: float) -> Array[float]:
	var n2 := n * n
	var n3 := n2 * n
	var n4 := n2 * n2
	return [
		n / 2.0 - 2.0 * n2 / 3.0 + 37.0 * n3 / 96.0 - n4 / 360.0,
		n2 / 48.0 + n3 / 15.0 - 437.0 * n4 / 1440.0,
		17.0 * n3 / 480.0 - 37.0 * n4 / 840.0,
		4397.0 * n4 / 161280.0
	]

## Use the map's zone even across its nominal 6-degree longitude strip.
## UTM covers latitudes 80 S to 84 N. Reject remote points where this local
## projection would be inappropriate, rather than wrapping them into the map.
static func gps_to_utm(gps: Array[float], crs: String) -> Array[float]:
	var params := _parameters(crs)
	if params.is_empty() or gps.size() != 2 or not is_finite(gps[0]) or not is_finite(gps[1]) \
			or gps[0] < -80.0 or gps[0] > 84.0 or absf(gps[1]) > 180.0:
		return []
	var central_meridian: float = params[0] * 6.0 - 183.0
	var longitude_delta := wrapf(gps[1] - central_meridian, -180.0, 180.0)
	if absf(longitude_delta) > 30.0:
		return []
	var flattening: float = params[2]
	var n := flattening / (2.0 - flattening)
	var eccentricity := sqrt(flattening * (2.0 - flattening))
	var phi := deg_to_rad(gps[0])
	var lam := deg_to_rad(longitude_delta)
	# Geographic latitude -> conformal latitude -> spherical TM.
	var q := asinh(tan(phi)) - eccentricity * atanh(eccentricity * sin(phi))
	var chi := atan(sinh(q))
	var xi0 := atan2(tan(chi), cos(lam))
	var eta0 := atanh(cos(chi) * sin(lam))
	var xi := xi0
	var eta := eta0
	var alpha := _alpha(n)
	for j: int in range(1, alpha.size() + 1):
		var angle := 2.0 * j
		xi += alpha[j - 1] * sin(angle * xi0) * cosh(angle * eta0)
		eta += alpha[j - 1] * cos(angle * xi0) * sinh(angle * eta0)
	var scale := SCALE_FACTOR * _rectifying_radius(n)
	return [FALSE_EASTING + scale * eta, params[1] + scale * xi]

static func utm_to_gps(utm: Array[float], crs: String) -> Array[float]:
	var params := _parameters(crs)
	if params.is_empty() or utm.size() != 2 or not is_finite(utm[0]) or not is_finite(utm[1]):
		return []
	var flattening: float = params[2]
	var n := flattening / (2.0 - flattening)
	var eccentricity := sqrt(flattening * (2.0 - flattening))
	var scale := SCALE_FACTOR * _rectifying_radius(n)
	var xi := (utm[1] - params[1]) / scale
	var eta := (utm[0] - FALSE_EASTING) / scale
	# Reject coordinates well beyond the supported UTM domain before hyperbolic functions.
	if absf(xi) > PI / 2.0 or absf(eta) > 0.6:
		return []
	var xi0 := xi
	var eta0 := eta
	var beta := _beta(n)
	for j: int in range(1, beta.size() + 1):
		var angle := 2.0 * j
		xi0 -= beta[j - 1] * sin(angle * xi) * cosh(angle * eta)
		eta0 -= beta[j - 1] * cos(angle * xi) * sinh(angle * eta)
	var chi := asin(clampf(sin(xi0) / cosh(eta0), -1.0, 1.0))
	var q := asinh(tan(chi))
	# Invert the conformal latitude; this iteration converges rapidly for Earth.
	var geographic_q := q
	for i: int in range(8):
		geographic_q = q + eccentricity * atanh(eccentricity * tanh(geographic_q))
	var latitude := rad_to_deg(atan(sinh(geographic_q)))
	var longitude_delta := rad_to_deg(atan2(sinh(eta0), cos(xi0)))
	if latitude < -80.00000001 or latitude > 84.00000001 or absf(longitude_delta) > 30.00000001:
		return []
	var longitude := wrapf(params[0] * 6.0 - 183.0 + longitude_delta, -180.0, 180.0)
	return [clampf(latitude, -80.0, 84.0), longitude]
