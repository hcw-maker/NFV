shader_type sky;
uniform vec3 sun_dir = vec3(0.95, 0.12, -0.3);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.1; a *= 0.5; } return v; }

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 s = normalize(sun_dir);
	float h = max(d.y, 0.0);
	vec3 col = mix(vec3(1.0, 0.42, 0.25), vec3(0.93, 0.2, 0.48), smoothstep(0.0, 0.13, h));
	col = mix(col, vec3(0.36, 0.12, 0.52), smoothstep(0.1, 0.36, h));
	col = mix(col, vec3(0.05, 0.04, 0.2), smoothstep(0.3, 0.9, h));
	float toward = max(dot(d, s), 0.0);
	col = mix(col * vec3(0.6, 0.55, 0.85), col, smoothstep(-0.4, 0.7, dot(d, s)));
	col += vec3(1.0, 0.45, 0.2) * pow(toward, 12.0) * 0.55;
	if (d.y > 0.01) {
		vec2 uv = d.xz / (d.y + 0.12);
		float c = smoothstep(0.48, 0.8, fbm(uv * vec2(0.7, 1.5) + TIME * 0.006));
		vec3 cc = mix(vec3(0.45, 0.18, 0.5), vec3(1.0, 0.55, 0.5), pow(toward, 2.0));
		col = mix(col, cc, c * 0.65 * smoothstep(0.01, 0.15, d.y));
		vec2 g = d.xz / (d.y + 0.4) * 170.0;
		float star = step(0.9975, hash(floor(g))) * smoothstep(0.35, 0.8, d.y) * (1.0 - c);
		col += star * smoothstep(0.35, 0.0, length(fract(g) - 0.5));
	}
	// Big striped retro sun sitting on the sea.
	float ang = acos(clamp(dot(d, s), -1.0, 1.0));
	float R = 0.17;
	if (d.y > -0.01) {
		float t = (d.y - s.y) / R;
		float stripe = t < 0.25 ? smoothstep(0.0, 0.06, abs(fract(t * 5.0) - 0.5) - 0.12 * (0.6 - t)) : 1.0;
		float disc = smoothstep(R, R - 0.004, ang) * stripe;
		col = mix(col, mix(vec3(1.9, 0.35, 0.65), vec3(2.2, 1.45, 0.5), clamp(t * 0.5 + 0.5, 0.0, 1.0)), disc);
	}
	if (d.y < 0.0) col = mix(col, vec3(0.2, 0.08, 0.25), smoothstep(0.0, -0.2, d.y));
	COLOR = col;
}
