extends Control
## Title screen: pick a starting airport on the world map.

var map: WorldMap
var details: RichTextLabel
var start_btn: Button
var chosen := ""


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.06, 0.1)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	margin.add_child(v)

	var title := Label.new()
	title.text = "AIRPORT EXPLORER"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	v.add_child(title)
	var sub := Label.new()
	sub.text = "Real airports built from OpenStreetMap and terrain data. Explore the terminals and the country around them, then catch a flight."
	sub.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9))
	v.add_child(sub)

	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	map = WorldMap.new()
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.airport_clicked.connect(_select)
	h.add_child(map)

	var side_panel := PanelContainer.new()
	side_panel.add_theme_stylebox_override("panel", AirportHUD.panel_style(0.9))
	side_panel.custom_minimum_size = Vector2(380, 0)
	h.add_child(side_panel)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	side_panel.add_child(sv)
	details = RichTextLabel.new()
	details.bbcode_enabled = true
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.custom_minimum_size = Vector2(350, 120)
	sv.add_child(details)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 2)
	sv.add_child(list)
	for ap in Game.airports:
		var b := Button.new()
		b.text = "%s  ·  %s, %s" % [ap["iata"], ap["city"], ap["country"]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not ap["has_data"]
		b.pressed.connect(_select.bind(ap["icao"]))
		list.add_child(b)
	start_btn = Button.new()
	start_btn.text = "Choose an airport"
	start_btn.disabled = true
	start_btn.custom_minimum_size = Vector2(0, 48)
	start_btn.add_theme_font_size_override("font_size", 20)
	start_btn.pressed.connect(_start)
	sv.add_child(start_btn)
	var quit := Button.new()
	quit.text = "Quit"
	quit.pressed.connect(func(): get_tree().quit())
	sv.add_child(quit)

	var footer := Label.new()
	footer.text = "Map data © OpenStreetMap contributors (ODbL) · Elevation: AWS Terrain Tiles · World outline: Natural Earth · Airlines are fictional"
	footer.add_theme_color_override("font_color", Color(0.5, 0.55, 0.6))
	footer.add_theme_font_size_override("font_size", 12)
	v.add_child(footer)

	var playable := Game.playable_airports()
	if playable.is_empty():
		details.text = "[b]No airport data found.[/b]\n\nRun this from the project folder to download it:\n\n[code]python3 tools/fetch_data.py[/code]"
	else:
		_select(Game.current_icao if Game.current_icao != "" else playable[0]["icao"])


func _select(icao: String) -> void:
	var ap: Dictionary = Game.airport(icao)
	if ap.is_empty():
		return
	chosen = icao
	map.selected = icao
	map.queue_redraw()
	details.text = "[font_size=24][b]%s[/b][/font_size]\n[color=#8cf]%s / %s[/color]   %s, %s\n\n%s\n\n[b]Local time:[/b] %s (UTC%+d)\n[b]Currency:[/b] %s\n[b]Language:[/b] %s\n[b]Position:[/b] %.3f°, %.3f°" % [
		ap["name"], ap["iata"], ap["icao"], ap["city"], ap["country"], ap.get("blurb", ""),
		Game.local_clock(icao), int(ap.get("tz", 0)), ap.get("currency", ""), ap.get("language", ""), ap["lat"], ap["lon"]]
	if not ap["has_data"]:
		details.text += "\n\n[color=#f88]No map data yet. Run: python3 tools/fetch_data.py %s[/color]" % icao
	start_btn.disabled = not ap["has_data"]
	start_btn.text = "Start at %s" % ap["iata"] if ap["has_data"] else "No data"


func _start() -> void:
	if chosen != "":
		Game.ticket = {}
		Game.go_to_airport(chosen)
