// The tank's back panel: a lit blue-green backdrop, like the open water in godrays.mp4 seen through
// the back of an aquarium (user 2026-12-18: vivid teal like the video, but a tank, not endless sea).
// Darker to the sides, a bright column under the light that keeps a little ahead of the pan, and
// brightest up near the surface, where the light comes in. It is glass in front of that, so it
// mirrors the tank a little (user 2026-12-18, reflection.png): the mirror image from tank/mirrors.gd
// (drawn left-right flipped: read back), desktop only.
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

uniform vec3 edge = vec3(0.002, 0.06, 0.115);  // to the sides (linear)
uniform vec3 glow = vec3(0.007, 0.27, 0.42);   // the column under the light
uniform vec3 top = vec3(0.25, 0.62, 0.78);     // near the surface, under the light
uniform float width = 0.55;                    // the column's half width (m)
uniform float follow = 0.85;                   // (as tank/sunrays.gdshader)
uniform float height = 0.8;                    // the tank's water height
uniform sampler2D mirror_tex : source_color, hint_default_black, filter_linear;
uniform float mirror_on = 0.0;
uniform float mirror = 0.2;                    // how strongly it mirrors

varying vec3 w;
void vertex() {
	w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float cx = (INV_VIEW_MATRIX[3].x) * follow;
	float dx = (w.x - cx) / width;
	float col = exp(-dx * dx);
	float v = clamp(w.y / height, 0.0, 1.0);
	vec3 c = mix(edge, glow, col) * (0.7 + 0.5 * v);
	c = mix(c, top, col * smoothstep(0.55, 1.0, v) * 0.6);
	vec3 m = texture(mirror_tex, vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y)).rgb;
	ALBEDO = mix(c, m, mirror * mirror_on);
}
