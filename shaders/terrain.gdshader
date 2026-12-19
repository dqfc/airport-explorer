shader_type spatial;
// Terrain coloured by Sentinel-2 satellite imagery (or the OpenStreetMap land-use
// painting where there is none). Up close, CC0 detail textures from ambientCG add
// surface detail while keeping the satellite colour: grass on green ground, forest
// floor in woods, sand or dry ground on bare land, gravel on built-up areas and
// rock on steep slopes.
uniform sampler2D ground : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float has_detail = 0.0;
uniform float satellite = 0.0;     // 1 when `ground` is satellite imagery
uniform float sat_gain = 1.0;      // satellite mosaics are a little dark
varying vec3 wpos;
varying float slope;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float lum(vec3 c) { return dot(c, vec3(0.3, 0.59, 0.11)); }

// detail texture as a brightness modulation around 1.0 (keeps the satellite colour),
// sampled at two scales so the repetition is hard to see
float detail(sampler2D t, vec2 p, float s) {
	float avg = lum(textureLod(t, vec2(0.5), 10.0).rgb);
	float d = lum(texture(t, p / s).rgb) * 0.65 + lum(texture(t, p / (s * 6.1)).rgb) * 0.35;
	return clamp(d / max(avg, 0.03), 0.3, 2.2);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = 1.0 - (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}

void fragment() {
	vec3 c = texture(ground, UV).rgb;
	if (satellite > 0.5) {
		c = pow(c * sat_gain, vec3(1.12)) * 1.08;
	} else {
		float n = noise(wpos.xz * 0.02) * 0.6 + noise(wpos.xz * 0.003) * 0.4;
		c *= 0.86 + 0.28 * n;
	}
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	if (has_detail > 0.5) {
		float near = 1.0 - smoothstep(400.0, 2500.0, dist);
		float green = smoothstep(0.0, 0.045, c.g - max(c.r, c.b) * 0.97);
		float dark = 1.0 - smoothstep(0.11, 0.2, lum(c));
		float forest = green * dark;
		float grass = green * (1.0 - dark);
		float sandy = smoothstep(0.02, 0.1, c.r - c.b) * (1.0 - green) * smoothstep(0.3, 0.45, lum(c));
		float rocky = smoothstep(0.35, 0.6, slope);
		float other = clamp(1.0 - forest - grass - sandy, 0.0, 1.0);
		float m = detail(grass_tex, wpos.xz, 3.0) * grass
			+ detail(forest_tex, wpos.xz, 2.5) * forest
			+ detail(sand_tex, wpos.xz, 3.0) * sandy
			+ detail(gravel_tex, wpos.xz, 2.0) * other;
		m = mix(m, detail(rock_tex, wpos.xz, 4.0), rocky);
		// grass and woods also get a little of the texture's own colour variation
		vec3 tint = mix(vec3(1.0), texture(grass_tex, wpos.xz / 3.0).rgb / max(textureLod(grass_tex, vec2(0.5), 10.0).rgb, vec3(0.03)), 0.25 * (grass + forest));
		c *= mix(vec3(1.0), m * tint, 0.7 * near);
		vec3 nm = mix(vec3(0.5, 0.5, 1.0), texture(grass_nrm, wpos.xz / 3.0).rgb, grass * 0.8);
		nm = mix(nm, texture(rock_nrm, wpos.xz / 4.0).rgb, rocky);
		NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), nm, near);
	}
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
