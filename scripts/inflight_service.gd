class_name InflightService
extends Node3D
## Cabin crew, trolley service (drinks, meals, snacks), call button, tray table
## and the seat-back screen. Owned by the flight scene (scripts/flight.gd).

const DRINKS := ["Water", "Sparkling water", "Orange juice", "Apple juice", "Coffee", "Tea", "Cola", "Beer", "Red wine", "White wine"]
const DRINK_COLORS := {"Water": Color(0.8, 0.9, 1.0), "Sparkling water": Color(0.85, 0.95, 1.0), "Orange juice": Color(1.0, 0.6, 0.1),
	"Apple juice": Color(0.95, 0.8, 0.35), "Coffee": Color(0.25, 0.14, 0.07), "Tea": Color(0.6, 0.35, 0.12), "Cola": Color(0.15, 0.06, 0.03),
	"Beer": Color(0.95, 0.75, 0.25), "Red wine": Color(0.45, 0.03, 0.08), "White wine": Color(0.95, 0.9, 0.6)}
const SNACKS := ["Pretzels", "Chocolate cookies", "Cheese and crackers", "Fresh fruit", "Cup noodles"]
const BREAKFASTS := ["Cheese omelette with potatoes", "Pancakes with maple syrup", "Yoghurt with granola and fruit"]

var flight: Node             # the flight scene
var cabin: Cabin
var livery: Dictionary
var services: Array = []     # {kind, t, done}
var active: Dictionary = {}  # current trolley run
var crew_idle: Node3D
var crew_walk: Node3D
var trolley: AnimatableBody3D
var tray: Node3D
var tray_until := -1.0
var served := {}             # service index -> true
var menu: PanelContainer
var menu_box: VBoxContainer
var menu_title: Label
var menu_open := false
var call_pending := -1.0
var screen_mode := 0
var screen_vp: SubViewport
var screen_map: WorldMap
var screen_text: Label
var screen_quad: MeshInstance3D
var _mat: StandardMaterial3D


func setup(f: Node, c: Cabin, liv: Dictionary, ui_root: Control) -> void:
	flight = f
	cabin = c
	livery = liv
	_mat = Mats.pbr("plastic", 1.0, true, false, 0.7, 0.2)
	_plan_services()
	crew_idle = _make_crew(liv.get("tail", Color(0.2, 0.3, 0.6)))
	crew_idle.position = Vector3(cabin.aisle_x[0] if cabin.aisle_x.size() > 0 else 0.0, 0, cabin.z_front + 1.5)
	crew_idle.rotation.y = PI
	add_child(crew_idle)
	_make_menu(ui_root)
	_make_screen()


func _plan_services() -> void:
	var ph: Array = flight.phases
	var cruise: Dictionary = ph[3]
	var cruise_dur: float = cruise["dur"]
	var cruise_t0: float = cruise["t0"]
	if cruise_dur < 1800.0:
		services.append({"kind": "drinks", "t": ph[2]["t0"] + ph[2]["dur"] * 0.55})
	else:
		services.append({"kind": "drinks", "t": cruise_t0 + 600.0})
	if cruise_dur > 5400.0:
		services.append({"kind": "meal", "t": cruise_t0 + 2400.0})
	if cruise_dur > 5.0 * 3600.0:
		services.append({"kind": "drinks", "t": cruise_t0 + cruise_dur * 0.5})
	if cruise_dur > 3.0 * 3600.0:
		services.append({"kind": "breakfast" if cruise_dur > 7.0 * 3600.0 else "snack", "t": cruise_t0 + cruise_dur - 2400.0})


# ------------------------------------------------------------------ models
func _make_crew(uniform: Color) -> Node3D:
	var n := Node3D.new()
	var mb := MeshBuf.new()
	var skin := Color(0.85, 0.66, 0.52)
	var dark := Color(0.1, 0.1, 0.12)
	mb.box(Vector3(-0.1, 0.42, 0), Vector3(0.13, 0.84, 0.15), dark)
	mb.box(Vector3(0.1, 0.42, 0), Vector3(0.13, 0.84, 0.15), dark)
	mb.box(Vector3(0, 0.95, 0), Vector3(0.38, 0.35, 0.22), uniform.darkened(0.2))
	mb.box(Vector3(0, 1.28, 0), Vector3(0.4, 0.45, 0.22), uniform)
	mb.box(Vector3(0, 1.48, -0.112), Vector3(0.14, 0.12, 0.01), Color(0.95, 0.95, 0.95))
	mb.box(Vector3(-0.25, 1.2, -0.08), Vector3(0.09, 0.5, 0.1), uniform, Basis(Vector3.RIGHT, 0.5))
	mb.box(Vector3(0.25, 1.2, -0.08), Vector3(0.09, 0.5, 0.1), uniform, Basis(Vector3.RIGHT, 0.5))
	mb.box(Vector3(0, 1.56, 0), Vector3(0.1, 0.08, 0.1), skin)
	mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(0, 1.6, 0)), 0.11, 0.1, 0.0, 0.24, skin, 10)
	mb.box(Vector3(0, 1.8, 0.03), Vector3(0.23, 0.1, 0.22), Color(0.2, 0.14, 0.1))
	mb.box(Vector3(0, 1.83, 0), Vector3(0.24, 0.06, 0.24), uniform.darkened(0.3))
	var mi := mb.to_instance(_mat, "Crew")
	n.add_child(mi)
	return n


func _make_trolley() -> AnimatableBody3D:
	var b := AnimatableBody3D.new()
	b.sync_to_physics = false
	var mb := MeshBuf.new()
	var steel := Color(0.75, 0.77, 0.8)
	mb.box(Vector3(0, 0.55, 0), Vector3(0.32, 0.95, 0.8), steel)
	for k in 4:
		mb.box(Vector3(0.162, 0.25 + k * 0.2, 0), Vector3(0.01, 0.16, 0.72), Color(0.6, 0.62, 0.66))
		mb.box(Vector3(-0.162, 0.25 + k * 0.2, 0), Vector3(0.01, 0.16, 0.72), Color(0.6, 0.62, 0.66))
	mb.box(Vector3(0, 1.04, 0), Vector3(0.34, 0.03, 0.82), Color(0.3, 0.3, 0.32))
	for k in 6:
		var col: Color = DRINK_COLORS[DRINKS[k]]
		mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(-0.08 + (k % 2) * 0.16, 1.055, -0.3 + (k / 2) * 0.22)), 0.035, 0.035, 0.0, 0.22, col, 8)
	for k in 4:
		mb.box(Vector3(-0.12 + (k % 2) * 0.24, 0.04, -0.32 + (k / 2) * 0.64), Vector3(0.05, 0.08, 0.08), Color(0.1, 0.1, 0.1))
	b.add_child(mb.to_instance(_mat, "Trolley"))
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.34, 1.1, 0.82)
	cs.shape = bs
	cs.position.y = 0.55
	b.add_child(cs)
	return b


func _show_tray(kind: String, item: String, drink: String) -> void:
	if tray:
		tray.queue_free()
	tray = Node3D.new()
	var mb := MeshBuf.new()
	var sp: Vector3 = flight.seat_pos
	var tz := sp.z - cabin.row_pitch + 0.47
	mb.box(Vector3(sp.x, 0.71, tz), Vector3(0.42, 0.03, 0.3), Color(0.55, 0.55, 0.58))
	mb.box(Vector3(sp.x, 0.73, tz), Vector3(0.38, 0.015, 0.27), Color(0.85, 0.8, 0.7))
	if kind != "drinks" and kind != "call":
		mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(sp.x - 0.04, 0.74, tz)), 0.1, 0.1, 0.0, 0.02, Color(0.98, 0.98, 0.98), 16)
		var food := Color(0.8, 0.55, 0.25) if kind != "snack" else Color(0.75, 0.55, 0.3)
		mb.box(Vector3(sp.x - 0.04, 0.765, tz), Vector3(0.12, 0.035, 0.1), food)
		mb.box(Vector3(sp.x - 0.06, 0.765, tz + 0.02), Vector3(0.06, 0.03, 0.05), Color(0.3, 0.55, 0.2))
		mb.box(Vector3(sp.x + 0.14, 0.745, tz + 0.06), Vector3(0.02, 0.01, 0.16), Color(0.8, 0.8, 0.82))
		mb.box(Vector3(sp.x + 0.12, 0.76, tz - 0.07), Vector3(0.07, 0.05, 0.07), Color(0.9, 0.75, 0.5))
	var col: Color = DRINK_COLORS.get(drink, Color(0.8, 0.9, 1.0))
	mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(sp.x + 0.12, 0.74, tz - 0.07 if kind == "drinks" else tz + 0.08)), 0.035, 0.04, 0.0, 0.1, Color(0.95, 0.95, 0.97), 10)
	mb.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(sp.x + 0.12, 0.745, tz - 0.07 if kind == "drinks" else tz + 0.08)), 0.033, 0.036, 0.0, 0.085, col, 10)
	tray.add_child(mb.to_instance(_mat, "Tray"))
	cabin.node.add_child(tray)
	tray_until = Game.utc + (1500.0 if kind in ["meal", "breakfast"] else 900.0)


# ------------------------------------------------------------------ seat-back screen
func _make_screen() -> void:
	screen_vp = SubViewport.new()
	screen_vp.size = Vector2i(480, 300)
	screen_vp.transparent_bg = false
	screen_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(screen_vp)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.05, 0.1)
	bg.size = Vector2(480, 300)
	screen_vp.add_child(bg)
	screen_map = WorldMap.new()
	screen_map.interactive = false
	screen_map.show_labels = false
	screen_map.position = Vector2(0, 30)
	screen_map.size = Vector2(480, 240)
	screen_map.route_from = flight.flight["from"]
	screen_map.route_to = flight.flight["to"]
	screen_vp.add_child(screen_map)
	screen_text = Label.new()
	screen_text.position = Vector2(10, 4)
	screen_text.size = Vector2(460, 290)
	screen_text.add_theme_font_size_override("font_size", 18)
	screen_text.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	screen_vp.add_child(screen_text)
	screen_quad = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.21, 0.131)
	screen_quad.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = screen_vp.get_texture()
	screen_quad.material_override = m
	var sp: Vector3 = flight.seat_pos
	var tilt := Basis(Vector3.RIGHT, 0.12)
	screen_quad.transform = Transform3D(tilt, Vector3(sp.x, 0.95, sp.z - cabin.row_pitch + 0.315) + tilt * Vector3(0, 0, 0.012))
	cabin.node.add_child(screen_quad)


func _update_screen(st: Dictionary, remaining: float) -> void:
	screen_map.visible = screen_mode == 0
	screen_quad.visible = screen_mode != 2
	var f: Dictionary = flight.flight
	if screen_mode == 0:
		screen_map.plane_pos = flight.map.plane_pos
		screen_map.plane_heading = flight.map.plane_heading
		screen_map.queue_redraw()
		screen_text.text = "%s → %s   ·   %s to go" % [Game.airport(f["from"])["iata"], Game.airport(f["to"])["iata"], Game.duration_text(remaining)]
	else:
		var dest: Dictionary = Game.airport(f["to"])
		screen_text.text = "FLIGHT %s\n%s\n\nPhase: %s\nAltitude: %d ft\nGround speed: %d km/h\nTime to destination: %s\nLocal time in %s: %s\n\nV: switch screen" % [
			f["number"], livery["name"], st["name"], int(float(st["alt"]) * 3.28084), int(float(st["speed"]) * 3.6),
			Game.duration_text(remaining), dest["city"], Game.local_clock(dest["icao"])]


func cycle_screen() -> void:
	screen_mode = (screen_mode + 1) % 3
	flight._say(["Seat screen: moving map", "Seat screen: flight information", "Seat screen off"][screen_mode], 2.0)


# ------------------------------------------------------------------ menu
func _make_menu(root: Control) -> void:
	menu = PanelContainer.new()
	menu.add_theme_stylebox_override("panel", AirportHUD.panel_style(0.94))
	AirportHUD.place(menu, Control.PRESET_CENTER, Vector2(-230, -230), Vector2(460, 0))
	menu.visible = false
	root.add_child(menu)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	menu.add_child(v)
	menu_title = Label.new()
	menu_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_title.custom_minimum_size = Vector2(430, 0)
	menu_title.add_theme_font_size_override("font_size", 20)
	menu_title.add_theme_color_override("font_color", Color(1, 0.85, 0.35))
	v.add_child(menu_title)
	menu_box = VBoxContainer.new()
	v.add_child(menu_box)


func _open_menu(title: String, options: Array, on_pick: Callable) -> void:
	menu_title.text = title
	for c in menu_box.get_children():
		c.queue_free()
	for o in options:
		var b := Button.new()
		b.text = o
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			_close_menu()
			on_pick.call(o))
		menu_box.add_child(b)
	var no := Button.new()
	no.text = "No, thank you"
	no.pressed.connect(func():
		_close_menu()
		on_pick.call(""))
	menu_box.add_child(no)
	menu.visible = true
	menu_open = true
	flight.scale_idx = 0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_menu() -> void:
	menu.visible = false
	menu_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _meal_options() -> Array:
	var f: Dictionary = flight.flight
	var dest: Dictionary = Game.airport(f["to"])
	var orig: Dictionary = Game.airport(f["from"])
	var opts := ["Chicken with rice and vegetables", "Beef with mashed potatoes", "Vegetarian pasta with tomato and basil"]
	var df: Array = dest.get("food", [])
	if df.size() > 0:
		opts.append("%s special: %s" % [dest["country"], df[0]])
	var of: Array = orig.get("food", [])
	if of.size() > 1:
		opts.append("%s special: %s" % [orig["country"], of[1]])
	return opts


## Offer the service to the player (when the trolley reaches the row).
func _offer(kind: String) -> void:
	var crew_line := "%s cabin crew" % livery["name"]
	match kind:
		"drinks", "call":
			_open_menu("%s: Would you like something to drink?" % crew_line, DRINKS, func(d: String):
				if d != "":
					_show_tray("drinks", "", d)
					flight._say("Here's your %s. Enjoy!" % d.to_lower(), 3.0))
		"snack":
			_open_menu("%s: A snack before landing?" % crew_line, SNACKS, func(s2: String):
				if s2 == "":
					return
				_open_menu("And to drink?", DRINKS, func(d: String):
					_show_tray("snack", s2, d)
					flight._say("%s%s. Enjoy!" % [s2, (" and " + d.to_lower()) if d != "" else ""], 3.0)))
		"meal", "breakfast":
			var opts := _meal_options() if kind == "meal" else BREAKFASTS.duplicate()
			_open_menu("%s: %s is served. What would you like?" % [crew_line, "Dinner" if kind == "meal" else "Breakfast"], opts, func(m: String):
				if m == "":
					return
				_open_menu("And to drink with your meal?", DRINKS, func(d: String):
					_show_tray(kind, m, d)
					flight._say("%s%s. Bon appétit!" % [m, (", with " + d.to_lower()) if d != "" else ""], 4.0)))


# ------------------------------------------------------------------ crew movement
func call_crew() -> void:
	var t: float = Game.utc - float(flight.flight["dep"])
	if not active.is_empty() or call_pending > 0.0:
		flight._say("The cabin crew will be with you shortly.", 2.5)
		return
	var idx: int = int(Schedule.phase_state(flight.phases, t)["index"]) if t >= 0.0 else -1
	if idx != 3:
		flight._say("The crew are seated for %s. They'll come by once we're cruising." % ("take-off" if idx < 3 else "landing"), 3.0)
		return
	call_pending = Game.utc + 45.0
	flight._say("Ding! You pressed the call button.", 2.0)


func _start_run(kind: String, si: int) -> void:
	var aisle: float = flight._nearest_aisle(flight.seat_pos.x)
	if trolley == null:
		trolley = _make_trolley()
		add_child(trolley)
		crew_walk = _make_crew(livery.get("tail", Color(0.2, 0.3, 0.6)).lightened(0.1))
		add_child(crew_walk)
	trolley.visible = kind != "call"
	trolley.process_mode = Node.PROCESS_MODE_INHERIT if kind != "call" else Node.PROCESS_MODE_DISABLED
	crew_walk.visible = true
	active = {"kind": kind, "si": si, "x": aisle, "z": cabin.z_front + 2.0, "stop": 0.0, "offered": false,
		"next_row": cabin.z_front + 2.6, "back": false}
	match kind:
		"drinks": flight._say("Captain: The cabin crew will now be coming through the cabin with drinks.", 5.0)
		"meal": flight._say("We'll shortly be serving a meal. Please return to your seat and lower your tray table.", 5.0)
		"breakfast": flight._say("Good morning! We'll now be serving breakfast before our descent.", 5.0)
		"snack": flight._say("The cabin crew will now pass through the cabin with a light snack.", 5.0)


func _end_run() -> void:
	active = {}
	if trolley:
		trolley.visible = false
		trolley.process_mode = Node.PROCESS_MODE_DISABLED
	if crew_walk:
		crew_walk.visible = false


func update(sim_dt: float, real_dt: float, st: Dictionary, remaining: float) -> void:
	var t: float = Game.utc - float(flight.flight["dep"])
	_update_screen(st, remaining)
	# idle crew gently shifts weight
	crew_idle.position.y = sin(Time.get_ticks_msec() * 0.002) * 0.01
	if tray and Game.utc > tray_until:
		tray.queue_free()
		tray = null
		flight._say("A flight attendant clears your tray. Thank you!", 2.5)
	if int(st["index"]) >= 5 and tray:
		tray.queue_free()
		tray = null
	if menu_open:
		return
	if active.is_empty():
		if call_pending > 0.0 and Game.utc >= call_pending:
			call_pending = -1.0
			_start_run("call", -1)
			return
		for si in services.size():
			var s: Dictionary = services[si]
			if not s.get("done", false) and t >= float(s["t"]) and int(st["index"]) == 3:
				s["done"] = true
				_start_run(s["kind"], si)
				break
			if not s.get("done", false) and int(st["index"]) >= 4:
				s["done"] = true
		return
	# move along the aisle
	var row_z: float = flight.seat_pos.z
	var kind: String = active["kind"]
	var speed := 0.7
	var dz := minf(sim_dt, 30.0) * speed
	if active["stop"] > 0.0:
		active["stop"] -= minf(sim_dt, 30.0)
	elif not active["back"]:
		var z0: float = active["z"]
		var z1 := z0 + dz
		if kind != "call" and z1 >= active["next_row"]:
			z1 = active["next_row"]
			active["next_row"] += cabin.row_pitch
			active["stop"] = 8.0
		if not active["offered"] and z0 <= row_z - 0.3 and z1 >= row_z - 0.3:
			z1 = row_z - 0.3
			active["offered"] = true
			if flight.seated and flight.view_mode == 0:
				_offer(kind)
			elif kind != "call":
				flight._say("The crew passed your empty seat. Press B to call them when you're back.", 3.5)
			if kind == "call":
				active["back"] = true
		active["z"] = z1
		if z1 > cabin.z_back - 2.0:
			_end_run()
			return
	else:
		active["z"] -= dz * 2.0
		if active["z"] < cabin.z_front + 1.5:
			_end_run()
			return
	var x: float = active["x"]
	var z: float = active["z"]
	var moving: bool = active["stop"] <= 0.0
	var bob := absf(sin(Time.get_ticks_msec() * 0.008)) * 0.03 if moving else 0.0
	if trolley and trolley.visible:
		trolley.position = Vector3(x, 0, z)
		crew_walk.position = Vector3(x, bob, z - 0.75)
		crew_walk.rotation.y = PI
	else:
		crew_walk.position = Vector3(x, bob, z)
		crew_walk.rotation.y = PI if not active["back"] else 0.0
