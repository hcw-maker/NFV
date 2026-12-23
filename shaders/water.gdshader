shader_type spatial;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float waves(vec2 p) { return noise(p * 0.12 + TIME * 0.12) * 1.6 + noise(p * 0.45 - TIME * vec2(0.3, 0.17)) * 0.5 + noise(p * 1.6 + TIME * 0.6) * 0.13; }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float e = 0.25 + dist * 0.004;
	float h = waves(wp.xz);
	vec3 n = normalize(vec3(h - waves(wp.xz + vec2(e, 0)), e * 3.0, h - waves(wp.xz + vec2(0, e))));
	n = normalize(mix(n, vec3(0, 1, 0), clamp(dist / 900.0, 0.0, 0.75)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float shore = smoothstep(172.0, 152.0, wp.x + sin(wp.z * 0.07 + TIME * 0.4) * 2.5 + h * 2.0);
	float foam = smoothstep(0.55, 0.9, shore * (0.6 + 0.6 * noise(wp.xz * 1.3 + TIME * 0.4)));
	ALBEDO = mix(mix(vec3(0.01, 0.09, 0.17), vec3(0.05, 0.5, 0.55), shore), vec3(0.95, 0.85, 0.9), foam);
	ROUGHNESS = mix(0.07, 0.8, foam); METALLIC = 0.0; SPECULAR = 0.8;
}
