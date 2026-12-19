class_name AircraftModel
## Procedural airliner. Nose points to -Z, origin on the ground under the
## fuselage centre. spec comes from Schedule.aircraft_for(), livery from Schedule.AIRLINES.

static var _mesh_cache := {}
static var _mat: StandardMaterial3D


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = MeshBuf.vertex_color_material(true, 0.35)
		_mat.metallic = 0.15
	return _mat


static func dims(spec: Dictionary) -> Dictionary:
	var L: float = spec["length"]
	var R: float = spec["radius"]
	var gear := 1.3 if spec.get("body", "wide") == "narrow" else 1.9
	var axis := R + gear
	return {"length": L, "radius": R, "axis": axis, "floor": axis - 0.42 * R,
			"span": spec["span"], "nose_z": -L * 0.5, "door_z": -L * 0.5 + L * 0.13}


static func build(spec: Dictionary, livery: Dictionary, with_gear := true, with_name := true) -> Node3D:
	var key := "%s|%s|%s|%s" % [spec["type"], livery.get("code", ""), with_gear, livery.get("tail", Color.WHITE)]
	var parts: Dictionary = _mesh_cache.get(key, {})
	if parts.is_empty():
		parts = _build_meshes(spec, livery, with_gear)
		_mesh_cache[key] = parts
	var root := Node3D.new()
	root.name = "Aircraft"
	for part_name in parts:
		var mi := MeshInstance3D.new()
		mi.name = part_name
		mi.mesh = parts[part_name]
		root.add_child(mi)
	if with_name and livery.has("name"):
		var d := dims(spec)
		for side in [-1, 1]:
			var lb := Label3D.new()
			lb.text = livery["name"]
			lb.font_size = 96
			lb.pixel_size = 0.012 * d["radius"] / 2.9
			lb.modulate = livery["tail"]
			lb.outline_size = 0
			lb.double_sided = false
			lb.position = Vector3(side * (d["radius"] + 0.03), d["axis"] + d["radius"] * 0.42, -d["length"] * 0.12)
			lb.rotation.y = PI / 2 * side
			lb.name = "Name%d" % side
			root.add_child(lb)
	return root


static func collision(spec: Dictionary) -> StaticBody3D:
	var d := dims(spec)
	var body := StaticBody3D.new()
	body.name = "AircraftBody"
	var fus := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(d["radius"] * 2.0, d["radius"] * 2.0, d["length"] * 0.95)
	fus.shape = b
	fus.position = Vector3(0, d["axis"], 0)
	body.add_child(fus)
	var wing := CollisionShape3D.new()
	var wb := BoxShape3D.new()
	wb.size = Vector3(d["span"] * 0.9, 0.8, d["length"] * 0.14)
	wing.shape = wb
	wing.position = Vector3(0, d["axis"] - d["radius"] * 0.3, d["length"] * 0.04)
	body.add_child(wing)
	return body


# --------------------------------------------------------------------------- mesh building
static func _hexa(mb: MeshBuf, p: Array, col: Color) -> void:
	mb.quad(p[0], p[2], p[6], p[4], col)
	mb.quad(p[1], p[5], p[7], p[3], col)
	mb.quad(p[0], p[4], p[5], p[1], col)
	mb.quad(p[2], p[3], p[7], p[6], col)
	mb.quad(p[0], p[1], p[3], p[2], col)
	mb.quad(p[4], p[6], p[7], p[5], col)


## A tapered slab: root (centre, chord along z) to tip, given thickness.
## root_le/tip_le are leading-edge points; chords run towards +z.
static func _slab(mb: MeshBuf, root_le: Vector3, root_chord: float, tip_le: Vector3, tip_chord: float,
		root_th: float, tip_th: float, col: Color, thick_axis := Vector3.UP) -> void:
	var tr := thick_axis * root_th * 0.5
	var tt := thick_axis * tip_th * 0.5
	var rte := root_le + Vector3(0, 0, root_chord)
	var tte := tip_le + Vector3(0, 0, tip_chord)
	# bit0 = tip, bit1 = top, bit2 = trailing edge
	var p := [root_le - tr, tip_le - tt, root_le + tr, tip_le + tt,
			rte - tr * 0.3, tte - tt * 0.3, rte + tr * 0.3, tte + tt * 0.3]
	_hexa(mb, p, col)


static func _build_meshes(spec: Dictionary, liv: Dictionary, with_gear: bool) -> Dictionary:
	var d := dims(spec)
	var L: float = d["length"]
	var R: float = d["radius"]
	var axis: float = d["axis"]
	var span: float = d["span"]
	var body_col: Color = liv.get("body", Color(0.95, 0.95, 0.96))
	var tail_col: Color = liv.get("tail", Color(0.2, 0.3, 0.6))
	var stripe_col: Color = liv.get("stripe", Color(0.8, 0.2, 0.2))
	var belly_col := body_col.darkened(0.18)
	var window_col := Color(0.08, 0.1, 0.14)
	var grey := Color(0.72, 0.74, 0.77)
	var dark := Color(0.12, 0.12, 0.13)

	# ---- fuselage (lathe)
	var fus := MeshBuf.new()
	var angles := []
	for a in range(0, 360, 15):
		angles.append(float(a))
	for a in [-12.0, -4.0, 3.0, 10.0]:
		angles.append(fposmod(a, 360.0))
		angles.append(fposmod(180.0 - a, 360.0))
	angles.sort()
	var uniq := []
	for a in angles:
		if uniq.is_empty() or absf(a - uniq[uniq.size() - 1]) > 0.5:
			uniq.append(a)
	angles = uniq
	var stations := []
	for i in 13:
		stations.append(0.1 * pow(float(i) / 12.0, 0.7))
	for i in range(1, 9):
		stations.append(0.1 + 0.62 * float(i) / 8.0)
	for i in range(1, 11):
		stations.append(0.72 + 0.28 * float(i) / 10.0)
	var rings := []
	for t in stations:
		var r := R
		var cy := axis
		if t < 0.1:
			var u: float = (0.1 - t) / 0.1
			r = R * sqrt(maxf(0.0, 1.0 - u * u)) * 0.98 + R * 0.02
			cy = axis - 0.22 * R * u * u
		elif t > 0.72:
			var u2: float = (t - 0.72) / 0.28
			r = R * (1.0 - 0.86 * pow(u2, 1.2))
			cy = axis + R * 0.58 * u2
		rings.append({"z": -L * 0.5 + t * L, "r": r, "cy": cy, "t": t})
	for si in rings.size() - 1:
		var A: Dictionary = rings[si]
		var B: Dictionary = rings[si + 1]
		var tm: float = (A["t"] + B["t"]) * 0.5
		for ai in angles.size():
			var a0 := deg_to_rad(angles[ai])
			var a1 := deg_to_rad(angles[(ai + 1) % angles.size()] + (360.0 if ai == angles.size() - 1 else 0.0))
			var am := (a0 + a1) * 0.5
			var s := sin(am)
			var col := body_col
			if s < -0.42:
				col = belly_col
			if tm > 0.11 and tm < 0.76:
				if s > 0.05 and s < 0.18:
					col = window_col if fmod(tm * L, 1.0) < 0.55 or tm < 0.14 else body_col
				elif s > -0.22 and s < -0.06:
					col = stripe_col
			if tm < 0.075 and tm > 0.045 and s > 0.2 and s < 0.62:
				col = window_col
			if tm > 0.8 and s > 0.0:
				col = tail_col.lerp(body_col, 0.15) if tm > 0.9 else col
			var c0 := Vector3(cos(a0), sin(a0), 0)
			var c1 := Vector3(cos(a1), sin(a1), 0)
			var p00: Vector3 = Vector3(0, A["cy"], A["z"]) + c0 * A["r"]
			var p01: Vector3 = Vector3(0, A["cy"], A["z"]) + c1 * A["r"]
			var p10: Vector3 = Vector3(0, B["cy"], B["z"]) + c0 * B["r"]
			var p11: Vector3 = Vector3(0, B["cy"], B["z"]) + c1 * B["r"]
			var slope: float = (B["r"] - A["r"]) / maxf(absf(B["z"] - A["z"]), 0.001)
			var n0 := Vector3(c0.x, c0.y, -slope).normalized()
			var n1 := Vector3(c1.x, c1.y, -slope).normalized()
			fus.tri_n(p00, p11, p01, n0, n1, n1, col)
			fus.tri_n(p00, p10, p11, n0, n0, n1, col)
	# close the tail cone
	var last: Dictionary = rings[rings.size() - 1]
	for ai in angles.size():
		var a0 := deg_to_rad(angles[ai])
		var a1 := deg_to_rad(angles[(ai + 1) % angles.size()])
		var c := Vector3(0, last["cy"], last["z"])
		fus.tri(c, c + Vector3(cos(a1), sin(a1), 0) * last["r"], c + Vector3(cos(a0), sin(a0), 0) * last["r"], body_col)

	# ---- wings, stabilisers, engines
	var wings := MeshBuf.new()
	var semi := span * 0.5
	var root_chord := L * 0.19
	var tip_chord := root_chord * 0.24
	var sweep := tan(deg_to_rad(30.0))
	var wing_y := axis - R * 0.5
	var root_z := -L * 0.08
	var dihedral := tan(deg_to_rad(5.5))
	for side in [-1.0, 1.0]:
		var root_le := Vector3(side * R * 0.7, wing_y, root_z)
		var tip_le := Vector3(side * semi, wing_y + (semi - R) * dihedral, root_z + (semi - R) * sweep)
		_slab(wings, root_le, root_chord, tip_le, tip_chord, root_chord * 0.1, tip_chord * 0.1, grey)
		# winglet
		var wl_base := tip_le + Vector3(0, 0, tip_chord * 0.1)
		_slab(wings, wl_base, tip_chord * 0.8, wl_base + Vector3(side * 0.4, 2.2 * R / 2.9, 1.6), tip_chord * 0.4, 0.25, 0.12, tail_col, Vector3(1, 0, 0))
		# engine
		var ex: float = side * semi * 0.34
		var le_z := root_z + (absf(ex) - R * 0.7) * sweep
		var er := maxf(1.0, L * 0.024)
		var elen := L * 0.085
		var ey := wing_y + (absf(ex) - R) * dihedral - er - 0.25
		var exf := Transform3D(Basis.IDENTITY, Vector3(ex, ey, le_z - elen * 0.55))
		wings.cylinder(exf, er, er * 0.8, 0.0, elen, grey.darkened(0.1), 16, false)
		wings.cylinder(exf, er * 0.95, er * 0.95, 0.05, 0.25, dark, 16, true)
		wings.cylinder(exf, er * 0.6, er * 0.35, elen, elen + er * 0.9, dark.lightened(0.25), 12, true)
		# pylon
		wings.box(Vector3(ex, ey + er * 0.9, le_z + elen * 0.1), Vector3(0.35, er * 0.9, elen * 0.7), grey)
		# horizontal stabiliser
		var hs_root := Vector3(side * R * 0.25, axis + R * 0.35, L * 0.38)
		var hs_semi := span * 0.17
		var hs_tip := Vector3(side * hs_semi, hs_root.y + hs_semi * 0.08, hs_root.z + hs_semi * 0.6)
		_slab(wings, hs_root, L * 0.1, hs_tip, L * 0.035, 0.5, 0.15, body_col)

	# ---- fin
	var fin := MeshBuf.new()
	var fin_root := Vector3(0, axis + R * 0.55, L * 0.27)
	var fin_h := L * 0.17
	var fin_tip := Vector3(0, fin_root.y + fin_h, fin_root.z + fin_h * 0.85)
	_slab(fin, fin_root, L * 0.17, fin_tip, L * 0.07, 0.7, 0.25, tail_col, Vector3(1, 0, 0))

	# ---- landing gear
	var gear := MeshBuf.new()
	if with_gear:
		var fus_bottom := axis - R
		var nose_z := -L * 0.4
		gear.box(Vector3(0, fus_bottom * 0.5, nose_z), Vector3(0.25, fus_bottom, 0.25), grey)
		gear.box(Vector3(0, 0.45, nose_z), Vector3(0.7, 0.9, 0.9), dark)
		for side in [-1.0, 1.0]:
			var gx: float = side * R * 0.85
			var gz := root_z + root_chord * 0.7
			gear.box(Vector3(gx, (wing_y) * 0.5, gz), Vector3(0.35, wing_y, 0.35), grey)
			gear.box(Vector3(gx, 0.6, gz), Vector3(1.4, 1.2, 2.6), dark)

	var out := {
		"Body": fus.to_mesh(material()),
		"Wings": wings.to_mesh(material()),
		"Fin": fin.to_mesh(material()),
	}
	if with_gear:
		out["Gear"] = gear.to_mesh(material())
	return out
