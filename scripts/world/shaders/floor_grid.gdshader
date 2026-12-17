shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_color : source_color = vec3(0.486, 0.557, 0.659);
uniform vec3 seam_color : source_color = vec3(0.169, 0.220, 0.302);
uniform float tile_size = 2.0;
uniform float seam_width = 0.025;
uniform float roughness_base = 0.22;
uniform float metallic_base = 0.10;
uniform float specular_base = 0.60;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world_pos.xz / tile_size;
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float halfw = seam_width / tile_size * 0.5;
	float seam = max(max(step(f.x, halfw), step(1.0 - halfw, f.x)), max(step(f.y, halfw), step(1.0 - halfw, f.y)));
	float variation = (hash21(cell) - 0.5) * 0.08;
	vec3 col = mix(base_color * (1.0 + variation), seam_color, seam);
	ALBEDO = col;
	ROUGHNESS = mix(roughness_base, 0.55, seam);
	METALLIC = mix(metallic_base, 0.02, seam);
	SPECULAR = specular_base;
}
