extends SceneTree
## Renders the high-detail Poly Haven trees in assets_src/trees/ into billboard
## images ("impostors") in assets/trees/<id>.png plus assets/trees/trees.json
## (size of each tree). Needs a GPU:
##   godot --path . -s tools/bake_trees.gd        (use xvfb-run on a headless box)

const SRC := "res://assets_src/trees/"
const OUT := "res://assets/trees/"
const RES := 1024


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var meta := {}
	for id in DirAccess.get_directories_at(ProjectSettings.globalize_path(SRC)):
		var path := ProjectSettings.globalize_path(SRC + id + "/" + id + ".gltf")
		if not FileAccess.file_exists(path):
			continue
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) != OK:
			push_error("could not load " + path)
			continue
		var scene: Node3D = doc.generate_scene(state)
		var info := await _bake(id, scene)
		meta[id] = info
		print("baked ", id, " ", info)
	var f := FileAccess.open(OUT + "trees.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(meta, "  "))
	f.close()
	quit(0)


func _aabb(n: Node, xf: Transform3D, acc: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var a: AABB = t * (n as MeshInstance3D).get_aabb()
		acc[0] = a if acc[0] == null else (acc[0] as AABB).merge(a)
	for c in n.get_children():
		_aabb(c, t, acc)


func _bake(id: String, scene: Node3D) -> Dictionary:
	var vp := SubViewport.new()
	vp.size = Vector2i(RES, RES)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	vp.add_child(scene)
	var acc := [null]
	_aabb(scene, Transform3D.IDENTITY, acc)
	var box: AABB = acc[0]
	var h := box.size.y
	var w := maxf(box.size.x, box.size.z)
	var side := maxf(h, w) * 1.02
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.8)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0)
	sun.light_energy = 1.1
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = side
	var c := box.get_center()
	cam.position = Vector3(c.x, box.position.y + side * 0.5, c.z + 200.0)
	cam.near = 1.0
	cam.far = 400.0
	vp.add_child(cam)
	cam.current = true
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	# crop to the used width so the billboard quad is not mostly empty
	var used := img.get_used_rect()
	img = img.get_region(used)
	# fill transparent pixels with nearby colour to avoid dark fringes in mipmaps
	img.fix_alpha_edges()
	img.save_png(ProjectSettings.globalize_path(OUT + id + ".png"))
	vp.queue_free()
	var px_m := side / RES
	return {"height": used.size.y * px_m, "width": used.size.x * px_m, "aspect": float(used.size.x) / float(used.size.y)}
