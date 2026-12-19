extends SceneTree
# Screenshots of features: godot --path . -s tools/shot_test2.gd -- ICAO OUTDIR
var icao := "EGLL"
var out := "user://"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0: icao = args[0]
	if args.size() > 1: out = args[1]
	_run.call_deferred()

func snap(name: String) -> void:
	for i in 14: await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out + "/" + icao + "_" + name + ".png")
	print("saved ", name)

func look(p, pos: Vector3, target: Vector3) -> void:
	p.global_position = pos
	var d := target - (pos + Vector3(0, 1.65, 0))
	p.look_toward(d)
	p.pitch = atan2(d.y, Vector2(d.x, d.z).length())
	p.head.rotation.x = p.pitch

func _run() -> void:
	var game = root.get_node("Game")
	game.current_icao = icao
	change_scene_to_file("res://scenes/airport.tscn")
	for i in 3: await process_frame
	var sc = current_scene
	while not sc.ready_to_play: await process_frame
	game.utc = 1797588000.0 - fmod(1797588000.0, 86400.0) + 3600.0 * (13.0 - sc.ap["tz"])
	sc._update_sun()
	sc.hud.toast_time = 0.0
	var p = sc.player
	p.set_flying(true)
	var b = sc.builder
	# interior specials
	for kind in ["shelf", "till", "checkin", "info", "security", "food", "lounge", "baggage"]:
		for d in b.desks:
			if d["kind"] == kind:
				look(p, d["pos"] + (Vector3(0, 0.6, 2.5) if kind == "shelf" else (Vector3(-2, 0.8, 7) if kind == "till" else Vector3(9, 0.5, 9))), d["pos"])
				await snap("in_" + kind)
				break
	# outside the terminal: forecourt, taxis, car park
	for a in b.life_areas:
		var poly: PackedVector2Array = a["poly"]
		if poly.size() == 4 and poly[0].distance_to(poly[1]) > 30.0:
			var p0 := Vector3(poly[0].x, a["y"], poly[0].y)
			var p1 := Vector3(poly[1].x, a["y"], poly[1].y)
			var p3 := Vector3(poly[3].x, a["y"], poly[3].y)
			look(p, p0 + (p3 - p0) * 1.8 + Vector3(0, 0.2, 0) - (p1 - p0).normalized() * 6.0, p1)
			await snap("forecourt")
			look(p, p0 + (p3 - p0) * 6.0 + Vector3(0, 25, 0) - (p1 - p0).normalized() * 30.0, (p0 + p1) * 0.5 + (p3 - p0) * 4.0)
			await snap("forecourt_high")
			break
	var lots: Array = b.data.get("parking", [])
	if lots.size() > 0:
		var best = null
		for lot in lots:
			var c: Vector2 = b.centroid(b.P(lot["poly"]))
			if lot["area"] > 8000 and (best == null or c.length() < best.length()):
				best = c
		if best != null:
			var gy: float = b.terrain.height(best.x, best.y)
			look(p, Vector3(best.x + 60, gy + 45, best.y + 60), Vector3(best.x, gy, best.y))
			await snap("carpark")
	# gate with sign + beam after booking
	var flights = load("res://scripts/schedule.gd").departures(icao, game.utc, 14.0)
	sc._on_book(flights[0])
	sc.hud.toast_time = 0.0
	var g = sc._gate_dict(game.ticket["gate_ref"])
	var along = Vector3(-g["out"].z, 0, g["out"].x)
	look(p, g["pos"] - along * 9.0 - g["out"] * 3.0, g["pos"] + Vector3(0, 2.5, 0) - along * 3.0)
	await snap("gate_sign")
	look(p, g["pos"] + along * 4.0 - g["out"] * 4.0 , g["pos"] + Vector3(0, 0.0, 0))
	await snap("gate_beam")
	look(p, g["pos"] - g["out"] * 16.0 + along * 6.0 + Vector3(0, 0.3, 0), g["pos"] - g["out"] * 9.0)
	await snap("gate_seats")
	print("crowd active: ", b.crowd.active_count(), " of ", b.crowd.slots.size(), " slots; parked cars: ", b.prop_xf.keys().filter(func(k): return k.begins_with("pp/car_")).map(func(k): return b.prop_xf[k].size()).reduce(func(x, y): return x + y, 0))
	# outside: apron vehicles and tower
	look(p, g["wall"] + g["out"] * 30.0 + along * 40.0 + Vector3(0, 12, 0), g["wall"] + g["out"] * 35.0)
	await snap("apron")
	look(p, Vector3(g["wall"].x, 300, g["wall"].z) - g["out"] * 600.0, g["wall"] + g["out"] * 300.0)
	await snap("aerial")
	# street level in town
	for pl in b.data.get("places", []):
		var pp = Vector2(pl["pos"][0], pl["pos"][1])
		if pp.length() > 3000 and pp.length() < 4500:
			var gy = b.terrain.height(pp.x, pp.y)
			look(p, Vector3(pp.x, gy + 25, pp.y), Vector3(pp.x + 200, gy, pp.y + 100))
			await snap("town")
			var best = null
			var bd := INF
			for r in b.data.get("roads", []):
				if r["kind"] in ["residential", "tertiary", "secondary"]:
					var q0 = Vector2(r["pts"][0][0], r["pts"][0][1])
					if q0.distance_to(pp) < bd and r["pts"].size() > 1:
						bd = q0.distance_to(pp); best = r
			var a0 = Vector2(best["pts"][0][0], best["pts"][0][1])
			var a1 = Vector2(best["pts"][1][0], best["pts"][1][1])
			var ga = b.terrain.height(a0.x, a0.y)
			look(p, Vector3(a0.x, ga + 0.1, a0.y), Vector3(a1.x, ga + 1.6, a1.y) + Vector3(a1.x - a0.x, 0, a1.y - a0.y).normalized() * 100.0)
			await snap("street")
			if b.road_traffic:
				print("cars driving: ", b.road_traffic._active_count())
				for c in b.road_traffic.cars:
					if c["active"]:
						var cn: Node3D = c["node"]
						var fw := cn.global_basis.z
						look(p, cn.global_position + fw * 14.0 + cn.global_basis.x * 4.0 + Vector3(0, 1.0, 0), cn.global_position + fw * 4.0)
						await snap("traffic")
						break
			break
	# night
	game.utc += 12 * 3600.0
	sc._update_sun()
	look(p, Vector3(g["wall"].x, 120, g["wall"].z) - g["out"] * 300.0, g["wall"] + g["out"] * 100.0)
	await snap("night")
	game.utc -= 12 * 3600.0
	# flight with service
	game.ticket = flights[0]
	game.utc = flights[0]["dep"] - 60
	change_scene_to_file("res://scenes/flight.tscn")
	for i in 20: await process_frame
	var fl = current_scene
	fl.toast_time = 0
	await snap("seat_boarding")
	var svc = fl.service
	game.utc = flights[0]["dep"] + svc.services[0]["t"] + 1
	fl.scale_idx = 4
	var frames := 0
	while not svc.menu_open and frames < 3000:
		await process_frame
		frames += 1
	fl.seat_yaw = -0.5
	fl.seat_pitch = -0.2
	await snap("service_menu")
	svc.menu_box.get_child(4).pressed.emit()
	fl.toast_time = 0
	fl.seat_yaw = 0.0
	fl.seat_pitch = -0.45
	await snap("tray_screen")
	quit(0)
