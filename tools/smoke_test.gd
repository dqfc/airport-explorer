extends SceneTree
# Headless smoke test: godot --headless --path . -s smoke_test.gd -- [ICAO]
var icao := "EGLL"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		icao = args[0]
	for f in DirAccess.get_files_at("res://scripts"):
		if f.ends_with(".gd"):
			var s = load("res://scripts/" + f)
			if s == null:
				print("FAILED TO LOAD ", f)
	_run.call_deferred()

func _run() -> void:
	var game = root.get_node("Game")
	change_scene_to_file("res://scenes/main_menu.tscn")
	for i in 5: await process_frame
	print("menu ok")
	game.current_icao = icao
	var t0 := Time.get_ticks_msec()
	change_scene_to_file("res://scenes/airport.tscn")
	for i in 3: await process_frame
	var sc = current_scene
	var last := ""
	while not sc.ready_to_play:
		await process_frame
		if sc.hud and sc.hud.loading_label.text != last:
			last = sc.hud.loading_label.text
			print("  [%d ms] %s" % [Time.get_ticks_msec() - t0, last.replace("\n", " | ")])
		if Time.get_ticks_msec() - t0 > 240000:
			print("TIMEOUT building airport"); quit(1); return
	print("airport built in %d ms: gates=%d planes=%d terminals=%d boards=%d" % [Time.get_ticks_msec() - t0, sc.builder.gates.size(), sc.gates_with_planes.size(), sc.builder.terminals.size(), sc.builder.boards.size()])
	for i in 30: await physics_frame
	print("player at ", sc.player.global_position, " on_floor=", sc.player.is_on_floor())
	var flights = load("res://scripts/schedule.gd").departures(icao, game.utc, 14.0)
	print("departures: ", flights.size(), " first: ", flights[0]["number"], " -> ", flights[0]["to"])
	sc._on_book(flights[0])
	print("ticket gate ", game.ticket["gate_ref"])
	sc._toggle_car(); 
	for i in 10: await physics_frame
	game.utc = game.ticket["dep"] - 60
	change_scene_to_file("res://scenes/flight.tscn")
	for i in 20: await process_frame
	var fl = current_scene
	print("flight scene ok, total ", fl.total)
	for k in 9:
		fl._skip_phase()
		for i in 5: await process_frame
		print("  phase ", fl.last_phase, " alt ", int(fl.ground.position.y))
	game.utc = game.ticket["dep"] + fl.total + 1
	for i in 5: await process_frame
	print("arrived=", fl.arrived)
	fl._leave_aircraft()
	for i in 3: await process_frame
	var sc2 = current_scene
	while sc2 == null or not ("ready_to_play" in sc2) or not sc2.ready_to_play:
		await process_frame
		sc2 = current_scene
	print("arrived at ", game.current_icao, " player at ", sc2.player.global_position)
	print("SMOKE OK")
	quit(0)
