class_name Crowd
extends Node3D
## People in and around the airport. The builder lays out "slots" (a person
## standing in a queue, sitting at a gate, walking through a terminal...); only
## the slots near the camera get a real animated model, recycled from a pool, so
## thousands of slots cost almost nothing. Walkers wander inside their area
## (a terminal or a forecourt), steering around desks, shops and seats.

const ON_R := 55.0
const OFF_R := 68.0
const MAX_ACTIVE := 110
const CELL := 40.0
const OB_CELL := 8.0

var slots: Array = []
var areas: Array = []
var obstacles: Array = []

var _slot_cells := {}   # Vector2i -> Array of slot indices
var _ob_cells := {}     # Vector2i -> Array of obstacle indices
var _active: Array = []
var _pool := {}         # model id -> Array of spare nodes
var _refresh_t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(p_slots: Array, p_areas: Array, p_obstacles: Array) -> void:
	slots = p_slots
	areas = p_areas
	obstacles = p_obstacles
	_rng.seed = 77
	for i in slots.size():
		var s: Dictionary = slots[i]
		s["node"] = null
		s["speed"] = _rng.randf_range(1.05, 1.45)
		s["turn_t"] = _rng.randf_range(1.0, 6.0)
		s["pause"] = 0.0
		s["cell"] = _cell(s["pos"])
		_slot_cells.get_or_add(s["cell"], []).append(i)
	for i in obstacles.size():
		var o: Array = obstacles[i]
		var c: Vector2 = o[0]
		var r: float = (o[1] as Vector2).length() + 0.5
		for cx in range(floori((c.x - r) / OB_CELL), floori((c.x + r) / OB_CELL) + 1):
			for cz in range(floori((c.y - r) / OB_CELL), floori((c.y + r) / OB_CELL) + 1):
				_ob_cells.get_or_add(Vector2i(cx, cz), []).append(i)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func active_count() -> int:
	return _active.size()


func _process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not is_visible_in_tree():
		return
	var cp := cam.global_position
	_refresh_t -= dt
	if _refresh_t <= 0.0:
		_refresh_t = 0.35
		_refresh(cp)
	for i in _active:
		var s: Dictionary = slots[i]
		if s["kind"] == "walk":
			_walk(s, dt, cp)


func _refresh(cp: Vector3) -> void:
	# put away people who are now far
	var keep := []
	for i in _active:
		var s: Dictionary = slots[i]
		if (s["pos"] as Vector3).distance_to(cp) > OFF_R:
			_deactivate(i)
		else:
			keep.append(i)
	_active = keep
	if _active.size() >= MAX_ACTIVE:
		return
	# bring in the nearest ones
	var c := _cell(cp)
	var near := []
	var reach := ceili(ON_R / CELL)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			for i in _slot_cells.get(c + Vector2i(dx, dz), []):
				var s: Dictionary = slots[i]
				if s["node"] != null:
					continue
				var d := (s["pos"] as Vector3).distance_to(cp)
				if d < ON_R:
					near.append([d, i])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for e in near:
		if _active.size() >= MAX_ACTIVE:
			break
		_activate(e[1])


func _activate(i: int) -> void:
	var s: Dictionary = slots[i]
	var id: String = s["id"]
	var n: Node3D
	var spare: Array = _pool.get(id, [])
	if not spare.is_empty():
		n = spare.pop_back()
	else:
		n = People.make(id, s["hmul"])
	add_child(n)
	n.position = s["pos"]
	n.rotation.y = s["yaw"]
	match s["kind"]:
		"walk":
			People.play(n, "walk", s["speed"] / 1.25)
		"sit":
			People.play(n, "sit")
		_:
			People.play(n, "idle")
	s["node"] = n
	_active.append(i)


func _deactivate(i: int) -> void:
	var s: Dictionary = slots[i]
	var n: Node3D = s["node"]
	if n == null:
		return
	remove_child(n)
	_pool.get_or_add(s["id"], []).append(n)
	s["node"] = null
	if s["kind"] == "walk":
		# the slot stays where the walker got to: move it to that grid cell
		var now := _cell(s["pos"])
		var home: Vector2i = s.get("cell", now)
		if home != now:
			(_slot_cells.get(home, []) as Array).erase(i)
			_slot_cells.get_or_add(now, []).append(i)
		s["cell"] = now


func blocked(p: Vector2, margin := 0.35) -> bool:
	for oi in _ob_cells.get(Vector2i(floori(p.x / OB_CELL), floori(p.y / OB_CELL)), []):
		var o: Array = obstacles[oi]
		var local := (p - (o[0] as Vector2)).rotated(-float(o[2]))
		var half: Vector2 = o[1]
		if absf(local.x) < half.x + margin and absf(local.y) < half.y + margin:
			return true
	return false


func _free(area: int, p: Vector2) -> bool:
	if area >= 0 and area < areas.size():
		if not Geometry2D.is_point_in_polygon(p, areas[area]["poly"]):
			return false
	return not blocked(p)


func _walk(s: Dictionary, dt: float, cp: Vector3) -> void:
	var n: Node3D = s["node"]
	var pos: Vector3 = s["pos"]
	var p := Vector2(pos.x, pos.z)
	if s["pause"] > 0.0:
		s["pause"] -= dt
		if s["pause"] <= 0.0:
			People.play(n, "walk", s["speed"] / 1.25)
		return
	var yaw: float = s["yaw"]
	s["turn_t"] -= dt
	if s["turn_t"] <= 0.0:
		s["turn_t"] = _rng.randf_range(2.0, 7.0)
		yaw += _rng.randf_range(-0.6, 0.6)
		if _rng.randf() < 0.12:
			# stop for a moment, as people do
			s["pause"] = _rng.randf_range(2.0, 6.0)
			People.play(n, "idle")
	var dir := Vector2(-sin(yaw), -cos(yaw))
	var ahead := p + dir * 1.1
	var player := Vector2(cp.x, cp.z)
	var near_player := ahead.distance_to(player) < 1.0 and absf(cp.y - pos.y) < 3.0
	if near_player or not _free(s["area"], ahead):
		# look for a free direction, turning further each try
		var found := false
		var sgn := 1.0 if _rng.randf() < 0.5 else -1.0
		for k in range(1, 9):
			var y2 := yaw + sgn * float(k) * 0.4 * (1.0 if k % 2 == 1 else -1.0) * ceilf(k / 2.0)
			var d2 := Vector2(-sin(y2), -cos(y2))
			var a2 := p + d2 * 1.1
			if _free(s["area"], a2) and a2.distance_to(player) > 1.0:
				yaw = y2
				dir = d2
				found = true
				break
		if not found:
			s["pause"] = 1.0
			People.play(n, "idle")
			s["yaw"] = yaw + PI
			return
	s["yaw"] = yaw
	p += dir * float(s["speed"]) * dt
	pos = Vector3(p.x, pos.y, p.y)
	s["pos"] = pos
	n.position = pos
	n.rotation.y = lerp_angle(n.rotation.y, yaw, minf(1.0, dt * 6.0))
