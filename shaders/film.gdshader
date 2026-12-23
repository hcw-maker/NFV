shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float hurt = 0.0;
uniform float oil = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.99, 78.23))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// thin slanted rain, two depths
float rain(vec2 uv, float n, float speed) {
	uv.x += uv.y * 0.16;
	vec2 g = vec2(uv.x * n, uv.y * n * 0.06 - TIME * speed);
	g.y += hash(vec2(floor(g.x), 3.0)) * 9.0;
	float on = step(0.86, hash(floor(g)));
	return on * smoothstep(0.12, 0.0, abs(fract(g.x) - 0.5)) * smoothstep(0.0, 0.5, fract(g.y)) * smoothstep(1.0, 0.6, fract(g.y));
}
void fragment() {
	vec2 uv = SCREEN_UV;
	// oil thrown back from the engine: spots and runs that smear the view
	vec2 q = uv * vec2(9.0, 7.0);
	float blot = noise(q * 1.3 + 4.0) * 0.55 + noise(q * 4.1) * 0.3 + noise(vec2(q.x * 7.0, q.y * 0.7)) * 0.25;
	float grime = smoothstep(1.02 - oil * 0.42, 1.08 - oil * 0.42, blot) * step(0.01, oil);
	vec3 c = texture(screen, uv + grime * 0.012).rgb;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, l * vec3(1.08, 0.99, 0.84), 0.5);
	c = (c - 0.5) * 1.36 + 0.435;
	c += (rain(uv, 90.0, 2.6) * 0.09 + rain(uv + 0.3, 170.0, 1.9) * 0.05);
	c = mix(c, vec3(0.03, 0.022, 0.015), grime * 0.9);
	float t = floor(TIME * 18.0);
	c += (hash(floor(FRAGCOORD.xy / 1.5) + t) - 0.5) * 0.075;
	float scratch = step(0.9994, hash(vec2(floor(uv.x * 700.0), floor(t / 3.0))));
	c += scratch * 0.1;
	float v = length((uv - 0.5) * vec2(1.05, 1.0));
	c *= mix(1.0, 0.28, smoothstep(0.32, 0.82, v)) * (0.98 + 0.02 * hash(vec2(t)));
	c = mix(c, vec3(0.22, 0.02, 0.01) * (0.4 + l), hurt * smoothstep(0.15, 0.7, v));
	COLOR = vec4(c, 1.0);
}
