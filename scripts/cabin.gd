class_name Cabin
## Builds a walkable passenger cabin that lines up with AircraftModel.
## Cabin frame: floor at y = 0, nose towards -Z, same z as the aircraft model.

var node: Node3D
var seats := {}          # "23A" -> Vector3 seat position (floor level)
var z_front := 0.0
var z_back := 0.0
var half_floor := 2.0
var aisle_x: Array = []
var screen_label: Label3D
var belt_label: Label3D
var lights: Array = []
var row_pitch := 0.8
var bin_y := 2.2


func build(spec: Dictionary, livery: Dictionary) -> Node3D:
	var d := AircraftModel.dims(spec)
	var L: float = d["length"]
	var R: float = d["radius"]
	var Ri := R - 0.14
	var yax: float = d["axis"] - d["floor"]
	z_front = -L * 0.5 + L * 0.13
	z_back = -L * 0.5 + L * 0.68
	half_floor = sqrt(Ri * Ri - yax * yax)
	node = Node3D.new()
	node.name = "Cabin"
	var wall := MeshBuf.new()
	var glass := MeshBuf.new()
	var mb := MeshBuf.new()
	var wide: bool = spec.get("body", "wide") == "wide"
	var rows: int = spec.get("rows", 30)
	var pitch := (z_back - z_front - 4.0) / float(rows)
	row_pitch = pitch
	var first_row_z := z_front + 2.6

	# ---- hull with window openings
	var th_floor := asin(-yax / Ri)
	var w0 := asin(clampf((0.88 - yax) / Ri, -1.0, 1.0))
	var w1 := asin(clampf((1.36 - yax) / Ri, -1.0, 1.0))
	var thetas := []
	var a := th_floor
	while a < PI - th_floor:
		thetas.append(a)
		a += deg_to_rad(9.0)
	thetas.append(PI - th_floor)
	for extra in [w0, w1, PI - w0, PI - w1]:
		thetas.append(extra)
	thetas.sort()
	var tz := [z_front, z_back]
	var windows := []
	for r in rows:
		var zc := first_row_z + (float(r) + 0.15) * pitch
		windows.append([zc - 0.17, zc + 0.17])
		tz.append(zc - 0.17)
		tz.append(zc + 0.17)
	tz.sort()
	var in_band := func(t0: float, t1: float) -> bool:
		var m := (t0 + t1) * 0.5
		return (m > w0 and m < w1) or (m > PI - w1 and m < PI - w0)
	var in_window := func(z0: float, z1: float) -> bool:
		var m := (z0 + z1) * 0.5
		for wz in windows:
			if m > wz[0] and m < wz[1]:
				return true
		return false
	var pt := func(t: float, z: float) -> Vector3:
		return Vector3(Ri * cos(t), yax + Ri * sin(t), z)
	var panel := Color(0.93, 0.93, 0.91)
	for i in thetas.size() - 1:
		var t0: float = thetas[i]
		var t1: float = thetas[i + 1]
		if t1 - t0 < 1e-4:
			continue
		var band: bool = in_band.call(t0, t1)
		var col := panel if (t0 + t1) * 0.5 > th_floor + 0.25 else Color(0.55, 0.57, 0.6)
		for j in tz.size() - 1:
			var z0: float = tz[j]
			var z1: float = tz[j + 1]
			if z1 - z0 < 1e-4:
				continue
			var q := [pt.call(t0, z0), pt.call(t1, z0), pt.call(t1, z1), pt.call(t0, z1)]
			if band and in_window.call(z0, z1):
				glass.quad(q[0], q[1], q[2], q[3], Color.WHITE)
			else:
				wall.quad(q[0], q[1], q[2], q[3], col)
	# window surrounds (slightly darker reveal)
	for wz in windows:
		for side in [1.0, -1.0]:
			var x: float = side * (Ri * cos(w0) - 0.02)
			wall.box(Vector3(x, (yax + Ri * sin(w0)) - 0.04, (wz[0] + wz[1]) * 0.5), Vector3(0.06, 0.05, 0.42), Color(0.75, 0.75, 0.74))
	# bulkheads
	for zb in [z_front, z_back]:
		var outline := PackedVector2Array()
		var steps := 24
		for k in steps + 1:
			var t := th_floor + (PI - 2.0 * th_floor) * float(k) / steps
			outline.append(Vector2(Ri * cos(t), yax + Ri * sin(t)))
		var idx := Geometry2D.triangulate_polygon(outline)
		for k in range(0, idx.size(), 3):
			wall.tri(Vector3(outline[idx[k]].x, outline[idx[k]].y, zb), Vector3(outline[idx[k + 1]].x, outline[idx[k + 1]].y, zb),
				Vector3(outline[idx[k + 2]].x, outline[idx[k + 2]].y, zb), Color(0.82, 0.8, 0.78))
	# floor
	var carpet := MeshBuf.new()
	var seat_mb := MeshBuf.new()
	carpet.box(Vector3(0, -0.05, (z_front + z_back) * 0.5), Vector3(half_floor * 2.0, 0.1, z_back - z_front), Color(0.55, 0.6, 0.8))

	# ---- seats
	var layout: Array
	var seat_w := 0.47
	var aisle := 0.56
	if wide:
		layout = [["A", "B"], ["D", "E", "F", "G"], ["J", "K"]]
	else:
		layout = [["A", "B", "C"], ["D", "E", "F"]]
	var total := 0.0
	for g in layout:
		total += g.size() * seat_w
	total += (layout.size() - 1) * aisle
	var xs := {}
	var x := -total * 0.5 + seat_w * 0.5
	for gi in layout.size():
		for s in layout[gi]:
			xs[s] = x
			x += seat_w
		if gi < layout.size() - 1:
			aisle_x.append(x - seat_w * 0.5 + aisle * 0.5)
			x += aisle - seat_w + seat_w
	var fabric: Color = livery.get("tail", Color(0.2, 0.3, 0.6)).darkened(0.25)
	var body := StaticBody3D.new()
	body.name = "CabinBody"
	node.add_child(body)
	for r in rows:
		var zr := first_row_z + (float(r) + 0.5) * pitch
		var row_no := r + 1 + (1 if r >= 12 else 0)  # airlines skip row 13
		for s in xs:
			var sx: float = xs[s]
			seats["%d%s" % [row_no, s]] = Vector3(sx, 0, zr)
			seat_mb.box(Vector3(sx, 0.45, zr), Vector3(seat_w - 0.04, 0.13, 0.48), fabric)
			seat_mb.box(Vector3(sx, 0.92, zr + 0.25), Vector3(seat_w - 0.04, 0.85, 0.1), fabric, Basis(Vector3.RIGHT, 0.12))
			mb.box(Vector3(sx, 1.28, zr + 0.28), Vector3(seat_w - 0.1, 0.16, 0.12), Color(0.85, 0.85, 0.85), Basis(Vector3.RIGHT, 0.12))
			mb.box(Vector3(sx, 0.95, zr + 0.315), Vector3(0.22, 0.14, 0.01), Color(0.05, 0.08, 0.15), Basis(Vector3.RIGHT, 0.12))
			mb.box(Vector3(sx, 0.2, zr), Vector3(0.06, 0.4, 0.3), Color(0.3, 0.3, 0.32))
		for g in layout:
			var gx0: float = xs[g[0]] - seat_w * 0.5
			var gx1: float = xs[g[g.size() - 1]] + seat_w * 0.5
			for ax in [gx0, gx1]:
				mb.box(Vector3(ax, 0.62, zr), Vector3(0.05, 0.08, 0.45), Color(0.3, 0.3, 0.32))
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(gx1 - gx0, 1.2, 0.55)
			cs.shape = bs
			cs.position = Vector3((gx0 + gx1) * 0.5, 0.6, zr + 0.05)
			body.add_child(cs)
	# overhead bins and lights
	bin_y = minf(yax + Ri * 0.62, 2.25)
	for side in [-1.0, 1.0]:
		var bx: float = side * (half_floor - 0.55)
		mb.box(Vector3(bx, bin_y, (z_front + z_back) * 0.5), Vector3(0.75, 0.45, z_back - z_front - 1.0), Color(0.9, 0.9, 0.9))
	if wide:
		mb.box(Vector3(0, bin_y + 0.1, (z_front + z_back) * 0.5), Vector3(1.6, 0.4, z_back - z_front - 6.0), Color(0.9, 0.9, 0.9))
	var strip := MeshBuf.new()
	for side in [-1.0, 1.0]:
		strip.box(Vector3(side * (half_floor - 0.95), bin_y + 0.3, (z_front + z_back) * 0.5), Vector3(0.05, 0.05, z_back - z_front - 1.0), Color(0.75, 0.85, 1.0))
	# galley at the front, toilets at the back
	mb.box(Vector3(0, 1.0, z_front + 0.6), Vector3(half_floor * 1.4, 2.0, 1.0), Color(0.7, 0.7, 0.72))
	mb.box(Vector3(-half_floor * 0.5, 1.0, z_back - 0.8), Vector3(1.1, 2.0, 1.4), Color(0.8, 0.8, 0.82))
	mb.box(Vector3(half_floor * 0.5, 1.0, z_back - 0.8), Vector3(1.1, 2.0, 1.4), Color(0.8, 0.8, 0.82))
	for c in [[Vector3(0, 1.0, z_front + 0.6), Vector3(half_floor * 1.4, 2.0, 1.0)], [Vector3(-half_floor * 0.5, 1.0, z_back - 0.8), Vector3(1.1, 2.0, 1.4)],
			[Vector3(half_floor * 0.5, 1.0, z_back - 0.8), Vector3(1.1, 2.0, 1.4)],
			[Vector3(0, -0.05, (z_front + z_back) * 0.5), Vector3(half_floor * 2.0, 0.1, z_back - z_front)],
			[Vector3(-half_floor - 0.1, 1.5, (z_front + z_back) * 0.5), Vector3(0.2, 3.0, z_back - z_front)],
			[Vector3(half_floor + 0.1, 1.5, (z_front + z_back) * 0.5), Vector3(0.2, 3.0, z_back - z_front)],
			[Vector3(0, 1.5, z_front - 0.1), Vector3(half_floor * 2.0, 3.0, 0.2)],
			[Vector3(0, 1.5, z_back + 0.1), Vector3(half_floor * 2.0, 3.0, 0.2)]]:
		var cs2 := CollisionShape3D.new()
		var bs2 := BoxShape3D.new()
		bs2.size = c[1]
		cs2.shape = bs2
		cs2.position = c[0]
		body.add_child(cs2)

	var wall_mat: Material = Mats.pbr("plastic", 0.8, true, true, 0.8, 0.25) if Mats.has_texture("plastic") else MeshBuf.vertex_color_material(true, 0.8)
	node.add_child(wall.to_instance(wall_mat, "Hull"))
	node.add_child(mb.to_instance(Mats.pbr("plastic", 0.8, true, false, 0.8, 0.25) if Mats.has_texture("plastic") else MeshBuf.vertex_color_material(false, 0.85), "Interior"))
	node.add_child(carpet.to_instance(Mats.pbr("carpet", 1.5, true) if Mats.has_texture("carpet") else MeshBuf.vertex_color_material(false, 0.95), "Carpet"))
	node.add_child(seat_mb.to_instance(Mats.pbr("seat_fabric", 7.0, true) if Mats.has_texture("seat_fabric") else MeshBuf.vertex_color_material(false, 0.9), "Seats"))
	var glass_mat := StandardMaterial3D.new()
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.albedo_color = Color(0.8, 0.9, 1.0, 0.08)
	glass_mat.roughness = 0.0
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var gi := glass.to_instance(glass_mat, "Windows")
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(gi)
	var strip_mat := StandardMaterial3D.new()
	strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strip_mat.vertex_color_use_as_albedo = true
	node.add_child(strip.to_instance(strip_mat, "LightStrips"))
	var n_lights := 5
	for k in n_lights:
		var ol := OmniLight3D.new()
		ol.position = Vector3(0, bin_y, lerpf(z_front + 2.0, z_back - 2.0, float(k) / (n_lights - 1)))
		ol.omni_range = 8.0
		ol.light_energy = 0.7
		ol.light_color = Color(1.0, 0.96, 0.9)
		ol.shadow_enabled = false
		node.add_child(ol)
		lights.append(ol)
	# front screen and seatbelt sign
	screen_label = Label3D.new()
	screen_label.font_size = 28
	screen_label.pixel_size = 0.0035
	screen_label.position = Vector3(0, 1.75, z_front + 1.12)
	screen_label.modulate = Color(0.85, 0.95, 1.0)
	screen_label.outline_size = 0
	screen_label.double_sided = false
	var scr := MeshBuf.new()
	scr.box(Vector3(0, 1.75, z_front + 1.1), Vector3(1.6, 0.9, 0.03), Color(0.02, 0.04, 0.08))
	node.add_child(scr.to_instance(strip_mat, "Screen"))
	node.add_child(screen_label)
	belt_label = Label3D.new()
	belt_label.font_size = 24
	belt_label.pixel_size = 0.004
	belt_label.text = "FASTEN SEAT BELT"
	belt_label.position = Vector3(0, bin_y - 0.3, z_front + 3.0)
	belt_label.modulate = Color(1.0, 0.75, 0.2)
	node.add_child(belt_label)
	return node
