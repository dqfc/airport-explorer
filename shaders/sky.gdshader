shader_type sky;
// Sky from CC0 Poly Haven HDR panoramas (a clear day sky and a dusk sky), blended
// by the real sun elevation, with a sun disc, a night gradient and stars.
uniform sampler2D day_tex : filter_linear, hint_default_black;
uniform sampler2D dusk_tex : filter_linear, hint_default_black;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);   // towards the sun (world space)
uniform float exposure = 1.0;
uniform float rotation = 0.0;                 // turns the clouds per airport

float hash3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 45.164))) * 43758.5453); }

vec3 pano(sampler2D t, vec3 d) {
	float u = atan(d.x, -d.z) / TAU + 0.5 + rotation;
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	return texture(t, vec2(fract(u), v)).rgb;
}

void sky() {
	vec3 d = EYEDIR;
	vec3 dd = vec3(d.x, max(d.y, 0.002), d.z);   // mirror nothing below the horizon: reuse the horizon band
	dd = normalize(dd);
	float h = sun_dir.y;
	vec3 day = pano(day_tex, dd);
	vec3 dusk = pano(dusk_tex, dd);
	float to_day = smoothstep(0.04, 0.3, h);
	float light = smoothstep(-0.18, 0.03, h);
	vec3 col = mix(dusk, day, to_day) * light;
	// night: deep blue gradient and stars
	float night = 1.0 - smoothstep(-0.2, 0.0, h);
	vec3 night_col = mix(vec3(0.012, 0.018, 0.035), vec3(0.002, 0.004, 0.012), clamp(d.y * 2.0, 0.0, 1.0));
	vec3 cell = floor(d * 420.0);
	float star = step(0.9975, hash3(cell)) * smoothstep(0.0, 0.15, d.y);
	night_col += vec3(star) * (0.4 + 0.6 * hash3(cell + 7.0));
	col = mix(col, night_col, night);
	// sun disc and glow
	float sd = dot(d, normalize(sun_dir));
	col += vec3(1.0, 0.9, 0.75) * (smoothstep(0.99985, 0.99995, sd) * 40.0 + pow(max(sd, 0.0), 300.0) * 0.6) * smoothstep(-0.02, 0.02, h);
	// below the horizon the ground hides the sky; keep a hazy colour for the far distance
	if (d.y < 0.0) {
		col = mix(col, col * 0.55, smoothstep(0.0, -0.08, d.y));
	}
	COLOR = col * exposure;
}
