shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float energy = 4.0;
uniform float online_mix = 0.0;
uniform float flow_speed = 0.11;

varying vec3 v_world_pos;

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 amber = vec3(1.0, 0.698, 0.247);
	float flow = fract((v_world_pos.x + v_world_pos.z) * 0.015 + TIME * flow_speed);
	vec3 rainbow = hsv2rgb(vec3(flow, 0.62, 1.0));
	vec3 col = mix(amber, mix(amber, rainbow, 0.72), clamp(online_mix, 0.0, 1.0));
	ALBEDO = col * energy;
}
