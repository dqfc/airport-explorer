class_name AirportBuilder
extends RefCounted
## Builds a 3D airport and its surroundings from the data in data/airports/<ICAO>.json.

signal progress(text: String)

const GROUND_TEX_SIZE := 4096
const CHUNK := 2000.0

const C_GRASS := Color(0.36, 0.46, 0.25)
const C_AIRFIELD := Color(0.45, 0.55, 0.32)
const C_ASPHALT := Color(0.16, 0.16, 0.17)
const C_TAXI := Color(0.24, 0.24, 0.25)
const C_APRON := Color(0.55, 0.55, 0.53)
const C_PARKING := Color(0.3, 0.3, 0.31)
const C_ROAD := Color(0.22, 0.22, 0.23)
const C_WHITE := Color(0.92, 0.92, 0.9)
const C_YELLOW := Color(0.93, 0.75, 0.1)
const C_WATER := Color(0.17, 0.33, 0.45)
const LANDUSE_COLORS := {
	"forest": Color(0.2, 0.33, 0.16), "wood": Color(0.2, 0.33, 0.16), "scrub": Color(0.33, 0.4, 0.22),
	"residential": Color(0.5, 0.49, 0.44), "industrial": Color(0.52, 0.5, 0.5), "commercial": Color(0.55, 0.5, 0.5),
	"retail": Color(0.56, 0.5, 0.48), "farmland": Color(0.55, 0.55, 0.32), "grass": Color(0.4, 0.52, 0.27),
	"meadow": Color(0.43, 0.53, 0.28), "recreation_ground": Color(0.38, 0.52, 0.28), "cemetery": Color(0.35, 0.45, 0.3),
	"park": Color(0.33, 0.5, 0.26), "golf_course": Color(0.4, 0.58, 0.3), "pitch": Color(0.35, 0.55, 0.3),
	"beach": Color(0.82, 0.76, 0.58), "sand": Color(0.8, 0.73, 0.55), "wetland": Color(0.3, 0.4, 0.33),
}
const LANDUSE_ORDER := ["farmland", "meadow", "grass", "scrub", "residential", "commercial", "retail", "industrial",
	"cemetery", "recreation_ground", "park", "golf_course", "pitch", "wetland", "beach", "sand", "forest", "wood"]
const ROAD_WIDTH := {"motorway": 15.0, "trunk": 13.0, "primary": 11.0, "secondary": 9.0, "tertiary": 8.0,
	"motorway_link": 7.0, "trunk_link": 7.0, "primary_link": 7.0, "secondary_link": 6.5,
	"residential": 6.0, "unclassified": 6.0}
const BUILDING_COLORS := [Color(0.78, 0.74, 0.66), Color(0.7, 0.7, 0.7), Color(0.62, 0.4, 0.33),
	Color(0.85, 0.84, 0.8), Color(0.58, 0.6, 0.63), Color(0.74, 0.66, 0.55), Color(0.9, 0.88, 0.82)]
const SHOP_NAMES := ["Duty Free", "Coffee", "Books & News", "Noodle Bar", "Pharmacy", "Electronics",
	"Sweets", "Fashion", "Currency Exchange", "Burger Grill", "Sushi", "Souvenirs", "Wine & Spirits", "Bakery"]

var data: Dictionary
var info: Dictionary   # from airports.json
var terrain: Terrain
var root: Node3D
var radius := 8000.0

var aerodrome := PackedVector2Array()
var terminals: Array = []   # {poly, name, height, area, centroid, doors: [{pos: Vector2, out: Vector2}]}
var aprons: Array = []      # PackedVector2Array
var runways: Array = []     # {a: Vector2, b: Vector2, width: float, ref: String, ends: [String, String]}
var gates: Array = []       # {ref, pos: Vector3, out: Vector3, wall: Vector3, terminal: int, plane: Node3D}
var boards: Array = []      # Label3D nodes showing departures
var desks: Array = []       # {pos: Vector3, kind: String, name: String}
var spawn_point := Vector3.ZERO
var spawn_facing := Vector3.FORWARD
var car_spawn := Vector3.ZERO
var ground_texture: Texture2D
var ground_image: Image
var sat_inner: Texture2D
var sat_outer: Texture2D
var outer: Dictionary = {}
var mono_font: SystemFont

var _mat_vc: StandardMaterial3D
var _mat_vc2: StandardMaterial3D
var _mat_glass: StandardMaterial3D
var _mat_emissive: StandardMaterial3D
var night_lights: Array = []
var _tower_spots: Array = []
var prop_xf := {}   # Poly Haven model id -> Array of Transform3D (see Props)
## people: {kind: walk/stand/sit/work, pos, yaw, id, area}; areas they may walk in;
## floor-level obstacles [centre, half size, yaw] they walk around
var life_slots: Array = []
var life_areas: Array = []
var obstacles: Array = []
var crowd: Crowd
var road_traffic: RoadTraffic
var _wood_mb: MeshBuf
var _soft_mb: MeshBuf
var _mat_water: Material
var _mat_light: StandardMaterial3D


func _init(airport_data: Dictionary, airport_info: Dictionary) -> void:
	data = airport_data
	info = airport_info
	radius = float(data.get("radius", 8000.0))
	terrain = Terrain.new(data)
	mono_font = SystemFont.new()
	mono_font.font_names = PackedStringArray(["DejaVu Sans Mono", "Consolas", "Menlo", "Courier New", "monospace"])


# --------------------------------------------------------------------------- helpers
static func P(arr) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in arr:
		out.append(Vector2(c[0], c[1]))
	if out.size() > 2 and out[0].distance_squared_to(out[out.size() - 1]) < 0.01:
		out.remove_at(out.size() - 1)
	return out


static func signed_area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Make the winding clockwise seen from above (positive shoelace with z = south).
static func normalized(poly: PackedVector2Array) -> PackedVector2Array:
	if signed_area(poly) < 0.0:
		poly.reverse()
	return poly


static func centroid(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / maxf(1.0, poly.size())


static func dist_to_edges(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
		best = minf(best, p.distance_to(q))
	return best


## Closest point on the polygon outline and the outward normal of that edge.
static func closest_on_outline(p: Vector2, poly: PackedVector2Array) -> Dictionary:
	var best := INF
	var out := {}
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := p.distance_to(q)
		if d < best and a.distance_to(b) > 0.5:
			best = d
			var dir := (b - a).normalized()
			out = {"point": q, "normal": Vector2(dir.y, -dir.x), "dist": d, "dir": dir}
	return out


static func h(s: String) -> int:
	return absi(s.hash())


func ground_h(x: float, z: float) -> float:
	return terrain.height(x, z)


func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


func _materials() -> void:
	_mat_vc = MeshBuf.vertex_color_material(false, 0.9)
	_mat_vc2 = MeshBuf.vertex_color_material(true, 0.6)
	_mat_glass = StandardMaterial3D.new()
	_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_glass.albedo_color = Color(0.55, 0.72, 0.82, 0.32)
	_mat_glass.roughness = 0.05
	_mat_glass.metallic = 0.4
	_mat_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/water.gdshader")
	_mat_water = wm
	_mat_light = StandardMaterial3D.new()
	_mat_light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_light.vertex_color_use_as_albedo = true
	_mat_emissive = StandardMaterial3D.new()
	_mat_emissive.vertex_color_use_as_albedo = true
	_mat_emissive.emission_enabled = true
	_mat_emissive.emission = Color(1.0, 0.9, 0.7)


func set_night(amount: float) -> void:
	for m in Mats.all_building_materials():
		m.set_shader_parameter("night", amount)
	for l in night_lights:
		l.visible = amount > 0.5
	if _mat_emissive:
		_mat_emissive.emission_energy_multiplier = lerpf(0.3, 3.0, amount)
	if _mat_light:
		_mat_light.albedo_color = Color(1, 1, 1).lerp(Color(1.6, 1.6, 1.6), amount)


# --------------------------------------------------------------------------- main entry
func build(parent: Node) -> void:
	_materials()
	root = Node3D.new()
	root.name = "World"
	parent.add_child(root)

	aerodrome = normalized(P(data.get("aerodrome", [])))
	for a in data.get("aprons", []):
		var ap := P(a)
		if ap.size() >= 3:
			aprons.append(normalized(ap))
	for r in data.get("runways", []):
		var pts := P(r["pts"])
		if pts.size() < 2:
			continue
		var a := pts[0]
		var b := pts[pts.size() - 1]
		if a.distance_to(b) < 500.0:
			continue
		runways.append({"a": a, "b": b, "pts": pts, "width": clampf(float(r.get("width", 45.0)), 30.0, 75.0),
				"ref": str(r.get("ref", ""))})
	for t in data.get("terminals", []):
		var poly := normalized(P(t["poly"]))
		if poly.size() < 3 or Geometry2D.triangulate_polygon(poly).is_empty():
			continue
		terminals.append({"poly": poly, "name": t.get("name", "Terminal"), "height": clampf(float(t.get("height", 16.0)), 12.0, 26.0),
				"area": absf(signed_area(poly)), "centroid": centroid(poly), "doors": []})

	progress.emit("Painting the ground from map data...")
	await _ground_texture(parent)
	progress.emit("Shaping the terrain...")
	_terrain()
	await parent.get_tree().process_frame
	progress.emit("Laying runways and taxiways...")
	_airfield()
	await parent.get_tree().process_frame
	progress.emit("Building terminals...")
	_ensure_terminal()
	_terminals()
	_gates()
	_ensure_gates()
	await parent.get_tree().process_frame
	progress.emit("Parking aircraft...")
	_parked_aircraft()
	progress.emit("Adding towers, lights and ground vehicles...")
	_extras()
	await parent.get_tree().process_frame
	progress.emit("Building the city...")
	_buildings()
	await parent.get_tree().process_frame
	progress.emit("Paving roads...")
	_roads()
	progress.emit("Planting trees...")
	_trees()
	_outdoor_props()
	AirportLife.new(self).build()
	_place_props()
	crowd = Crowd.new()
	crowd.name = "Crowd"
	root.add_child(crowd)
	crowd.setup(life_slots, life_areas, obstacles)
	if Props.has("pp/car_sedan"):
		road_traffic = RoadTraffic.new()
		road_traffic.name = "RoadTraffic"
		root.add_child(road_traffic)
		var small_ap: bool = info.get("size", "") == "small"
		road_traffic.setup(data.get("roads", []), 12 if small_ap else 45, str(info.get("icao", "")) in LEFT_HAND, Callable(self, "ground_h"))
	_labels()
	_pick_spawns()


# --------------------------------------------------------------------------- ground texture
class GroundPainter:
	extends Node2D
	var builder: AirportBuilder
	var scale_px := 1.0

	func px(p: Vector2) -> Vector2:
		return (p + Vector2(builder.radius, builder.radius)) * scale_px

	func fill(poly: PackedVector2Array, col: Color) -> void:
		if poly.size() < 3:
			return
		var pts := PackedVector2Array()
		for p in poly:
			pts.append(px(p))
		var idx := Geometry2D.triangulate_polygon(pts)
		if idx.is_empty():
			return
		var cols := PackedColorArray()
		cols.resize(pts.size())
		cols.fill(col)
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)

	func line(pts_m: PackedVector2Array, col: Color, width_m: float) -> void:
		if pts_m.size() < 2:
			return
		var pts := PackedVector2Array()
		for p in pts_m:
			pts.append(px(p))
		draw_polyline(pts, col, maxf(1.0, width_m * scale_px))

	func _draw() -> void:
		var d := builder.data
		draw_rect(Rect2(Vector2.ZERO, Vector2.ONE * AirportBuilder.GROUND_TEX_SIZE), AirportBuilder.C_GRASS)
		if builder.sat_inner:
			# Real satellite colours: only paint the man-made surfaces on top, crisper than 8 m pixels.
			draw_texture_rect(builder.sat_inner, Rect2(Vector2.ZERO, Vector2.ONE * AirportBuilder.GROUND_TEX_SIZE), false)
			# 10 m satellite pixels blur narrow features: let the mapped land use show through a little
			var by_kind2 := {}
			for lu in d.get("landuse", []):
				by_kind2.get_or_add(lu["kind"], []).append(lu["poly"])
			for kind in AirportBuilder.LANDUSE_ORDER:
				var col: Color = AirportBuilder.LANDUSE_COLORS.get(kind, AirportBuilder.C_GRASS)
				var green_kind: bool = kind in ["grass", "meadow", "park", "recreation_ground", "golf_course", "cemetery", "residential", "village_green"]
				if kind == "residential":
					col = Color(0.33, 0.42, 0.26)
				col.a = 0.32 if green_kind else 0.15
				for poly in by_kind2.get(kind, []):
					fill(AirportBuilder.P(poly), col)
			if builder._tree_kinds() != AirportBuilder.TREES_DRY:   # desert airfields stay sandy
				var air := Color(0.34, 0.43, 0.24, 0.45)
				fill(builder.aerodrome, air)
			for ap in builder.aprons:
				fill(ap, AirportBuilder.C_APRON)
			for pk in d.get("parking", []):
				fill(AirportBuilder.P(pk["poly"]), AirportBuilder.C_PARKING)
			for t in d.get("taxiways", []):
				line(AirportBuilder.P(t["pts"]), AirportBuilder.C_TAXI, float(t.get("width", 23.0)))
			for r in builder.runways:
				line(r["pts"], AirportBuilder.C_ASPHALT, r["width"])
			for r in d.get("roads", []):
				if not r.get("tunnel", false):
					line(AirportBuilder.P(r["pts"]), AirportBuilder.C_ROAD, AirportBuilder.ROAD_WIDTH.get(r["kind"], 6.0) * 0.8)
			for t in builder.terminals:
				fill(t["poly"], Color(0.75, 0.77, 0.8))
			return
		var by_kind := {}
		for lu in d.get("landuse", []):
			by_kind.get_or_add(lu["kind"], []).append(lu["poly"])
		for kind in AirportBuilder.LANDUSE_ORDER:
			for poly in by_kind.get(kind, []):
				fill(AirportBuilder.P(poly), AirportBuilder.LANDUSE_COLORS.get(kind, AirportBuilder.C_GRASS))
		for w in d.get("water", []):
			fill(AirportBuilder.P(w), AirportBuilder.C_WATER)
		for r in d.get("rivers", []):
			line(AirportBuilder.P(r["pts"]), AirportBuilder.C_WATER, float(r.get("width", 20.0)))
		fill(builder.aerodrome, AirportBuilder.C_AIRFIELD)
		for ap in builder.aprons:
			fill(ap, AirportBuilder.C_APRON)
		for pk in d.get("parking", []):
			fill(AirportBuilder.P(pk["poly"]), AirportBuilder.C_PARKING)
		for t in d.get("taxiways", []):
			line(AirportBuilder.P(t["pts"]), AirportBuilder.C_TAXI, float(t.get("width", 23.0)))
		for r in builder.runways:
			line(r["pts"], AirportBuilder.C_ASPHALT, r["width"])
		for r in d.get("roads", []):
			if r.get("tunnel", false):
				continue
			line(AirportBuilder.P(r["pts"]), AirportBuilder.C_ROAD, AirportBuilder.ROAD_WIDTH.get(r["kind"], 6.0))
		for r in d.get("rails", []):
			line(AirportBuilder.P(r), Color(0.35, 0.3, 0.27), 4.0)
		for b in d.get("buildings", []):
			fill(AirportBuilder.P(b["poly"]), Color(0.42, 0.41, 0.4))
		for t in builder.terminals:
			fill(t["poly"], Color(0.75, 0.77, 0.8))


func _load_imagery() -> void:
	var icao: String = info.get("icao", "")
	var pi := "res://data/imagery/%s_inner.jpg" % icao
	var po := "res://data/imagery/%s_outer.jpg" % icao
	if ResourceLoader.exists(pi):
		sat_inner = load(pi)
	if ResourceLoader.exists(po):
		sat_outer = load(po)
	var oj := "res://data/airports/%s_outer.json" % icao
	if FileAccess.file_exists(oj):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(oj))
		if parsed is Dictionary:
			outer = parsed


func _ground_texture(parent: Node) -> void:
	_load_imagery()
	if DisplayServer.get_name() == "headless":
		ground_image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
		ground_image.fill(C_GRASS)
		ground_texture = ImageTexture.create_from_image(ground_image)
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(GROUND_TEX_SIZE, GROUND_TEX_SIZE)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var painter := GroundPainter.new()
	painter.builder = self
	painter.scale_px = GROUND_TEX_SIZE / (2.0 * radius)
	vp.add_child(painter)
	parent.add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
		img.fill(C_GRASS)
	ground_image = img
	var tex_img := img.duplicate()
	tex_img.generate_mipmaps()
	ground_texture = ImageTexture.create_from_image(tex_img)


# --------------------------------------------------------------------------- terrain & sea
func _terrain() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("ground", ground_texture)
	_terrain_detail(mat)
	mat.set_shader_parameter("satellite", 1.0 if sat_inner and DisplayServer.get_name() != "headless" else 0.0)
	root.add_child(terrain.build_mesh(mat))
	if not outer.is_empty() and sat_outer:
		_outer_terrain()
	# skirt beyond the data so the horizon is not empty
	var skirt := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(radius * 12.0, radius * 12.0)
	skirt.mesh = pm
	var edge := INF
	for i in terrain.grid:
		edge = minf(edge, minf(minf(terrain.at(i, 0), terrain.at(i, terrain.grid - 1)), minf(terrain.at(0, i), terrain.at(terrain.grid - 1, i))))
	var sm := StandardMaterial3D.new()
	sm.albedo_color = C_GRASS.darkened(0.1)
	sm.roughness = 1.0
	skirt.material_override = sm
	skirt.position.y = maxf(edge, terrain.sea_y) - 3.0
	skirt.name = "Skirt"
	if outer.is_empty():
		root.add_child(skirt)
	# sea level water plane
	var sea := MeshInstance3D.new()
	var sp := PlaneMesh.new()
	sp.size = Vector2(240000.0, 240000.0)
	sea.mesh = sp
	sea.material_override = _mat_water
	_water_imagery(_mat_water as ShaderMaterial)
	sea.position.y = terrain.sea_y + 0.2
	sea.name = "Sea"
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sea)
	_lakes()


## Water takes its colour from the satellite images (turquoise lagoons, muddy rivers).
func _water_imagery(m: ShaderMaterial) -> void:
	if m == null:
		return
	m.set_shader_parameter("inner_radius", radius)
	if _tree_kinds() == TREES_TROPICAL:
		m.set_shader_parameter("deep_color", Color(0.03, 0.2, 0.26))
		m.set_shader_parameter("shallow_color", Color(0.12, 0.42, 0.42))
	if sat_inner:
		m.set_shader_parameter("sat_inner", sat_inner)
		m.set_shader_parameter("inner_radius", radius)
		m.set_shader_parameter("has_inner", 1.0)
	if sat_outer and not outer.is_empty():
		m.set_shader_parameter("sat_outer", sat_outer)
		m.set_shader_parameter("outer_radius", float(outer["radius"]))
		m.set_shader_parameter("has_outer", 1.0)


## Lakes and reservoirs from OpenStreetMap as flat water surfaces at the
## lowest shore height (elevation data is flat over water).
func _lakes() -> void:
	var mb := MeshBuf.new()
	for w in data.get("water", []):
		var poly := normalized(P(w))
		if poly.size() < 3 or absf(signed_area(poly)) < 1500.0:
			continue
		var lo := INF
		var inside := 0
		for q in poly:
			if terrain.contains(q.x, q.y, 5.0):
				lo = minf(lo, terrain.height(q.x, q.y))
				inside += 1
		if inside < 3 or lo < terrain.sea_y + 1.0:
			continue
		var c := centroid(poly)
		lo = minf(lo, terrain.height(c.x, c.y))
		mb.polygon(poly, lo + 0.25, Color.WHITE)
	if mb.is_empty():
		return
	var mi := mb.to_instance(_mat_water, "Lakes")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


func _terrain_detail(mat: ShaderMaterial) -> void:
	if not Mats.has_texture("grass"):
		return
	mat.set_shader_parameter("grass_tex", Mats.tex("grass"))
	mat.set_shader_parameter("grass_nrm", Mats.tex("grass", "normal"))
	mat.set_shader_parameter("forest_tex", Mats.tex("forest_ground" if Mats.has_texture("forest_ground") else "grass"))
	mat.set_shader_parameter("sand_tex", Mats.tex("sand"))
	mat.set_shader_parameter("gravel_tex", Mats.tex("gravel"))
	mat.set_shader_parameter("rock_tex", Mats.tex("rock" if Mats.has_texture("rock") else "gravel"))
	mat.set_shader_parameter("rock_nrm", Mats.tex("rock" if Mats.has_texture("rock") else "gravel", "normal"))
	mat.set_shader_parameter("has_detail", 1.0)


## Low-detail terrain out to 40 km with satellite imagery, so the horizon shows
## the real landscape. Vertices under the playable square sink below it.
func _outer_terrain() -> void:
	var R := float(outer["radius"])
	var g := int(outer["grid"])
	var hs: Array = outer["heights"]
	var cell := 2.0 * R / (g - 1)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	verts.resize(g * g)
	uvs.resize(g * g)
	norms.resize(g * g)
	var hh := PackedFloat32Array()
	hh.resize(g * g)
	for k in g * g:
		var v := float(hs[k])
		hh[k] = v if v - terrain.sea_y > 0.5 else minf(v, terrain.sea_y - 3.0)
	var inner := radius - 2.0
	for j in g:
		for i in g:
			var k := j * g + i
			var x := -R + i * cell
			var z := -R + j * cell
			var y := hh[k]
			var inside := maxf(absf(x), absf(z))
			if inside < inner:
				# blend into the detailed terrain at its edge, then drop out of sight
				y = minf(y, terrain.height(clampf(x, -radius, radius), clampf(z, -radius, radius))) - (2.0 if inside > inner - cell else 40.0)
			verts[k] = Vector3(x, y, z)
			uvs[k] = Vector2(float(i) / (g - 1), float(j) / (g - 1))
	for j in g:
		for i in g:
			var dx := hh[j * g + mini(i + 1, g - 1)] - hh[j * g + maxi(i - 1, 0)]
			var dz := hh[mini(j + 1, g - 1) * g + i] - hh[maxi(j - 1, 0) * g + i]
			norms[j * g + i] = Vector3(-dx, 2.0 * cell, -dz).normalized()
	var idx := PackedInt32Array()
	for j in g - 1:
		for i in g - 1:
			var x0 := -R + i * cell
			var z0 := -R + j * cell
			if maxf(absf(x0), absf(x0 + cell)) < inner - cell and maxf(absf(z0), absf(z0 + cell)) < inner - cell:
				continue
			var v00 := j * g + i
			idx.append_array([v00, v00 + 1, v00 + g + 1, v00, v00 + g + 1, v00 + g])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("ground", sat_outer)
	mat.set_shader_parameter("satellite", 1.0)
	_terrain_detail(mat)
	var mi := MeshInstance3D.new()
	mi.name = "OuterTerrain"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


# --------------------------------------------------------------------------- runways / taxiways / aprons
func _airfield() -> void:
	var hf := Callable(self, "ground_h")
	var apron_mb := MeshBuf.new()
	for ap in aprons:
		apron_mb.polygon(ap, 0.05, Color(0.78, 0.78, 0.77), hf)
	var taxi_mb := MeshBuf.new()
	var line_mb := MeshBuf.new()
	for t in data.get("taxiways", []):
		var pts := P(t["pts"])
		if pts.size() < 2:
			continue
		taxi_mb.ribbon(pts, clampf(float(t.get("width", 23.0)), 10.0, 30.0), 0.09, Color(0.62, 0.62, 0.63), hf, 40.0)
		line_mb.ribbon(pts, 0.35, 0.13, C_YELLOW, hf, 40.0)
	var rw_mb := MeshBuf.new()
	var mark_mb := MeshBuf.new()
	var lights_mb := MeshBuf.new()
	for rw in runways:
		_runway(rw, rw_mb, mark_mb, lights_mb)
	var mats := {"Aprons": Mats.pbr("apron", 0.1, true), "Taxiways": Mats.pbr("asphalt", 0.12, true),
		"Runways": Mats.pbr("asphalt", 0.12, true), "TaxiLines": _mat_vc, "RunwayMarkings": _mat_vc}
	for item in [[apron_mb, "Aprons"], [taxi_mb, "Taxiways"], [line_mb, "TaxiLines"], [rw_mb, "Runways"], [mark_mb, "RunwayMarkings"]]:
		var mi: MeshInstance3D = item[0].to_instance(mats[item[1]], item[1])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	root.add_child(lights_mb.to_instance(_mat_light, "RunwayLights"))
	# jet bridges from OSM
	var jb := MeshBuf.new()
	for pts in data.get("jet_bridges", []):
		var p := P(pts)
		for i in p.size() - 1:
			jb.beam(_v3(p[i], 4.8), _v3(p[i + 1], 4.8), 3.0, 3.0, Color(0.6, 0.62, 0.65))
		if p.size() >= 2:
			jb.box(_v3(p[p.size() - 1], 2.0), Vector3(0.6, 4.0, 0.6), Color(0.3, 0.3, 0.32))
	if not jb.is_empty():
		root.add_child(jb.to_instance(_mat_vc, "JetBridges"))
		root.add_child(jb.to_trimesh_body("JetBridgeBody"))


func _runway(rw: Dictionary, mb: MeshBuf, mark: MeshBuf, lights: MeshBuf) -> void:
	var a: Vector2 = rw["a"]
	var b: Vector2 = rw["b"]
	var w: float = rw["width"]
	var L := a.distance_to(b)
	var dir := (b - a) / L
	var nrm := Vector2(-dir.y, dir.x)
	var y := 0.12
	mb.ribbon(PackedVector2Array([a, b]), w, y, Color(0.42, 0.42, 0.43), Callable(self, "ground_h"), 60.0)
	var gy := func(p: Vector2) -> float: return ground_h(p.x, p.y) + y + 0.04
	var rect := func(center: Vector2, along: float, across: float, col: Color) -> void:
		var hl := dir * along * 0.5
		var hw := nrm * across * 0.5
		var c1: Vector2 = center - hl - hw
		var c2: Vector2 = center + hl - hw
		var c3: Vector2 = center + hl + hw
		var c4: Vector2 = center - hl + hw
		var yy: float = gy.call(center)
		var p1 := Vector3(c1.x, yy, c1.y)
		var p2 := Vector3(c2.x, yy, c2.y)
		var p3 := Vector3(c3.x, yy, c3.y)
		var p4 := Vector3(c4.x, yy, c4.y)
		if (p3 - p1).cross(p2 - p1).y < 0.0:
			mark.quad(p1, p4, p3, p2, col)
		else:
			mark.quad(p1, p2, p3, p4, col)
	# centreline dashes
	var s := 120.0
	while s < L - 120.0:
		rect.call(a + dir * s, 30.0, 0.9, C_WHITE)
		s += 50.0
	# side stripes
	for side in [-1.0, 1.0]:
		var off: Vector2 = nrm * side * (w * 0.5 - 1.5)
		var k := 0.0
		while k < L:
			var seg := minf(150.0, L - k)
			rect.call(a + dir * (k + seg * 0.5) + off, seg, 0.9, C_WHITE)
			k += seg
	# thresholds, aiming points, edge lights
	for end in 2:
		var origin := a if end == 0 else b
		var fwd := dir if end == 0 else -dir
		var n_keys := 12
		for i in n_keys:
			var across := (float(i) - (n_keys - 1) * 0.5) * (w - 6.0) / n_keys
			var c := origin + fwd * 36.0 + nrm * across
			var hl := fwd * 25.0
			var hw := nrm * 0.9
			var yy: float = gy.call(c)
			var q := [c - hl - hw, c + hl - hw, c + hl + hw, c - hl + hw]
			var pts3 := []
			for v in q:
				pts3.append(Vector3(v.x, yy, v.y))
			if (pts3[2] - pts3[0]).cross(pts3[1] - pts3[0]).y < 0.0:
				mark.quad(pts3[0], pts3[3], pts3[2], pts3[1], C_WHITE)
			else:
				mark.quad(pts3[0], pts3[1], pts3[2], pts3[3], C_WHITE)
		for side in [-1.0, 1.0]:
			rect.call(origin + fwd * 400.0 + nrm * side * w * 0.22, 50.0, 8.0, C_WHITE)
	var k2 := 0.0
	while k2 <= L:
		for side in [-1.0, 1.0]:
			var p: Vector2 = a + dir * k2 + nrm * side * (w * 0.5 + 1.5)
			var col := Color(1.0, 0.95, 0.75)
			if k2 < 1.0 or k2 > L - 1.0:
				col = Color(0.3, 1.0, 0.3) if k2 < 1.0 else Color(1.0, 0.25, 0.2)
			lights.box(_v3(p, ground_h(p.x, p.y) + 0.35), Vector3(0.4, 0.5, 0.4), col)
		k2 += 60.0
	# runway designators
	var ref: String = rw["ref"]
	var parts := ref.split("/")
	if parts.size() == 2:
		var brg := fposmod(rad_to_deg(atan2(dir.x, -dir.y)), 360.0)
		var first_num := parts[0].to_int() * 10.0
		var first_at_a := absf(angle_difference(deg_to_rad(brg), deg_to_rad(first_num))) < PI / 2
		rw["ends"] = [parts[0], parts[1]] if first_at_a else [parts[1], parts[0]]
		for end in 2:
			var origin := a if end == 0 else b
			var fwd := dir if end == 0 else -dir
			var lb := Label3D.new()
			lb.text = rw["ends"][end]
			lb.font_size = 64
			lb.pixel_size = 0.14
			lb.outline_size = 0
			lb.double_sided = false
			var p := origin + fwd * 110.0
			var f3 := Vector3(fwd.x, 0, fwd.y)
			var r3 := f3.cross(Vector3.UP)
			lb.transform = Transform3D(Basis(r3, f3, Vector3.UP), Vector3(p.x, ground_h(p.x, p.y) + 0.25, p.y))
			root.add_child(lb)
	else:
		rw["ends"] = [ref, ref]


# --------------------------------------------------------------------------- terminals
func _terminals() -> void:
	var walls := MeshBuf.new()
	var frames := MeshBuf.new()
	var glass := MeshBuf.new()
	var floors := MeshBuf.new()
	var roofs := MeshBuf.new()
	var props := MeshBuf.new()
	_wood_mb = MeshBuf.new()
	_soft_mb = MeshBuf.new()
	var body := StaticBody3D.new()
	body.name = "TerminalBody"
	root.add_child(body)
	for ti in terminals.size():
		var t: Dictionary = terminals[ti]
		var poly: PackedVector2Array = t["poly"]
		var H: float = t["height"]
		floors.polygon(poly, 0.15, Color(1, 1, 1))
		roofs.polygon(poly, H, Color(0.85, 0.86, 0.88))
		var glass_top := minf(7.0, H - 2.0)
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var L := a.distance_to(b)
			if L < 0.3:
				continue
			var dir := (b - a) / L
			var outn := Vector2(dir.y, -dir.x)
			var pieces := [[0.0, L]]
			if L > 28.0:
				var m := L * 0.5
				pieces = [[0.0, m - 3.0], [m + 3.0, L]]
				var door_c := a + dir * m
				t["doors"].append({"pos": door_c, "out": outn})
				frames.quad(_v3(a + dir * (m - 3.0), 3.4), _v3(a + dir * (m - 3.0), glass_top), _v3(a + dir * (m + 3.0), glass_top), _v3(a + dir * (m + 3.0), 3.4), Color(0.4, 0.42, 0.46))
				frames.box(_v3(door_c + outn * 1.5, 3.6), Vector3(7.0, 0.2, 3.0), Color(0.35, 0.36, 0.4), Basis(Vector3(dir.x, 0, dir.y), Vector3.UP, Vector3(outn.x, 0, outn.y)))
			# upper solid band
			walls.quad(_v3(a, glass_top), _v3(a, H), _v3(b, H), _v3(b, glass_top), Color(1.0, 1.0, 1.0))
			for pc in pieces:
				var p0: Vector2 = a + dir * pc[0]
				var p1: Vector2 = a + dir * pc[1]
				var plen: float = pc[1] - pc[0]
				if plen < 0.2:
					continue
				glass.quad(_v3(p0, 0.1), _v3(p0, glass_top), _v3(p1, glass_top), _v3(p1, 0.1), Color.WHITE)
				var cs := CollisionShape3D.new()
				var bs := BoxShape3D.new()
				bs.size = Vector3(plen, 8.0, 0.5)
				cs.shape = bs
				var mid := (p0 + p1) * 0.5
				cs.transform = Transform3D(Basis(Vector3(dir.x, 0, dir.y), Vector3.UP, Vector3(-outn.x, 0, -outn.y)), Vector3(mid.x, 4.0, mid.y))
				body.add_child(cs)
				# mullions
				var k := 0.0
				while k <= plen:
					var mp := p0 + dir * k
					frames.box(_v3(mp, glass_top * 0.5), Vector3(0.18, glass_top, 0.18), Color(0.35, 0.37, 0.4))
					k += 6.0
		_terminal_interior(ti, t, props, body)
	root.add_child(walls.to_instance(Mats.pbr("metal_panels", 0.33, true, true), "TerminalWalls"))
	root.add_child(frames.to_instance(_mat_vc2, "TerminalFrames"))
	var fl := floors.to_instance(Mats.pbr("terrazzo", 0.3, true, false, 0.6), "TerminalFloors")
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fl)
	root.add_child(roofs.to_instance(Mats.pbr("concrete", 0.1, true, true), "TerminalRoofs"))
	root.add_child(props.to_instance(Mats.pbr("plastic", 0.5, true, false, 1.0, 0.3), "TerminalProps"))
	root.add_child(_wood_mb.to_instance(Mats.pbr("wood", 0.5, true), "TerminalWood"))
	root.add_child(_soft_mb.to_instance(Mats.pbr("leather", 0.6, true), "TerminalSofas"))
	var gi := glass.to_instance(_mat_glass, "TerminalGlass")
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(gi)


func _add_box_collider(body: StaticBody3D, center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = Transform3D(basis, center)
	body.add_child(cs)
	if center.y - size.y * 0.5 < 1.2 and size.y > 0.3 and size.x < 120.0 and size.z < 120.0:
		var fwd := basis.z
		obstacles.append([Vector2(center.x, center.z), Vector2(size.x, size.z) * 0.5, atan2(fwd.x, fwd.z)])


## A person for the crowd system. `face` is the direction they look (x, z).
## kind: walk, stand, sit (needs a model with a sitting animation) or work.
func _person(kind: String, p: Vector2, y: float, face: Vector2, area := -1, seed_s := "") -> void:
	if not People.available():
		return
	var hh := h(seed_s if seed_s != "" else "%s%.1f%.1f" % [kind, p.x, p.y])
	var ids: Array = People.SITTERS if kind == "sit" else People.PASSENGERS
	var id: String = ids[hh % ids.size()]
	if kind == "work":
		id = "person_worker"
	life_slots.append({"kind": kind, "pos": Vector3(p.x, y, p.y), "yaw": atan2(-face.x, -face.y), "id": id,
			"area": area, "hmul": 0.93 + float(hh % 15) * 0.01})


func _terminal_interior(ti: int, t: Dictionary, mb: MeshBuf, body: StaticBody3D) -> void:
	var poly: PackedVector2Array = t["poly"]
	var H: float = t["height"]
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	var spacing := 16.0
	var best_center := Vector2.INF
	var best_d := INF
	var cand := []
	var x := r.position.x + spacing * 0.5
	var ix := 0
	while x < r.end.x:
		var z := r.position.y + spacing * 0.5
		var iz := 0
		while z < r.end.y:
			var p := Vector2(x, z)
			if Geometry2D.is_point_in_polygon(p, poly):
				var clearance := dist_to_edges(p, poly)
				if clearance > 9.0:
					cand.append([p, clearance, ix, iz])
					var dc := p.distance_to(t["centroid"]) - clearance * 2.0
					if clearance > 14.0 and dc < best_d:
						best_d = dc
						best_center = p
			z += spacing
			iz += 1
		x += spacing
		ix += 1
	if cand.is_empty():
		return
	if best_center == Vector2.INF:
		best_center = cand[0][0]
	t["hub"] = best_center
	# passengers wandering through the terminal
	var area_i := life_areas.size()
	life_areas.append({"poly": poly, "y": 0.0})
	var walkers := clampi(int(float(t["area"]) / 200.0), 4, 450)
	for k in walkers:
		var c: Array = cand[h("w%d_%d" % [ti, k]) % cand.size()]
		var jit := Vector2(float(h("wx%d_%d" % [ti, k]) % 100) - 50.0, float(h("wz%d_%d" % [ti, k]) % 100) - 50.0) * 0.12
		_person("walk", c[0] + jit, 0.0, Vector2.from_angle(float(k) * 2.4), area_i, "w%d_%d" % [ti, k])
	var lit := 0
	for c in cand:
		if lit >= 6:
			break
		if (c[2] * 7 + c[3] * 3) % 5 == 0 and c[1] > 12.0:
			var ol := OmniLight3D.new()
			ol.position = _v3(c[0], H - 2.0)
			ol.omni_range = 40.0
			ol.light_energy = 0.9
			ol.light_color = Color(1.0, 0.93, 0.82)
			ol.shadow_enabled = false
			root.add_child(ol)
			lit += 1
	# main departure board + check-in row
	_board(best_center, H, mb, body, true)
	var row_dir := Vector2.RIGHT
	for i in 10:
		var dp := best_center + Vector2(0, 14.0) + row_dir * (float(i) - 4.5) * 3.2
		if not Geometry2D.is_point_in_polygon(dp, poly):
			continue
		mb.box(_v3(dp, 0.55), Vector3(2.6, 1.1, 1.0), Color(0.3, 0.32, 0.38))
		mb.box(_v3(dp + Vector2(0, -0.9), 0.25), Vector3(2.0, 0.35, 0.8), Color(0.15, 0.15, 0.15))
		mb.box(_v3(dp + Vector2(0, 0.3), 2.0), Vector3(0.08, 1.8, 0.08), Color(0.2, 0.2, 0.2))
		mb.box(_v3(dp + Vector2(0, 0.3), 3.2), Vector3(1.4, 0.6, 0.12), Color(0.1, 0.2, 0.5))
		_add_box_collider(body, _v3(dp, 0.55), Vector3(2.6, 1.1, 1.0))
		# an agent behind the desk, a short queue with suitcases in front
		_person("stand", dp + Vector2(0.5, 1.0), 0.0, Vector2(0, -1), -1, "agent%d%d" % [ti, i])
		var q := h("queue%d%d" % [ti, i]) % 4
		for k in q:
			var qp := dp + Vector2(0.15 * float(k % 2), -2.0 - k * 1.15)
			_person("stand", qp, 0.0, Vector2(0, 1), -1, "q%d%d%d" % [ti, i, k])
			_prop("pp/bag_suitcase", _v3(qp + Vector2(0.5, 0.1), 0.0), PI * 0.5 + 0.2 * k)
	desks.append({"pos": _v3(best_center + Vector2(0, 14.0), 1.0), "kind": "checkin", "name": "Check-in"})
	var info_p := best_center + Vector2(-12.0, -6.0)
	if Geometry2D.is_point_in_polygon(info_p, poly):
		mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), _v3(info_p, 0.0)), 1.8, 1.8, 0.0, 1.1, Color(0.85, 0.85, 0.88), 16)
		# pole from the desk top (1.1 m) up into the sign (bottom at 3.6 m)
		mb.box(_v3(info_p, 2.4), Vector3(0.12, 2.6, 0.12), Color(0.2, 0.2, 0.2))
		mb.box(_v3(info_p, 4.2), Vector3(1.2, 1.2, 0.2), Color(0.95, 0.75, 0.1))
		_add_box_collider(body, _v3(info_p, 0.55), Vector3(3.4, 1.1, 3.4))
		_label(_v3(info_p, 4.2) + Vector3(0, 0, 0.12), "i", 128, 0.006, Color(0.1, 0.1, 0.1), false)
		var back_i := _label(_v3(info_p, 4.2) - Vector3(0, 0, 0.12), "i", 128, 0.006, Color(0.1, 0.1, 0.1), false)
		back_i.rotation.y = PI
		_person("stand", info_p + Vector2(0.6, 2.4), 0.0, Vector2(-0.2, -1), -1, "info%d" % ti)
		_prop("wheelchair_01", _v3(info_p + Vector2(-2.8, 0.4), 0.0), 1.2)
		desks.append({"pos": _v3(info_p, 1.0), "kind": "info", "name": "Information"})
	_special_areas(ti, t, cand, best_center, mb, body)
	var placed := 0
	for c in cand:
		var p: Vector2 = c[0]
		if p.distance_to(best_center) < 22.0:
			continue
		var reserved := false
		for u in t.get("used", []):
			if p.distance_to(u) < 20.0:
				reserved = true
				break
		if reserved:
			continue
		var hh := h("%d-%d-%d" % [ti, c[2], c[3]]) % 100
		if (c[2] + c[3]) % 3 == 0 and c[1] > 10.0:
			mb.box(_v3(p + Vector2(8, 8), H * 0.5), Vector3(0.9, H, 0.9), Color(0.85, 0.85, 0.86))
			if hh % 4 == 0:
				_prop("korean_fire_extinguisher_01", _v3(p + Vector2(8, 8.65), 0.0), 0.0)
			elif hh % 4 == 1:
				_prop("security_camera_01", _v3(p + Vector2(8, 8.5), minf(H - 0.5, 4.5)), PI)
			_add_box_collider(body, _v3(p + Vector2(8, 8), H * 0.5), Vector3(0.9, H, 0.9))
		if placed > 260:
			continue
		if hh < 18:
			_seats(p, mb, body, Vector2.RIGHT, 6, 2)
			placed += 1
		elif hh < 27 and c[1] > 11.0:
			_store(p, SHOP_NAMES[hh % SHOP_NAMES.size()], hh, mb, body)
			placed += 1
		elif hh < 33:
			var plant: String = ["potted_plant_04", "calathea_orbifolia_01", "anthurium_botany_01"][hh % 3]
			if not _prop(plant, _v3(p, 0.0), float(hh), 1.6 if plant == "potted_plant_04" else 1.0):
				mb.box(_v3(p, 0.4), Vector3(1.2, 0.8, 1.2), Color(0.45, 0.35, 0.28))
				mb.box(_v3(p, 1.6), Vector3(1.6, 1.8, 1.6), Color(0.18, 0.42, 0.2))
			_add_box_collider(body, _v3(p, 0.6), Vector3(1.4, 1.2, 1.4))
			placed += 1
		elif hh < 37:
			_board(p, H, mb, body, false)
			placed += 1
		elif hh < 42 and Props.has("CoffeeCart_01"):
			# coffee cart with a barista and a customer
			_prop("CoffeeCart_01", _v3(p, 0.0), 0.0)
			_add_box_collider(body, _v3(p, 0.6), Vector3(2.0, 1.2, 1.2))
			_person("stand", p + Vector2(0, -1.3), 0.0, Vector2(0, 1), -1, "barista%d%d" % [ti, c[2] * 100 + c[3]])
			_person("stand", p + Vector2(0.3, 1.5), 0.0, Vector2(0, -1), -1, "coffee%d%d" % [ti, c[2] * 100 + c[3]])
			_prop("plastic_monobloc_chair_01", _v3(p + Vector2(2.6, 1.0), 0.0), 2.6)
			_prop("plastic_monobloc_chair_01", _v3(p + Vector2(3.4, 0.2), 0.0), 1.9)
			_prop("pp/trashcan_large", _v3(p + Vector2(-2.2, 0.8), 0.0), 0.0)
			placed += 1
		elif hh < 47 and Props.has("sofa_02"):
			# a quiet seating corner
			_prop("sofa_02", _v3(p + Vector2(0, -1.2), 0.0), 0.0)
			_prop("coffee_table_round_01", _v3(p + Vector2(0, 0.3), 0.0), 0.0)
			_prop("ArmChair_01" if Props.has("ArmChair_01") else "modern_arm_chair_01", _v3(p + Vector2(1.9, 0.6), 0.0), -PI * 0.5)
			_prop("planter_box_02", _v3(p + Vector2(-2.3, -1.0), 0.0), 0.0)
			_add_box_collider(body, _v3(p + Vector2(0, -0.6), 0.45), Vector3(2.6, 0.9, 2.2))
			if hh % 2 == 0:
				_person("sit", p + Vector2(-0.4, -1.0), 0.0, Vector2(0, 1))
			placed += 1
		elif hh < 51:
			for k in 3:
				var pid: String = ["potted_plant_02", "planter_box_03", "pachira_aquatica_01"][k]
				_prop(pid, _v3(p + Vector2(float(k) * 1.4 - 1.4, 0.0), 0.0), float(hh + k))
			_add_box_collider(body, _v3(p, 0.5), Vector3(4.2, 1.0, 1.2))
			placed += 1


func _seats(p: Vector2, mb: MeshBuf, body: StaticBody3D, dir: Vector2, n: int, rows: int) -> void:
	var nrm := Vector2(-dir.y, dir.x)
	var blue := Color(0.15, 0.3, 0.55)
	for r in rows:
		for i in n:
			var sp := p + dir * (float(i) - (n - 1) * 0.5) * 0.65 + nrm * (float(r) - (rows - 1) * 0.5) * 1.7
			var back := nrm * (0.25 if r == 0 else -0.25)
			mb.box(_v3(sp, 0.45), Vector3(0.55, 0.1, 0.55), blue)
			mb.box(_v3(sp + back, 0.75), Vector3(0.55, 0.6, 0.08), blue)
			if h("seat%.1f%.1f" % [sp.x, sp.y]) % 100 < 35:
				_person("sit", sp, 0.0, -back.normalized())
		mb.box(_v3(p + nrm * (float(r) - (rows - 1) * 0.5) * 1.7, 0.2), Vector3(n * 0.65, 0.4, 0.15), Color(0.3, 0.3, 0.32))
	_add_box_collider(body, _v3(p, 0.45), Vector3(n * 0.65, 0.9, 2.6))
	_prop("metal_trash_can", _v3(p + dir * (n * 0.325 + 0.6), 0.0), 0.0)


func _board(p: Vector2, H: float, mb: MeshBuf, body: StaticBody3D, big: bool) -> void:
	var w := 5.0 if big else 3.2
	var hgt := 3.0 if big else 2.0
	var y := 4.2 if big else 3.6
	for side in [-1.0, 1.0]:
		mb.box(_v3(p + Vector2(side * (w * 0.5 - 0.2), 0), y * 0.5), Vector3(0.2, y, 0.2), Color(0.25, 0.25, 0.27))
	mb.box(_v3(p, y), Vector3(w, hgt, 0.3), Color(0.04, 0.04, 0.05))
	_add_box_collider(body, _v3(p, y * 0.5), Vector3(w, y, 0.4))
	for side in [-1.0, 1.0]:
		var lb := _label(_v3(p, y) + Vector3(0, 0, 0.17 * side), "DEPARTURES", 28, 0.0062 if big else 0.0040, Color(1.0, 0.85, 0.25), false)
		lb.font = mono_font
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lb.autowrap_mode = TextServer.AUTOWRAP_OFF
		lb.line_spacing = 2.0
		if side < 0:
			lb.rotation.y = PI
		lb.position += lb.basis.x * (-w * 0.5 + 0.15)
		boards.append(lb)
	desks.append({"pos": _v3(p, 1.0), "kind": "board", "name": "Departures board"})


func _label(pos: Vector3, text: String, size: int, px: float, col: Color, billboard: bool) -> Label3D:
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = size
	lb.pixel_size = px
	lb.modulate = col
	lb.outline_size = 0 if not billboard else 8
	lb.position = pos
	lb.double_sided = false
	if billboard:
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	root.add_child(lb)
	return lb


# --------------------------------------------------------------------------- gates
func _gates() -> void:
	var seen := {}
	for g in data.get("gates", []):
		var p := Vector2(g["pos"][0], g["pos"][1])
		var ref := str(g.get("ref", "")).strip_edges()
		if ref.is_empty() or ref.length() > 6:
			continue
		var best := {}
		var best_t := -1
		for ti in terminals.size():
			var c := closest_on_outline(p, terminals[ti]["poly"])
			if not c.is_empty() and (best.is_empty() or c["dist"] < best["dist"]):
				best = c
				best_t = ti
		if best.is_empty() or best["dist"] > 70.0:
			continue
		var wall: Vector2 = best["point"]
		var outn: Vector2 = best["normal"]
		var inside := wall - outn * 7.0
		if not Geometry2D.is_point_in_polygon(inside, terminals[best_t]["poly"]):
			continue
		var key := ref
		if seen.has(key):
			continue
		var too_close := false
		for o in gates:
			if Vector2(o["pos"].x, o["pos"].z).distance_to(inside) < 9.0:
				too_close = true
				break
		if too_close:
			continue
		seen[key] = true
		gates.append({"ref": ref, "pos": _v3(inside, 0.15), "out": Vector3(outn.x, 0, outn.y),
				"wall": _v3(wall, 0.0), "terminal": best_t})
	if gates.size() < 6:
		_synth_gates()
	var mb := MeshBuf.new()
	var body := StaticBody3D.new()
	body.name = "GateBody"
	root.add_child(body)
	for g in gates:
		var p := Vector2(g["pos"].x, g["pos"].z)
		var outn := Vector2(g["out"].x, g["out"].z)
		var along := Vector2(-outn.y, outn.x)
		var basis := Basis(Vector3(along.x, 0, along.y), Vector3.UP, Vector3(outn.x, 0, outn.y))
		mb.box(_v3(p, 0.55), Vector3(2.2, 1.1, 0.8), Color(0.2, 0.22, 0.28), basis)
		mb.box(_v3(p - along * 3.0, 1.6), Vector3(0.12, 3.2, 0.12), Color(0.2, 0.2, 0.2))
		var out3 := Vector3(outn.x, 0, outn.y)
		var along3 := Vector3(along.x, 0, along.y)
		mb.box(_v3(p - along * 3.0, 3.6), Vector3(1.8, 1.0, 0.3), Color(0.08, 0.12, 0.3), Basis(out3, Vector3.UP, along3))
		_add_box_collider(body, _v3(p, 0.55), Vector3(2.2, 1.1, 0.8), basis)
		for side in [-1.0, 1.0]:
			var lb := _label(_v3(p - along * 3.0, 3.6), "GATE\n" + g["ref"], 40, 0.01, Color(1, 1, 1), false)
			var face: Vector3 = along3 * side
			lb.position += face * 0.17
			lb.basis = Basis(Vector3.UP.cross(face).normalized(), Vector3.UP, face)
		var tp: Dictionary = terminals[g["terminal"]]
		if Geometry2D.is_point_in_polygon(p - outn * 9.0, tp["poly"]):
			_seats(p - outn * 9.0, mb, body, along, 8, 2)
	root.add_child(mb.to_instance(_mat_vc, "Gates"))


func _synth_gates() -> void:
	var letters := "ABCDEFGH"
	for ti in terminals.size():
		var t: Dictionary = terminals[ti]
		var poly: PackedVector2Array = t["poly"]
		var n := 1
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var L := a.distance_to(b)
			if L < 40.0:
				continue
			var dir := (b - a) / L
			var outn := Vector2(dir.y, -dir.x)
			var k := 20.0
			while k < L - 20.0 and gates.size() < 60:
				var wall := a + dir * k
				var probe := wall + outn * 45.0
				var on_apron := false
				for ap in aprons:
					if Geometry2D.is_point_in_polygon(probe, ap):
						on_apron = true
						break
				var inside := wall - outn * 7.0
				if on_apron and Geometry2D.is_point_in_polygon(inside, poly):
					gates.append({"ref": "%s%d" % [letters[ti % letters.length()], n], "pos": _v3(inside, 0.15),
							"out": Vector3(outn.x, 0, outn.y), "wall": _v3(wall, 0.0), "terminal": ti})
					n += 1
				k += 70.0


# --------------------------------------------------------------------------- parked aircraft
func _plane_clear(center: Vector2, span: float, placed: Array) -> bool:
	for q in placed:
		if q[0].distance_to(center) < (span + q[1]) * 0.5 + 4.0:
			return false
	for t in terminals:
		if Geometry2D.is_point_in_polygon(center, t["poly"]):
			return false
		if dist_to_edges(center, t["poly"]) < span * 0.25:
			return false
	for rw in runways:
		var q := Geometry2D.get_closest_point_to_segment(center, rw["a"], rw["b"])
		if q.distance_to(center) < rw["width"] * 0.5 + span * 0.6:
			return false
	return true


func _parked_aircraft() -> void:
	var placed := []
	var bridge := MeshBuf.new()
	var bridge_body := StaticBody3D.new()
	bridge_body.name = "BridgeBody"
	root.add_child(bridge_body)
	var count := 0
	for gi in gates.size():
		var g: Dictionary = gates[gi]
		if count >= 48:
			break
		var hh := h("plane-%s" % g["ref"])
		var spec: Dictionary = Schedule.aircraft_for(1000000.0 if hh % 3 == 0 else 6000000.0 + (hh % 5) * 1000000.0)
		if info.get("size", "") == "small":
			spec = Schedule.aircraft_for(1000000.0)
		var d := AircraftModel.dims(spec)
		var outn := Vector2(g["out"].x, g["out"].z)
		var wall := Vector2(g["wall"].x, g["wall"].z)
		var center: Vector2 = wall + outn * (8.0 + d["length"] * 0.5)
		if not _plane_clear(center, d["span"], placed):
			continue
		placed.append([center, d["span"]])
		var plane := _place_plane(spec, Schedule.airline(hh >> 4), center, outn)
		g["plane"] = plane
		g["spec"] = spec
		count += 1
		# jet bridge to the forward left door
		var fwd := -outn
		var left := Vector2(fwd.y, -fwd.x)  # port side when facing fwd
		var door: Vector2 = center + fwd * (d["length"] * 0.5 - d["length"] * 0.13) + left * (d["radius"] + 1.6)
		var door_y: float = d["floor"] + 1.2
		var start := wall + left * left.dot(door - wall)
		if Geometry2D.is_point_in_polygon(start - outn * 0.5, terminals[g["terminal"]]["poly"]) or true:
			var s3 := _v3(start, door_y)
			var e3 := _v3(door, door_y)
			bridge.beam(s3, e3, 2.8, 2.8, Color(0.62, 0.64, 0.68))
			var leg := s3.lerp(e3, 0.7)
			bridge.box(Vector3(leg.x, door_y * 0.5, leg.z), Vector3(0.5, door_y, 0.5), Color(0.3, 0.3, 0.32))
			bridge.box(Vector3(leg.x, 0.5, leg.z), Vector3(2.4, 1.0, 1.2), Color(0.25, 0.25, 0.27))
	# remote stands
	for s in data.get("stands", []):
		if count >= 70:
			break
		var p := Vector2(s["pos"][0], s["pos"][1])
		var hh := h("stand-%s-%d" % [s.get("ref", ""), int(p.x)])
		var spec2: Dictionary = Schedule.aircraft_for(1000000.0 if hh % 2 == 0 else 7000000.0)
		var d2 := AircraftModel.dims(spec2)
		# point the nose at the nearest terminal or along a fixed heading
		var face := Vector2.from_angle(float(hh % 360) * PI / 180.0)
		var nearest := INF
		for t in terminals:
			var dd: float = p.distance_to(t["centroid"])
			if dd < nearest:
				nearest = dd
				face = (t["centroid"] - p).normalized()
		var center2: Vector2 = p - face * d2["length"] * 0.4
		if not _plane_clear(center2, d2["span"], placed):
			continue
		var on_apron := false
		for ap in aprons:
			if Geometry2D.is_point_in_polygon(center2, ap):
				on_apron = true
				break
		if not on_apron:
			continue
		placed.append([center2, d2["span"]])
		_place_plane(spec2, Schedule.airline(hh >> 3), center2, -face)
		count += 1
	if not bridge.is_empty():
		root.add_child(bridge.to_instance(_mat_vc, "GateBridges"))
		var bb := bridge.to_trimesh_body("GateBridgeCollision")
		root.add_child(bb)


## Place an aircraft whose tail points along `back` (unit Vector2).
func _place_plane(spec: Dictionary, livery: Dictionary, center: Vector2, back: Vector2) -> Node3D:
	var plane := AircraftModel.build(spec, livery)
	var z := Vector3(back.x, 0, back.y).normalized()
	var x := Vector3.UP.cross(z).normalized()
	plane.transform = Transform3D(Basis(x, Vector3.UP, z), _v3(center, ground_h(center.x, center.y)))
	plane.add_child(AircraftModel.collision(spec))
	root.add_child(plane)
	return plane


func replace_plane(g: Dictionary, livery: Dictionary, spec: Dictionary) -> void:
	if not g.has("plane") or not is_instance_valid(g["plane"]):
		return
	var old: Node3D = g["plane"]
	var xf := old.transform
	var d_old := AircraftModel.dims(g["spec"])
	var d_new := AircraftModel.dims(spec)
	var plane := AircraftModel.build(spec, livery)
	# keep the nose at the same spot
	var shift: float = (d_old["length"] - d_new["length"]) * 0.5
	plane.transform = Transform3D(xf.basis, xf.origin - xf.basis.z * shift)
	plane.add_child(AircraftModel.collision(spec))
	old.queue_free()
	root.add_child(plane)
	g["plane"] = plane
	g["spec"] = spec


# --------------------------------------------------------------------------- buildings
func _building_style(kind: String, height: float, area: float, hh: int) -> String:
	var hot: bool = absf(float(info.get("lat", 45.0))) < 30.0
	if kind in ["industrial", "warehouse", "hangar", "shed", "service", "manufacture", "storage_tank", "roof", "transportation", "garage", "garages"]:
		return "corrugated"
	if kind == "parking":
		return "concrete"
	if height >= 22.0 or kind in ["office", "commercial", "hotel", "retail"] and height >= 12.0:
		return "facade_glass" if hh % 2 == 0 else "facade_office"
	if kind in ["apartments", "residential"] and height >= 14.0:
		return "facade_office"
	if hot:
		return "plaster"
	return "bricks" if hh % 3 != 0 else "plaster"


const STYLE := {
	"corrugated": {"tile": Vector2(4, 4), "grid": Vector2(1, 1), "proc": false, "tint": Color(0.85, 0.87, 0.9)},
	"concrete": {"tile": Vector2(6, 6), "grid": Vector2(1, 1), "proc": true, "tint": Color(0.9, 0.9, 0.9)},
	"facade_glass": {"tile": Vector2(28, 40), "grid": Vector2(8, 12), "proc": false, "tint": Color(1, 1, 1)},
	"facade_office": {"tile": Vector2(48, 66), "grid": Vector2(16, 20), "proc": false, "tint": Color(1, 1, 1)},
	"bricks": {"tile": Vector2(2.5, 2.5), "grid": Vector2(1, 1), "proc": true, "tint": Color(1, 1, 1)},
	"plaster": {"tile": Vector2(3, 3), "grid": Vector2(1, 1), "proc": true, "tint": Color(1, 1, 1)},
}


func _buildings() -> void:
	var chunks := {}
	var all := []
	for b in data.get("buildings", []):
		all.append([b["poly"], float(b.get("height", 8.0)), str(b.get("kind", "yes"))])
	for hg in data.get("hangars", []):
		all.append([hg["poly"], float(hg.get("height", 22.0)), "hangar"])
	for item in all:
		var poly := normalized(P(item[0]))
		if poly.size() < 3:
			continue
		var c := centroid(poly)
		if not terrain.contains(c.x, c.y, 50.0):
			continue
		var skip := false
		for tp in _tower_spots:
			if Geometry2D.is_point_in_polygon(tp, poly):
				skip = true
		for t in terminals:
			if Geometry2D.is_point_in_polygon(c, t["poly"]):
				skip = true
				break
		if skip:
			continue
		var hh := h("%d,%d" % [int(c.x), int(c.y)])
		var area := absf(signed_area(poly))
		var style := _building_style(item[2], item[1], area, hh)
		var key := "%d_%d_%s" % [int(floor(c.x / CHUNK)), int(floor(c.y / CHUNK)), style]
		if not chunks.has(key):
			chunks[key] = [MeshBuf.new(), style]
		var mb: MeshBuf = chunks[key][0]
		var gmin := INF
		var gmax := -INF
		for p in poly:
			var gh := terrain.height(p.x, p.y)
			gmin = minf(gmin, gh)
			gmax = maxf(gmax, gh)
		var base := gmin - 0.5
		var top: float = gmax + maxf(3.0, item[1])
		var col: Color = STYLE[style]["tint"]
		if style == "plaster" or style == "concrete":
			col = BUILDING_COLORS[hh % BUILDING_COLORS.size()].lightened(0.25)
		elif style == "corrugated":
			col = [Color(0.85, 0.87, 0.9), Color(0.7, 0.78, 0.85), Color(0.9, 0.88, 0.82), Color(0.75, 0.55, 0.45)][hh % 4]
		var per := 0.0
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var L := a.distance_to(b)
			mb.quad(_v3(a, base), _v3(a, top), _v3(b, top), _v3(b, base), col,
				Vector2(per, 0.0), Vector2(per, top - base), Vector2(per + L, top - base), Vector2(per + L, 0.0))
			per += L
		var idx := Geometry2D.triangulate_polygon(poly)
		var roof := Color(0.85, 0.85, 0.85) if style != "corrugated" else col.darkened(0.1)
		if area > 500.0 and style in ["concrete", "facade_glass", "facade_office", "corrugated"]:
			for u in mini(1 + int(area / 1500.0), 4):
				var q := c + Vector2(float((hh >> (u * 3)) % 9) - 4.0, float((hh >> (u * 3 + 9)) % 9) - 4.0)
				if Geometry2D.is_point_in_polygon(q, poly) and dist_to_edges(q, poly) > 2.0:
					_prop("exterior_aircon_unit", _v3(q, top), float(hh % 4) * PI / 2.0)
		for i in range(0, idx.size(), 3):
			var A := _v3(poly[idx[i]], top)
			var B := _v3(poly[idx[i + 1]], top)
			var C := _v3(poly[idx[i + 2]], top)
			if (C - A).cross(B - A).y < 0.0:
				mb.tri(A, C, B, roof, Vector2(0, -1), Vector2(0, -1), Vector2(0, -1))
			else:
				mb.tri(A, B, C, roof, Vector2(0, -1), Vector2(0, -1), Vector2(0, -1))
	for key in chunks:
		var mb: MeshBuf = chunks[key][0]
		var st: Dictionary = STYLE[chunks[key][1]]
		var mat := Mats.building(chunks[key][1], st["tile"], st["grid"], st["proc"])
		var mi := mb.to_instance(mat, "Buildings_" + key)
		mi.visibility_range_end = 9000.0
		root.add_child(mi)
		root.add_child(mb.to_trimesh_body("BuildingBody_" + key))


# --------------------------------------------------------------------------- roads
func _roads() -> void:
	var hf := Callable(self, "ground_h")
	var chunks := {}
	var bridges := MeshBuf.new()
	for r in data.get("roads", []):
		if r.get("tunnel", false):
			continue
		var kind: String = r["kind"]
		var pts := P(r["pts"])
		if pts.size() < 2:
			continue
		var c := pts[pts.size() / 2]
		if (kind == "residential" or kind == "unclassified") and c.length() > 5000.0:
			continue
		var kept := PackedVector2Array()
		for p in pts:
			if terrain.contains(p.x, p.y, 5.0):
				kept.append(p)
		pts = kept
		if pts.size() < 2:
			continue
		var key := Vector2i(int(floor(c.x / CHUNK)), int(floor(c.y / CHUNK)))
		if not chunks.has(key):
			chunks[key] = MeshBuf.new()
		var w: float = ROAD_WIDTH.get(kind, 6.0)
		var yoff := 0.3 if kind.begins_with("motorway") or kind.begins_with("trunk") else 0.22
		if r.get("bridge", false):
			# straight deck between the two ends
			var a := pts[0]
			var b := pts[pts.size() - 1]
			var ya := terrain.height(a.x, a.y)
			var yb := terrain.height(b.x, b.y)
			var total := 0.0
			for i in pts.size() - 1:
				total += pts[i].distance_to(pts[i + 1])
			var acc := 0.0
			for i in pts.size() - 1:
				var p0 := pts[i]
				var p1 := pts[i + 1]
				var y0 := lerpf(ya, yb, acc / maxf(total, 1.0)) + 0.4
				acc += p0.distance_to(p1)
				var y1 := lerpf(ya, yb, acc / maxf(total, 1.0)) + 0.4
				bridges.beam(_v3(p0, y0 - 0.5), _v3(p1, y1 - 0.5), w, 1.0, Color(0.75, 0.75, 0.75))
			continue
		var tint := Color(1, 1, 1) if not kind.begins_with("motorway") else Color(0.85, 0.85, 0.85)
		chunks[key].ribbon(pts, w, yoff, tint, hf, 25.0, 1.0 / maxf(w * 1.2, 6.0))
	var rails := MeshBuf.new()
	for r in data.get("rails", []):
		var pts := P(r)
		if pts.size() < 2:
			continue
		rails.ribbon(pts, 3.2, 0.25, Color(0.75, 0.68, 0.6), hf, 25.0)
	var road_mat := Mats.pbr("road", 1.0)
	for key in chunks:
		var mi: MeshInstance3D = chunks[key].to_instance(road_mat, "Roads_%d_%d" % [key.x, key.y])
		mi.visibility_range_end = 7000.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	if not rails.is_empty():
		var rm := rails.to_instance(Mats.pbr("gravel", 0.3, true), "Railways")
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(rm)
	if not bridges.is_empty():
		root.add_child(bridges.to_instance(Mats.pbr("concrete", 0.2, true), "Bridges"))


# --------------------------------------------------------------------------- trees
## Tree species per climate: [billboard id (assets/trees/sprites.json), min height, max height, weight]
const TREES_TEMPERATE := [["jacaranda_tree", 9.0, 17.0, 3.0], ["fir_sapling", 9.0, 19.0, 2.0], ["pine_sapling_small", 8.0, 16.0, 2.0], ["searsia_lucida", 3.0, 6.0, 1.0]]
const TREES_DRY := [["quiver_tree_01", 4.0, 8.0, 2.0], ["searsia_lucida", 2.5, 5.0, 3.0], ["jacaranda_tree", 6.0, 10.0, 1.0]]
const TREES_TROPICAL := [["island_tree_02", 8.0, 16.0, 3.0], ["jacaranda_tree", 8.0, 15.0, 2.0], ["searsia_lucida", 3.0, 6.0, 1.0]]
const TREES_WARM := [["jacaranda_tree", 7.0, 14.0, 3.0], ["searsia_lucida", 3.0, 6.0, 2.0], ["pine_sapling_small", 8.0, 15.0, 1.0]]


func _tree_kinds() -> Array:
	match str(info.get("icao", "")):
		"OMDB":
			return TREES_DRY
		"WSSS", "NGTA", "ANYN":
			return TREES_TROPICAL
		"YSSY", "KLAX":
			return TREES_WARM
	return TREES_TEMPERATE


func _tree_points() -> Array:
	var density := {"forest": 1.0 / 700.0, "wood": 1.0 / 700.0, "park": 1.0 / 2000.0, "scrub": 1.0 / 2500.0,
		"golf_course": 1.0 / 4000.0, "cemetery": 1.0 / 2500.0, "residential": 1.0 / 7000.0, "recreation_ground": 1.0 / 4000.0}
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var pts: Array = []
	var max_trees := 42000
	var ok := func(q: Vector2) -> bool:
		if not terrain.contains(q.x, q.y, 10.0) or Geometry2D.is_point_in_polygon(q, aerodrome):
			return false
		return terrain.height(q.x, q.y) > terrain.sea_y + 0.5
	for lu in data.get("landuse", []):
		var kind: String = lu["kind"]
		if not density.has(kind):
			continue
		var poly := P(lu["poly"])
		if poly.size() < 3:
			continue
		var r := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		var n := mini(int(absf(signed_area(poly)) * density[kind]), 3000)
		var tries := n * 3
		while n > 0 and tries > 0 and pts.size() < max_trees / 2:
			tries -= 1
			var q := Vector2(rng.randf_range(r.position.x, r.end.x), rng.randf_range(r.position.y, r.end.y))
			if Geometry2D.is_point_in_polygon(q, poly) and ok.call(q):
				pts.append(q)
				n -= 1
	# woodland seen on the satellite image (dark green pixels)
	if sat_inner:
		var img := sat_inner.get_image()
		if img:
			if img.is_compressed():
				img.decompress()
			var W := img.get_width()
			var step := 28.0
			var y := -radius
			while y < radius and pts.size() < max_trees:
				var x := -radius
				while x < radius:
					var q := Vector2(x + rng.randf_range(-12, 12), y + rng.randf_range(-12, 12))
					var c := img.get_pixel(clampi(int((q.x + radius) / (2.0 * radius) * W), 0, W - 1), clampi(int((q.y + radius) / (2.0 * radius) * W), 0, W - 1))
					var l := c.r * 0.3 + c.g * 0.59 + c.b * 0.11
					if c.g > c.r * 1.04 and c.g > c.b * 1.08 and l < 0.2 and ok.call(q):
						pts.append(q)
					x += step
				y += step
	return pts


func _trees() -> void:
	var pts := _tree_points()
	if pts.is_empty():
		return
	var sprites: Dictionary = {}
	if FileAccess.file_exists("res://assets/trees/sprites.json"):
		sprites = JSON.parse_string(FileAccess.get_file_as_string("res://assets/trees/sprites.json"))
	# flatten species -> individual sprites, each with its own MultiMesh
	var kinds := []
	var total_w := 0.0
	for sp in _tree_kinds():
		var list: Array = sprites.get(sp[0], [])
		for s2 in list:
			var tex_path := "res://assets/trees/" + str(s2["file"])
			if not ResourceLoader.exists(tex_path):
				continue
			var w := float(sp[3]) / list.size()
			kinds.append({"tex": tex_path, "aspect": float(s2["aspect"]), "h0": sp[1], "h1": sp[2], "w": w, "xf": []})
			total_w += w
	if kinds.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for q in pts:
		var pick := rng.randf() * total_w
		var k: Dictionary = kinds[0]
		for kk in kinds:
			pick -= kk["w"]
			if pick <= 0.0:
				k = kk
				break
		var hgt := rng.randf_range(k["h0"], k["h1"])
		var yaw := rng.randf() * TAU
		(k["xf"] as Array).append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(hgt, hgt, hgt)), Vector3(q.x, terrain.height(q.x, q.y) - 0.1, q.y)))
	for k in kinds:
		var xfs: Array = k["xf"]
		if xfs.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _billboard_mesh(k["aspect"], load(k["tex"]))
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Trees"
		mmi.multimesh = mm
		mmi.visibility_range_end = 7000.0
		root.add_child(mmi)


## Three crossed vertical quads, 1 m tall, textured with a tree billboard.
func _billboard_mesh(aspect: float, tex: Texture2D) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := aspect * 0.5
	for k in 3:
		var d := Vector3.RIGHT.rotated(Vector3.UP, k * PI / 3.0) * hw
		var n := Vector3(0, 1, 0)
		var a := -d
		var b := d
		var quad := [[a, Vector2(0, 1)], [b, Vector2(1, 1)], [b + Vector3.UP, Vector2(1, 0)], [a + Vector3.UP, Vector2(0, 0)]]
		for t in [0, 2, 1, 0, 3, 2]:
			st.set_normal(n)
			st.set_uv(quad[t][1])
			st.add_vertex(quad[t][0])
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(1.25, 1.25, 1.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.45
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	return mesh


# --------------------------------------------------------------------------- place names
func _labels() -> void:
	var sizes := {"city": 1.6, "town": 1.3, "island": 1.3, "suburb": 1.0, "village": 1.0, "quarter": 0.85, "neighbourhood": 0.8}
	for pl in data.get("places", []) + data.get("pois", []):
		var p := Vector2(pl["pos"][0], pl["pos"][1])
		if not terrain.contains(p.x, p.y, 20.0):
			continue
		var s: float = sizes.get(pl.get("kind", ""), 0.8)
		var lb := Label3D.new()
		lb.text = pl["name"]
		lb.font_size = 40
		lb.outline_size = 10
		lb.fixed_size = true
		lb.pixel_size = 0.0011 * s
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.modulate = Color(1, 1, 1) if not sizes.has(pl.get("kind", "")) else Color(1.0, 0.95, 0.8)
		if pl.get("kind", "") in ["attraction", "museum", "viewpoint"]:
			lb.modulate = Color(0.7, 0.9, 1.0)
			lb.text = "★ " + lb.text
		lb.position = _v3(p, terrain.height(p.x, p.y) + 45.0)
		lb.visibility_range_end = 6500.0
		lb.visibility_range_begin = 250.0
		lb.name = "Place"
		root.add_child(lb)


# --------------------------------------------------------------------------- spawns
func _pick_spawns() -> void:
	var main_t := {}
	for t in terminals:
		if main_t.is_empty() or t["area"] > main_t["area"]:
			main_t = t
	if main_t.is_empty():
		spawn_point = Vector3(0, 2, 0)
		if aprons.size() > 0:
			var c := centroid(aprons[0])
			spawn_point = _v3(c, 2.0)
		car_spawn = spawn_point + Vector3(10, 0, 0)
		return
	var hub: Vector2 = main_t.get("hub", main_t["centroid"])
	spawn_point = _v3(hub + Vector2(0, 7.0), 1.2)
	spawn_facing = Vector3(0, 0, -1)
	# landside door: the one farthest from any runway
	var best := -1.0
	car_spawn = spawn_point + Vector3(0, 0, 30)
	for door in main_t["doors"]:
		var outside: Vector2 = door["pos"] + door["out"] * 12.0
		var blocked := false
		for t in terminals:
			if Geometry2D.is_point_in_polygon(outside, t["poly"]) or dist_to_edges(outside, t["poly"]) < 10.0:
				blocked = true
		for ap in aprons:
			if Geometry2D.is_point_in_polygon(outside, ap):
				blocked = true
		if blocked:
			continue
		var dmin := INF
		for rw in runways:
			var q := Geometry2D.get_closest_point_to_segment(outside, rw["a"], rw["b"])
			dmin = minf(dmin, q.distance_to(outside))
		if dmin > best:
			best = dmin
			car_spawn = _v3(outside, terrain.height(outside.x, outside.y) + 1.0)


# --------------------------------------------------------------------------- small-airport fallbacks
## Some airports (e.g. small island airfields) have no mapped terminal or gates.
func _ensure_terminal() -> void:
	if not terminals.is_empty():
		return
	var c := centroid(aerodrome)
	var dir := Vector2(0, 1)
	if not aprons.is_empty():
		var big: PackedVector2Array = aprons[0]
		for ap in aprons:
			if absf(signed_area(ap)) > absf(signed_area(big)):
				big = ap
		c = centroid(big)
		if not runways.is_empty():
			var q := Geometry2D.get_closest_point_to_segment(c, runways[0]["a"], runways[0]["b"])
			dir = (c - q).normalized()
		var e := c
		for k in 200:
			if not Geometry2D.is_point_in_polygon(e + dir * 5.0, big):
				break
			e += dir * 5.0
		c = e + dir * 24.0
	var side := Vector2(-dir.y, dir.x)
	var poly := PackedVector2Array([c - side * 55 - dir * 18, c + side * 55 - dir * 18, c + side * 55 + dir * 18, c - side * 55 + dir * 18])
	poly = normalized(poly)
	terminals.append({"poly": poly, "name": "Terminal", "height": 12.0, "area": absf(signed_area(poly)), "centroid": c, "doors": []})


func _ensure_gates() -> void:
	if not gates.is_empty() or terminals.is_empty():
		return
	var t: Dictionary = terminals[0]
	var target := centroid(aerodrome) if aprons.is_empty() else centroid(aprons[0])
	var c := closest_on_outline(target, t["poly"])
	if c.is_empty():
		return
	for k in 2:
		var wall: Vector2 = c["point"] + c["dir"] * (k * 40.0 - 20.0)
		var outn: Vector2 = c["normal"]
		var inside := wall - outn * 7.0
		if Geometry2D.is_point_in_polygon(inside, t["poly"]):
			gates.append({"ref": str(k + 1), "pos": _v3(inside, 0.15), "out": Vector3(outn.x, 0, outn.y), "wall": _v3(wall, 0.0), "terminal": 0})


# --------------------------------------------------------------------------- airport structures
func _clear_of_airfield(p: Vector2, rw_clear := 160.0, apron_clear := 30.0) -> bool:
	if not Geometry2D.is_point_in_polygon(p, aerodrome):
		return false
	for t in terminals:
		if Geometry2D.is_point_in_polygon(p, t["poly"]) or dist_to_edges(p, t["poly"]) < 40.0:
			return false
	for ap in aprons:
		if Geometry2D.is_point_in_polygon(p, ap) or dist_to_edges(p, ap) < apron_clear:
			return false
	for rw in runways:
		if Geometry2D.get_closest_point_to_segment(p, rw["a"], rw["b"]).distance_to(p) < rw_clear:
			return false
	for tw in data.get("taxiways", []):
		var pts := P(tw["pts"])
		for i in pts.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) < 35.0:
				return false
	return true


func _find_spot(center: Vector2, r0: float, r1: float, seed_s: String) -> Vector2:
	var hh := h(seed_s)
	for ring in 6:
		var r := lerpf(r0, r1, ring / 5.0)
		for k in 16:
			var ang := float(hh % 360) * PI / 180.0 + k * TAU / 16.0
			var p := center + Vector2.from_angle(ang) * r
			if _clear_of_airfield(p):
				return p
	return Vector2.INF


func _main_terminal() -> Dictionary:
	var main_t := {}
	for t in terminals:
		if main_t.is_empty() or t["area"] > main_t["area"]:
			main_t = t
	return main_t


func _extras() -> void:
	var small: bool = info.get("size", "") == "small"
	var concrete := MeshBuf.new()
	var metal := MeshBuf.new()
	var glass := MeshBuf.new()
	var glow := MeshBuf.new()
	var body := StaticBody3D.new()
	body.name = "ExtrasBody"
	root.add_child(body)
	var main_t := _main_terminal()
	var hub: Vector2 = main_t.get("hub", main_t.get("centroid", Vector2.ZERO)) if not main_t.is_empty() else centroid(aerodrome)

	# control tower
	var towers: Array = data.get("towers", [])
	if towers.is_empty():
		var spot := _find_spot(hub, 220.0, 700.0, "tower")
		if spot != Vector2.INF:
			towers = [{"pos": [spot.x, spot.y], "height": 28.0 if small else 70.0, "radius": 4.0}]
	for tw in towers:
		var p := Vector2(tw["pos"][0], tw["pos"][1])
		_tower_spots.append(p)
		var H := clampf(float(tw.get("height", 45.0)), 15.0, 110.0)
		var g := terrain.height(p.x, p.y)
		var r := clampf(float(tw.get("radius", 5.0)) * 0.6, 2.5, 5.0)
		var up := Basis(Vector3.RIGHT, -PI / 2)
		concrete.box(_v3(p, g + 4.0), Vector3(24, 8, 14), Color(0.9, 0.9, 0.9))
		concrete.cylinder(Transform3D(up, _v3(p, g)), r, r * 0.9, 0.0, H - 9.0, Color(0.92, 0.92, 0.92), 16)
		concrete.cylinder(Transform3D(up, _v3(p, g + H - 9.0)), r * 0.9, r * 2.1, 0.0, 2.0, Color(0.85, 0.85, 0.86), 8)
		glass.cylinder(Transform3D(up, _v3(p, g + H - 7.0)), r * 2.1, r * 2.3, 0.0, 4.5, Color.WHITE, 8, false)
		metal.cylinder(Transform3D(up, _v3(p, g + H - 2.5)), r * 2.5, r * 1.2, 0.0, 1.5, Color(0.3, 0.32, 0.35), 8)
		metal.box(_v3(p, g + H + 3.0), Vector3(0.2, 7.0, 0.2), Color(0.8, 0.2, 0.2))
		glow.box(_v3(p, g + H + 6.6), Vector3(0.5, 0.5, 0.5), Color(1.0, 0.15, 0.1))
		_add_box_collider(body, _v3(p, g + 4.0), Vector3(24, 8, 14))
		_add_box_collider(body, _v3(p, g + H * 0.5), Vector3(r * 2.0, H, r * 2.0))
		var lb := _label(_v3(p, g + 9.5) + Vector3(0, 0, 7.1), "CONTROL TOWER", 48, 0.02, Color(0.2, 0.25, 0.35), false)
		lb.name = "TowerSign"

	# windsocks near runway ends
	var socks: Array = data.get("windsocks", [])
	var wind := Vector2.from_angle(float(h(str(info.get("icao", ""))) % 360) * PI / 180.0)
	if socks.is_empty():
		for rw in runways.slice(0, 2):
			var d: Vector2 = (rw["b"] - rw["a"]).normalized()
			var n := Vector2(-d.y, d.x)
			for e in [rw["a"] + d * 300.0 + n * (rw["width"] * 0.5 + 90.0), rw["b"] - d * 300.0 - n * (rw["width"] * 0.5 + 90.0)]:
				socks.append([e.x, e.y])
	for s in socks:
		var p := Vector2(s[0], s[1])
		var g := terrain.height(p.x, p.y)
		metal.box(_v3(p, g + 3.5), Vector3(0.15, 7.0, 0.15), Color(0.85, 0.85, 0.85))
		var w3 := Vector3(wind.x, 0, wind.y)
		var x3 := Vector3.UP.cross(w3).normalized()
		for k in 5:
			var col := Color(1.0, 0.45, 0.05) if k % 2 == 0 else Color(0.95, 0.95, 0.95)
			var xf := Transform3D(Basis(x3, Vector3.UP, w3), _v3(p, g + 6.6) + w3 * (k * 0.7))
			metal.cylinder(xf, 0.45 - k * 0.05, 0.4 - k * 0.05, 0.0, 0.7, col, 10, false)

	# apron floodlight masts
	var masts := []
	for ap in aprons:
		var acc := 0.0
		for i in ap.size():
			var a: Vector2 = ap[i]
			var b: Vector2 = ap[(i + 1) % ap.size()]
			var L := a.distance_to(b)
			var k := 0.0
			while k < L:
				acc += minf(L - k, 40.0)
				if acc >= 170.0:
					acc = 0.0
					masts.append(a.lerp(b, k / L))
				k += 40.0
		if masts.size() > 60:
			break
	masts.sort_custom(func(p, q): return p.distance_to(hub) < q.distance_to(hub))
	for mi in mini(masts.size(), 60):
		var p: Vector2 = masts[mi]
		var g := terrain.height(p.x, p.y)
		metal.box(_v3(p, g + 12.5), Vector3(0.6, 25.0, 0.6), Color(0.55, 0.57, 0.6))
		metal.box(_v3(p, g + 25.2), Vector3(3.2, 0.9, 1.2), Color(0.3, 0.3, 0.32))
		glow.box(_v3(p, g + 24.7), Vector3(2.8, 0.1, 1.0), Color(1.0, 0.92, 0.75))
		_add_box_collider(body, _v3(p, g + 12.5), Vector3(0.6, 25.0, 0.6))
		if mi < 12:
			var sl := SpotLight3D.new()
			sl.position = _v3(p, g + 24.5)
			sl.rotation.x = -PI / 2
			sl.spot_range = 70.0
			sl.spot_angle = 55.0
			sl.light_energy = 6.0
			sl.light_color = Color(1.0, 0.9, 0.75)
			sl.visible = false
			root.add_child(sl)
			night_lights.append(sl)

	# ground service vehicles around parked aircraft
	var veh := MeshBuf.new()
	for g2 in gates:
		if not g2.has("plane") or not is_instance_valid(g2["plane"]):
			continue
		var xf: Transform3D = g2["plane"].transform
		var d := AircraftModel.dims(g2["spec"])
		var hh := h("gse" + str(g2["ref"]))
		var L: float = d["length"]
		var R: float = d["radius"]
		_vehicle(veh, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, -L * 0.5 - 6.0)), "tug")
		# safety cones at the nose and wing tips, a couple of ground crew
		for cone in [Vector3(0, 0, -L * 0.5 - 1.5), Vector3(d["span"] * 0.5 + 1.0, 0, 0), Vector3(-d["span"] * 0.5 - 1.0, 0, 0), Vector3(0, 0, L * 0.5 + 1.5)]:
			var cp: Vector3 = xf * cone
			_prop("pp/traffic_cone", Vector3(cp.x, 0.0, cp.z), 0.0)
		var crew_a: Vector3 = xf * Vector3(R + 3.5, 0, -L * 0.15)
		var crew_b: Vector3 = xf * Vector3(-2.5, 0, -L * 0.5 - 3.0)
		_person("work", Vector2(crew_a.x, crew_a.z), 0.0, Vector2(xf.basis.x.x, xf.basis.x.z) * -1.0, -1, "crewa" + str(g2["ref"]))
		_person("work", Vector2(crew_b.x, crew_b.z), 0.0, Vector2(xf.basis.z.x, xf.basis.z.z), -1, "crewb" + str(g2["ref"]))
		if hh % 2 == 0:
			_vehicle(veh, xf * Transform3D(Basis(Vector3.UP, 0.3), Vector3(R + 7.0, 0, -L * 0.1)), "baggage")
		if hh % 3 != 0:
			_vehicle(veh, xf * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(R + 2.6, 0, -L * 0.22)), "belt")
		if hh % 4 == 1:
			_vehicle(veh, xf * Transform3D(Basis(Vector3.UP, -0.5), Vector3(d["span"] * 0.22, 0, L * 0.12)), "fuel")
		if hh % 5 < 2:
			_vehicle(veh, xf * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(R + 3.5, 0, L * 0.3)), "catering")

	# fire station beside the longest runway
	if not runways.is_empty():
		var rw: Dictionary = runways[0]
		for r2 in runways:
			if r2["a"].distance_to(r2["b"]) > rw["a"].distance_to(rw["b"]):
				rw = r2
		var mid: Vector2 = (rw["a"] + rw["b"]) * 0.5
		var spot := _find_spot(mid, 260.0, 600.0, "fire")
		if spot != Vector2.INF:
			var g := terrain.height(spot.x, spot.y)
			var to_rw := (mid - spot).normalized()
			var bas := Basis(Vector3.UP.cross(Vector3(to_rw.x, 0, to_rw.y)).normalized(), Vector3.UP, Vector3(to_rw.x, 0, to_rw.y))
			concrete.box(_v3(spot, g + 4.5), Vector3(36, 9, 18), Color(0.75, 0.42, 0.35), bas)
			for k in 4:
				var off := bas * Vector3((k - 1.5) * 8.0, 0, 9.05)
				metal.box(_v3(spot, g + 2.8) + off, Vector3(6.0, 5.6, 0.1), Color(0.6, 0.1, 0.08), bas)
			for k in 2:
				var tx := Transform3D(bas, _v3(spot, g) + bas * Vector3((k - 0.5) * 8.0, 0, 16.0))
				_vehicle(veh, tx, "fire")
			_add_box_collider(body, _v3(spot, g + 4.5), Vector3(36, 9, 18), bas)
			var lb2 := _label(_v3(spot, g + 7.5) + bas * Vector3(0, 0, 9.1), "FIRE STATION", 48, 0.025, Color(1, 1, 1), false)
			lb2.basis = bas

	# fuel farm
	if not small:
		var spot2 := _find_spot(hub, 900.0, 2200.0, "fuel")
		if spot2 != Vector2.INF:
			var g := terrain.height(spot2.x, spot2.y)
			for k in 4:
				var tp := spot2 + Vector2((k % 2) * 30.0 - 15.0, (k / 2) * 30.0 - 15.0)
				concrete.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), _v3(tp, g)), 11.0, 11.0, 0.0, 13.0, Color(0.95, 0.95, 0.93), 20)
				_add_box_collider(body, _v3(tp, g + 6.5), Vector3(20, 13, 20))

	# approach lights
	for rw in runways:
		var d: Vector2 = (rw["b"] - rw["a"]).normalized()
		var n := Vector2(-d.y, d.x)
		for end in 2:
			var origin: Vector2 = rw["a"] if end == 0 else rw["b"]
			var back := -d if end == 0 else d
			var k := 60.0
			while k <= 900.0:
				var p: Vector2 = origin + back * k
				if terrain.contains(p.x, p.y, 10.0):
					var g := maxf(terrain.height(p.x, p.y), terrain.sea_y)
					var top := maxf(g + 1.5, 0.5)
					metal.box(_v3(p, (g + top) * 0.5), Vector3(0.2, maxf(top - g, 0.2), 0.2), Color(0.5, 0.5, 0.5))
					var bar := 4 if int(k) % 300 != 0 else 14
					for j in bar + 1:
						var lp := p + n * (float(j) - bar * 0.5) * 1.6
						glow.box(_v3(lp, top), Vector3(0.35, 0.35, 0.35), Color(1.0, 0.95, 0.8))
				k += 30.0

	root.add_child(concrete.to_instance(Mats.pbr("concrete", 0.15, true), "AirportConcrete"))
	root.add_child(metal.to_instance(Mats.pbr("plastic", 0.5, true, true, 0.8, 0.3), "AirportMetal"))
	var gi := glass.to_instance(_mat_glass, "TowerGlass")
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(gi)
	root.add_child(glow.to_instance(_mat_emissive, "AirportLights"))
	if not veh.is_empty():
		root.add_child(veh.to_instance(Mats.pbr("plastic", 0.5, true, false, 0.6, 0.2), "GroundVehicles"))
		root.add_child(veh.to_trimesh_body("VehicleBody"))


## Airport ground vehicles. `xf` is the vehicle's ground transform; it faces -Z.
func _vehicle(mb: MeshBuf, xf: Transform3D, kind: String) -> void:
	var b := xf.basis
	var at := func(v: Vector3) -> Vector3: return xf * v
	var dark := Color(0.08, 0.08, 0.09)
	var wheels := func(w: float, l: float, r: float) -> void:
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				mb.box(at.call(Vector3(sx * w * 0.5, r, sz * l * 0.35)), Vector3(0.3, r * 2.0, r * 2.0), dark, b)
	match kind:
		"tug":
			mb.box(at.call(Vector3(0, 0.75, 0)), Vector3(2.6, 0.9, 5.5), Color(0.95, 0.75, 0.1), b)
			mb.box(at.call(Vector3(0, 1.6, 1.6)), Vector3(1.6, 0.9, 1.4), Color(0.2, 0.25, 0.3), b)
			wheels.call(2.6, 5.5, 0.45)
		"baggage":
			mb.box(at.call(Vector3(0, 0.8, 0)), Vector3(1.5, 0.9, 2.6), Color(0.95, 0.95, 0.95), b)
			mb.box(at.call(Vector3(0, 1.5, 0.4)), Vector3(1.4, 0.6, 1.0), Color(0.2, 0.25, 0.3), b)
			wheels.call(1.5, 2.6, 0.3)
			for k in 3:
				var cz := 3.2 + k * 3.0
				mb.box(at.call(Vector3(0, 0.55, cz)), Vector3(1.5, 0.15, 2.4), Color(0.4, 0.42, 0.45), b)
				mb.box(at.call(Vector3(0, 1.2, cz)), Vector3(1.4, 1.1, 2.2), [Color(0.2, 0.4, 0.7), Color(0.8, 0.3, 0.2), Color(0.3, 0.6, 0.3)][k], b)
				wheels.call(1.4, 2.4, 0.22)
		"belt":
			mb.box(at.call(Vector3(0, 0.6, 0)), Vector3(2.0, 0.8, 6.0), Color(0.95, 0.8, 0.15), b)
			var belt_b := b * Basis(Vector3.RIGHT, 0.32)
			mb.box(at.call(Vector3(0, 2.2, -0.5)), Vector3(0.9, 0.2, 7.5), dark, belt_b)
			wheels.call(2.0, 6.0, 0.35)
		"fuel":
			mb.box(at.call(Vector3(0, 1.5, -3.5)), Vector3(2.5, 2.2, 2.2), Color(0.9, 0.9, 0.9), b)
			mb.cylinder(Transform3D(b, at.call(Vector3(0, 1.9, -2.2))), 1.3, 1.3, 0.0, 7.5, Color(0.92, 0.92, 0.94), 14)
			mb.box(at.call(Vector3(0, 0.7, 1.0)), Vector3(2.5, 0.5, 10.0), Color(0.25, 0.25, 0.28), b)
			wheels.call(2.5, 10.0, 0.55)
		"catering":
			mb.box(at.call(Vector3(0, 1.5, -3.0)), Vector3(2.5, 2.2, 2.4), Color(0.95, 0.95, 0.95), b)
			mb.box(at.call(Vector3(0, 4.6, 1.2)), Vector3(2.5, 2.6, 6.0), Color(0.95, 0.95, 0.97), b)
			mb.box(at.call(Vector3(0, 2.4, 1.2)), Vector3(1.0, 2.6, 1.0), Color(0.5, 0.5, 0.52), b)
			mb.box(at.call(Vector3(0, 0.7, 0.0)), Vector3(2.5, 0.5, 8.5), Color(0.25, 0.25, 0.28), b)
			wheels.call(2.5, 8.5, 0.5)
		"fire":
			mb.box(at.call(Vector3(0, 1.9, 0)), Vector3(3.0, 2.8, 10.0), Color(0.85, 0.1, 0.08), b)
			mb.box(at.call(Vector3(0, 2.4, -4.6)), Vector3(2.8, 1.4, 0.9), Color(0.15, 0.2, 0.3), b)
			mb.box(at.call(Vector3(0, 3.5, 0.5)), Vector3(0.3, 0.3, 3.0), Color(0.8, 0.8, 0.8), b)
			wheels.call(3.0, 10.0, 0.65)


# --------------------------------------------------------------------------- terminal areas
func _special_areas(ti: int, t: Dictionary, cand: Array, hub: Vector2, mb: MeshBuf, body: StaticBody3D) -> void:
	var used: Array = [hub]
	t["used"] = used
	var by_dist := cand.duplicate()
	by_dist.sort_custom(func(a, b): return a[0].distance_to(hub) < b[0].distance_to(hub))
	var take := func(min_clear: float, min_d: float) -> Vector2:
		for c in by_dist:
			if c[1] < min_clear or c[0].distance_to(hub) < min_d:
				continue
			var ok := true
			for u in used:
				if c[0].distance_to(u) < 30.0:
					ok = false
					break
			if ok:
				used.append(c[0])
				return c[0]
		return Vector2.INF
	var area: float = t["area"]
	var big := area > 6000.0
	var p: Vector2 = take.call(14.0, 25.0)
	if p != Vector2.INF:
		_security(p, mb, body)
	if big or ti == 0:
		p = take.call(12.0, 30.0)
		if p != Vector2.INF:
			_carousel(p, mb, body, ti)
	p = take.call(13.0, 30.0)
	if p != Vector2.INF:
		_food_court(p, mb, body)
	if big:
		p = take.call(13.0, 40.0)
		if p != Vector2.INF:
			_lounge(p, mb, body)
	p = take.call(9.0, 20.0)
	if p != Vector2.INF:
		mb.box(_v3(p, 1.75), Vector3(9.0, 3.5, 6.0), Color(0.85, 0.86, 0.88))
		mb.box(_v3(p + Vector2(-2.0, 3.02), 1.2), Vector3(1.2, 2.4, 0.05), Color(0.25, 0.4, 0.65))
		mb.box(_v3(p + Vector2(2.0, 3.02), 1.2), Vector3(1.2, 2.4, 0.05), Color(0.65, 0.3, 0.35))
		_add_box_collider(body, _v3(p, 1.75), Vector3(9.0, 3.5, 6.0))
		_label(_v3(p, 3.0) + Vector3(0, 0, 3.05), "WC  Toilets", 40, 0.012, Color(0.1, 0.15, 0.25), false)
		desks.append({"pos": _v3(p + Vector2(0, 3.5), 1.0), "kind": "wc", "name": "Toilets"})
		_prop("WetFloorSign_01", _v3(p + Vector2(1.2, 4.2), 0.0), 0.4)


func _hanging_sign(pos: Vector3, text: String, mb: MeshBuf, w := 6.0) -> void:
	mb.box(pos, Vector3(w, 0.9, 0.12), Color(0.08, 0.12, 0.22))
	for side in [-1.0, 1.0]:
		var lb := _label(pos + Vector3(0, 0, 0.07 * side), text, 40, 0.012, Color(1.0, 0.85, 0.2), false)
		if side < 0:
			lb.rotation.y = PI
	mb.box(pos + Vector3(-w * 0.4, 1.5, 0), Vector3(0.05, 2.2, 0.05), Color(0.3, 0.3, 0.3))
	mb.box(pos + Vector3(w * 0.4, 1.5, 0), Vector3(0.05, 2.2, 0.05), Color(0.3, 0.3, 0.3))


func _security(p: Vector2, mb: MeshBuf, body: StaticBody3D) -> void:
	for lane in 4:
		var x := p.x + (lane - 1.5) * 4.0
		mb.box(Vector3(x, 0.45, p.y), Vector3(0.9, 0.9, 6.0), Color(0.35, 0.36, 0.38))
		mb.box(Vector3(x, 0.95, p.y), Vector3(0.7, 0.05, 6.0), Color(0.12, 0.12, 0.12))
		mb.box(Vector3(x, 1.0, p.y + 0.5), Vector3(1.3, 1.6, 1.8), Color(0.55, 0.57, 0.6))
		mb.box(Vector3(x, 1.2, p.y + 0.5), Vector3(0.75, 0.55, 1.85), Color(0.05, 0.05, 0.05))
		var ax := x + 1.6
		mb.box(Vector3(ax - 0.45, 1.1, p.y + 0.5), Vector3(0.15, 2.2, 0.5), Color(0.75, 0.76, 0.8))
		mb.box(Vector3(ax + 0.45, 1.1, p.y + 0.5), Vector3(0.15, 2.2, 0.5), Color(0.75, 0.76, 0.8))
		mb.box(Vector3(ax, 2.25, p.y + 0.5), Vector3(1.05, 0.15, 0.5), Color(0.75, 0.76, 0.8))
		_add_box_collider(body, Vector3(x, 0.8, p.y), Vector3(1.3, 1.6, 6.0))
		_person("stand", Vector2(x + 2.5, p.y + 0.5), 0.0, Vector2(-1, 0), -1, "guard%d%.1f" % [lane, p.x])
		for k in h("secq%d%.1f" % [lane, p.x]) % 4:
			_person("stand", Vector2(x - 1.0, p.y - 4.2 - k * 1.2), 0.0, Vector2(0, 1), -1, "secq%d%d%.1f" % [lane, k, p.x])
		for k in 4:
			mb.box(Vector3(x - 1.9, 0.5, p.y - 6.0 - k * 1.6), Vector3(0.08, 1.0, 0.08), Color(0.7, 0.7, 0.72))
			mb.box(Vector3(x - 1.9, 0.95, p.y - 6.8 - k * 1.6), Vector3(0.03, 0.06, 1.6), Color(0.15, 0.2, 0.6))
	_hanging_sign(_v3(p + Vector2(0, -3.0), 4.2), "SECURITY", mb, 7.0)
	desks.append({"pos": _v3(p + Vector2(0, -4.0), 1.0), "kind": "security", "name": "Security"})


func _carousel(p: Vector2, mb: MeshBuf, body: StaticBody3D, ti: int) -> void:
	var L := 14.0
	var W := 5.0
	var belt := Color(0.12, 0.12, 0.13)
	var steel := Color(0.7, 0.72, 0.75)
	mb.box(_v3(p, 0.35), Vector3(W + 2.0, 0.7, L + 2.0), steel)
	mb.box(_v3(p, 0.72), Vector3(W + 1.6, 0.04, L + 1.6), belt)
	mb.box(_v3(p, 0.8), Vector3(W - 1.2, 0.9, L - 1.2), Color(0.55, 0.57, 0.6))
	_add_box_collider(body, _v3(p, 0.6), Vector3(W + 2.0, 1.2, L + 2.0))
	var bag_cols := [Color(0.1, 0.1, 0.12), Color(0.6, 0.1, 0.1), Color(0.1, 0.25, 0.55), Color(0.4, 0.4, 0.42), Color(0.75, 0.55, 0.2)]
	for k in 7:
		var hh := h("bag%d%d" % [ti, k])
		var side := 1.0 if k % 2 == 0 else -1.0
		var bp := p + Vector2(side * (W * 0.5 + 0.4), (float(k) - 3.0) * 1.9)
		if k % 3 != 1 or not _prop("vintage_suitcase", _v3(bp, 0.74), float(hh % 6)):
			mb.box(_v3(bp, 1.0), Vector3(0.45, 0.5, 0.75), bag_cols[hh % bag_cols.size()])
	_hanging_sign(_v3(p, 4.5), "BAGGAGE RECLAIM %d" % (ti + 1), mb, 8.0)
	for k in 6:
		var side2 := 1.0 if k < 3 else -1.0
		var wp := p + Vector2(side2 * (W * 0.5 + 1.8), float(k % 3 - 1) * 3.5)
		_person("stand", wp, 0.0, Vector2(-side2, 0), -1, "rec%d%d" % [ti, k])
	desks.append({"pos": _v3(p + Vector2(W * 0.5 + 1.8, 0), 1.0), "kind": "baggage", "name": "Baggage reclaim"})


func _food_court(p: Vector2, mb: MeshBuf, body: StaticBody3D) -> void:
	for k in 9:
		var tp := p + Vector2((k % 3 - 1) * 4.0, (k / 3 - 1) * 4.0)
		if h("fc%.1f%.1f" % [tp.x, tp.y]) % 3 != 0 and Props.has("outdoor_table_chair_set_01"):
			# the set's two chairs sit 0.55 m either side of the table along its local z
			var yaw := float(k) * 0.7
			var axis := Vector2(sin(yaw), cos(yaw))
			for c2 in 1 + h("fcn%.1f" % tp.x) % 2:
				var sp2 := tp + axis * (0.62 if c2 == 0 else -0.56)
				_person("sit", sp2, 0.0, (tp - sp2).normalized())
		if _prop("outdoor_table_chair_set_01", _v3(tp, 0.0), float(k) * 0.7):
			_add_box_collider(body, _v3(tp, 0.45), Vector3(1.4, 0.9, 1.4))
			continue
		_wood_mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), _v3(tp, 0.72)), 0.7, 0.7, 0.0, 0.05, Color(1, 1, 1), 14)
		mb.box(_v3(tp, 0.36), Vector3(0.1, 0.72, 0.1), Color(0.2, 0.2, 0.2))
		for c in 4:
			var cp := tp + Vector2.from_angle(c * PI / 2) * 1.05
			_wood_mb.box(_v3(cp, 0.45), Vector3(0.45, 0.06, 0.45), Color(0.9, 0.9, 0.9))
			mb.box(_v3(cp, 0.22), Vector3(0.05, 0.45, 0.05), Color(0.2, 0.2, 0.2))
		_add_box_collider(body, _v3(tp, 0.45), Vector3(1.4, 0.9, 1.4))
	var names := ["Noodles", "Grill", "Café"]
	for k in 3:
		var cp := p + Vector2((k - 1) * 5.0, -8.0)
		_wood_mb.box(_v3(cp, 0.55), Vector3(4.2, 1.1, 1.2), Color(0.9, 0.85, 0.8))
		mb.box(_v3(cp + Vector2(0, -0.8), 1.8), Vector3(4.4, 3.6, 0.2), Color.from_hsv(k * 0.3, 0.4, 0.8))
		_add_box_collider(body, _v3(cp, 0.55), Vector3(4.2, 1.1, 1.2))
		_label(_v3(cp + Vector2(0, -0.68), 3.0), names[k], 48, 0.012, Color(1, 1, 1), false)
		_person("stand", cp + Vector2(0.8, -0.2), 0.0, Vector2(0, 1), -1, "cook%d%.1f" % [k, p.x])
		_person("stand", cp + Vector2(-0.6, 1.4), 0.0, Vector2(0, -1), -1, "buyer%d%.1f" % [k, p.x])
	_hanging_sign(_v3(p, 4.8), "FOOD COURT", mb, 7.0)
	desks.append({"pos": _v3(p + Vector2(0, -6.5), 1.0), "kind": "food", "name": "Food court"})


func _lounge(p: Vector2, mb: MeshBuf, body: StaticBody3D) -> void:
	var W := 16.0
	var D := 11.0
	var part := Color(0.25, 0.3, 0.35)
	for side in [-1.0, 1.0]:
		mb.box(_v3(p + Vector2(side * W * 0.5, 0), 1.1), Vector3(0.2, 2.2, D), part)
		_add_box_collider(body, _v3(p + Vector2(side * W * 0.5, 0), 1.1), Vector3(0.2, 2.2, D))
	mb.box(_v3(p + Vector2(0, -D * 0.5), 1.1), Vector3(W, 2.2, 0.2), part)
	_add_box_collider(body, _v3(p + Vector2(0, -D * 0.5), 1.1), Vector3(W, 2.2, 0.2))
	for side in [-1.0, 1.0]:
		mb.box(_v3(p + Vector2(side * (W * 0.25 + 1.0), D * 0.5), 1.1), Vector3(W * 0.5 - 2.0, 2.2, 0.2), part)
		_add_box_collider(body, _v3(p + Vector2(side * (W * 0.25 + 1.0), D * 0.5), 1.1), Vector3(W * 0.5 - 2.0, 2.2, 0.2))
	for k in 6:
		var sp := p + Vector2((k % 3 - 1) * 4.5, (k / 3) * 4.0 - 2.5)
		var seat_id := "Sofa_01" if k % 2 == 0 else "modern_arm_chair_01"
		if k % 2 == 0:
			_person("sit", sp + Vector2(-0.4, 0.1), 0.0, Vector2(0, 1))
		if _prop(seat_id, _v3(sp, 0.0), 0.0):
			_prop("modern_coffee_table_01", _v3(sp + Vector2(0, 1.1), 0.0), 0.0)
			continue
		_soft_mb.box(_v3(sp, 0.25), Vector3(2.2, 0.5, 0.9), Color(1, 1, 1))
		_soft_mb.box(_v3(sp + Vector2(0, -0.4), 0.65), Vector3(2.2, 0.8, 0.2), Color(1, 1, 1))
		_wood_mb.box(_v3(sp + Vector2(0, 1.0), 0.25), Vector3(1.0, 0.5, 0.6), Color(0.7, 0.6, 0.5))
	var lb := _label(_v3(p + Vector2(0, D * 0.5 + 0.12), 1.7), "LOUNGE", 56, 0.012, Color(0.95, 0.8, 0.4), false)
	lb.name = "LoungeSign"
	desks.append({"pos": _v3(p, 1.0), "kind": "lounge", "name": "Lounge"})


# --------------------------------------------------------------------------- props (Poly Haven models)
func _prop(id: String, pos: Vector3, yaw := 0.0, sc := 1.0) -> bool:
	if not Props.has(id):
		return false
	prop_xf.get_or_add(id, []).append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), pos))
	return true


## countries that drive on the left
const LEFT_HAND := ["EGLL", "RJTT", "YSSY", "WSSS", "NGTA", "ANYN"]

const PROP_VIS := {"street_lamp_02": [900.0, 500.0, false], "street_lamp_01": [900.0, 500.0, false],
	"exterior_aircon_unit": [1200.0, 600.0, false], "shrub_03": [700.0, 400.0, true], "shrub_04": [700.0, 400.0, true],
	"Barrel_01": [600.0, 400.0, true], "wooden_crate_01": [600.0, 400.0, true], "plastic_crate_02": [600.0, 400.0, true],
	"utility_box_01": [600.0, 400.0, true], "painted_wooden_bench": [500.0, 400.0, true], "planter_box_01": [600.0, 400.0, true]}


func _place_props() -> void:
	for id in prop_xf:
		var v: Array = PROP_VIS.get(id, [250.0, 300.0, true])
		if id.begins_with("pp/car_"):
			v = [650.0, 250.0, false]
		elif id.begins_with("pp/"):
			v = [300.0, 300.0, false]
		Props.place(root, id, prop_xf[id], v[0], v[1], v[2])


## Street lamps along main roads, rooftop air-conditioning units, benches and
## planters outside terminals, crates and barrels by hangars.
func _outdoor_props() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lamp_id := "street_lamp_02" if info.get("size", "") != "small" else "street_lamp_01"
	var lamps := 0
	for r in data.get("roads", []):
		if not r["kind"] in ["primary", "secondary", "tertiary", "trunk", "primary_link", "secondary_link"] or r.get("bridge", false) or r.get("tunnel", false):
			continue
		var pts := P(r["pts"])
		var off: float = ROAD_WIDTH.get(r["kind"], 8.0) * 0.5 + 1.2
		var acc := 20.0
		var side := 1.0
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var L := a.distance_to(b)
			if L < 0.1:
				continue
			var d := (b - a) / L
			var nrm := Vector2(-d.y, d.x)
			var t := acc
			while t < L:
				var q := a + d * t + nrm * off * side
				if q.length() < 6000.0 and terrain.contains(q.x, q.y, 20.0) and lamps < 2500:
					var face := -nrm * side
					_prop(lamp_id, _v3(q, terrain.height(q.x, q.y)), atan2(face.x, face.y))
					lamps += 1
				side = -side
				t += 42.0
			acc = t - L
	# terminal forecourts: benches, planters and shrubs along the landside wall
	for t in terminals:
		var poly: PackedVector2Array = t["poly"]
		var k := 0
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var L := a.distance_to(b)
			if L < 20.0:
				continue
			var d := (b - a) / L
			var outn := Vector2(d.y, -d.x)
			var x := 8.0
			while x < L - 8.0:
				var q := a + d * x + outn * 4.0
				var clear := true
				for ap in aprons:
					if Geometry2D.is_point_in_polygon(q, ap) or dist_to_edges(q, ap) < 25.0:
						clear = false
						break
				if clear and not Geometry2D.is_point_in_polygon(q, poly):
					var g := terrain.height(q.x, q.y)
					var yaw := atan2(outn.x, outn.y)
					match k % 3:
						0: _prop("painted_wooden_bench", _v3(q, g), yaw)
						1: _prop("planter_box_01", _v3(q, g), yaw)
						2: _prop("shrub_03", _v3(q + outn * 1.5, g), rng.randf() * TAU, rng.randf_range(0.8, 1.3))
					k += 1
				x += 9.0
	# cargo clutter beside hangars
	for hg in data.get("hangars", []):
		var poly := P(hg["poly"])
		if poly.size() < 3:
			continue
		var c := centroid(poly)
		var a := poly[0]
		var dir := (a - c).normalized()
		var base := a + dir * 4.0
		for n in 6:
			var q := base + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
			if Geometry2D.is_point_in_polygon(q, poly):
				continue
			var id: String = ["Barrel_01", "wooden_crate_01", "plastic_crate_02", "utility_box_01"][rng.randi() % 4]
			_prop(id, _v3(q, terrain.height(q.x, q.y)), rng.randf() * TAU)


# --------------------------------------------------------------------------- walk-in stores
const STORE_W := 9.0
const STORE_D := 7.0
const STORE_H := 3.2


## A walk-in shop: three walls, an open front with a sign, shelves full of
## products you can browse (E at a shelf) and a till counter. Front faces +Z.
func _store(p: Vector2, nm: String, hh: int, mb: MeshBuf, body: StaticBody3D) -> void:
	var W := STORE_W
	var D := STORE_D
	var col := Color.from_hsv(float(hh % 13) / 13.0, 0.55, 0.7)
	var wall := Color(0.93, 0.92, 0.89)
	var items := ShopCatalog.items_for(nm, info)
	var walls := [
		[Vector2(0, -D * 0.5), Vector3(W, STORE_H, 0.15)],
		[Vector2(-W * 0.5, 0), Vector3(0.15, STORE_H, D)],
		[Vector2(W * 0.5, 0), Vector3(0.15, STORE_H, D)],
		[Vector2(-W * 0.5 + 1.0, D * 0.5), Vector3(2.0, STORE_H, 0.15)],
		[Vector2(W * 0.5 - 1.0, D * 0.5), Vector3(2.0, STORE_H, 0.15)],
	]
	for w in walls:
		mb.box(_v3(p + w[0], STORE_H * 0.5), w[1], wall)
		_add_box_collider(body, _v3(p + w[0], STORE_H * 0.5), w[1])
	# shop front: coloured fascia over the entrance and display windows on the stubs
	mb.box(_v3(p + Vector2(0, D * 0.5), STORE_H + 0.35), Vector3(W + 0.3, 0.7, 0.3), col)
	for sx in [-1.0, 1.0]:
		mb.box(_v3(p + Vector2(sx * (W * 0.5 - 1.0), D * 0.5 + 0.09), 1.5), Vector3(1.6, 1.8, 0.03), Color(0.55, 0.7, 0.8))
	_wood_mb.box(_v3(p, 0.02), Vector3(W - 0.15, 0.04, D - 0.15), Color(1, 1, 1))
	var lb := _label(_v3(p + Vector2(0, D * 0.5 + 0.17), STORE_H + 0.35), nm, 56, 0.011, Color.WHITE, false)
	lb.outline_size = 0
	var lb2 := _label(_v3(p + Vector2(0, -D * 0.5 - 0.09), STORE_H - 0.4), nm, 48, 0.012, col.darkened(0.3), false)
	lb2.rotation.y = PI
	var lamp := OmniLight3D.new()
	lamp.position = _v3(p, STORE_H - 0.3)
	lamp.omni_range = 7.0
	lamp.light_energy = 0.7
	lamp.light_color = Color(1.0, 0.95, 0.85)
	root.add_child(lamp)
	# till counter at the front right
	var till := p + Vector2(W * 0.5 - 1.5, D * 0.5 - 1.3)
	_wood_mb.box(_v3(till, 0.5), Vector3(2.2, 1.0, 0.7), Color(0.9, 0.85, 0.8))
	if not _prop("CashRegister_01", _v3(till + Vector2(0.4, 0), 1.0), PI):
		mb.box(_v3(till + Vector2(0.4, 0), 1.12), Vector3(0.35, 0.22, 0.3), Color(0.15, 0.15, 0.17))
	_add_box_collider(body, _v3(till, 0.5), Vector3(2.2, 1.0, 0.7))
	desks.append({"pos": _v3(till + Vector2(0, -0.9), 1.0), "kind": "till", "name": nm, "shop": nm})
	_person("stand", till + Vector2(-0.3, 0.75), 0.0, Vector2(0, -1), -1, "cashier" + nm + str(hh))
	if items.is_empty():
		# currency exchange: just a long counter with a rates board
		mb.box(_v3(p + Vector2(0, -D * 0.5 + 0.6), 0.55), Vector3(W - 1.0, 1.1, 0.8), Color(0.3, 0.32, 0.38))
		mb.box(_v3(p + Vector2(0, -D * 0.5 + 0.1), 2.2), Vector3(3.0, 1.2, 0.05), Color(0.05, 0.05, 0.06))
		_label(_v3(p + Vector2(0, -D * 0.5 + 0.14), 2.2), "USD  EUR  GBP  JPY\nBUY  SELL", 32, 0.008, Color(1.0, 0.6, 0.1), false)
		_add_box_collider(body, _v3(p + Vector2(0, -D * 0.5 + 0.6), 0.55), Vector3(W - 1.0, 1.1, 0.8))
		desks.append({"pos": _v3(p + Vector2(0, -D * 0.5 + 1.6), 1.0), "kind": "exchange", "name": nm})
		return
	# shelves: back wall, left wall, and a double-sided island
	var shelves := [
		{"c": p + Vector2(0, -D * 0.5 + 0.4), "len": W - 1.2, "x": true, "face": Vector2(0, 1)},
		{"c": p + Vector2(-W * 0.5 + 0.4, -0.6), "len": D - 2.6, "x": false, "face": Vector2(1, 0)},
		{"c": p + Vector2(0.4, -0.3), "len": 3.2, "x": false, "face": Vector2(-1, 0), "double": true},
		{"c": p + Vector2(W * 0.5 - 0.4, -1.3), "len": D - 4.0, "x": false, "face": Vector2(-1, 0)},
	]
	var n := shelves.size()
	for si in n:
		var sh: Dictionary = shelves[si]
		var sub: Array = []
		for k in items.size():
			if k % n == si or items.size() <= si:
				sub.append(items[k])
		if sub.is_empty():
			sub = items
		_shelf_unit(sh["c"], sh["len"], sh["x"], sh["face"], sh.get("double", false), sub, hh + si, mb, body)
		var front: Vector2 = sh["c"] + sh["face"] * 1.1
		desks.append({"pos": _v3(front, 1.0), "kind": "shelf", "name": nm, "shop": nm, "items": sub})
		if (hh + si) % 3 == 0:
			var along: Vector2 = Vector2(sh["face"].y, -sh["face"].x)
			_person("stand", front + along * 0.8, 0.0, -sh["face"], -1, "browse%s%d%d" % [nm, hh, si])
		if sh.get("double", false):
			desks.append({"pos": _v3(sh["c"] - sh["face"] * 1.1, 1.0), "kind": "shelf", "name": nm, "shop": nm, "items": sub})


func _shelf_unit(c: Vector2, length: float, along_x: bool, face: Vector2, double: bool, items: Array, seed_i: int, mb: MeshBuf, body: StaticBody3D) -> void:
	var depth := 0.8 if double else 0.45
	var size := Vector3(length, 1.9, depth) if along_x else Vector3(depth, 1.9, length)
	var frame := Color(0.82, 0.83, 0.85)
	var axis := Vector2(1, 0) if along_x else Vector2(0, 1)
	# back panel (centre for an island, against the wall otherwise), ends and boards
	var back := c if double else c - face * (depth * 0.5 - 0.02)
	mb.box(_v3(back, 0.95), Vector3(length, 1.9, 0.04) if along_x else Vector3(0.04, 1.9, length), frame.darkened(0.1))
	for e in [-1.0, 1.0]:
		mb.box(_v3(c + axis * e * length * 0.5, 0.95), Vector3(0.04, 1.9, depth) if along_x else Vector3(depth, 1.9, 0.04), frame)
	var levels := [0.12, 0.58, 1.04, 1.5]
	for y in levels:
		mb.box(_v3(c, y), Vector3(size.x, 0.03, size.z), frame)
	_add_box_collider(body, _v3(c, 0.95), size)
	# products, packed along each board from the back panel outwards
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i * 7919 + 17
	var faces := [face, -face] if double else [face]
	for f in faces:
		var start: Vector2 = c + f * 0.03 if double else back + f * 0.03
		var room := (depth * 0.5 if double else depth) - 0.06
		for y in levels:
			var t := -length * 0.5 + 0.08
			while t < length * 0.5 - 0.15:
				var it: Array = items[rng.randi() % items.size()]
				var w := rng.randf_range(0.12, 0.3)
				var hgt := rng.randf_range(0.12, 0.36)
				var d := rng.randf_range(0.12, room)
				var col: Color = it[2]
				col = col.lightened(rng.randf_range(-0.1, 0.15))
				var pos2: Vector2 = start + f * (d * 0.5) + axis * (t + w * 0.5)
				var bsize := Vector3(w * 0.9, hgt, d) if along_x else Vector3(d, hgt, w * 0.9)
				mb.box(_v3(pos2, y + 0.015 + hgt * 0.5), bsize, col)
				t += w + rng.randf_range(0.0, 0.04)
