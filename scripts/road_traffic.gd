class_name RoadTraffic
extends Node3D
## Cars driving along the real (OpenStreetMap) roads near the camera, on the
## correct side for the country. At the end of a road a car carries on along
## a connected one; cars that end up far from the camera are recycled.

const CARS := ["pp/car_sedan", "pp/car_compact", "pp/car_suv", "pp/car_pickup", "pp/car_hatchback",
	"pp/car_stationwagon", "pp/car_taxi", "pp/car_sports", "pp/car_sedan", "pp/car_compact", "pp/car_suv"]
const SPEED := {"motorway": 29.0, "trunk": 24.0, "primary": 16.0, "secondary": 14.0, "tertiary": 12.0,
	"motorway_link": 16.0, "trunk_link": 14.0, "primary_link": 11.0, "secondary_link": 10.0,
	"residential": 8.0, "unclassified": 9.0}
const SPAWN_R := 1100.0
const DROP_R := 1500.0

var roads: Array = []        # {pts: PackedVector2Array, kind, len}
var _ends := {}              # Vector2i(rounded end point) -> Array of [road, at_start]
var _road_cells := {}        # Vector2i(500 m) -> Array of road indices
var cars: Array = []
var count := 40
var drive_left := false
var height_fn: Callable
var _rng := RandomNumberGenerator.new()
var _spawn_t := 0.0


func setup(p_roads: Array, p_count: int, left: bool, hf: Callable) -> void:
	drive_left = left
	count = p_count
	height_fn = hf
	_rng.seed = 99
	for r in p_roads:
		if r.get("bridge", false) or r.get("tunnel", false) or not SPEED.has(r["kind"]):
			continue
		var pts := PackedVector2Array()
		for q in r["pts"]:
			pts.append(Vector2(q[0], q[1]))
		if pts.size() < 2:
			continue
		var L := 0.0
		for i in pts.size() - 1:
			L += pts[i].distance_to(pts[i + 1])
		if L < 25.0:
			continue
		var ri := roads.size()
		roads.append({"pts": pts, "kind": r["kind"], "len": L})
		_ends.get_or_add(_key(pts[0]), []).append([ri, true])
		_ends.get_or_add(_key(pts[pts.size() - 1]), []).append([ri, false])
		var seen := {}
		for q in pts:
			var c := Vector2i(floori(q.x / 500.0), floori(q.y / 500.0))
			if not seen.has(c):
				seen[c] = true
				_road_cells.get_or_add(c, []).append(ri)


func _key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x / 3.0), roundi(p.y / 3.0))


func _make_car(id: String) -> Node3D:
	var n := Node3D.new()
	for part in Props.parts(id):
		var mi := MeshInstance3D.new()
		mi.mesh = part[0]
		mi.transform = part[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 900.0
		n.add_child(mi)
	return n


func _process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or roads.is_empty() or not is_visible_in_tree():
		return
	var cp := Vector2(cam.global_position.x, cam.global_position.z)
	_spawn_t -= dt
	if _spawn_t <= 0.0:
		_spawn_t = 0.5
		for c in cars:
			if c["active"] and (c["p"] as Vector2).distance_to(cp) > DROP_R:
				c["active"] = false
				(c["node"] as Node3D).visible = false
		var tries := 0
		while _active_count() < count and tries < 12:
			tries += 1
			_spawn(cp)
	for c in cars:
		if c["active"]:
			_drive(c, dt)


func _active_count() -> int:
	var n := 0
	for c in cars:
		if c["active"]:
			n += 1
	return n


func _spawn(cp: Vector2) -> void:
	var cell := Vector2i(floori(cp.x / 500.0), floori(cp.y / 500.0))
	var ring := []
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			ring.append_array(_road_cells.get(cell + Vector2i(dx, dz), []))
	if ring.is_empty():
		return
	var ri: int = ring[_rng.randi() % ring.size()]
	var r: Dictionary = roads[ri]
	var pts: PackedVector2Array = r["pts"]
	var seg := _rng.randi() % (pts.size() - 1)
	var p := pts[seg].lerp(pts[seg + 1], _rng.randf())
	var d := p.distance_to(cp)
	if d > SPAWN_R or d < 120.0:   # don't pop in right next to the player
		return
	var c: Dictionary = {}
	for e in cars:
		if not e["active"]:
			c = e
			break
	if c.is_empty():
		c = {"node": _make_car(CARS[cars.size() % CARS.size()])}
		add_child(c["node"])
		cars.append(c)
	var fwd := _rng.randf() < 0.5
	c.merge({"active": true, "road": ri, "seg": seg, "fwd": fwd, "t": pts[seg].distance_to(p), "p": p,
		"speed": float(SPEED[r["kind"]]) * _rng.randf_range(0.8, 1.1)}, true)
	(c["node"] as Node3D).visible = true


func _drive(c: Dictionary, dt: float) -> void:
	var r: Dictionary = roads[c["road"]]
	var pts: PackedVector2Array = r["pts"]
	var move: float = c["speed"] * dt
	var seg: int = c["seg"]
	var t: float = c["t"]
	# t is the distance from the segment start in the direction of travel
	while true:
		var a := pts[seg] if c["fwd"] else pts[seg + 1]
		var b := pts[seg + 1] if c["fwd"] else pts[seg]
		var L := a.distance_to(b)
		if t + move <= L:
			t += move
			break
		move -= L - t
		t = 0.0
		if c["fwd"]:
			seg += 1
		else:
			seg -= 1
		if seg < 0 or seg >= pts.size() - 1:
			if not _next_road(c):
				c["active"] = false
				(c["node"] as Node3D).visible = false
				return
			r = roads[c["road"]]
			pts = r["pts"]
			seg = c["seg"]
	c["seg"] = seg
	c["t"] = t
	var a2 := pts[seg] if c["fwd"] else pts[seg + 1]
	var b2 := pts[seg + 1] if c["fwd"] else pts[seg]
	var dir := (b2 - a2).normalized()
	var right := Vector2(-dir.y, dir.x)
	var lane: float = maxf(1.6, AirportBuilder.ROAD_WIDTH.get(r["kind"], 6.0) * 0.25)
	var p := a2 + dir * t + right * (-lane if drive_left else lane)
	c["p"] = p
	var n: Node3D = c["node"]
	var y: float = height_fn.call(p.x, p.y) + 0.22
	n.position = Vector3(p.x, y, p.y)
	# the models face +Z
	var want := atan2(dir.x, dir.y)
	n.rotation.y = lerp_angle(n.rotation.y, want, minf(1.0, dt * 5.0))


func _next_road(c: Dictionary) -> bool:
	var r: Dictionary = roads[c["road"]]
	var pts: PackedVector2Array = r["pts"]
	var end := pts[pts.size() - 1] if c["fwd"] else pts[0]
	var options: Array = []
	for e in _ends.get(_key(end), []):
		if e[0] != c["road"]:
			options.append(e)
	if options.is_empty():
		return false
	var e: Array = options[_rng.randi() % options.size()]
	var nr: Dictionary = roads[e[0]]
	c["road"] = e[0]
	c["fwd"] = e[1]
	c["seg"] = 0 if e[1] else (nr["pts"] as PackedVector2Array).size() - 2
	c["speed"] = float(SPEED[nr["kind"]]) * _rng.randf_range(0.8, 1.1)
	return true
