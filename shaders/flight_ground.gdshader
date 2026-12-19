shader_type spatial;
// Ground seen from the aircraft. Land and sea come from the real world outline
// (Natural Earth) at the aircraft's current position; detail is procedural.
uniform sampler2D land_mask : filter_linear_mipmap, repeat_enable;
uniform float plane_lat = 0.0;   // radians
uniform float plane_lon = 0.0;   // radians
uniform float heading = 0.0;     // radians, 0 = north
uniform float has_mask = 0.0;
const float R = 6371000.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

varying vec2 local_xz;
void vertex() { local_xz = VERTEX.xz; }

void fragment() {
	float fwd = -local_xz.y;
	float right = local_xz.x;
	float north = fwd * cos(heading) - right * sin(heading);
	float east = fwd * sin(heading) + right * cos(heading);
	float lat = plane_lat + north / R;
	float lon = plane_lon + east / (R * cos(plane_lat));
	vec2 uv = vec2((lon + PI) / (2.0 * PI), clamp((PI * 0.5 - lat) / PI, 0.001, 0.999));
	// detail coordinates anchored to the ground, in km
	vec2 g = vec2(lon * R * cos(plane_lat), lat * R) / 1000.0;
	float n1 = fbm(g * 0.08);
	float n2 = fbm(g * 0.9);
	float n3 = noise(g * 6.0);
	float land = has_mask > 0.5 ? texture(land_mask, uv).r : step(0.55, fbm(g * 0.01));
	land = smoothstep(0.35 + (n1 - 0.5) * 0.3, 0.65 + (n1 - 0.5) * 0.3, land);
	float alat = abs(degrees(lat));
	vec3 tropical = vec3(0.12, 0.25, 0.1);
	vec3 temperate = mix(vec3(0.22, 0.32, 0.14), vec3(0.42, 0.38, 0.22), n2);
	vec3 desert = mix(vec3(0.62, 0.5, 0.33), vec3(0.75, 0.62, 0.42), n2);
	vec3 boreal = vec3(0.14, 0.2, 0.13);
	vec3 snow = vec3(0.88, 0.9, 0.93);
	float arid = smoothstep(0.45, 0.65, fbm(g * 0.004 + 3.0)) * (1.0 - smoothstep(12.0, 18.0, abs(alat - 25.0)));
	vec3 lc = mix(tropical, temperate, smoothstep(12.0, 28.0, alat));
	lc = mix(lc, boreal, smoothstep(48.0, 58.0, alat));
	lc = mix(lc, snow, smoothstep(64.0, 72.0, alat));
	lc = mix(lc, desert, arid);
	lc *= 0.8 + 0.4 * n3;
	// fields pattern
	vec2 cell = floor(g * 1.6);
	lc *= 0.9 + 0.2 * hash(cell);
	vec3 deep = vec3(0.03, 0.1, 0.2);
	vec3 shallow = vec3(0.08, 0.25, 0.32);
	float coast = has_mask > 0.5 ? texture(land_mask, uv, 3.0).r : 0.0;
	vec3 sea = mix(deep, shallow, smoothstep(0.0, 0.5, coast)) * (0.9 + 0.2 * n2);
	ALBEDO = mix(sea, lc, land);
	ROUGHNESS = mix(0.15, 0.95, land);
	SPECULAR = mix(0.6, 0.2, land);
}
