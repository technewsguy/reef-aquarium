// A light shaft: a soft, slowly flickering beam on a card, brightest just under the surface and
// fading out on its way down; added to what is behind it.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

uniform vec3 tint = vec3(0.55, 0.85, 1.0);
uniform float strength = 0.10;
uniform float phase = 0.0;

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float down = UV.y;                                  // 0 at the surface, 1 at the bottom end
	float a = smoothstep(0.0, 0.6, across) * pow(clamp(1.0 - down, 0.0, 1.0), 1.6) * smoothstep(0.0, 0.06, down);
	float flick = 0.65 + 0.35 * sin(TIME * 0.6 + phase) * sin(TIME * 0.37 + phase * 1.7 + UV.x * 3.0);
	ALBEDO = tint * strength * a * flick;
}
