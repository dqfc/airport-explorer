class_name AirportHUD
extends CanvasLayer
## On-screen interface while exploring an airport.

signal book_requested(flight: Dictionary)
signal menu_requested
signal panel_toggled(open: bool)

var info_label: RichTextLabel
var prompt: Label
var toast: Label
var toast_time := 0.0
var ticket_label: RichTextLabel
var minimap: Minimap
var compass: Compass
var departures: PanelContainer
var dep_list: VBoxContainer
var dep_title: Label
var text_panel: PanelContainer
var shop_panel: PanelContainer
var shop_title: Label
var shop_list: VBoxContainer
var shop_footer: Label
var text_body: RichTextLabel
var pause_panel: PanelContainer
var loading: ColorRect
var loading_label: Label
var mode_label: Label


static func panel_style(alpha := 0.78) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.1, alpha)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


## Anchor a control to a preset and give it explicit offsets from that anchor.
static func place(c: Control, preset: int, off: Vector2, sz: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = off.x
	c.offset_top = off.y
	c.offset_right = off.x + sz.x
	c.offset_bottom = off.y + sz.y


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var ip := PanelContainer.new()
	ip.add_theme_stylebox_override("panel", panel_style())
	ip.position = Vector2(16, 16)
	ip.custom_minimum_size = Vector2(360, 0)
	root.add_child(ip)
	info_label = RichTextLabel.new()
	info_label.bbcode_enabled = true
	info_label.fit_content = true
	info_label.scroll_active = false
	info_label.custom_minimum_size = Vector2(340, 0)
	ip.add_child(info_label)

	var tp := PanelContainer.new()
	tp.add_theme_stylebox_override("panel", panel_style())
	tp.position = Vector2(16, 150)
	tp.custom_minimum_size = Vector2(360, 0)
	root.add_child(tp)
	ticket_label = RichTextLabel.new()
	ticket_label.bbcode_enabled = true
	ticket_label.fit_content = true
	ticket_label.scroll_active = false
	ticket_label.custom_minimum_size = Vector2(340, 0)
	tp.add_child(ticket_label)

	minimap = Minimap.new()
	minimap.custom_minimum_size = Vector2(260, 260)
	minimap.size = Vector2(260, 260)
	AirportHUD.place(minimap, Control.PRESET_TOP_RIGHT, Vector2(-276, 16), Vector2.ZERO)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(minimap)

	compass = Compass.new()
	AirportHUD.place(compass, Control.PRESET_CENTER_TOP, Vector2(-160, 14), Vector2(320, 64))
	compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(compass)

	mode_label = Label.new()
	AirportHUD.place(mode_label, Control.PRESET_BOTTOM_LEFT, Vector2(18, -40), Vector2.ZERO)
	mode_label.add_theme_color_override("font_outline_color", Color.BLACK)
	mode_label.add_theme_constant_override("outline_size", 6)
	mode_label.text = "H: help"
	root.add_child(mode_label)

	prompt = Label.new()
	AirportHUD.place(prompt, Control.PRESET_CENTER_BOTTOM, Vector2(-400, -130), Vector2(800, 40))
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_size_override("font_size", 22)
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt.add_theme_constant_override("outline_size", 8)
	root.add_child(prompt)

	toast = Label.new()
	AirportHUD.place(toast, Control.PRESET_CENTER, Vector2(-380, -180), Vector2(760, 120))
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast.add_theme_font_size_override("font_size", 22)
	toast.add_theme_color_override("font_outline_color", Color.BLACK)
	toast.add_theme_constant_override("outline_size", 8)
	root.add_child(toast)

	var cross := Label.new()
	cross.text = "·"
	AirportHUD.place(cross, Control.PRESET_CENTER, Vector2(-4, -16), Vector2.ZERO)
	cross.add_theme_font_size_override("font_size", 28)
	root.add_child(cross)

	_build_departures(root)
	_build_text_panel(root)
	_build_shop_panel(root)
	_build_pause(root)

	loading = ColorRect.new()
	loading.color = Color(0.03, 0.05, 0.08)
	loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(loading)
	loading_label = Label.new()
	AirportHUD.place(loading_label, Control.PRESET_CENTER, Vector2(-400, -40), Vector2(800, 80))
	loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_label.add_theme_font_size_override("font_size", 26)
	loading.add_child(loading_label)


func _build_departures(root: Control) -> void:
	departures = PanelContainer.new()
	departures.add_theme_stylebox_override("panel", panel_style(0.92))
	AirportHUD.place(departures, Control.PRESET_CENTER, Vector2(-490, -310), Vector2(980, 620))
	departures.custom_minimum_size = Vector2(980, 620)
	departures.visible = false
	root.add_child(departures)
	var v := VBoxContainer.new()
	departures.add_child(v)
	dep_title = Label.new()
	dep_title.add_theme_font_size_override("font_size", 26)
	dep_title.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	v.add_child(dep_title)
	var hint := Label.new()
	hint.text = "Pick a flight to book a seat. Then walk to the gate shown and press E to board. (Tab / Esc to close)"
	hint.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85))
	v.add_child(hint)
	var header := _row(["Time", "Flight", "Destination", "Aircraft", "Gate", "Status", ""], true)
	v.add_child(header)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(940, 500)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	dep_list = VBoxContainer.new()
	dep_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(dep_list)


func _row(cols: Array, header := false) -> HBoxContainer:
	var widths := [80, 110, 290, 120, 80, 140, 100]
	var hb := HBoxContainer.new()
	for i in cols.size():
		var l := Label.new()
		l.text = str(cols[i])
		l.custom_minimum_size = Vector2(widths[i], 0)
		l.clip_text = true
		if header:
			l.add_theme_color_override("font_color", Color(0.6, 0.7, 0.8))
		hb.add_child(l)
	return hb


func show_departures(title: String, flights: Array, gate_for: Callable, now: float, tz: float, booked_id: String) -> void:
	dep_title.text = title
	for c in dep_list.get_children():
		c.queue_free()
	for f in flights:
		var st := Schedule.status(f, now)
		var dest: Dictionary = Game.airport(f["to"])
		var row := _row([Game.hhmm(f["dep"] + tz), f["number"], "%s (%s)" % [dest.get("city", f["to"]), dest.get("iata", "")],
				f["aircraft"]["type"], gate_for.call(f), st])
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(100, 0)
		if f["id"] == booked_id:
			btn.text = "Booked"
			btn.disabled = true
		elif st == "Departed" or st == "Gate closing":
			btn.text = "—"
			btn.disabled = true
		else:
			btn.text = "Book"
			btn.pressed.connect(func(): book_requested.emit(f))
		row.add_child(btn)
		if st == "Boarding":
			(row.get_child(5) as Label).add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
		dep_list.add_child(row)
	departures.visible = true
	panel_toggled.emit(true)


func _build_text_panel(root: Control) -> void:
	text_panel = PanelContainer.new()
	text_panel.add_theme_stylebox_override("panel", panel_style(0.92))
	AirportHUD.place(text_panel, Control.PRESET_CENTER, Vector2(-380, -240), Vector2(760, 480))
	text_panel.custom_minimum_size = Vector2(760, 480)
	text_panel.visible = false
	root.add_child(text_panel)
	text_body = RichTextLabel.new()
	text_body.bbcode_enabled = true
	text_body.custom_minimum_size = Vector2(730, 460)
	text_panel.add_child(text_body)


func _build_shop_panel(root: Control) -> void:
	shop_panel = PanelContainer.new()
	shop_panel.add_theme_stylebox_override("panel", panel_style(0.94))
	AirportHUD.place(shop_panel, Control.PRESET_CENTER, Vector2(-260, -250), Vector2(520, 500))
	shop_panel.custom_minimum_size = Vector2(520, 0)
	shop_panel.visible = false
	root.add_child(shop_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	shop_panel.add_child(v)
	shop_title = Label.new()
	shop_title.add_theme_font_size_override("font_size", 22)
	shop_title.add_theme_color_override("font_color", Color(1, 0.85, 0.35))
	shop_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(shop_title)
	shop_list = VBoxContainer.new()
	v.add_child(shop_list)
	shop_footer = Label.new()
	shop_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shop_footer.custom_minimum_size = Vector2(490, 0)
	shop_footer.add_theme_color_override("font_color", Color(0.75, 0.85, 0.95))
	v.add_child(shop_footer)
	var close := Button.new()
	close.text = "Done browsing (Esc)"
	close.pressed.connect(close_panels)
	v.add_child(close)


## Shows a shop shelf. `rows` is an Array of [label, price text]; `on_pick` gets the row index.
func show_shop(title: String, rows: Array, footer: String, on_pick: Callable) -> void:
	shop_title.text = title
	for c in shop_list.get_children():
		c.queue_free()
	for i in rows.size():
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "%s   —   %s" % [rows[i][0], rows[i][1]]
		b.pressed.connect(on_pick.bind(i))
		shop_list.add_child(b)
	shop_footer.text = footer
	shop_panel.reset_size()
	shop_panel.visible = true
	panel_toggled.emit(true)


func show_text(bbcode: String) -> void:
	text_body.text = bbcode
	text_panel.visible = true
	panel_toggled.emit(true)


func _build_pause(root: Control) -> void:
	pause_panel = PanelContainer.new()
	pause_panel.add_theme_stylebox_override("panel", panel_style(0.92))
	AirportHUD.place(pause_panel, Control.PRESET_CENTER, Vector2(-160, -120), Vector2(320, 240))
	pause_panel.custom_minimum_size = Vector2(320, 240)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pause_panel.add_child(v)
	var t := Label.new()
	t.text = "Paused"
	t.add_theme_font_size_override("font_size", 28)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(close_panels)
	v.add_child(resume)
	var menu := Button.new()
	menu.text = "World map (choose airport)"
	menu.pressed.connect(func(): menu_requested.emit())
	v.add_child(menu)
	var quit := Button.new()
	quit.text = "Quit game"
	quit.pressed.connect(func(): get_tree().quit())
	v.add_child(quit)


func show_pause() -> void:
	pause_panel.visible = true
	panel_toggled.emit(true)


func any_panel_open() -> bool:
	return departures.visible or text_panel.visible or pause_panel.visible or shop_panel.visible


func close_panels() -> void:
	departures.visible = false
	text_panel.visible = false
	pause_panel.visible = false
	shop_panel.visible = false
	panel_toggled.emit(false)


func show_toast(text: String, seconds := 4.0) -> void:
	toast.text = text
	toast_time = seconds


func _process(delta: float) -> void:
	if toast_time > 0.0:
		toast_time -= delta
		toast.modulate.a = clampf(toast_time, 0.0, 1.0)


# ------------------------------------------------------------------ minimap
class Minimap:
	extends Control
	var image_tex: Texture2D
	var world_radius := 8000.0
	var player_pos := Vector2.ZERO
	var player_yaw := 0.0
	var target := Vector2.INF
	var view_m := 900.0

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var s := size
		draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.6))
		if image_tex:
			var tex_size := image_tex.get_size()
			var m2px := tex_size.x / (2.0 * world_radius)
			var center_px := (player_pos + Vector2(world_radius, world_radius)) * m2px
			var half := view_m * m2px * 0.5
			draw_texture_rect_region(image_tex, Rect2(Vector2.ZERO, s), Rect2(center_px - Vector2(half, half), Vector2(half, half) * 2.0))
		var c := s * 0.5
		var scale := s.x / view_m
		if target != Vector2.INF:
			var tp := (target - player_pos) * scale
			var clamped := tp.limit_length(s.x * 0.47)
			draw_circle(c + clamped, 6.0, Color(0.2, 1.0, 0.4))
			draw_arc(c + clamped, 9.0, 0, TAU, 20, Color.BLACK, 2.0)
		var fwd := Vector2(-sin(player_yaw), -cos(player_yaw))
		var right := Vector2(-fwd.y, fwd.x)
		draw_colored_polygon(PackedVector2Array([c + fwd * 11.0, c - fwd * 7.0 + right * 7.0, c - fwd * 7.0 - right * 7.0]), Color(1.0, 0.3, 0.2))
		draw_string(get_theme_default_font(), Vector2(s.x * 0.5 - 4, 16), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
		draw_rect(Rect2(Vector2.ZERO, s), Color(1, 1, 1, 0.4), false, 2.0)


# ------------------------------------------------------------------ compass / waypoint
class Compass:
	extends Control
	var yaw := 0.0
	var target_text := ""
	var target_bearing := INF  # radians relative to view, 0 = straight ahead

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		draw_rect(Rect2(0, 0, w, 26), Color(0, 0, 0, 0.45))
		var font := get_theme_default_font()
		var heading := fposmod(rad_to_deg(-yaw), 360.0)
		for deg in range(0, 360, 15):
			var rel := wrapf(float(deg) - heading, -180.0, 180.0)
			if absf(rel) > 60.0:
				continue
			var x := w * 0.5 + rel / 60.0 * w * 0.5
			var lbl := ""
			match deg:
				0: lbl = "N"
				90: lbl = "E"
				180: lbl = "S"
				270: lbl = "W"
			if lbl != "":
				draw_string(font, Vector2(x - 5, 19), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 0.9, 0.5))
			else:
				draw_line(Vector2(x, 8), Vector2(x, 18), Color(1, 1, 1, 0.6), 1.0)
		draw_line(Vector2(w * 0.5, 0), Vector2(w * 0.5, 26), Color(1, 0.3, 0.2), 2.0)
		if target_bearing != INF:
			var a := target_bearing
			var c := Vector2(w * 0.5, 46)
			var d := Vector2(sin(a), -cos(a))
			var r := Vector2(-d.y, d.x)
			draw_colored_polygon(PackedVector2Array([c + d * 14.0, c - d * 9.0 + r * 9.0, c - d * 9.0 - r * 9.0]), Color(0.2, 1.0, 0.4))
			draw_string(font, Vector2(w * 0.5 + 22, 52), target_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.7, 1.0, 0.75))
