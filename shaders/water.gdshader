shader_type spatial;
// Sea and lake surface: moving wave normals, sky reflections (from the HDR sky's
// radiance) and a Fresnel blend between deep water colour and reflection.
render_mode cull_disabled;
uniform vec3 deep_color : source_color = vec3(0.03, 0.09, 0.13);
uniform vec3 shallow_color : source_color = vec3(0.06, 0.16, 0.18);
uniform float wave_scale = 1.0;
uniform sampler2D sat_inner : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sat_outer : source_color, filter_linear_mipmap, repeat_disable;
uniform float inner_radius = 8000.0;
uniform float outer_radius = 40000.0;
uniform float has_inner = 0.0;
uniform float has_outer = 0.0;
varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float waves(vec2 p, float t) {
	return noise(p * 0.35 + vec2(t * 0.25, t * 0.1)) * 0.5
		+ noise(p * 0.9 - vec2(t * 0.2, -t * 0.35)) * 0.3
		+ noise(p * 2.3 + vec2(-t * 0.5, t * 0.4)) * 0.2;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz / wave_scale;
	float t = TIME;
	float e = 0.15;
	float h0 = waves(p, t);
	vec3 n = normalize(vec3(waves(p + vec2(e, 0.0), t) - h0, e * 1.2, waves(p + vec2(0.0, e), t) - h0));
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	n = normalize(mix(n, vec3(0.0, 1.0, 0.0), smoothstep(30.0, 500.0, dist)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 base = mix(deep_color, shallow_color, 0.3 + 0.4 * h0);
	// colour of the water seen from space, where we have imagery
	vec3 sat = base;
	float w = 0.0;
	if (has_outer > 0.5 && max(abs(wpos.x), abs(wpos.z)) < outer_radius) {
		sat = texture(sat_outer, (wpos.xz + outer_radius) / (2.0 * outer_radius)).rgb;
		w = 1.0;
	}
	if (max(abs(wpos.x), abs(wpos.z)) < inner_radius) {
		if (has_inner > 0.5) {
			sat = texture(sat_inner, (wpos.xz + inner_radius) / (2.0 * inner_radius)).rgb;
		} else {
			w = 0.0;   // no close-up imagery: the coarse outer image would look blocky here
		}
	}
	// imagery over water is darkened by reflections already; keep its hue, limit brightness
	sat = sat / max(1.0, max(sat.r, max(sat.g, sat.b)) * 2.5);
	ALBEDO = mix(base, sat * 0.85, w * 0.8);
	METALLIC = 0.0;
	ROUGHNESS = 0.04;
	SPECULAR = 0.5 + 0.5 * fres;
}
