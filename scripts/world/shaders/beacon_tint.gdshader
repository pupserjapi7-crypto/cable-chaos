shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 tint = vec3(0.31, 0.94, 0.78);
uniform float energy = 2.0;

void fragment() {
	ALBEDO = tint * energy;
}
