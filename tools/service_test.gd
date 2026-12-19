extends SceneTree
# Headless test of the in-flight service: godot --headless --path . -s tools/service_test.gd
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = root.get_node("Game")
	var sched = load("res://scripts/schedule.gd")
	var flights = sched.departures("EGLL", game.utc, 24.0)
	var f = null
	for x in flights:
		if x["to"] == "KJFK": f = x; break
	game.ticket = f
	game.utc = f["dep"] - 60
	change_scene_to_file("res://scenes/flight.tscn")
	for i in 10: await process_frame
	var fl = current_scene
	var svc = fl.service
	print("services planned: ", svc.services.map(func(s): return s["kind"]))
	game.utc = f["dep"] + svc.services[0]["t"] + 1
	for i in 5: await process_frame
	print("run active: ", not svc.active.is_empty(), " kind ", svc.active.get("kind", ""))
	fl.scale_idx = 4
	var frames := 0
	while not svc.menu_open and frames < 20000:
		await process_frame
		frames += 1
	print("menu open after ", frames, " frames: ", svc.menu_open, " title: ", svc.menu_title.text)
	var btn = svc.menu_box.get_child(2)
	print("picking ", btn.text)
	btn.pressed.emit()
	await process_frame
	print("tray shown: ", svc.tray != null)
	svc.call_crew()
	print("SERVICE OK")
	quit(0)
