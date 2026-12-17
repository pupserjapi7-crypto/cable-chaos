shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

varying vec4 v_color;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_color = COLOR;
}

void fragment() {
	vec2 uv = UV;
	vec2 q = vec2(uv.x * 5.0 + sin(TIME * 0.9 + uv.y * 5.0) * 0.28, uv.y * 4.5 - TIME * 1.8);
	float n = vnoise(q);
	float wisp = smoothstep(0.40, 0.82, n);
	float edge = smoothstep(0.0, 0.24, uv.x) * smoothstep(1.0, 0.76, uv.x) * smoothstep(0.0, 0.20, uv.y) * smoothstep(1.0, 0.72, uv.y);
	float a = wisp * edge * clamp(v_color.a, 0.0, 1.0);
	vec3 col = mix(vec3(1.0, 0.36, 0.16), vec3(1.0, 0.72, 0.42), n);
	ALBEDO = col * 1.5;
	ALPHA = a;
}
