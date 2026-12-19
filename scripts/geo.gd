class_name Geo
## Great-circle maths and sun position.

const EARTH_R := 6371000.0


static func distance(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	var p1 := deg_to_rad(lat1)
	var p2 := deg_to_rad(lat2)
	var dp := p2 - p1
	var dl := deg_to_rad(lon2 - lon1)
	var a := sin(dp / 2) ** 2 + cos(p1) * cos(p2) * sin(dl / 2) ** 2
	return 2.0 * EARTH_R * asin(min(1.0, sqrt(a)))


## Point a fraction f of the way along the great circle. Returns Vector2(lat, lon) degrees.
static func interpolate(lat1: float, lon1: float, lat2: float, lon2: float, f: float) -> Vector2:
	var p1 := deg_to_rad(lat1)
	var l1 := deg_to_rad(lon1)
	var p2 := deg_to_rad(lat2)
	var l2 := deg_to_rad(lon2)
	var d := distance(lat1, lon1, lat2, lon2) / EARTH_R
	if d < 1e-9:
		return Vector2(lat1, lon1)
	var a := sin((1.0 - f) * d) / sin(d)
	var b := sin(f * d) / sin(d)
	var x := a * cos(p1) * cos(l1) + b * cos(p2) * cos(l2)
	var y := a * cos(p1) * sin(l1) + b * cos(p2) * sin(l2)
	var z := a * sin(p1) + b * sin(p2)
	return Vector2(rad_to_deg(atan2(z, sqrt(x * x + y * y))), rad_to_deg(atan2(y, x)))


## Initial bearing in degrees (0 = north, 90 = east).
static func bearing(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	var p1 := deg_to_rad(lat1)
	var p2 := deg_to_rad(lat2)
	var dl := deg_to_rad(lon2 - lon1)
	var y := sin(dl) * cos(p2)
	var x := cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
	return fposmod(rad_to_deg(atan2(y, x)), 360.0)


## Direction towards the sun in local East-Up-South coordinates, matching the
## game's axes: x = east, y = up, z = south.
static func sun_direction(lat: float, lon: float, utc: float) -> Vector3:
	var doy := fposmod(utc / 86400.0, 365.2422)  # day of year (epoch starts on 1 January)
	var decl := deg_to_rad(-23.44) * cos(TAU / 365.2422 * (doy + 10.0))
	var solar_hours := fposmod(utc / 3600.0 + lon / 15.0, 24.0)
	var h := deg_to_rad((solar_hours - 12.0) * 15.0)
	var la := deg_to_rad(lat)
	var east := -cos(decl) * sin(h)
	var north := sin(decl) * cos(la) - cos(decl) * cos(h) * sin(la)
	var up := sin(decl) * sin(la) + cos(decl) * cos(h) * cos(la)
	return Vector3(east, up, -north).normalized()


## Points along a great circle, for drawing routes on the world map.
static func route_points(lat1: float, lon1: float, lat2: float, lon2: float, n: int = 64) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n + 1:
		var p := interpolate(lat1, lon1, lat2, lon2, float(i) / n)
		out.append(Vector2(p.y, p.x))
	return out
