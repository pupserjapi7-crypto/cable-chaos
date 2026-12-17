shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform float energy = 1.0;
varying vec4 v_color;

void vertex() {
	v_color = COLOR;
}

void fragment() {
	ALBEDO = v_color.rgb * energy;
	ALPHA = 1.0;
}
