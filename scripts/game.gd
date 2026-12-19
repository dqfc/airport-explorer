extends Node
## Global game state (autoload "Game"): airport catalogue, game clock, the
## player's ticket and scene switching.

const AIRPORT_LIST := "res://data/airports.json"
const WORLD_LAND := "res://data/world_land.json"

var airports: Array = []          # dictionaries from data/airports.json
var by_icao: Dictionary = {}
var world_rings: Array = []       # Array of PackedVector2Array (lon, lat)

## Game clock, unix seconds UTC. Advances in real time unless a scene drives it.
var utc: float = 0.0
var clock_running := true

var current_icao := ""
var bag: Array = []               # things bought in airport shops: {item, price, airport}
var ticket: Dictionary = {}       # the booked flight (see Schedule.departures)
var arrived_from: Dictionary = {} # flight we just landed with, used for spawning at a gate
var settings := {"mouse_sensitivity": 0.0025}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	utc = Time.get_unix_time_from_system()
	_load_catalogue()
	_setup_input()


func _process(delta: float) -> void:
	if clock_running and not get_tree().paused:
		utc += delta


func _load_catalogue() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(AIRPORT_LIST))
	if d is Dictionary:
		for a in d.get("airports", []):
			a["has_data"] = FileAccess.file_exists(airport_data_path(a["icao"]))
			airports.append(a)
			by_icao[a["icao"]] = a
	var w = JSON.parse_string(FileAccess.get_file_as_string(WORLD_LAND))
	if w is Dictionary:
		for ring in w.get("rings", []):
			var p := PackedVector2Array()
			for c in ring:
				p.append(Vector2(c[0], c[1]))
			world_rings.append(p)


func airport_data_path(icao: String) -> String:
	return "res://data/airports/%s.json" % icao


func load_airport_data(icao: String) -> Dictionary:
	var path := airport_data_path(icao)
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func playable_airports() -> Array:
	return airports.filter(func(a): return a["has_data"])


func airport(icao: String) -> Dictionary:
	return by_icao.get(icao, {})


# ------------------------------------------------------------------ time helpers
func local_time(icao: String, t: float = -1.0) -> float:
	if t < 0.0:
		t = utc
	return t + float(airport(icao).get("tz", 0)) * 3600.0


static func hhmm(t: float) -> String:
	var s := int(floor(t))
	var day := posmod(s, 86400)
	return "%02d:%02d" % [day / 3600, (day % 3600) / 60]


static func duration_text(seconds: float) -> String:
	var s := int(max(seconds, 0.0))
	if s >= 3600:
		return "%dh %02dm" % [s / 3600, (s % 3600) / 60]
	return "%dm %02ds" % [s / 60, s % 60]


func local_clock(icao: String) -> String:
	return hhmm(local_time(icao))


# ------------------------------------------------------------------ scenes
func go_to_airport(icao: String) -> void:
	current_icao = icao
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/airport.tscn")


func start_flight() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func go_to_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


# ------------------------------------------------------------------ input map
func _setup_input() -> void:
	var keys := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "interact": [KEY_E],
		"car": [KEY_F], "summon_car": [KEY_G], "fly_mode": [KEY_N],
		"departures": [KEY_TAB], "map": [KEY_M], "info": [KEY_I], "help": [KEY_H],
		"wait": [KEY_T], "camera": [KEY_C], "pause": [KEY_ESCAPE],
		"time_faster": [KEY_BRACKETRIGHT, KEY_EQUAL, KEY_KP_ADD],
		"time_slower": [KEY_BRACKETLEFT, KEY_MINUS, KEY_KP_SUBTRACT],
		"skip_phase": [KEY_ENTER, KEY_KP_ENTER], "descend": [KEY_Q], "ascend": [KEY_SPACE],
		"call_crew": [KEY_B], "screen": [KEY_V],
	}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
