// An air bubble: clear in the middle, a bright rim (Fresnel) and a small highlight.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = vec3(0.9, 0.97, 1.0);
	ROUGHNESS = 0.02;
	SPECULAR = 1.0;
	ALPHA = 0.08 + 0.8 * rim;
	EMISSION = vec3(0.25, 0.32, 0.35) * rim;
}
