extends Node3D
## In-flight scene. The aircraft stays at the origin and the world (ground,
## clouds, runways, sun) moves and tilts around it. Time can be sped up.

const TIME_SCALES := [1.0, 4.0, 16.0, 60.0, 240.0, 1000.0, 4000.0]
const VIEW_RADIUS := 300000.0

var flight: Dictionary
var origin: Dictionary
var dest: Dictionary
var spec: Dictionary
var dims: Dictionary
var livery: Dictionary
var phases: Array
var total := 0.0
var s_touch := 0.0
var taxi_out_len := 0.0
var taxi_in_len := 0.0
var roll_len := 0.0

var cabin: Cabin
var exterior: Node3D
var pivot: Node3D          # rotates to fake pitch; holds everything outside
var ground: MeshInstance3D
var ground_mat: ShaderMaterial
var dep_ground: Node3D
var arr_ground: Node3D
var clouds: Array = []
var cloud_layer := 1800.0
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial

var player: Player
var seat_cam: Camera3D
var ext_cam: Camera3D
var seated := true
var seat_pos := Vector3.ZERO
var seat_yaw := 0.0
var seat_pitch := 0.0
var view_mode := 0        # 0 cabin, 1 outside
var ext_yaw := 0.6
var ext_pitch := -0.15
var ext_dist := 0.0
var scale_idx := 0
var last_phase := -2
var pitch_now := 0.0
var shake_t := 0.0
var arrived := false
var map_big := false
var service: InflightService
var hud_root: Control

# HUD
var hud: CanvasLayer
var info: RichTextLabel
var map: WorldMap
var map_panel: PanelContainer
var prompt: Label
var toast: Label
var toast_time := 0.0
var bottom: Label
var pause_panel: PanelContainer

# engine sound
var audio: AudioStreamPlayer
var playback: AudioStreamGeneratorPlayback
var brown := 0.0
var engine_level := 0.2


func _ready() -> void:
	Game.clock_running = false
	flight = Game.ticket
	if flight.is_empty():
		# opened directly: make up a flight so the scene still works
		var deps := Schedule.departures(Game.playable_airports()[0]["icao"], Game.utc, 12.0)
		flight = deps[0]
		Game.ticket = flight
	origin = Game.airport(flight["from"])
	dest = Game.airport(flight["to"])
	spec = flight["aircraft"]
	dims = AircraftModel.dims(spec)
	livery = Schedule.airline(flight["airline"])
	phases = Schedule.profile(flight["distance"])
	var last: Dictionary = phases[phases.size() - 1]
	total = last["t0"] + last["dur"]
	s_touch = phases[6]["s0"]
	taxi_out_len = (phases[0]["v0"] + phases[0]["v1"]) * 0.5 * phases[0]["dur"]
	taxi_in_len = (phases[7]["v0"] + phases[7]["v1"]) * 0.5 * phases[7]["dur"]
	roll_len = (phases[6]["v0"] + phases[6]["v1"]) * 0.5 * phases[6]["dur"]
	_environment()
	_aircraft()
	_world()
	_hud()
	service = InflightService.new()
	service.name = "Service"
	get_node("Craft").add_child(service)
	service.setup(self, cabin, livery, hud_root)
	_audio()
	await _land_mask()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_say("Welcome aboard %s flight %s to %s. Your seat is %s by the window." % [livery["name"], flight["number"], dest["city"], flight["seat"]], 7.0)


func _exit_tree() -> void:
	Game.clock_running = true


# ------------------------------------------------------------------ setup
func _environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.18, 0.36, 0.72)
	sky_mat.sky_horizon_color = Color(0.66, 0.75, 0.86)
	sky_mat.ground_horizon_color = Color(0.55, 0.62, 0.7)
	sky_mat.ground_bottom_color = Color(0.2, 0.25, 0.3)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.65, 0.74, 0.86)
	env.fog_density = 0.00002
	env.fog_aerial_perspective = 0.8
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	we.environment = env
	add_child(we)


func _aircraft() -> void:
	var craft := Node3D.new()
	craft.name = "Craft"
	add_child(craft)
	cabin = Cabin.new()
	craft.add_child(cabin.build(spec, livery))
	exterior = AircraftModel.build(spec, livery, true, true)
	exterior.position = Vector3(0, -dims["floor"], 0)
	craft.add_child(exterior)
	seat_pos = cabin.seats.get(flight["seat"], cabin.seats.values()[0])
	seat_cam = Camera3D.new()
	seat_cam.near = 0.05
	seat_cam.far = VIEW_RADIUS * 1.5
	seat_cam.fov = 70.0
	seat_cam.position = seat_pos + Vector3(0, 1.1, 0.06)
	craft.add_child(seat_cam)
	seat_yaw = 0.7  # look a bit towards the window (seat A is on the left)
	ext_cam = Camera3D.new()
	ext_cam.near = 0.5
	ext_cam.far = VIEW_RADIUS * 1.5
	craft.add_child(ext_cam)
	ext_dist = dims["length"] * 1.3
	player = Player.new()
	player.radius = 0.2
	player.enabled = false
	craft.add_child(player)
	player.position = Vector3(cabin.aisle_x[0] if cabin.aisle_x.size() > 0 else 0.0, 0.05, seat_pos.z)
	player.cam.far = VIEW_RADIUS * 1.5
	player.cam.near = 0.05
	player.set_physics_process(false)
	_apply_view()


func _world() -> void:
	pivot = Node3D.new()
	pivot.name = "WorldPivot"
	add_child(pivot)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	pivot.add_child(sun)
	ground = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(VIEW_RADIUS * 2.0, VIEW_RADIUS * 2.0)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	ground.mesh = pm
	ground_mat = ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/flight_ground.gdshader")
	ground.material_override = ground_mat
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(ground)
	dep_ground = _airport_strip(true)
	arr_ground = _airport_strip(false)
	pivot.add_child(dep_ground)
	pivot.add_child(arr_ground)
	# clouds
	var rng := RandomNumberGenerator.new()
	rng.seed = flight["id"].hash()
	cloud_layer = rng.randf_range(900.0, 2600.0)
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var shader: Shader = load("res://shaders/cloud.gdshader")
	var cover := rng.randf_range(0.3, 1.0)
	for i in int(160 * cover):
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("seed", rng.randf() * 100.0)
		m.set_shader_parameter("opacity", rng.randf_range(0.55, 0.95))
		mi.material_override = m
		var s := rng.randf_range(500.0, 1800.0)
		mi.scale = Vector3(s * 1.6, s * 0.7, 1.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(mi)
		clouds.append({"node": mi, "x": rng.randf_range(-30000.0, 30000.0), "z": rng.randf_range(-30000.0, 30000.0),
				"dy": rng.randf_range(-150.0, 250.0), "mat": m})


## Runway, taxiway and terminal used near the departure and arrival airports.
## Local coordinate: the aircraft path runs along -Z through x = 0.
func _airport_strip(departure: bool) -> Node3D:
	var n := Node3D.new()
	var mb := MeshBuf.new()
	var rw_start := -(taxi_out_len + 150.0) if departure else 0.0
	var rw_len := 4000.0
	var term_z := 0.0 if departure else -(400.0 + roll_len + taxi_in_len)
	# grass field
	mb.box(Vector3(0, -0.3, rw_start - rw_len * 0.5), Vector3(900, 0.5, rw_len + 3000.0), Color(0.33, 0.43, 0.24))
	mb.box(Vector3(0, -0.3, term_z), Vector3(900, 0.5, 1200.0), Color(0.33, 0.43, 0.24))
	# runway
	mb.box(Vector3(0, 0.0, rw_start - rw_len * 0.5), Vector3(50, 0.1, rw_len), Color(0.15, 0.15, 0.16))
	var z := rw_start - 100.0
	while z > rw_start - rw_len + 100.0:
		mb.box(Vector3(0, 0.06, z), Vector3(0.9, 0.05, 30.0), Color(0.92, 0.92, 0.9))
		z -= 50.0
	for k in 12:
		var x := (float(k) - 5.5) * 3.6
		mb.box(Vector3(x, 0.06, rw_start - 36.0), Vector3(1.8, 0.05, 50.0), Color(0.92, 0.92, 0.9))
		mb.box(Vector3(x, 0.06, rw_start - rw_len + 36.0), Vector3(1.8, 0.05, 50.0), Color(0.92, 0.92, 0.9))
	# taxiway between terminal and runway
	var tz0 := term_z + 300.0 if departure else rw_start - rw_len
	var tz1 := rw_start if departure else term_z - 300.0
	mb.box(Vector3(0, 0.0, (tz0 + tz1) * 0.5), Vector3(23, 0.08, absf(tz1 - tz0)), Color(0.24, 0.24, 0.25))
	# terminal and apron on the left (where the jet bridge is)
	mb.box(Vector3(-110, 0.0, term_z), Vector3(160, 0.1, 600), Color(0.55, 0.55, 0.53))
	mb.box(Vector3(-200, 9.0, term_z), Vector3(40, 18, 520), Color(0.7, 0.74, 0.8))
	mb.box(Vector3(-178, 5.0, term_z), Vector3(4, 8, 520), Color(0.35, 0.5, 0.6))
	for k in 6:
		var pz := term_z - 250.0 + k * 100.0
		mb.box(Vector3(-140, 0.0 + 9.0, pz), Vector3(70, 18, 6), Color(0.65, 0.68, 0.72))
	mb.box(Vector3(-dims["radius"] - 9.0, dims["floor"] + 1.2, 0.0 if departure else term_z), Vector3(14.0, 2.8, 2.8), Color(0.62, 0.64, 0.68))
	n.add_child(mb.to_instance(MeshBuf.vertex_color_material(false, 0.9)))
	# neighbouring aircraft at the terminal
	for k in [-2, -1, 1, 2]:
		var pl := AircraftModel.build(Schedule.aircraft_for(3000000.0 * absf(k)), Schedule.airline(k + 4), true, false)
		pl.position = Vector3(-dims["radius"] - 10.0 + 0.0, 0.0, term_z + k * 85.0)
		pl.position.x = -60.0
		pl.rotation.y = -PI / 2
		n.add_child(pl)
	n.visible = false
	return n


func _land_mask() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(2048, 1024)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var painter := MaskPainter.new()
	vp.add_child(painter)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img and not img.is_empty():
		img.generate_mipmaps()
		ground_mat.set_shader_parameter("land_mask", ImageTexture.create_from_image(img))
		ground_mat.set_shader_parameter("has_mask", 1.0)


class MaskPainter:
	extends Node2D
	func _draw() -> void:
		draw_rect(Rect2(0, 0, 2048, 1024), Color.BLACK)
		for ring in Game.world_rings:
			var pts := PackedVector2Array()
			for p in ring:
				pts.append(Vector2((p.x + 180.0) / 360.0 * 2048.0, (90.0 - p.y) / 180.0 * 1024.0))
			var idx := Geometry2D.triangulate_polygon(pts)
			if idx.is_empty():
				continue
			var cols := PackedColorArray()
			cols.resize(pts.size())
			cols.fill(Color.WHITE)
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)


func _audio() -> void:
	audio = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.25
	audio.stream = gen
	audio.volume_db = -14.0
	add_child(audio)
	audio.play()
	playback = audio.get_stream_playback()


func _fill_audio() -> void:
	if playback == null:
		return
	var n := playback.get_frames_available()
	var lvl := engine_level
	for i in n:
		brown = (brown + randf_range(-1.0, 1.0) * 0.05) * 0.985
		var v := brown * lvl * 3.0
		playback.push_frame(Vector2(v, v))


# ------------------------------------------------------------------ HUD
func _hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)
	hud_root = root
	var ip := PanelContainer.new()
	ip.add_theme_stylebox_override("panel", AirportHUD.panel_style())
	ip.position = Vector2(16, 16)
	root.add_child(ip)
	info = RichTextLabel.new()
	info.bbcode_enabled = true
	info.fit_content = true
	info.scroll_active = false
	info.custom_minimum_size = Vector2(400, 0)
	ip.add_child(info)
	map_panel = PanelContainer.new()
	map_panel.add_theme_stylebox_override("panel", AirportHUD.panel_style())
	root.add_child(map_panel)
	map = WorldMap.new()
	map.interactive = false
	map.show_labels = false
	map.route_from = flight["from"]
	map.route_to = flight["to"]
	map_panel.add_child(map)
	_layout_map()
	prompt = Label.new()
	AirportHUD.place(prompt, Control.PRESET_CENTER_BOTTOM, Vector2(-400, -120), Vector2(800, 40))
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_size_override("font_size", 22)
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt.add_theme_constant_override("outline_size", 8)
	root.add_child(prompt)
	toast = Label.new()
	AirportHUD.place(toast, Control.PRESET_CENTER_TOP, Vector2(-420, 300), Vector2(840, 100))
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast.add_theme_font_size_override("font_size", 21)
	toast.add_theme_color_override("font_color", Color(0.85, 0.93, 1.0))
	toast.add_theme_color_override("font_outline_color", Color.BLACK)
	toast.add_theme_constant_override("outline_size", 8)
	root.add_child(toast)
	bottom = Label.new()
	AirportHUD.place(bottom, Control.PRESET_BOTTOM_WIDE, Vector2(0, -36), Vector2(0, 30))
	bottom.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_theme_color_override("font_outline_color", Color.BLACK)
	bottom.add_theme_constant_override("outline_size", 6)
	root.add_child(bottom)
	pause_panel = PanelContainer.new()
	pause_panel.add_theme_stylebox_override("panel", AirportHUD.panel_style(0.92))
	AirportHUD.place(pause_panel, Control.PRESET_CENTER, Vector2(-170, -110), Vector2(340, 220))
	pause_panel.custom_minimum_size = Vector2(340, 220)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pause_panel.add_child(v)
	var t := Label.new()
	t.text = "Paused"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 28)
	v.add_child(t)
	var b1 := Button.new()
	b1.text = "Resume"
	b1.pressed.connect(_toggle_pause)
	v.add_child(b1)
	var b2 := Button.new()
	b2.text = "Skip to arrival"
	b2.pressed.connect(_skip_to_arrival)
	v.add_child(b2)
	var b3 := Button.new()
	b3.text = "World map (abandon flight)"
	b3.pressed.connect(_abandon)
	v.add_child(b3)


func _skip_to_arrival() -> void:
	Game.utc = flight["dep"] + total - 5.0
	_toggle_pause()


func _abandon() -> void:
	Game.ticket = {}
	Game.go_to_menu()


func _layout_map() -> void:
	var sz := Vector2(900, 470) if map_big else Vector2(430, 230)
	map.custom_minimum_size = sz
	AirportHUD.place(map_panel, Control.PRESET_TOP_RIGHT, Vector2(-sz.x - 44, 16), sz + Vector2(28, 20))


func _say(text: String, seconds := 6.0) -> void:
	toast.text = text
	toast_time = seconds


# ------------------------------------------------------------------ input
func _toggle_pause() -> void:
	pause_panel.visible = not pause_panel.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pause_panel.visible else Input.MOUSE_MODE_CAPTURED
	get_tree().paused = false


func _apply_view() -> void:
	var outside := view_mode == 1
	for part in ["Body", "Fin", "Name-1", "Name1"]:
		var n := exterior.get_node_or_null(part)
		if n:
			n.visible = outside
	cabin.node.visible = not outside
	if outside:
		ext_cam.current = true
	elif seated:
		seat_cam.current = true
	else:
		player.cam.current = true
	player.enabled = not outside and not seated
	player.set_physics_process(not seated)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_toggle_pause()
		return
	if pause_panel.visible or (service and service.menu_open):
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s: float = Game.settings["mouse_sensitivity"]
		if view_mode == 1:
			ext_yaw -= event.relative.x * s
			ext_pitch = clampf(ext_pitch - event.relative.y * s, -1.3, 0.6)
		elif seated:
			seat_yaw = clampf(seat_yaw - event.relative.x * s, -1.9, 1.9)
			seat_pitch = clampf(seat_pitch - event.relative.y * s, -1.2, 1.0)
	if event is InputEventMouseButton and view_mode == 1:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			ext_dist = maxf(dims["length"] * 0.7, ext_dist * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			ext_dist = minf(dims["length"] * 6.0, ext_dist * 1.1)
	if event.is_action_pressed("time_faster"):
		scale_idx = mini(scale_idx + 1, TIME_SCALES.size() - 1)
	elif event.is_action_pressed("time_slower"):
		scale_idx = maxi(scale_idx - 1, 0)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_7:
		scale_idx = event.physical_keycode - KEY_1
	elif event.is_action_pressed("camera"):
		view_mode = 1 - view_mode
		_apply_view()
	elif event.is_action_pressed("map"):
		map_big = not map_big
		_layout_map()
	elif event.is_action_pressed("skip_phase"):
		_skip_phase()
	elif event.is_action_pressed("interact"):
		_interact()
	elif event.is_action_pressed("call_crew"):
		service.call_crew()
	elif event.is_action_pressed("screen"):
		service.cycle_screen()


func _skip_phase() -> void:
	var t: float = Game.utc - flight["dep"]
	if t < 0.0:
		Game.utc = flight["dep"]
		return
	for p in phases:
		if p["t0"] > t + 1.0:
			Game.utc = flight["dep"] + p["t0"]
			return


func _interact() -> void:
	if arrived:
		_leave_aircraft()
		return
	if view_mode == 1:
		return
	if seated:
		seated = false
		player.position = Vector3(_nearest_aisle(seat_pos.x), 0.05, seat_pos.z)
		player.rotation.y = 0.0
		_apply_view()
	elif player.position.distance_to(seat_pos) < 1.6:
		seated = true
		_apply_view()


func _nearest_aisle(x: float) -> float:
	var best := 0.0
	var bd := INF
	for ax in cabin.aisle_x:
		if absf(ax - x) < bd:
			bd = absf(ax - x)
			best = ax
	return best


func _leave_aircraft() -> void:
	Game.clock_running = true
	Game.arrived_from = flight.duplicate()
	Game.ticket = {}
	Game.go_to_airport(flight["to"])


# ------------------------------------------------------------------ simulation
func _process(delta: float) -> void:
	toast_time -= delta
	toast.modulate.a = clampf(toast_time, 0.0, 1.0)
	if pause_panel.visible:
		_fill_audio()
		return
	var ts: float = TIME_SCALES[scale_idx]
	var t: float = Game.utc - flight["dep"]
	if not arrived:
		Game.utc += delta * ts
		t = Game.utc - flight["dep"]
	var st := {}
	var u_dep := 0.0
	var u_arr := -INF
	var pos := Vector2(origin["lat"], origin["lon"])
	var hdg := Geo.bearing(origin["lat"], origin["lon"], dest["lat"], dest["lon"])
	if t < 0.0:
		st = {"index": -1, "name": "Boarding", "alt": 0.0, "speed": 0.0, "vs": 0.0, "s": 0.0, "frac": 0.0}
	else:
		st = Schedule.phase_state(phases, minf(t, total))
		var frac: float = st["frac"]
		pos = Geo.interpolate(origin["lat"], origin["lon"], dest["lat"], dest["lon"], frac)
		var ahead := Geo.interpolate(origin["lat"], origin["lon"], dest["lat"], dest["lon"], minf(frac + 0.001, 1.0))
		if frac < 0.999:
			hdg = Geo.bearing(pos.x, pos.y, ahead.x, ahead.y)
		else:
			hdg = Geo.bearing(origin["lat"], origin["lon"], dest["lat"], dest["lon"])
		var idx: int = st["index"]
		var taxi0 := _taxi_dist(phases[0], t)
		u_dep = taxi0 + float(st["s"])
		if idx >= 4:
			u_arr = float(st["s"]) - (s_touch - 400.0)
			if idx == 7:
				u_arr += _taxi_dist(phases[7], t)
	if t >= total and not arrived:
		arrived = true
		scale_idx = 0
		_say("Welcome to %s! Local time is %s.\nPress E to leave the aircraft." % [dest["city"], Game.local_clock(dest["icao"])], 1e9)
	var alt: float = st["alt"]
	var spd: float = st["speed"]
	var idx2: int = st["index"]
	if idx2 != last_phase:
		_announce(idx2)
		last_phase = idx2
	# move the world
	var gy: float = -alt - dims["floor"]
	ground.position = Vector3(0, gy - 0.4, 0)
	ground_mat.set_shader_parameter("plane_lat", deg_to_rad(pos.x))
	ground_mat.set_shader_parameter("plane_lon", deg_to_rad(pos.y))
	ground_mat.set_shader_parameter("heading", deg_to_rad(hdg))
	dep_ground.visible = idx2 <= 2 and u_dep < 40000.0
	dep_ground.position = Vector3(0, gy, u_dep)
	arr_ground.visible = idx2 >= 4 and u_arr > -40000.0
	arr_ground.position = Vector3(0, gy, u_arr)
	var gear := exterior.get_node_or_null("Gear")
	if gear:
		gear.visible = alt < 500.0
	var move := spd * delta * ts
	for c in clouds:
		c["z"] += move
		if c["z"] > 30000.0:
			c["z"] -= 60000.0
			c["x"] = randf_range(-30000.0, 30000.0)
		c["node"].position = Vector3(c["x"], cloud_layer + c["dy"] - alt - dims["floor"], c["z"])
	# attitude
	var target_pitch := 0.0
	if idx2 >= 0:
		target_pitch = atan2(float(st["vs"]), maxf(spd, 30.0))
		if idx2 == 1 and float(st["phase_t"]) > float(st["phase_dur"]) - 6.0:
			target_pitch = deg_to_rad(9.0)
		elif idx2 == 2:
			target_pitch += deg_to_rad(6.0) * (1.0 - float(st["phase_t"]) / float(st["phase_dur"]))
		elif idx2 == 5:
			target_pitch += deg_to_rad(3.0)
	pitch_now = lerpf(pitch_now, target_pitch, minf(1.0, delta * 1.5))
	shake_t += delta
	var shake := 0.0
	if alt <= 0.5 and spd > 5.0:
		shake = 0.0015 * spd / 10.0
	elif idx2 == 2 or idx2 == 4 or idx2 == 5:
		shake = 0.0025 * (0.5 + 0.5 * sin(shake_t * 0.7))
	elif idx2 == 3:
		shake = 0.0008
	var roll := sin(shake_t * 13.0) * shake + sin(shake_t * 3.1) * shake * 0.6
	pivot.rotation = Vector3(-pitch_now + sin(shake_t * 17.0) * shake * 0.5, 0, roll)
	env.sky_rotation = Vector3(-pitch_now, 0, roll)
	# sun & sky (world pivot space: -Z is the flight heading)
	var sd := Geo.sun_direction(pos.x, pos.y, Game.utc)
	var h := deg_to_rad(hdg)
	var rel := Vector3(sd.x * cos(h) + sd.z * sin(h), sd.y, -sd.x * sin(h) + sd.z * cos(h))
	var light_dir := rel if rel.y > -0.08 else Vector3(-rel.x, 0.5, -rel.z).normalized()
	var up := Vector3.UP if absf(light_dir.y) < 0.99 else Vector3.FORWARD
	sun.transform = Transform3D(Basis.looking_at(-light_dir, up), Vector3.ZERO)
	var day := clampf(sd.y * 4.0 + 0.25, 0.0, 1.0)
	sun.light_energy = lerpf(0.05, 1.2, day)
	sun.light_color = Color(1.0, 0.82, 0.65).lerp(Color(1, 0.98, 0.95), clampf(sd.y * 3.0, 0.0, 1.0)) if sd.y > -0.08 else Color(0.6, 0.7, 1.0)
	env.ambient_light_energy = lerpf(0.2, 0.9, day)
	env.background_energy_multiplier = lerpf(0.05, 1.0, day)
	var high := clampf(alt / 11000.0, 0.0, 1.0)
	sky_mat.sky_top_color = Color(0.25, 0.45, 0.78).lerp(Color(0.05, 0.16, 0.45), high)
	env.fog_density = lerpf(0.00006, 0.000012, high)
	env.fog_light_color = Color(0.05, 0.06, 0.1).lerp(Color(0.68, 0.76, 0.88), day)
	for c in clouds:
		c["mat"].set_shader_parameter("tint", Color(0.12, 0.13, 0.17).lerp(Color(1, 1, 1), day))
	for l in cabin.lights:
		l.light_energy = 0.7 if day > 0.3 else 0.35
	# engine sound level
	var want := 0.12
	if idx2 == 1 or (idx2 == 2 and float(st["phase_t"]) < 300.0):
		want = 0.55
	elif idx2 >= 2 and idx2 <= 5:
		want = 0.3
	elif idx2 == 0 or idx2 == 7:
		want = 0.18
	if arrived:
		want = 0.04
	engine_level = lerpf(engine_level, want, minf(1.0, delta * 0.8))
	audio.volume_db = -14.0 if view_mode == 0 else -6.0
	_fill_audio()
	# cameras
	if seated:
		seat_cam.rotation = Vector3(seat_pitch, seat_yaw, 0)
	var ec := Basis(Vector3.UP, ext_yaw) * Basis(Vector3.RIGHT, ext_pitch) * Vector3(0, 0, ext_dist)
	ext_cam.position = ec + Vector3(0, dims["radius"], 0)
	ext_cam.look_at(Vector3(0, dims["radius"] * 0.5, 0), Vector3.UP)
	# HUD
	map.plane_pos = Vector2(pos.y, pos.x)
	map.plane_heading = hdg
	map.queue_redraw()
	_update_hud(st, t, alt, spd)
	if service:
		service.update(delta * ts if not arrived else 0.0, delta, st, total - maxf(t, 0.0))


func _taxi_dist(p: Dictionary, t: float) -> float:
	var lt := clampf(t - float(p["t0"]), 0.0, float(p["dur"]))
	return float(p["v0"]) * lt + (float(p["v1"]) - float(p["v0"])) * lt * lt / (2.0 * float(p["dur"]))


func _update_hud(st: Dictionary, t: float, alt: float, spd: float) -> void:
	var remaining := total - maxf(t, 0.0)
	var phase_name: String = st["name"]
	var dep_line := "Departs in %s" % Game.duration_text(-t) if t < 0.0 else "Flight time remaining [b]%s[/b]" % Game.duration_text(remaining)
	if arrived:
		dep_line = "[color=#7f7]Arrived[/color]"
	info.text = "[b]%s[/b] · %s · %s\n%s (%s) → [b]%s (%s)[/b]\nPhase: [b]%s[/b]\n%s\nAltitude %s ft   Ground speed %d kt\nTime at %s %s · at %s %s" % [
		flight["number"], livery["name"], spec["type"], origin["city"], origin["iata"], dest["city"], dest["iata"],
		phase_name, dep_line, _fmt_int(int(alt * 3.28084)), int(spd * 1.94384),
		origin["iata"], Game.local_clock(origin["icao"]), dest["iata"], Game.local_clock(dest["icao"])]
	bottom.text = "Time ×%d  ([ / ] or 1-7)   Enter: next phase   C: %s view   M: map   B: call crew   V: seat screen   E: %s   Esc: menu" % [
		int(TIME_SCALES[scale_idx]), "cabin" if view_mode == 1 else "outside", "leave aircraft" if arrived else ("stand up" if seated else "sit down")]
	var belt_on: bool = int(st["index"]) <= 2 or int(st["index"]) >= 5
	cabin.belt_label.visible = belt_on and fmod(Time.get_ticks_msec() / 1000.0, 2.0) < 1.6
	cabin.screen_label.text = "%s → %s\n%s\nRemaining %s\nAlt %s ft  ·  %d km/h\nLocal time at destination %s" % [
		origin["iata"], dest["iata"], phase_name, Game.duration_text(remaining), _fmt_int(int(alt * 3.28084)), int(spd * 3.6),
		Game.local_clock(dest["icao"])]
	if arrived:
		prompt.text = "[E] Leave the aircraft"
	elif not seated and view_mode == 0 and player.position.distance_to(seat_pos) < 1.6:
		prompt.text = "[E] Sit in seat %s" % flight["seat"]
	elif not seated and view_mode == 0 and belt_on and st["index"] >= 0:
		prompt.text = "The seat belt sign is on. Please return to seat %s." % flight["seat"]
	else:
		prompt.text = ""


static func _fmt_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


func _announce(idx: int) -> void:
	var city: String = dest["city"]
	match idx:
		0: _say("Captain: Cabin crew, arm doors and cross-check. We're taxiing out to the runway for our %s flight to %s." % [Game.duration_text(total), city])
		1: _say("Cabin crew, seats for take-off.")
		2: _say("We're climbing to our cruising altitude. Sit back and enjoy the flight. (Tip: press ] to speed up time.)")
		3: _say("Captain: We've reached cruising altitude. The seat belt sign is off; feel free to move about the cabin.")
		4: _say("Captain: We've started our descent into %s, where the local time is %s." % [city, Game.local_clock(dest["icao"])])
		5: _say("Cabin crew, seats for landing.")
		6: _say("Welcome to %s!" % city)
		7: _say("Please remain seated until the aircraft has come to a complete stop at the gate.")
