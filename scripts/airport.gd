extends Node3D
## Airport scene: builds the airport from real data, then lets the player walk,
## drive and fly around, book flights and board them.

const INTERACT_RANGE := 3.6

var ap: Dictionary          # airports.json entry
var builder: AirportBuilder
var hud: AirportHUD
var player: Player
var car: Car
var traffic: Traffic
var sun: DirectionalLight3D
var env: Environment
var sky_shader: ShaderMaterial
var in_car := false
var ready_to_play := false
var interactables: Array = []
var current: Dictionary = {}
var gate_beam: MeshInstance3D
var board_timer := 0.0
var sun_timer := 0.0
var gates_with_planes: Array = []


func _ready() -> void:
	if Game.current_icao.is_empty():
		var list := Game.playable_airports()
		Game.current_icao = list[0]["icao"] if list.size() > 0 else "EGLL"
	ap = Game.airport(Game.current_icao)
	hud = AirportHUD.new()
	add_child(hud)
	hud.loading_label.text = "Loading %s..." % ap.get("name", Game.current_icao)
	hud.book_requested.connect(_on_book)
	hud.menu_requested.connect(func(): Game.go_to_menu())
	hud.panel_toggled.connect(_on_panel_toggled)
	_setup_environment()
	await get_tree().process_frame
	await get_tree().process_frame
	var data := Game.load_airport_data(Game.current_icao)
	if data.is_empty():
		hud.loading_label.text = "No map data for %s.\nRun: python3 tools/fetch_data.py %s" % [Game.current_icao, Game.current_icao]
		return
	builder = AirportBuilder.new(data, ap)
	builder.progress.connect(func(t): hud.loading_label.text = "%s\n%s" % [ap.get("name", ""), t])
	await builder.build(self)
	for g in builder.gates:
		if g.has("plane"):
			gates_with_planes.append(g)
	if gates_with_planes.is_empty():
		gates_with_planes = builder.gates.duplicate()
	_spawn_player()
	_spawn_car(builder.car_spawn)
	traffic = Traffic.new()
	traffic.name = "Traffic"
	add_child(traffic)
	traffic.setup(builder)
	_make_interactables()
	_make_beam()
	hud.minimap.image_tex = ImageTexture.create_from_image(builder.ground_image) if builder.ground_image else null
	hud.minimap.world_radius = builder.radius
	_update_sun()
	_update_boards()
	hud.loading.visible = false
	ready_to_play = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not Game.arrived_from.is_empty():
		var f: Dictionary = Game.arrived_from
		hud.show_toast("Welcome to %s! Flight %s has arrived.\nLocal time %s. Press I for information about %s." % [ap["city"], f["number"], Game.local_clock(ap["icao"]), ap["country"]], 8.0)
		Game.arrived_from = {}
	else:
		hud.show_toast("Welcome to %s.\nPress Tab to see departures, H for help." % ap["name"], 7.0)


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.25, 0.45, 0.78)
	sm.sky_horizon_color = Color(0.68, 0.76, 0.85)
	sm.ground_horizon_color = Color(0.6, 0.66, 0.72)
	sm.ground_bottom_color = Color(0.3, 0.32, 0.3)
	sky.sky_material = sm
	sky_shader = HDRSky.make()
	if sky_shader:
		sky_shader.set_shader_parameter("rotation", float(hash(str(ap["icao"])) % 100) / 100.0)
		sky.sky_material = sky_shader
		sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.ambient_light_color = Color(0.86, 0.83, 0.78)
	env.ambient_light_sky_contribution = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.75, 0.84)
	env.fog_density = 0.00003
	env.fog_aerial_perspective = 0.3
	env.fog_sky_affect = 0.3
	env.ssao_enabled = false
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_hdr_threshold = 1.5
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 300.0
	add_child(sun)


func _update_sun() -> void:
	var d := Geo.sun_direction(ap["lat"], ap["lon"], Game.utc)
	var up := Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD
	var light_dir := d if d.y > -0.05 else Vector3(-d.x, 0.6, -d.z).normalized()  # moonlight from opposite side
	sun.transform = Transform3D(Basis.looking_at(-light_dir, up), Vector3.ZERO)
	var day := clampf(d.y * 4.0 + 0.2, 0.0, 1.0)
	sun.light_energy = lerpf(0.06, 1.15, day)
	sun.light_color = Color(1.0, 0.85, 0.7).lerp(Color(1, 0.98, 0.95), clampf(d.y * 3.0, 0.0, 1.0)) if d.y > -0.05 else Color(0.6, 0.7, 1.0)
	env.ambient_light_energy = lerpf(0.2, 0.6, day)
	env.background_energy_multiplier = lerpf(0.08, 1.0, day)
	env.fog_light_color = Color(0.05, 0.06, 0.1).lerp(Color(0.68, 0.75, 0.84), day)
	if sky_shader:
		sky_shader.set_shader_parameter("sun_dir", d)
		env.background_energy_multiplier = 1.0
	if builder:
		builder.set_night(1.0 - day)


func _spawn_player() -> void:
	player = Player.new()
	player.name = "Player"
	player.terrain = builder.terrain
	add_child(player)
	var pos := builder.spawn_point
	var facing := builder.spawn_facing
	if not Game.arrived_from.is_empty() and gates_with_planes.size() > 0:
		var g: Dictionary = gates_with_planes[posmod(int(Game.arrived_from.get("gate_seed", 0)) >> 2, gates_with_planes.size())]
		pos = g["pos"] + Vector3(0, 1.0, 0) - g["out"] * 2.0
		facing = -g["out"]
	player.global_position = pos
	player.look_toward(facing)
	player.cam.current = true


func _spawn_car(at: Vector3) -> void:
	if car:
		car.queue_free()
	car = Car.new()
	car.name = "Car"
	car.terrain = builder.terrain
	add_child(car)
	car.global_position = at + Vector3(0, 1.0, 0)


# ------------------------------------------------------------------ interactions
func _make_interactables() -> void:
	for d in builder.desks:
		interactables.append(d)
	for g in builder.gates:
		interactables.append({"pos": g["pos"] + Vector3(0, 1, 0), "kind": "gate", "name": g["ref"], "gate": g})


func _find_interactable() -> Dictionary:
	if in_car or player.flying:
		return {}
	var p := player.global_position + Vector3(0, 1, 0)
	var best := {}
	var best_d := INF
	for it in interactables:
		var d: float = p.distance_to(it["pos"])
		var r := INTERACT_RANGE + (1.5 if it["kind"] == "gate" else 0.0)
		if d < r and d < best_d:
			best = it
			best_d = d
	return best


func _prompt_for(it: Dictionary) -> String:
	match it.get("kind", ""):
		"board":
			return "[E] Departures board"
		"checkin":
			return "[E] Check-in desk: book a flight"
		"info":
			return "[E] Information desk"
		"shop":
			return "[E] %s" % it["name"]
		"shelf":
			return "[E] Browse the shelf (%s)" % it["name"]
		"till":
			return "[E] Talk to the shop assistant (%s)" % it["name"]
		"exchange":
			return "[E] Currency exchange"
		"food":
			return "[E] Food court: buy something to eat"
		"lounge":
			return "[E] Relax in the lounge (wait 30 min)"
		"wc":
			return "[E] Toilets"
		"security":
			return "[E] Security check"
		"baggage":
			return "[E] Baggage reclaim"
		"gate":
			var ref: String = it["name"]
			if not Game.ticket.is_empty() and Game.ticket.get("gate_ref", "") == ref:
				var dt: float = Game.ticket["dep"] - Game.utc
				if dt < 0.0:
					return "Gate %s: flight %s has left. Book another flight." % [ref, Game.ticket["number"]]
				if dt <= Schedule.BOARDING_OPENS:
					return "[E] Board flight %s to %s" % [Game.ticket["number"], Game.airport(Game.ticket["to"]).get("city", "")]
				return "Gate %s: boarding opens at %s   [T] wait 10 min   [E] wait until boarding" % [ref, Game.hhmm(Game.ticket["dep"] - Schedule.BOARDING_OPENS + _tz())]
			return "Gate %s" % ref
	return ""


func _interact(it: Dictionary) -> void:
	match it.get("kind", ""):
		"board", "checkin":
			_open_departures()
		"info":
			_show_info()
		"shop":
			var lines := ["You browse the shelves for a while.", "You buy a snack. Tasty!", "Everything is priced in %s." % ap.get("currency", "local currency"),
				"A friendly clerk recommends a local speciality.", "You pick up a postcard of %s." % ap.get("city", "")]
			hud.show_toast("%s\n%s" % [it["name"], lines[randi() % lines.size()]])
		"shelf":
			_browse_shelf(it)
		"till":
			var lines := ["Can I help you find anything?", "Everything is priced in %s." % ap.get("currency", "local currency"),
				"We have a special on today, have a look around!", "Have a lovely flight!"]
			hud.show_toast("%s: \"%s\"" % [it["name"], lines[randi() % lines.size()]], 3.5)
		"exchange":
			var code := ShopCatalog.currency_code(ap)
			hud.show_toast("Today's rate: US$100 = %s. Your bag holds %d item%s." % [
				ShopCatalog.format(100.0 * float(ShopCatalog.RATES.get(code, 1.0)), ap), Game.bag.size(), "" if Game.bag.size() == 1 else "s"], 4.0)
		"food":
			var dishes: Array = ap.get("food", ["a sandwich"])
			hud.show_toast("You buy %s. Delicious!" % dishes[randi() % dishes.size()], 4.0)
		"lounge":
			Game.utc += 1800.0
			_update_sun()
			_update_boards()
			hud.show_toast("You sink into a leather armchair and relax for half an hour.\nLocal time %s." % Game.local_clock(ap["icao"]), 4.0)
		"wc":
			hud.show_toast("You freshen up.", 2.5)
		"security":
			hud.show_toast("Bags on the belt, laptop out, through the arch... Beep! Just your belt buckle. You're through.", 4.5)
		"baggage":
			var msg := "Your bag is on the belt. You grab it." if not Game.arrived_from.is_empty() or randi() % 2 == 0 else "The belt goes round and round, but your bag isn't here."
			hud.show_toast(msg, 3.5)
		"gate":
			var ref: String = it["name"]
			if Game.ticket.is_empty() or Game.ticket.get("gate_ref", "") != ref:
				hud.show_toast("Gate %s. Book a flight first (Tab), then come to its gate." % ref)
				return
			var dt: float = Game.ticket["dep"] - Game.utc
			if dt < 0.0:
				hud.show_toast("You missed it! Book another flight.")
			elif dt <= Schedule.BOARDING_OPENS:
				_board()
			else:
				Game.utc = Game.ticket["dep"] - Schedule.BOARDING_OPENS + 30.0
				_update_sun()
				hud.show_toast("You wait at the gate... Boarding has started!")


func _board() -> void:
	ready_to_play = false
	hud.loading.visible = true
	hud.loading_label.text = "Boarding flight %s to %s..." % [Game.ticket["number"], Game.airport(Game.ticket["to"]).get("city", "")]
	await get_tree().process_frame
	Game.start_flight()


func _tz() -> float:
	return float(ap.get("tz", 0)) * 3600.0


func _gate_for(f: Dictionary) -> String:
	if gates_with_planes.is_empty():
		return "-"
	return gates_with_planes[posmod(int(f["gate_seed"]), gates_with_planes.size())]["ref"]


func _gate_dict(ref: String) -> Dictionary:
	for g in builder.gates:
		if g["ref"] == ref:
			return g
	return {}


func _open_departures() -> void:
	var flights := Schedule.departures(ap["icao"], Game.utc, 14.0)
	var tz := _tz()
	hud.show_departures("Departures — %s   (local time %s)" % [ap["name"], Game.hhmm(Game.utc + tz)], flights,
			Callable(self, "_gate_for"), Game.utc, tz, Game.ticket.get("id", ""))


func _on_book(f: Dictionary) -> void:
	var t := f.duplicate(true)
	t["gate_ref"] = _gate_for(f)
	Game.ticket = t
	var g := _gate_dict(t["gate_ref"])
	if not g.is_empty() and g.has("plane"):
		builder.replace_plane(g, Schedule.airline(t["airline"]), t["aircraft"])
	hud.close_panels()
	var dest: Dictionary = Game.airport(t["to"])
	hud.show_toast("Booked %s %s to %s, seat %s.\nDeparts %s from gate %s. Follow the green arrow." % [
			Schedule.airline(t["airline"])["name"], t["number"], dest.get("city", ""), t["seat"],
			Game.hhmm(t["dep"] + _tz()), t["gate_ref"]], 7.0)
	_place_beam()


func _show_info() -> void:
	var d: Dictionary = builder.data
	hud.show_text("[font_size=26][b]%s (%s / %s)[/b][/font_size]\n%s, %s\n\n%s\n\n[b]Currency:[/b] %s\n[b]Language:[/b] %s\n[b]Local time:[/b] %s (UTC%+d)\n[b]Airfield elevation:[/b] %d m\n[b]Runways:[/b] %s\n[b]Terminals mapped:[/b] %d   [b]Gates:[/b] %d\n\n[b]Your bag:[/b] %s\n\n[color=#9ab]%s\nWorld outline: Natural Earth.[/color]\n\n(Esc to close)" % [
		ap["name"], ap["iata"], ap["icao"], ap["city"], ap["country"], ap.get("blurb", ""),
		ap.get("currency", ""), ap.get("language", ""), Game.local_clock(ap["icao"]), int(ap.get("tz", 0)),
		int(d.get("elevation", 0)), ", ".join(builder.runways.map(func(r): return r["ref"])),
		builder.terminals.size(), builder.gates.size(),
		"empty" if Game.bag.is_empty() else ", ".join(Game.bag.map(func(b): return "%s (%s)" % [b["item"], b["price"]])),
		d.get("attribution", "")])


func _browse_shelf(it: Dictionary) -> void:
	var items: Array = it["items"]
	var rows := []
	for x in items:
		rows.append([x[0], ShopCatalog.format(ShopCatalog.local_price(x[1], ap), ap)])
	var spent := 0
	for b in Game.bag:
		if b["airport"] == ap["icao"]:
			spent += 1
	var footer := "Click an item to buy it. Your bag: %d item%s." % [Game.bag.size(), "" if Game.bag.size() == 1 else "s"]
	if not Game.bag.is_empty():
		footer += "  Latest: %s." % Game.bag[-1]["item"]
	hud.show_shop("%s: shelf" % it["name"], rows, footer, func(i: int):
		var x: Array = items[i]
		var price := ShopCatalog.format(ShopCatalog.local_price(x[1], ap), ap)
		Game.bag.append({"item": x[0], "price": price, "airport": ap["icao"]})
		hud.close_panels()
		hud.show_toast("You buy %s for %s. It's in your bag." % [x[0], price], 3.0))


func _show_help() -> void:
	hud.show_text("""[font_size=26][b]Controls[/b][/font_size]

[b]WASD / mouse[/b]  walk and look      [b]Shift[/b]  run      [b]Space[/b]  jump
[b]E[/b]  interact (boards, desks, shops, gates)
[b]Tab[/b]  departures (book a flight anywhere)
[b]F[/b]  get in / out of the taxi      [b]G[/b]  call the taxi to you
[b]N[/b]  sightseeing flight mode (Space / Q up and down, Shift faster)
[b]T[/b]  wait 10 minutes      [b]I[/b]  airport and country info
[b]M[/b]  bigger map      [b]Esc[/b]  pause / world map

Find a flight on a departures board or with Tab, book it, then follow the
green arrow to the gate. Boarding opens 50 minutes before departure.

(Esc to close)""")


func _make_beam() -> void:
	gate_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.6
	cm.bottom_radius = 0.6
	cm.height = 30.0
	cm.cap_top = false
	cm.cap_bottom = false
	gate_beam.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.2, 1.0, 0.45, 0.35)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	gate_beam.material_override = m
	gate_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate_beam.visible = false
	add_child(gate_beam)
	_place_beam()


func _place_beam() -> void:
	if Game.ticket.is_empty() or Game.ticket.get("from", "") != ap["icao"]:
		gate_beam.visible = false
		hud.minimap.target = Vector2.INF
		return
	var g := _gate_dict(Game.ticket.get("gate_ref", ""))
	if g.is_empty():
		gate_beam.visible = false
		return
	gate_beam.visible = true
	gate_beam.global_position = g["pos"] + g["out"] * 2.5 + Vector3(0, 15.4, 0)
	hud.minimap.target = Vector2(g["pos"].x, g["pos"].z)


func _update_boards() -> void:
	if builder == null or builder.boards.is_empty():
		return
	var flights := Schedule.departures(ap["icao"], Game.utc, 8.0)
	var tz := _tz()
	var lines := ["DEPARTURES        %s" % Game.hhmm(Game.utc + tz), ""]
	var n := 0
	for f in flights:
		var st := Schedule.status(f, Game.utc)
		if st == "Departed":
			continue
		var city: String = Game.airport(f["to"]).get("city", f["to"]).to_upper()
		lines.append("%s %-7s %-13s %-4s %s" % [Game.hhmm(f["dep"] + tz), f["number"].replace(" ", ""), city.substr(0, 13), _gate_for(f), st.to_upper().substr(0, 12)])
		n += 1
		if n >= 10:
			break
	var text := "\n".join(lines)
	for b in builder.boards:
		b.text = text


# ------------------------------------------------------------------ loop
func _on_panel_toggled(open: bool) -> void:
	if not ready_to_play:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	player.enabled = not open and not in_car
	if car:
		car.driven = in_car and not open


func _unhandled_input(event: InputEvent) -> void:
	if not ready_to_play:
		return
	if event.is_action_pressed("pause"):
		if hud.any_panel_open():
			hud.close_panels()
		else:
			hud.show_pause()
		return
	if event.is_action_pressed("departures"):
		if hud.departures.visible:
			hud.close_panels()
		else:
			hud.close_panels()
			_open_departures()
		return
	if hud.any_panel_open():
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event.is_action_pressed("help"):
		_show_help()
	elif event.is_action_pressed("info"):
		_show_info()
	elif event.is_action_pressed("interact"):
		if not current.is_empty():
			_interact(current)
	elif event.is_action_pressed("car"):
		_toggle_car()
	elif event.is_action_pressed("summon_car") and not in_car:
		var fwd := -player.global_transform.basis.z
		var p := player.global_position + fwd * 6.0
		p.y = builder.terrain.height(p.x, p.z) + 1.5
		if p.y < player.global_position.y - 2.0 or p.y > player.global_position.y + 4.0:
			p.y = player.global_position.y + 1.0
		_spawn_car(p)
		car.rotation.y = player.rotation.y
		hud.show_toast("Your taxi has arrived. Press F to get in.", 3.0)
	elif event.is_action_pressed("fly_mode") and not in_car:
		player.set_flying(not player.flying)
		hud.show_toast("Sightseeing mode ON: Space/Q up/down, Shift faster. N to land." if player.flying else "Back on your feet.", 3.0)
		if not player.flying:
			var gp := player.global_position
			gp.y = maxf(builder.terrain.height(gp.x, gp.z), 0.0) + 1.0
			player.global_position = gp
	elif event.is_action_pressed("wait"):
		Game.utc += 600.0
		_update_sun()
		_update_boards()
		hud.show_toast("You wait 10 minutes. Local time %s." % Game.local_clock(ap["icao"]), 2.5)
	elif event.is_action_pressed("map"):
		hud.minimap.view_m = 4000.0 if hud.minimap.view_m < 2000.0 else (14000.0 if hud.minimap.view_m < 10000.0 else 900.0)


func _toggle_car() -> void:
	if in_car:
		in_car = false
		car.driven = false
		var side := car.global_transform.basis.x * -2.5
		player.global_position = car.global_position + side + Vector3(0, 0.5, 0)
		player.visible = true
		player.enabled = true
		player.cam.current = true
		player.process_mode = Node.PROCESS_MODE_INHERIT
	elif car and player.global_position.distance_to(car.global_position) < 6.0 and not player.flying:
		in_car = true
		car.driven = true
		player.enabled = false
		player.visible = false
		player.process_mode = Node.PROCESS_MODE_DISABLED
		car.cam.current = true
		car.cam_yaw = 0.0
		hud.show_toast("W/S drive, A/D steer, Space brake, Shift boost. F to get out.", 4.0)


func _process(delta: float) -> void:
	if not ready_to_play:
		return
	var focus: Node3D = car if in_car else player
	if in_car:
		player.global_position = car.global_position
	current = _find_interactable()
	var p := _prompt_for(current)
	if p.is_empty() and not in_car and car and player.global_position.distance_to(car.global_position) < 6.0 and not player.flying:
		p = "[F] Get in the taxi"
	hud.prompt.text = p
	# HUD text
	var tz := _tz()
	var speed_txt := ""
	if in_car:
		speed_txt = "   %d km/h" % int(absf(car.speed) * 3.6)
	elif player.flying:
		speed_txt = "   altitude %d m" % int(player.global_position.y)
	hud.info_label.text = "[b]%s[/b]  [color=#8cf]%s · %s[/color]\n%s, %s\nLocal time [b]%s[/b]   UTC %s%s" % [
		ap["name"], ap["iata"], ap["icao"], ap["city"], ap["country"], Game.hhmm(Game.utc + tz), Game.hhmm(Game.utc), speed_txt]
	if Game.ticket.is_empty() or Game.ticket.get("from", "") != ap["icao"]:
		hud.ticket_label.text = "[color=#aab]No flight booked. Press Tab or visit a departures board.[/color]"
	else:
		var t := Game.ticket
		var dest: Dictionary = Game.airport(t["to"])
		var dt: float = t["dep"] - Game.utc
		var status := Schedule.status(t, Game.utc)
		hud.ticket_label.text = "[b]Boarding pass[/b]  %s · %s\n%s → [b]%s[/b]   seat %s\nGate [b]%s[/b]   departs %s (%s)\n[color=#7f7]%s[/color]" % [
			t["number"], Schedule.airline(t["airline"])["name"], ap["iata"], dest.get("city", ""), t["seat"],
			t["gate_ref"], Game.hhmm(t["dep"] + tz), ("in " + Game.duration_text(dt)) if dt > 0 else "departed", status]
	# compass + minimap
	var yaw := focus.global_rotation.y
	if in_car:
		yaw = car.global_rotation.y + car.cam_yaw
	hud.compass.yaw = yaw
	hud.minimap.player_pos = Vector2(focus.global_position.x, focus.global_position.z)
	hud.minimap.player_yaw = yaw
	if gate_beam and gate_beam.visible:
		var to := gate_beam.global_position - focus.global_position
		var bearing := atan2(to.x, -to.z)
		var heading := -yaw
		hud.compass.target_bearing = wrapf(bearing - heading, -PI, PI)
		hud.compass.target_text = "Gate %s  %d m" % [Game.ticket["gate_ref"], int(Vector2(to.x, to.z).length())]
	else:
		hud.compass.target_bearing = INF
	hud.mode_label.text = ("Driving" if in_car else ("Sightseeing flight" if player.flying else "On foot")) + "   ·   H help   Tab departures   M map zoom"
	board_timer -= delta
	if board_timer <= 0.0:
		board_timer = 5.0
		_update_boards()
	sun_timer -= delta
	if sun_timer <= 0.0:
		sun_timer = 2.0
		_update_sun()
	if gate_beam and gate_beam.visible:
		var m: StandardMaterial3D = gate_beam.material_override
		m.albedo_color.a = 0.25 + 0.12 * sin(Time.get_ticks_msec() * 0.004)
