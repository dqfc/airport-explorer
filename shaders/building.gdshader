shader_type spatial;
// City buildings. UV.x = distance along the outline (m), UV.y = height above
// ground (m) on walls; roofs carry UV.y < -0.5.
// Walls use a tiled CC0 texture; facade textures already contain windows,
// plain textures (brick, plaster) get procedural windows.
uniform sampler2D wall_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wall_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wall_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float has_tex = 0.0;
uniform float has_roof_tex = 0.0;
uniform vec2 tile_m = vec2(4.0, 4.0);     // metres covered by one texture tile
uniform vec2 grid = vec2(8.0, 12.0);      // window columns/rows per tile (for night lights)
uniform float proc_windows = 1.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;

varying vec2 wxz;
void vertex() { wxz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }

float rand(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec3 tint = COLOR.rgb;
	if (UV.y < -0.5) {
		// roof
		vec3 r = has_roof_tex > 0.5 ? texture(roof_albedo, wxz / 9.0).rgb : vec3(0.6);
		ALBEDO = r * tint;
		ROUGHNESS = 0.95;
	} else {
		vec2 uv = UV / tile_m;
		uv.y = -uv.y;
		vec3 base = has_tex > 0.5 ? texture(wall_albedo, uv).rgb : vec3(0.8);
		ALBEDO = base * tint;
		ROUGHNESS = has_tex > 0.5 ? texture(wall_rough, uv).r : 0.85;
		if (has_tex > 0.5) {
			NORMAL_MAP = texture(wall_normal, uv).rgb;
		}
		float lit = 0.0;
		if (proc_windows > 0.5) {
			vec2 g = vec2(UV.x / 3.4, UV.y / 3.2);
			vec2 f = fract(g);
			float win = step(0.22, f.x) * step(f.x, 0.78) * step(0.3, f.y) * step(f.y, 0.82) * step(1.2, UV.y);
			float r = rand(floor(g));
			ALBEDO = mix(ALBEDO, vec3(0.08, 0.1, 0.13) + r * 0.06, win * 0.9);
			ROUGHNESS = mix(ROUGHNESS, 0.1, win);
			METALLIC = win * 0.3;
			lit = win * step(0.5, r);
		} else {
			// facade texture: dark pixels are glass
			float lum = dot(base, vec3(0.3, 0.59, 0.11));
			float glass = smoothstep(0.32, 0.18, lum);
			float r2 = rand(floor(uv * grid));
			lit = glass * step(0.55, r2) * step(1.5, UV.y);
			ROUGHNESS = mix(ROUGHNESS, 0.15, glass);
			METALLIC = glass * 0.4;
		}
		EMISSION = vec3(1.0, 0.8, 0.52) * lit * night * 2.2;
	}
}
