shader_type sky;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 6; i++) { v += a * noise(p); p = p * 2.03 + 7.1; a *= 0.5; } return v; }
void sky() {
	vec3 d = normalize(EYEDIR);
	float h = max(d.y, 0.0);
	vec2 uv = d.xz / (h + 0.16);
	float c = fbm(uv * 1.1 + TIME * 0.01);
	float c2 = fbm(uv * 2.4 - TIME * 0.014 + c * 1.5);
	vec3 col = mix(vec3(0.2, 0.2, 0.21), vec3(0.52, 0.49, 0.44), smoothstep(0.25, 0.75, c * 0.6 + c2 * 0.4));
	float gap = pow(max(dot(d, normalize(vec3(-0.6, 0.22, -0.7))), 0.0), 6.0);
	col += vec3(0.5, 0.36, 0.2) * gap * (0.4 + c);
	col = mix(vec3(0.46, 0.42, 0.36), col, smoothstep(0.0, 0.22, h));
	COLOR = col;
}
