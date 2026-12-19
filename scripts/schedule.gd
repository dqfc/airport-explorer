class_name Schedule
## Deterministic flight timetable between the airports in the game, plus the
## flight profile (taxi, climb, cruise, descent...) used to time each flight.

const AIRLINES := [
	{"name": "Aurora Atlantic", "code": "AU", "body": Color(0.96, 0.96, 0.97), "tail": Color(0.10, 0.22, 0.55), "stripe": Color(0.85, 0.15, 0.20)},
	{"name": "Meridian Air", "code": "MR", "body": Color(0.97, 0.97, 0.95), "tail": Color(0.85, 0.55, 0.05), "stripe": Color(0.55, 0.35, 0.05)},
	{"name": "Pacific Crest", "code": "PC", "body": Color(0.94, 0.96, 0.98), "tail": Color(0.05, 0.55, 0.60), "stripe": Color(0.05, 0.35, 0.45)},
	{"name": "Sahara Sky", "code": "SS", "body": Color(0.98, 0.95, 0.90), "tail": Color(0.70, 0.12, 0.12), "stripe": Color(0.75, 0.62, 0.30)},
	{"name": "Nordwind", "code": "NW", "body": Color(0.92, 0.93, 0.96), "tail": Color(0.20, 0.25, 0.35), "stripe": Color(0.30, 0.65, 0.90)},
	{"name": "Lotus Airways", "code": "LT", "body": Color(0.97, 0.96, 0.98), "tail": Color(0.55, 0.20, 0.55), "stripe": Color(0.90, 0.55, 0.75)},
	{"name": "Coral Air", "code": "CR", "body": Color(0.98, 0.98, 0.98), "tail": Color(0.95, 0.42, 0.30), "stripe": Color(0.20, 0.45, 0.70)},
	{"name": "Eucalypt Airlines", "code": "EU", "body": Color(0.95, 0.97, 0.95), "tail": Color(0.15, 0.45, 0.25), "stripe": Color(0.95, 0.75, 0.15)},
]

const CRUISE_SPEED := 245.0     # m/s, about 880 km/h
const CRUISE_ALT := 11000.0     # m
const BOARDING_OPENS := 50.0 * 60.0  # seconds before departure


static func airline(i: int) -> Dictionary:
	return AIRLINES[posmod(i, AIRLINES.size())]


static func aircraft_for(distance_m: float) -> Dictionary:
	if distance_m < 2500000.0:
		return {"type": "A321neo", "body": "narrow", "length": 44.5, "radius": 2.0, "span": 35.8, "engines": 2, "rows": 30}
	if distance_m < 9000000.0:
		return {"type": "787-9", "body": "wide", "length": 62.8, "radius": 2.9, "span": 60.1, "engines": 2, "rows": 38}
	return {"type": "A350-1000", "body": "wide", "length": 73.8, "radius": 3.0, "span": 64.8, "engines": 2, "rows": 42}


## Flight phases. Each: name, dur (s), alt0/alt1 (m), v0/v1 (m/s ground speed),
## moves (whether the aircraft travels along the route).
static func profile(distance_m: float) -> Array:
	var k := clampf(distance_m / 520000.0, 0.25, 1.0)  # short hops climb lower and shorter
	var cruise_alt := CRUISE_ALT * clampf(k * 1.1, 0.35, 1.0)
	var climb_dur := 1250.0 * k
	var desc_dur := 1500.0 * k
	var cruise_v := lerpf(190.0, CRUISE_SPEED, k)
	var phases := [
		{"name": "Taxi to runway", "dur": 480.0, "alt0": 0.0, "alt1": 0.0, "v0": 6.0, "v1": 9.0, "moves": false},
		{"name": "Take-off", "dur": 38.0, "alt0": 0.0, "alt1": 0.0, "v0": 0.0, "v1": 82.0, "moves": true},
		{"name": "Climb", "dur": climb_dur, "alt0": 0.0, "alt1": cruise_alt, "v0": 82.0, "v1": cruise_v, "moves": true},
		{"name": "Cruise", "dur": 0.0, "alt0": cruise_alt, "alt1": cruise_alt, "v0": cruise_v, "v1": cruise_v, "moves": true},
		{"name": "Descent", "dur": desc_dur, "alt0": cruise_alt, "alt1": 450.0, "v0": cruise_v, "v1": 85.0, "moves": true},
		{"name": "Final approach", "dur": 150.0, "alt0": 450.0, "alt1": 0.0, "v0": 85.0, "v1": 72.0, "moves": true},
		{"name": "Landing roll", "dur": 32.0, "alt0": 0.0, "alt1": 0.0, "v0": 72.0, "v1": 9.0, "moves": true},
		{"name": "Taxi to gate", "dur": 360.0, "alt0": 0.0, "alt1": 0.0, "v0": 8.0, "v1": 4.0, "moves": false},
	]
	var fixed := 0.0
	for p in phases:
		if p["moves"]:
			fixed += (p["v0"] + p["v1"]) * 0.5 * p["dur"]
	phases[3]["dur"] = maxf(0.0, (distance_m - fixed) / cruise_v)
	# if the hop is shorter than the fixed phases, stretch nothing; the distance
	# mismatch is absorbed by scaling along-track progress in phase_state()
	var t := 0.0
	var s := 0.0
	for p in phases:
		p["t0"] = t
		p["s0"] = s
		t += p["dur"]
		if p["moves"]:
			s += (p["v0"] + p["v1"]) * 0.5 * p["dur"]
	for p in phases:
		p["s_total"] = s
	return phases


static func total_duration(distance_m: float) -> float:
	var ph := profile(distance_m)
	var last: Dictionary = ph[ph.size() - 1]
	return last["t0"] + last["dur"]


## State at time t (seconds since departure). Returns phase index, altitude,
## speed and along-track fraction (0..1).
static func phase_state(phases: Array, t: float) -> Dictionary:
	var idx := phases.size() - 1
	for i in phases.size():
		var p: Dictionary = phases[i]
		if t < p["t0"] + p["dur"]:
			idx = i
			break
	var ph: Dictionary = phases[idx]
	var dur: float = max(ph["dur"], 0.001)
	var lt := clampf(t - ph["t0"], 0.0, dur)
	var f := lt / dur
	var e := f * f * (3.0 - 2.0 * f)
	var v: float = lerpf(ph["v0"], ph["v1"], f)
	var alt: float = lerpf(ph["alt0"], ph["alt1"], e)
	var s: float = ph["s0"]
	if ph["moves"]:
		s += ph["v0"] * lt + (ph["v1"] - ph["v0"]) * lt * lt / (2.0 * dur)
	var s_total: float = ph["s_total"]
	var vs: float = (ph["alt1"] - ph["alt0"]) * 6.0 * f * (1.0 - f) / dur
	return {"index": idx, "name": ph["name"], "alt": alt, "speed": v, "vs": vs,
			"s": s, "frac": clampf(s / max(s_total, 1.0), 0.0, 1.0), "phase_t": lt, "phase_dur": dur}


## All departures from `icao` between t_from and t_from + hours (UTC seconds).
static func departures(icao: String, t_from: float, hours: float = 14.0) -> Array:
	var here: Dictionary = Game.airport(icao)
	if here.is_empty():
		return []
	var out := []
	var tz := float(here.get("tz", 0)) * 3600.0
	var day0 := int(floor((t_from + tz) / 86400.0))
	for day in range(day0 - 1, day0 + 3):
		for dest in Game.airports:
			if dest["icao"] == icao:
				continue
			var dist := Geo.distance(here["lat"], here["lon"], dest["lat"], dest["lon"])
			var small: bool = here.get("size", "") == "small" or dest.get("size", "") == "small"
			if small and dist > 7000000.0:
				continue
			var per_day := 4 if dist < 2500000.0 else (3 if dist < 9000000.0 else 2)
			if small:
				per_day = 1
			for k in per_day:
				var h := ("%s-%s-%d-%d" % [icao, dest["icao"], day, k]).hash()
				var window := 17.0 * 3600.0 / per_day
				var local_secs := 6.0 * 3600.0 + window * k + float(posmod(h, int(window / 300.0))) * 300.0
				var dep := float(day) * 86400.0 + local_secs - tz
				if dep < t_from - 1800.0 or dep > t_from + hours * 3600.0:
					continue
				var al := posmod(h >> 3, AIRLINES.size())
				var ac := aircraft_for(1000000.0 if small else dist)
				var number := "%s %d" % [AIRLINES[al]["code"], 100 + posmod(h >> 7, 899)]
				out.append({
					"id": "%s-%s-%d" % [number, icao, int(dep)], "number": number, "airline": al,
					"from": icao, "to": dest["icao"], "dep": dep,
					"arr": dep + total_duration(dist), "distance": dist, "aircraft": ac,
					"gate_seed": h, "seat": "%d%s" % [8 + posmod(h >> 11, ac["rows"] - 10), "A"],
				})
	out.sort_custom(func(a, b): return a["dep"] < b["dep"])
	return out


static func status(flight: Dictionary, now: float) -> String:
	var dt: float = flight["dep"] - now
	if dt < 0.0:
		return "Departed"
	if dt < 10.0 * 60.0:
		return "Gate closing"
	if dt < BOARDING_OPENS:
		return "Boarding"
	if dt < 90.0 * 60.0:
		return "Go to gate"
	return "On time"
