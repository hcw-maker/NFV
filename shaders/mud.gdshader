shader_type spatial;
// Fields that decay into craters and trenches the closer you get to z = 0.
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 hash2(vec2 p) { return vec2(hash(p), hash(p + 17.3)); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// x: bowl height, y: water mask
vec2 craters(vec2 p, float cell) {
	vec2 g = floor(p / cell); float h = 0.0; float w = 0.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) {
		vec2 id = g + vec2(float(x), float(y));
		float r = cell * (0.16 + 0.3 * hash(id + 5.1));
		float d = length(p - (id + 0.15 + 0.7 * hash2(id)) * cell) / r;
		h += -smoothstep(0.95, 0.2, d) + 0.45 * exp(-pow((d - 1.05) * 4.5, 2.0));
		w = max(w, smoothstep(0.52, 0.42, d) * step(0.45, hash(id + 9.0)));
	}
	return vec2(h * cell * 0.07, w);
}
float zig(vec2 p, float z0) {
	float t = abs(fract(p.x / 46.0) - 0.5) * 2.0;
	return abs(p.y - z0 - (smoothstep(0.3, 0.7, t) - 0.5) * 18.0 - (noise(vec2(p.x * 0.01, z0)) - 0.5) * 50.0);
}
float height(vec2 p, float war) {
	float h = craters(p, 34.0).x + craters(p + 91.0, 13.0).x;
	return h * war + noise(p * 0.5) * 0.35;
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wp.xz;
	float war = smoothstep(620.0, 220.0, abs(p.y) + (noise(p * 0.006) - 0.5) * 260.0);
	float e = 0.7;
	float h = height(p, war);
	vec3 n = normalize(vec3(h - height(p + vec2(e, 0), war), e, h - height(p + vec2(0, e), war)));
	vec3 mud = mix(vec3(0.105, 0.082, 0.058), vec3(0.2, 0.165, 0.12), noise(p * 0.09) * 0.6 + noise(p * 0.9) * 0.4);
	vec2 fc = floor(p / vec2(150.0, 110.0));
	vec3 crop = mix(vec3(0.17, 0.18, 0.085), vec3(0.28, 0.24, 0.13), hash(fc));
	crop *= 0.82 + 0.18 * sin((hash(fc + 3.0) > 0.5 ? p.x : p.y) * 1.6) + 0.15 * noise(p * 0.2);
	vec2 fe = abs(fract(p / vec2(150.0, 110.0)) - 0.5);
	crop = mix(crop, vec3(0.06, 0.075, 0.035), smoothstep(0.482, 0.49, max(fe.x, fe.y)));
	vec3 col = mix(crop, mud, war);
	float trench = 1e9;
	float lines[4] = { 150.0, 215.0, -150.0, -215.0 };
	for (int i = 0; i < 4; i++) trench = min(trench, zig(p, lines[i]));
	col = mix(col, vec3(0.3, 0.25, 0.18), smoothstep(5.5, 3.0, trench) * 0.7);
	col = mix(col, vec3(0.015, 0.012, 0.01), smoothstep(2.0, 1.3, trench));
	vec2 c1 = craters(p, 34.0);
	float water = c1.y * war * smoothstep(1.0, 4.0, trench);
	col *= mix(1.0, 0.75 + 0.12 * h, war);
	col = mix(col, vec3(0.05, 0.055, 0.045), water);
	float road = abs(p.x - 60.0 - (noise(vec2(p.y * 0.004, 2.0)) - 0.5) * 120.0);
	col = mix(col, vec3(0.24, 0.2, 0.15), smoothstep(4.5, 3.0, road) * (1.0 - war * 0.7));
	// the airfield: worn grass strip
	float strip = smoothstep(26.0, 18.0, abs(p.x)) * smoothstep(250.0, 225.0, abs(p.y - 900.0));
	col = mix(col, mix(vec3(0.2, 0.19, 0.1), vec3(0.27, 0.23, 0.15), noise(p * vec2(0.4, 0.03))), strip);
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.12, water);
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(n, vec3(0, 1, 0), water), 0.0)).xyz);
}
