class_name Mats
## Shared PBR materials built from the CC0 textures in res://textures (ambientCG).
## Vertex colours tint the textures, so meshes keep their per-object colours.

static var _cache := {}


static func has_texture(name: String) -> bool:
	return ResourceLoader.exists("res://textures/%s/albedo.jpg" % name)


static func tex(name: String, map := "albedo") -> Texture2D:
	var p := "res://textures/%s/%s.jpg" % [name, map]
	return load(p) if ResourceLoader.exists(p) else null


## Textured material. `scale` is texture repeats per metre (for world triplanar)
## or per UV unit (when the mesh provides UVs in metres).
static func pbr(name: String, scale := 0.25, triplanar := false, cull_off := false, rough_mul := 1.0, normal_strength := 1.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s|%s" % [name, scale, triplanar, cull_off, rough_mul, normal_strength]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	var a := tex(name)
	if a:
		m.albedo_texture = a
		var n := tex(name, "normal")
		if n:
			m.normal_enabled = true
			m.normal_texture = n
			m.normal_scale = normal_strength
		var r := tex(name, "roughness")
		if r:
			m.roughness_texture = r
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			m.roughness = rough_mul
	m.uv1_scale = Vector3(scale, scale, scale)
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_triplanar_sharpness = 4.0
	if cull_off:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m


## Material for city buildings: textured walls with lit windows at night.
static func building(name: String, tile_m: Vector2, grid: Vector2, proc_windows: bool) -> ShaderMaterial:
	var key := "bld|%s|%s|%s|%s" % [name, tile_m, grid, proc_windows]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/building.gdshader")
	var a := tex(name)
	if a:
		m.set_shader_parameter("wall_albedo", a)
		m.set_shader_parameter("wall_normal", tex(name, "normal"))
		m.set_shader_parameter("wall_rough", tex(name, "roughness"))
		m.set_shader_parameter("has_tex", 1.0)
	m.set_shader_parameter("tile_m", tile_m)
	m.set_shader_parameter("grid", grid)
	m.set_shader_parameter("proc_windows", 1.0 if proc_windows else 0.0)
	var g := tex("gravel")
	if g:
		m.set_shader_parameter("roof_albedo", g)
		m.set_shader_parameter("has_roof_tex", 1.0)
	_cache[key] = m
	return m


static func all_building_materials() -> Array:
	var out := []
	for k in _cache:
		if str(k).begins_with("bld|"):
			out.append(_cache[k])
	return out
