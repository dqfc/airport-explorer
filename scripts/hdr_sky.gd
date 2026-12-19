class_name HDRSky
## Builds the sky material from the Poly Haven HDR panoramas in assets/sky/.

const DAY := "res://assets/sky/kloofendal_48d_partly_cloudy_puresky.hdr"
const DUSK := "res://assets/sky/qwantani_dusk_2_puresky.hdr"


static func make() -> ShaderMaterial:
	if not ResourceLoader.exists(DAY) or not ResourceLoader.exists(DUSK):
		return null
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/sky.gdshader")
	m.set_shader_parameter("day_tex", load(DAY))
	m.set_shader_parameter("dusk_tex", load(DUSK))
	return m
