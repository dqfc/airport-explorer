class_name MeshBuf
## Small helper for building ArrayMeshes out of coloured triangles.
## Triangles are given clockwise as seen from their front side (Godot's convention).

var verts := PackedVector3Array()
var norms := PackedVector3Array()
var cols := PackedColorArray()
var uvs := PackedVector2Array()


func is_empty() -> bool:
	return verts.is_empty()


func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, uva := Vector2.ZERO, uvb := Vector2.ZERO, uvc := Vector2.ZERO) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	verts.append(a); verts.append(b); verts.append(c)
	norms.append(n); norms.append(n); norms.append(n)
	cols.append(col); cols.append(col); cols.append(col)
	uvs.append(uva); uvs.append(uvb); uvs.append(uvc)


## Triangle with explicit per-vertex normals (for smooth shapes).
func tri_n(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	verts.append(a); verts.append(b); verts.append(c)
	norms.append(na); norms.append(nb); norms.append(nc)
	cols.append(col); cols.append(col); cols.append(col)
	uvs.append(Vector2.ZERO); uvs.append(Vector2.ZERO); uvs.append(Vector2.ZERO)


## Quad a-b-c-d, clockwise seen from the front.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, uv0 := Vector2.ZERO, uv1 := Vector2.ZERO, uv2 := Vector2.ZERO, uv3 := Vector2.ZERO) -> void:
	tri(a, b, c, col, uv0, uv1, uv2)
	tri(a, c, d, col, uv0, uv2, uv3)


## Axis-aligned (in `basis`) box centred at `center`.
func box(center: Vector3, size: Vector3, col: Color, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	var p := []
	for i in 8:
		var o := Vector3(h.x if (i & 1) else -h.x, h.y if (i & 2) else -h.y, h.z if (i & 4) else -h.z)
		p.append(center + basis * o)
	# faces: -x, +x, -y, +y, -z, +z (clockwise from outside)
	quad(p[0], p[2], p[6], p[4], col)  # -x
	quad(p[1], p[5], p[7], p[3], col)  # +x
	quad(p[0], p[4], p[5], p[1], col)  # -y
	quad(p[2], p[3], p[7], p[6], col)  # +y
	quad(p[0], p[1], p[3], p[2], col)  # -z
	quad(p[4], p[6], p[7], p[5], col)  # +z


## Box spanning from point a to point b (centre line), with width and height.
func beam(a: Vector3, b: Vector3, width: float, height: float, col: Color) -> void:
	var d := b - a
	var L := d.length()
	if L < 0.01:
		return
	var z := d / L
	var up := Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(z).normalized()
	var y := z.cross(x)
	box((a + b) * 0.5, Vector3(width, height, L), col, Basis(x, y, z))


## Cylinder along local Z from z0 to z1 in `xf` space.
func cylinder(xf: Transform3D, r0: float, r1: float, z0: float, z1: float, col: Color, seg: int = 12, caps := true) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var c0 := Vector3(cos(a0), sin(a0), 0)
		var c1 := Vector3(cos(a1), sin(a1), 0)
		var p00 := xf * (c0 * r0 + Vector3(0, 0, z0))
		var p01 := xf * (c1 * r0 + Vector3(0, 0, z0))
		var p10 := xf * (c0 * r1 + Vector3(0, 0, z1))
		var p11 := xf * (c1 * r1 + Vector3(0, 0, z1))
		var n0 := (xf.basis * c0).normalized()
		var n1 := (xf.basis * c1).normalized()
		tri_n(p00, p11, p01, n0, n1, n1, col)
		tri_n(p00, p10, p11, n0, n0, n1, col)
		if caps:
			tri(xf * Vector3(0, 0, z0), p00, p01, col)
			tri(xf * Vector3(0, 0, z1), p11, p10, col)


## Flat polygon (Vector2 x,z) at height y, facing up. Returns false if it could not be triangulated.
func polygon(poly: PackedVector2Array, y: float, col: Color, height_fn := Callable(), uv_scale := 0.0) -> bool:
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		return false
	for i in range(0, idx.size(), 3):
		var pa := poly[idx[i]]
		var pb := poly[idx[i + 1]]
		var pc := poly[idx[i + 2]]
		var ya := y
		var yb := y
		var yc := y
		if height_fn.is_valid():
			ya += height_fn.call(pa.x, pa.y)
			yb += height_fn.call(pb.x, pb.y)
			yc += height_fn.call(pc.x, pc.y)
		var a := Vector3(pa.x, ya, pa.y)
		var b := Vector3(pb.x, yb, pb.y)
		var c := Vector3(pc.x, yc, pc.y)
		# make it face up whatever the winding
		if (c - a).cross(b - a).y < 0.0:
			var t := b; b = c; c = t
			var tp := pb; pb = pc; pc = tp
		tri(a, b, c, col, pa * uv_scale, pb * uv_scale, pc * uv_scale)
	return true


## Ribbon along a 2D polyline (x,z) of given width. `height_fn(x, z)` gives ground height.
## Segments are subdivided every `step` metres so the ribbon follows the terrain.
func ribbon(pts: PackedVector2Array, width: float, y_off: float, col: Color, height_fn := Callable(), step := 0.0, uv_v_scale := 0.0) -> void:
	var uv_len := uv_v_scale > 0.0
	if pts.size() < 2:
		return
	var p := pts
	if step > 0.0:
		p = PackedVector2Array()
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var n := maxi(1, int(ceil(a.distance_to(b) / step)))
			for k in n:
				p.append(a.lerp(b, float(k) / n))
		p.append(pts[pts.size() - 1])
	var hw := width * 0.5
	var lefts := PackedVector3Array()
	var rights := PackedVector3Array()
	var dist := PackedFloat32Array()
	var acc := 0.0
	for i in p.size():
		var dir: Vector2
		if i == 0:
			dir = (p[1] - p[0])
		elif i == p.size() - 1:
			dir = (p[i] - p[i - 1])
		else:
			var d0 := (p[i] - p[i - 1]).normalized()
			var d1 := (p[i + 1] - p[i]).normalized()
			dir = d0 + d1
			if dir.length_squared() < 1e-6:
				dir = d1
		dir = dir.normalized()
		var nrm := Vector2(-dir.y, dir.x)
		var scale := 1.0
		if i > 0 and i < p.size() - 1:
			var d0 := (p[i] - p[i - 1]).normalized()
			var c := nrm.dot(Vector2(-d0.y, d0.x))
			scale = clampf(1.0 / maxf(c, 0.3), 1.0, 2.5)
		var l2 := p[i] + nrm * hw * scale
		var r2 := p[i] - nrm * hw * scale
		var yl := y_off
		var yr := y_off
		if height_fn.is_valid():
			yl += height_fn.call(l2.x, l2.y)
			yr += height_fn.call(r2.x, r2.y)
			var yc: float = y_off + height_fn.call(p[i].x, p[i].y)
			yl = maxf(yl, yc)
			yr = maxf(yr, yc)
		if i > 0:
			acc += p[i].distance_to(p[i - 1])
		lefts.append(Vector3(l2.x, yl, l2.y))
		rights.append(Vector3(r2.x, yr, r2.y))
		dist.append(acc)
	for i in p.size() - 1:
		var a := lefts[i]
		var b := lefts[i + 1]
		var c := rights[i + 1]
		var d := rights[i]
		var u0 := Vector2(0, dist[i] * uv_v_scale) if uv_len else Vector2.ZERO
		var u1 := Vector2(0, dist[i + 1] * uv_v_scale) if uv_len else Vector2.ZERO
		var u2 := Vector2(1, dist[i + 1] * uv_v_scale) if uv_len else Vector2.ZERO
		var u3 := Vector2(1, dist[i] * uv_v_scale) if uv_len else Vector2.ZERO
		if (c - a).cross(b - a).y < 0.0:
			quad(a, d, c, b, col, u0, u3, u2, u1)
		else:
			quad(a, b, c, d, col, u0, u1, u2, u3)


func to_mesh(mat: Material = null, mesh: ArrayMesh = null) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if mat:
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


func to_instance(mat: Material, name := "Mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = to_mesh(mat)
	return mi


## Collision shape made from these triangles.
func to_trimesh_body(name := "Collision") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name
	if verts.is_empty():
		return body
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(verts)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return body


static func vertex_color_material(cull_off := false, roughness := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = roughness
	if cull_off:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
