extends SceneTree
# Renders screenshots: godot --path . -s shot_test.gd -- ICAO OUTDIR
var icao := "EGLL"
var out := "user://"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0: icao = args[0]
	if args.size() > 1: out = args[1]
	_run.call_deferred()

func snap(name: String) -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out + "/" + name + ".png")
	print("saved ", name)

func _run() -> void:
	var game = root.get_node("Game")
	game.utc = 1797588000.0  # fixed daytime-ish clock
	change_scene_to_file("res://scenes/main_menu.tscn")
	for i in 5: await process_frame
	await snap("0_menu")
	game.current_icao = icao
	change_scene_to_file("res://scenes/airport.tscn")
	for i in 3: await process_frame
	var sc = current_scene
	while not sc.ready_to_play: await process_frame
	game.utc = 1797588000.0 + 3600.0 * (12.0 - sc.ap["tz"]) - fmod(1797588000.0, 86400.0)  # local noon
	sc._update_sun()
	for i in 20: await physics_frame
	await snap("1_spawn")
	var p = sc.player
	p.rotation.y += PI
	await snap("2_spawn_back")
	# gate with plane
	var g = sc.gates_with_planes[0]
	p.global_position = g["pos"] + Vector3(0, 0.1, 0)
	p.look_toward(g["out"])
	for i in 10: await physics_frame
	await snap("3_gate")
	# aerial view
	p.set_flying(true)
	p.global_position = Vector3(g["pos"].x, 250, g["pos"].z) - g["out"] * 400.0
	p.look_toward(g["out"])
	p.pitch = -0.45; p.head.rotation.x = p.pitch
	await snap("4_aerial")
	p.global_position = Vector3(0, 900, 4500)
	p.rotation.y = 0.0
	p.pitch = -0.35; p.head.rotation.x = p.pitch
	await snap("5_high")
	# city street level
	p.global_position = Vector3(-4000, sc.builder.terrain.height(-4000, 3000) + 30, 3000)
	p.pitch = -0.15; p.head.rotation.x = p.pitch
	await snap("6_country")
	# car
	p.set_flying(false)
	p.global_position = sc.builder.car_spawn + Vector3(2, 1, 0)
	for i in 10: await physics_frame
	sc._toggle_car()
	for i in 30: await physics_frame
	await snap("7_car")
	# flight
	var flights = load("res://scripts/schedule.gd").departures(icao, game.utc, 14.0)
	var f = flights[flights.size() - 1]
	for x in flights:
		if x["distance"] > 4000000: f = x; break
	sc._on_book(f)
	game.utc = game.ticket["dep"] - 120
	change_scene_to_file("res://scenes/flight.tscn")
	for i in 30: await process_frame
	var fl = current_scene
	await snap("8_cabin_boarding")
	fl._skip_phase(); fl._skip_phase()
	for i in 10: await process_frame
	game.utc = game.ticket["dep"] + fl.phases[1]["t0"] + 30
	for i in 10: await process_frame
	await snap("9_takeoff_window")
	game.utc = game.ticket["dep"] + fl.phases[3]["t0"] + 1800
	for i in 10: await process_frame
	await snap("10_cruise_window")
	fl.seat_yaw = 0.0
	for i in 3: await process_frame
	await snap("11_cabin_forward")
	fl.view_mode = 1; fl._apply_view()
	for i in 5: await process_frame
	await snap("12_outside")
	fl.map_big = true; fl._layout_map()
	await snap("13_map")
	quit(0)
