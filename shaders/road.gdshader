shader_type spatial;
// World-space wet asphalt with lane paint. axis 0 = road along z, 1 = along x.
instance uniform float axis = 0.0;
instance uniform float centre = 0.0;
instance uniform float half_w = 7.0;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float across = (axis < 0.5 ? wp.x : wp.z) - centre;
	float along = axis < 0.5 ? wp.z : wp.x;
	float n = noise(wp.xz * 6.0) * 0.5 + noise(wp.xz * 0.35) * 0.5;
	vec3 c = vec3(0.045, 0.043, 0.06) * (0.7 + n * 0.7);
	float puddle = smoothstep(0.5, 0.72, noise(wp.xz * 0.16) * 0.7 + noise(wp.xz * 0.6) * 0.3);
	float r = mix(0.55, 0.06, puddle);
	float block = axis < 0.5 ? abs(fract(along / 100.0 + 0.5) - 0.5) * 100.0 : abs(fract((along + 20.0) / 80.0 + 0.5) - 0.5) * 80.0;
	float open_road = step(9.0, block);
	float line = (1.0 - smoothstep(0.07, 0.1, abs(abs(across) - 0.18))) * open_road;
	float edge = (1.0 - smoothstep(0.08, 0.11, abs(abs(across) - (half_w - 0.6)))) * open_road;
	float lane = (1.0 - smoothstep(0.07, 0.1, abs(abs(across) - half_w * 0.5))) * step(0.5, fract(along / 8.0)) * open_road;
	float zebra = step(9.0, block) * step(block, 12.0) * step(0.5, fract(across / 1.4)) * step(abs(across), half_w - 1.0);
	c = mix(c, vec3(0.95, 0.62, 0.15), line);
	c = mix(c, vec3(0.75), max(max(edge, lane), zebra) * 0.85);
	ALBEDO = c; ROUGHNESS = r; SPECULAR = 0.6;
}
