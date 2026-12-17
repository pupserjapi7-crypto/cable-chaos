shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform float energy = 1.0;
varying vec4 v_color;

void vertex() {
	v_color = COLOR;
}

void fragment() {
	ALBEDO = v_color.rgb * energy;
	ALPHA = clamp(v_color.a, 0.0, 1.0);
}
