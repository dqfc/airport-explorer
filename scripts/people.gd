class_name People
## Animated low-poly people (CC0, Quaternius, via Poly Pizza). Each model is
## normalised to a real height from its skeleton, and its walk / idle / sit
## animations are found by name.

const DIR := "res://assets/pp/"
const IDS := [
	"person_man", "person_business_man", "person_man_suit", "person_worker",
	"person_punk", "person_beach", "person_woman_a", "person_woman_b", "person_woman_c", "person_woman_casual",
	"person_woman_dress", "person_woman", "person_woman_tanktop",
]
## everyone except the worker in a hard hat
const PASSENGERS := [
	"person_man", "person_business_man", "person_man_suit", "person_punk",
	"person_beach", "person_woman_a", "person_woman_b", "person_woman_c", "person_woman_casual",
	"person_woman_dress", "person_woman", "person_woman_tanktop",
]
## the ones that have a sitting animation
const SITTERS := [
	"person_man", "person_man_suit", "person_woman_a", "person_woman_casual", "person_woman_dress",
	"person_woman", "person_woman_tanktop",
]

static var _scenes := {}
static var _info := {}


static func available() -> bool:
	return ResourceLoader.exists(DIR + "person_man.glb")


static func _anim_pick(names: PackedStringArray, wants: Array, avoid: Array) -> String:
	for w in wants:
		for n in names:
			var short := n.get_slice("|", n.get_slice_count("|") - 1)
			if short.to_lower() == w:
				return n
	for w in wants:
		for n in names:
			var l := n.to_lower()
			var bad := false
			for a in avoid:
				if a in l:
					bad = true
			if not bad and w in l:
				return n
	return ""


static func _measure(id: String, node: Node3D) -> Dictionary:
	var top := 0.0
	for sk in node.find_children("*", "Skeleton3D", true, false):
		var s := sk as Skeleton3D
		var xf := Transform3D()
		var n: Node = s
		while n != null and n != node:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		for b in s.get_bone_count():
			top = maxf(top, (xf * s.get_bone_global_rest(b)).origin.y)
	var info := {"scale": 1.0, "walk": "", "idle": "", "sit": ""}
	if top > 0.0:
		# the highest bone is the head (or its tip): the top of the head is a bit above it
		info["scale"] = 1.72 / (top * 1.07)
	var aps := node.find_children("*", "AnimationPlayer", true, false)
	if aps.size() > 0:
		var names := (aps[0] as AnimationPlayer).get_animation_list()
		info["walk"] = _anim_pick(names, ["walk", "man_walk", "female_walk", "walking"], ["gun", "run", "sword"])
		info["idle"] = _anim_pick(names, ["idle", "man_idle", "female_idle", "idle_neutral", "standing"], ["gun", "sword", "jump", "sit"])
		info["sit"] = _anim_pick(names, ["sitting", "man_sitting", "female_sitting", "sitidle", "sit"], ["gun"])
	return info


## A new person: a Node3D whose child is the model, scaled to `height_mul` × the
## normal height and turned to face -Z (Godot forward). Meta: player, walk, idle, sit.
static func make(id: String, height_mul := 1.0) -> Node3D:
	if not _scenes.has(id):
		_scenes[id] = load(DIR + id + ".glb")
	var model: Node3D = (_scenes[id] as PackedScene).instantiate()
	if not _info.has(id):
		_info[id] = _measure(id, model)
	var inf: Dictionary = _info[id]
	var root := Node3D.new()
	root.name = id
	model.scale = Vector3.ONE * float(inf["scale"]) * height_mul
	model.rotation.y = PI   # the models face +Z
	root.add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var aps := model.find_children("*", "AnimationPlayer", true, false)
	if aps.size() > 0:
		root.set_meta("player", aps[0])
	root.set_meta("walk", inf["walk"])
	root.set_meta("idle", inf["idle"])
	root.set_meta("sit", inf["sit"])
	return root


static func play(p: Node3D, what: String, speed := 1.0) -> void:
	if not p.has_meta("player"):
		return
	var ap: AnimationPlayer = p.get_meta("player")
	var a: String = p.get_meta(what, "")
	if a == "":
		a = p.get_meta("idle", "")
	if a == "" or not ap.has_animation(a):
		return
	var anim := ap.get_animation(a)
	if anim.loop_mode == Animation.LOOP_NONE:
		anim.loop_mode = Animation.LOOP_LINEAR
	if ap.current_animation != a:
		ap.play(a, 0.2)
		ap.seek(randf() * anim.length, true)
	ap.speed_scale = speed
