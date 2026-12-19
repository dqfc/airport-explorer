class_name WorldMap
extends Control
## Equirectangular world map drawn from Natural Earth land polygons.

signal airport_clicked(icao: String)

const LAT_TOP := 78.0
const LAT_BOTTOM := -58.0

var selected := ""
var hovered := ""
var route_from := ""
var route_to := ""
var plane_pos := Vector2.INF  # (lon, lat)
var plane_heading := 0.0
var show_labels := true
var interactive := true

var _tris: Array = []   # [PackedVector2Array points (lon, lat), PackedInt32Array idx]


func _ready() -> void:
	for ring in Game.world_rings:
		var max_lat := -90.0
		for p in ring:
			max_lat = maxf(max_lat, p.y)
		if max_lat < LAT_BOTTOM:
			continue
		var idx := Geometry2D.triangulate_polygon(ring)
		if idx.is_empty():
			continue
		_tris.append([ring, idx])
	mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE


func map_rect() -> Rect2:
	var aspect := 360.0 / (LAT_TOP - LAT_BOTTOM)
	var w := size.x
	var hgt := w / aspect
	if hgt > size.y:
		hgt = size.y
		w = hgt * aspect
	return Rect2((size - Vector2(w, hgt)) * 0.5, Vector2(w, hgt))


func project(lon: float, lat: float) -> Vector2:
	var r := map_rect()
	return r.position + Vector2((lon + 180.0) / 360.0 * r.size.x, (LAT_TOP - lat) / (LAT_TOP - LAT_BOTTOM) * r.size.y)


func _draw() -> void:
	var r := map_rect()
	draw_rect(r, Color(0.07, 0.16, 0.27))
	# graticule
	for lon in range(-180, 181, 30):
		draw_line(project(lon, LAT_TOP), project(lon, LAT_BOTTOM), Color(1, 1, 1, 0.06), 1.0)
	for lat in range(-60, 90, 30):
		draw_line(project(-180, lat), project(180, lat), Color(1, 1, 1, 0.06 if lat != 0 else 0.15), 1.0)
	# land
	var land := Color(0.29, 0.38, 0.3)
	for t in _tris:
		var ring: PackedVector2Array = t[0]
		var pts := PackedVector2Array()
		pts.resize(ring.size())
		for i in ring.size():
			pts[i] = project(ring[i].x, ring[i].y)
		var cols := PackedColorArray([land])
		cols.resize(pts.size())
		cols.fill(land)
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), t[1], pts, cols)
	for t in _tris:
		var ring2: PackedVector2Array = t[0]
		var outline := PackedVector2Array()
		for p in ring2:
			outline.append(project(p.x, p.y))
		outline.append(outline[0])
		draw_polyline(outline, Color(0.5, 0.62, 0.5, 0.7), 1.0)
	# route
	if route_from != "" and route_to != "":
		var a: Dictionary = Game.airport(route_from)
		var b: Dictionary = Game.airport(route_to)
		var pts2 := Geo.route_points(a["lat"], a["lon"], b["lat"], b["lon"], 96)
		var seg := PackedVector2Array()
		for i in pts2.size():
			if i > 0 and absf(pts2[i].x - pts2[i - 1].x) > 180.0:
				if seg.size() > 1:
					draw_polyline(seg, Color(1.0, 0.8, 0.3), 2.0, true)
				seg = PackedVector2Array()
			seg.append(project(pts2[i].x, pts2[i].y))
		if seg.size() > 1:
			draw_polyline(seg, Color(1.0, 0.8, 0.3), 2.0, true)
	# airports
	var font := get_theme_default_font()
	for ap in Game.airports:
		var p := project(ap["lon"], ap["lat"])
		var col := Color(1.0, 0.55, 0.2) if ap["has_data"] else Color(0.6, 0.6, 0.6)
		var rad := 5.0
		if ap["icao"] == selected:
			col = Color(0.3, 1.0, 0.5)
			rad = 8.0
		elif ap["icao"] == hovered:
			rad = 7.0
		draw_circle(p, rad + 2.0, Color(0, 0, 0, 0.6))
		draw_circle(p, rad, col)
		if show_labels:
			var txt := "%s  %s" % [ap["iata"], ap["city"]]
			draw_string_outline(font, p + Vector2(10, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.8))
			draw_string(font, p + Vector2(10, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	# aircraft marker
	if plane_pos != Vector2.INF:
		var c := project(plane_pos.x, plane_pos.y)
		var a2 := deg_to_rad(plane_heading)
		var d := Vector2(sin(a2), -cos(a2))
		var rr := Vector2(-d.y, d.x)
		var shape := PackedVector2Array([c + d * 12.0, c + rr * 9.0 - d * 2.0, c - d * 4.0, c - rr * 9.0 - d * 2.0])
		draw_colored_polygon(shape, Color.WHITE)
		draw_polyline(PackedVector2Array([shape[0], shape[1], shape[2], shape[3], shape[0]]), Color.BLACK, 1.5)


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventMouseMotion:
		var h := _airport_at(event.position)
		if h != hovered:
			hovered = h
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var a := _airport_at(event.position)
		if a != "":
			airport_clicked.emit(a)


func _airport_at(pos: Vector2) -> String:
	for ap in Game.airports:
		if project(ap["lon"], ap["lat"]).distance_to(pos) < 12.0:
			return ap["icao"]
	return ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
