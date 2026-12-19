shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
// Soft billboard cloud puff.
uniform vec3 tint : source_color = vec3(1.0);
uniform float opacity = 0.85;
uniform float seed = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float n = noise(UV * 5.0 + seed) * 0.6 + noise(UV * 11.0 + seed * 2.0) * 0.4;
	float d = length(p * vec2(1.0, 1.6)) + (n - 0.5) * 0.7;
	float a = smoothstep(1.0, 0.35, d) * opacity;
	ALBEDO = tint * (0.82 + 0.18 * (1.0 - UV.y));
	ALPHA = a;
}
