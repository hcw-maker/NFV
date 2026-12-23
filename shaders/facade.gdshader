shader_type spatial;
instance uniform vec3 dims = vec3(10.0);
instance uniform vec3 tint : source_color = vec3(0.8);
instance uniform float seed = 0.0;
instance uniform float glassy = 0.0;
varying vec3 lp;
varying vec3 ln;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
void vertex() { lp = VERTEX * dims; ln = NORMAL; }
void fragment() {
	vec3 n = abs(ln);
	ALBEDO = tint; ROUGHNESS = 0.75; METALLIC = 0.0;
	if (n.y < 0.5) {
		vec2 uv = n.x > 0.5 ? vec2(lp.z + 11.7, lp.y + dims.y * 0.5) : vec2(lp.x + 5.3, lp.y + dims.y * 0.5);
		vec2 cell = mix(vec2(3.0, 3.4), vec2(1.9, 3.6), glassy);
		vec2 id = floor(uv / cell);
		vec2 f = fract(uv / cell);
		vec2 lo = mix(vec2(0.2, 0.28), vec2(0.05, 0.1), glassy);
		vec2 hi = mix(vec2(0.8, 0.8), vec2(0.95, 0.96), glassy);
		vec2 aa = fwidth(uv / cell);
		vec2 w = smoothstep(lo - aa, lo + aa, f) * (1.0 - smoothstep(hi - aa, hi + aa, f));
		float win = w.x * w.y;
		if (uv.y > dims.y - 1.4) win = 0.0;
		float r = hash(id + floor(ln.xz * 7.0));
		float lit = step(0.62, r);
		vec3 warm = mix(vec3(1.0, 0.62, 0.28), vec3(0.35, 0.85, 1.0), step(0.93, r));
		warm = mix(warm, vec3(1.0, 0.3, 0.7), step(0.975, r));
		ALBEDO = mix(tint, vec3(0.03, 0.04, 0.08), win);
		ROUGHNESS = mix(0.75, 0.08, win);
		METALLIC = win * 0.7;
		EMISSION = warm * win * lit * mix(1.1, 0.75, glassy) * (0.5 + r);
	}
}
