class_name Traffic
extends Node3D
## Background air traffic: aircraft landing and taking off on the airport's runways.

var runways: Array = []
var terrain: Terrain
var active: Array = []
var timer := 8.0
var serial := 0


func setup(builder: AirportBuilder) -> void:
	terrain = builder.terrain
	var rws := builder.runways.duplicate()
	rws.sort_custom(func(a, b): return a["a"].distance_to(a["b"]) > b["a"].distance_to(b["b"]))
	runways = rws.slice(0, 2)


func _process(delta: float) -> void:
	if runways.is_empty():
		return
	timer -= delta
	if timer <= 0.0 and active.size() < 3:
		timer = randf_range(35.0, 70.0)
		_spawn()
	for i in range(active.size() - 1, -1, -1):
		if not _update(active[i], delta):
			active[i]["node"].queue_free()
			active.remove_at(i)


func _spawn() -> void:
	serial += 1
	var rw: Dictionary = runways[serial % runways.size()]
	# wind direction changes with the hour, all traffic uses the same direction
	var reverse := int(Game.utc / 3600.0) % 2 == 1
	var a: Vector2 = rw["b"] if reverse else rw["a"]
	var b: Vector2 = rw["a"] if reverse else rw["b"]
	var dir := (b - a).normalized()
	var spec := Schedule.aircraft_for(randf_range(500000.0, 12000000.0))
	var node := AircraftModel.build(spec, Schedule.airline(randi()), true, true)
	add_child(node)
	var f := {"node": node, "a": a, "b": b, "dir": dir, "len": a.distance_to(b), "spec": spec,
			"axis": AircraftModel.dims(spec)["axis"]}
	if serial % 2 == 0:
		f["mode"] = "dep"
		f["s"] = 120.0
		f["v"] = 0.0
		f["alt"] = 0.0
	else:
		f["mode"] = "arr"
		f["s"] = -7000.0
		f["v"] = 76.0
		f["alt"] = 7400.0 * tan(deg_to_rad(3.0))
	active.append(f)
	_update(f, 0.0)


func _update(f: Dictionary, dt: float) -> bool:
	var pitch := 0.0
	if f["mode"] == "dep":
		if f["v"] < 80.0 and f["alt"] <= 0.0:
			f["v"] += 2.4 * dt
		else:
			f["v"] = minf(f["v"] + 1.5 * dt, 110.0)
			f["alt"] += 11.0 * dt
			pitch = deg_to_rad(9.0)
		if f["s"] > 12000.0:
			return false
	else:
		var touchdown := 400.0
		if f["s"] < touchdown:
			f["alt"] = maxf(0.0, (touchdown - f["s"]) * tan(deg_to_rad(3.0)))
			pitch = deg_to_rad(2.5)
		else:
			f["alt"] = 0.0
			f["v"] = maxf(f["v"] - 2.6 * dt, 14.0)
		if f["s"] > f["len"] - 200.0 or (f["s"] > touchdown and f["v"] <= 14.0):
			return false
	f["s"] += f["v"] * dt
	var p: Vector2 = f["a"] + f["dir"] * f["s"]
	var gh := 0.0
	if terrain and terrain.contains(p.x, p.y):
		gh = maxf(terrain.height(p.x, p.y), 0.0) if f["alt"] <= 0.0 else 0.0
	var node: Node3D = f["node"]
	var back := Vector3(-f["dir"].x, 0, -f["dir"].y)
	var x := Vector3.UP.cross(back).normalized()
	var basis := Basis(x, Vector3.UP, back).rotated(x, pitch)
	node.transform = Transform3D(basis, Vector3(p.x, gh + f["alt"], p.y))
	var gear := node.get_node_or_null("Gear")
	if gear:
		gear.visible = f["alt"] < 300.0
	return true
