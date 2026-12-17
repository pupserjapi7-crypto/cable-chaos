shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

varying vec4 v_color;

void vertex() {
	v_color = COLOR;
}

void fragment() {
	ALBEDO = vec3(0.788, 0.706, 0.549);
	ALPHA = clamp(v_color.a, 0.0, 0.8);
}
