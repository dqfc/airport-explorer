class_name AirportLife
extends RefCounted
## Brings the land side of the airport to life: parked cars in the real car
## parks (OpenStreetMap amenity=parking), paved terminal forecourts with
## bollards, bins and hydrants, a taxi rank, people walking along the front of
## the terminals, and a car park beside terminals that have none mapped.

const CAR_IDS := ["pp/car_sedan", "pp/car_compact", "pp/car_suv", "pp/car_pickup", "pp/car_hatchback",
	"pp/car_stationwagon", "pp/car_sedan", "pp/car_suv", "pp/car_compact", "pp/car_sports", "pp/car_police_b"]
const MAX_PARKED := 22000
const FORECOURT := 9.0

var b: AirportBuilder
var parked := 0
var _road_hash := {}
var paving := MeshBuf.new()
var asphalt := MeshBuf.new()
var lines := MeshBuf.new()
var metal := MeshBuf.new()


func _init(builder: AirportBuilder) -> void:
	b = builder


func build() -> void:
	if not Props.has("pp/car_sedan"):
		return
	for r in b.data.get("roads", []):
		for q in r["pts"]:
			_road_hash[Vector2i(floori(q[0] / 50.0), floori(q[1] / 50.0))] = true
	_forecourts()
	_car_parks()
	if not paving.is_empty():
		var fi := paving.to_instance(Mats.pbr("paving", 0.4, true), "Forecourts")
		fi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.root.add_child(fi)
	if not asphalt.is_empty():
		var ai := asphalt.to_instance(Mats.pbr("asphalt", 0.12, true), "CarParks")
		ai.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.root.add_child(ai)
	if not lines.is_empty():
		b.root.add_child(lines.to_instance(b._mat_vc, "CarParkLines"))
	if not metal.is_empty():
		b.root.add_child(metal.to_instance(Mats.pbr("plastic", 0.5, true, false, 0.7, 0.3), "Bollards"))


func _near_road(p: Vector2) -> bool:
	var c := Vector2i(floori(p.x / 50.0), floori(p.y / 50.0))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if _road_hash.has(c + Vector2i(dx, dz)):
				return true
	return false


func _landside(q: Vector2) -> bool:
	for ap in b.aprons:
		if Geometry2D.is_point_in_polygon(q, ap) or AirportBuilder.dist_to_edges(q, ap) < 25.0:
			return false
	return true


## Paving, bollards, bins and pedestrians along every landside wall; a taxi
## rank and (where nothing is mapped) a car park at each sizeable terminal.
func _forecourts() -> void:
	var main_i := 0
	for i in b.terminals.size():
		if b.terminals[i]["area"] > b.terminals[main_i]["area"]:
			main_i = i
	for ti in b.terminals.size():
		var t: Dictionary = b.terminals[ti]
		var poly: PackedVector2Array = t["poly"]
		var best_edge := []
		for i in poly.size():
			var a := poly[i]
			var e := poly[(i + 1) % poly.size()]
			var L := a.distance_to(e)
			if L < 18.0:
				continue
			var d := (e - a) / L
			var outn := Vector2(d.y, -d.x)
			var mid := (a + e) * 0.5
			if Geometry2D.is_point_in_polygon(mid + outn * 3.0, poly):
				continue   # concave notch, the outside is the other way
			if not (_landside(mid + outn * 6.0) and _landside(a + d * 4.0 + outn * 6.0) and _landside(e - d * 4.0 + outn * 6.0)):
				continue
			var g := b.terrain.height(mid.x, mid.y)
			var bas := Basis.looking_at(Vector3(outn.x, 0, outn.y), Vector3.UP)   # x along the wall, -Z outwards
			var c2 := mid + outn * (FORECOURT * 0.5 + 0.2)
			paving.box(b._v3(c2, g - 0.08), Vector3(L, 0.36, FORECOURT + 0.4), Color(1, 1, 1), bas)
			# kerb
			metal.box(b._v3(mid + outn * (FORECOURT + 0.35), g + 0.02), Vector3(L, 0.24, 0.3), Color(0.72, 0.72, 0.7), bas)
			# bollards every 2.5 m along the kerb
			var x := 1.5
			while x < L - 1.0:
				var bp := a + d * x + outn * (FORECOURT - 0.2)
				metal.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), b._v3(bp, g + 0.1)), 0.11, 0.11, 0.0, 0.9, Color(0.25, 0.26, 0.28), 8)
				x += 2.5
			b._prop("pp/trashcan_large", b._v3(a + d * (L * 0.5 + 3.0) + outn * 6.5, g + 0.1), atan2(outn.x, outn.y))
			if AirportBuilder.h("hyd%d%d" % [ti, i]) % 2 == 0:
				b._prop("pp/fire_hydrant", b._v3(a + d * 2.0 + outn * (FORECOURT - 0.6), g + 0.1), 0.0)
			# people walking along the front, standing by the doors with luggage
			var area_i := b.life_areas.size()
			var rect := PackedVector2Array([a + d * 0.5 + outn * 0.8, e - d * 0.5 + outn * 0.8,
				e - d * 0.5 + outn * (FORECOURT - 0.8), a + d * 0.5 + outn * (FORECOURT - 0.8)])
			b.life_areas.append({"poly": rect, "y": g + 0.1})
			for k in clampi(int(L / 14.0), 1, 12):
				var wp := a + d * (L * (float(k) + 0.5) / maxf(1.0, floorf(L / 14.0))) + outn * 4.0
				b._person("walk", wp, g + 0.1, d if k % 2 == 0 else -d, area_i, "fw%d_%d_%d" % [ti, i, k])
			for k in clampi(int(L / 40.0), 0, 4):
				var sp := a + d * (8.0 + float(k) * 11.0) + outn * 7.2
				b._person("stand", sp, g + 0.1, outn, -1, "fs%d_%d_%d" % [ti, i, k])
				b._prop("pp/bag_suitcase", b._v3(sp + d * 0.5, g + 0.1), atan2(d.x, d.y))
			if L > 30.0 and (best_edge.is_empty() or L > best_edge[2]):
				best_edge = [a, e, L, d, outn, g]
		if best_edge.is_empty():
			continue
		var a2: Vector2 = best_edge[0]
		var L2: float = best_edge[2]
		var d2: Vector2 = best_edge[3]
		var o2: Vector2 = best_edge[4]
		var g2: float = best_edge[5]
		var mid2 := a2 + d2 * L2 * 0.5
		var has_road := _near_road(mid2 + o2 * 14.0)
		if not has_road:
			# a drop-off lane in front of the terminal
			var bas2 := Basis.looking_at(Vector3(o2.x, 0, o2.y), Vector3.UP)
			asphalt.box(b._v3(mid2 + o2 * (FORECOURT + 4.5), g2 - 0.1), Vector3(L2 + 20.0, 0.36, 8.0), Color(1, 1, 1), bas2)
		# taxi rank (and a few drop-offs) at the kerb
		if ti == main_i or t["area"] > 8000.0:
			var n_taxi := mini(6, int(L2 / 9.0))
			for k in n_taxi:
				var tp := a2 + d2 * (L2 * 0.25 + float(k) * 6.0) + o2 * (FORECOURT + 2.6)
				# yellow cabs in the US, the other taxi model elsewhere
				var taxi := "pp/car_taxi" if b.info.get("icao", "") in ["KJFK", "KLAX"] else "pp/car_taxi_b"
				b._prop(taxi if k < n_taxi - 1 else CAR_IDS[k % CAR_IDS.size()], b._v3(tp, g2 + 0.12), atan2(d2.x, d2.y))
		# a car park if none is mapped close by
		if t["area"] > 1500.0 or ti == main_i:
			var c := t["centroid"] as Vector2
			var near := false
			for pk in b.data.get("parking", []):
				var pp := AirportBuilder.P(pk["poly"])
				if AirportBuilder.centroid(pp).distance_to(c) < 450.0:
					near = true
					break
			if not near:
				_make_car_park(mid2, d2, o2, minf(L2 + 20.0, 90.0), g2, has_road, ti)


func _make_car_park(mid: Vector2, d: Vector2, outn: Vector2, W: float, g: float, has_road: bool, ti: int) -> void:
	var D := 42.0
	var c := mid + outn * (FORECOURT + 8.0 + 2.0 + D * 0.5)
	for corner in [c + d * W * 0.5 + outn * D * 0.5, c - d * W * 0.5 + outn * D * 0.5, c + d * W * 0.5 - outn * D * 0.5, c - d * W * 0.5 - outn * D * 0.5]:
		if not b._clear_of_airfield(corner, 120.0, 20.0):
			return
	var bas := Basis.looking_at(Vector3(outn.x, 0, outn.y), Vector3.UP)
	asphalt.box(b._v3(c, g - 0.1), Vector3(W, 0.36, D), Color(1, 1, 1), bas)
	# link to the kerb lane
	asphalt.box(b._v3(mid + outn * (FORECOURT + 9.0), g - 0.1), Vector3(7.0, 0.36, 6.0), Color(1, 1, 1), bas)
	var poly := PackedVector2Array([c + d * W * 0.5 + outn * D * 0.5, c - d * W * 0.5 + outn * D * 0.5,
		c - d * W * 0.5 - outn * D * 0.5, c + d * W * 0.5 - outn * D * 0.5])
	_fill_lot(poly, d, g + 0.08, 0.75, "gen%d" % ti, true)


func _car_parks() -> void:
	var lots: Array = b.data.get("parking", [])
	var list := []
	for pk in lots:
		var poly := AirportBuilder.P(pk["poly"])
		if poly.size() < 3:
			continue
		var c := AirportBuilder.centroid(poly)
		if c.length() > 7000.0 or not b.terrain.contains(c.x, c.y, 20.0):
			continue
		var on_apron := false
		for ap in b.aprons:
			if Geometry2D.is_point_in_polygon(c, ap):
				on_apron = true
				break
		if not on_apron:
			list.append([c.length(), poly])
	list.sort_custom(func(x, y): return x[0] < y[0])
	for e in list:
		if parked >= MAX_PARKED:
			break
		var poly: PackedVector2Array = e[1]
		# rows run along the longest edge
		var best := Vector2.RIGHT
		var bl := 0.0
		for i in poly.size():
			var v := poly[(i + 1) % poly.size()] - poly[i]
			if v.length() > bl:
				bl = v.length()
				best = v / bl
		var c := AirportBuilder.centroid(poly)
		var fill := 0.45 + float(AirportBuilder.h("lot%.0f%.0f" % [c.x, c.y]) % 45) / 100.0
		if b.info.get("size", "") == "small":
			fill *= 0.35   # island airports: a handful of cars
		_fill_lot(poly, best, b.terrain.height(c.x, c.y) + 0.05, fill, "%.0f%.0f" % [c.x, c.y], false)


## Rows of parking stalls aligned with `along`; cars in a share `fill` of them.
func _fill_lot(poly: PackedVector2Array, along: Vector2, y: float, fill: float, seed_s: String, paint: bool) -> void:
	var across := Vector2(-along.y, along.x)
	var o := poly[0]
	var u0 := INF
	var u1 := -INF
	var v0 := INF
	var v1 := -INF
	for p in poly:
		var r := p - o
		u0 = minf(u0, r.dot(along))
		u1 = maxf(u1, r.dot(along))
		v0 = minf(v0, r.dot(across))
		v1 = maxf(v1, r.dot(across))
	var rng := RandomNumberGenerator.new()
	rng.seed = AirportBuilder.h(seed_s)
	var bas_row := Basis.looking_at(Vector3(across.x, 0, across.y), Vector3.UP)
	var v := v0 + 3.0
	var row := 0
	while v < v1 - 2.4:
		var u := u0 + 1.6
		while u < u1 - 1.4:
			var p := o + along * u + across * v
			var ok := Geometry2D.is_point_in_polygon(p, poly) \
				and Geometry2D.is_point_in_polygon(p + across * 2.3, poly) \
				and Geometry2D.is_point_in_polygon(p - across * 2.3, poly)
			if ok:
				var g := y if paint else b.terrain.height(p.x, p.y) + 0.05
				if paint:
					lines.box(b._v3(p + along * 1.3, g + 0.2), Vector3(0.12, 0.02, 4.8), Color(0.92, 0.92, 0.9), bas_row)
				if rng.randf() < fill and parked < MAX_PARKED:
					var id: String = CAR_IDS[rng.randi() % CAR_IDS.size()]
					# nose towards the aisle on alternate rows
					var face := across if row % 2 == 0 else -across
					b._prop(id, b._v3(p, g + (0.2 if paint else 0.05)), atan2(face.x, face.y) + rng.randf_range(-0.04, 0.04))
					parked += 1
			u += 2.7
		# two rows back to back, then a 6.5 m aisle
		v += 5.2 if row % 2 == 0 else 11.7
		row += 1
