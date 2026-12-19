class_name Props
## CC0 Poly Haven models from assets/models/<id>/<id>.gltf (see assets/CREDITS.md),
## drawn with MultiMeshes so hundreds of copies are cheap. Copies are grouped into
## square chunks that are hidden beyond `vis_end` metres.

## Poly Pizza models ("pp/<name>", assets/pp/<name>.glb) come in all scales:
## they are resized so that their length (x/z, metres) or height (h) is real.
const FIT := {
	"pp/car_sedan": {"len": 4.6}, "pp/car_compact": {"len": 3.9}, "pp/car_suv": {"len": 4.7},
	"pp/car_pickup": {"len": 5.3}, "pp/car_hatchback": {"len": 4.1}, "pp/car_stationwagon": {"len": 4.7},
	"pp/car_taxi": {"len": 4.7}, "pp/car_taxi_b": {"len": 4.7}, "pp/car_police": {"len": 4.8},
	"pp/car_police_b": {"len": 4.8}, "pp/car_truck": {"len": 7.5}, "pp/car_sports": {"len": 4.4},
	"pp/traffic_cone": {"h": 0.7}, "pp/traffic_barrier": {"h": 1.0}, "pp/bollard": {"h": 1.0},
	"pp/fire_hydrant": {"h": 0.8}, "pp/traffic_light": {"h": 5.0}, "pp/metal_fence": {"h": 2.4},
	"pp/flag": {"h": 9.0}, "pp/trashcan_large": {"h": 1.1}, "pp/dumpster": {"h": 1.5}, "pp/bench_park": {"len": 1.8},
	"pp/palm_a": {"h": 9.0}, "pp/palm_b": {"h": 11.0}, "pp/palm_c": {"h": 8.0}, "pp/palm_d": {"h": 10.0},
	"pp/bag_suitcase": {"h": 0.68}, "pp/bag_backpack": {"h": 0.5}, "pp/bag_duffel": {"len": 0.65}, "pp/bag_briefcase": {"len": 0.45},
}

static var _cache := {}


static func path(id: String) -> String:
	if id.begins_with("pp/"):
		return "res://assets/pp/%s.glb" % id.substr(3)
	return "res://assets/models/%s/%s.gltf" % [id, id]


static func has(id: String) -> bool:
	return ResourceLoader.exists(path(id))


## [[Mesh, Transform3D], ...] for every mesh in the model, relative to its root.
static func parts(id: String) -> Array:
	if _cache.has(id):
		return _cache[id]
	var out := []
	if has(id):
		var scene: PackedScene = load(path(id))
		var inst := scene.instantiate()
		_collect(inst, Transform3D.IDENTITY, out)
		inst.free()
		if FIT.has(id) and not out.is_empty():
			var box: AABB = (out[0][1] as Transform3D) * (out[0][0] as Mesh).get_aabb()
			for q in out:
				box = box.merge((q[1] as Transform3D) * (q[0] as Mesh).get_aabb())
			var f: Dictionary = FIT[id]
			var k := 1.0
			if f.has("len"):
				k = float(f["len"]) / maxf(box.size.x, box.size.z)
			else:
				k = float(f["h"]) / box.size.y
			# scale, stand it on y = 0 and centre it
			var c := box.get_center() * k
			var fix := Transform3D(Basis.from_scale(Vector3.ONE * k), Vector3(-c.x, -box.position.y * k, -c.z))
			for q in out:
				q[1] = fix * (q[1] as Transform3D)
	_cache[id] = out
	return out


static func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out.append([(n as MeshInstance3D).mesh, t])
	for c in n.get_children():
		_collect(c, t, out)


## Height of the model (metres), handy for placing things on top of it.
static func size(id: String) -> Vector3:
	var box := AABB()
	var first := true
	for p in parts(id):
		var a: AABB = p[1] * (p[0] as Mesh).get_aabb()
		box = a if first else box.merge(a)
		first = false
	return box.size


static func place(root: Node, id: String, xforms: Array, vis_end := 0.0, chunk := 0.0, shadows := true) -> void:
	var ps := parts(id)
	if ps.is_empty() or xforms.is_empty():
		return
	var groups := {}
	for xf in xforms:
		var key := Vector2i.ZERO
		if chunk > 0.0:
			key = Vector2i(floori(xf.origin.x / chunk), floori(xf.origin.z / chunk))
		groups.get_or_add(key, []).append(xf)
	for key in groups:
		var list: Array = groups[key]
		for p in ps:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = p[0]
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i, (list[i] as Transform3D) * (p[1] as Transform3D))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Prop_" + id
			mmi.multimesh = mm
			if vis_end > 0.0:
				mmi.visibility_range_end = vis_end
				mmi.visibility_range_end_margin = vis_end * 0.1
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if not shadows:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mmi)
