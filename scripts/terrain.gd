class_name Terrain
## Height grid around an airport (from AWS Terrain Tiles, flattened at the airfield).
## Heights are metres relative to the airfield; the airfield itself is at y = 0.

var grid := 0
var radius := 0.0
var cell := 1.0
var h := PackedFloat32Array()
var sea_y := 0.0


func _init(data: Dictionary) -> void:
	var t: Dictionary = data.get("terrain", {})
	grid = int(t.get("grid", 2))
	radius = float(data.get("radius", 8000.0))
	cell = 2.0 * radius / float(grid - 1)
	h = PackedFloat32Array(t.get("heights", []))
	if h.size() != grid * grid:
		h.resize(grid * grid)
		h.fill(0.0)
	sea_y = -float(data.get("elevation", 0.0))
	# Elevation tiles often give the open sea as ~0 m (void fill) instead of a sea floor.
	# Sink those samples so the sea surface covers them (atolls such as Tarawa need this).
	for k in h.size():
		if h[k] - sea_y <= 0.5:
			h[k] = minf(h[k], sea_y - 3.0)


func at(i: int, j: int) -> float:
	return h[clampi(j, 0, grid - 1) * grid + clampi(i, 0, grid - 1)]


## Exact height of the rendered terrain surface (same triangulation as the mesh).
func height(x: float, z: float) -> float:
	var fx := clampf((x + radius) / cell, 0.0, grid - 1.001)
	var fz := clampf((z + radius) / cell, 0.0, grid - 1.001)
	var i := int(fx)
	var j := int(fz)
	var ax := fx - i
	var az := fz - j
	var h00 := at(i, j)
	var h10 := at(i + 1, j)
	var h01 := at(i, j + 1)
	var h11 := at(i + 1, j + 1)
	if ax >= az:
		return h00 + (h10 - h00) * ax + (h11 - h10) * az
	return h00 + (h11 - h01) * ax + (h01 - h00) * az


func contains(x: float, z: float, margin := 0.0) -> bool:
	return absf(x) < radius - margin and absf(z) < radius - margin


func build_mesh(mat: Material) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(grid * grid)
	norms.resize(grid * grid)
	uvs.resize(grid * grid)
	for j in grid:
		for i in grid:
			var k := j * grid + i
			var x := -radius + i * cell
			var z := -radius + j * cell
			verts[k] = Vector3(x, h[k], z)
			var dx := at(i + 1, j) - at(i - 1, j)
			var dz := at(i, j + 1) - at(i, j - 1)
			norms[k] = Vector3(-dx, 2.0 * cell, -dz).normalized()
			uvs[k] = Vector2(float(i) / (grid - 1), float(j) / (grid - 1))
	var idx := PackedInt32Array()
	idx.resize((grid - 1) * (grid - 1) * 6)
	var n := 0
	for j in grid - 1:
		for i in grid - 1:
			var v00 := j * grid + i
			var v10 := v00 + 1
			var v01 := v00 + grid
			var v11 := v01 + 1
			idx[n] = v00; idx[n + 1] = v10; idx[n + 2] = v11
			idx[n + 3] = v00; idx[n + 4] = v11; idx[n + 5] = v01
			n += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	# collision from the very same triangles
	var faces := PackedVector3Array()
	faces.resize(idx.size())
	for q in idx.size():
		faces[q] = verts[idx[q]]
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	mi.add_child(body)
	return mi
