// The tank's end glass from inside (user 2026-12-18, reflection.png): at the slant we see it, glass
// mirrors nearly everything, so it shows the reef again, a little dimmed and blue, over the dark
// room behind. The mirror image comes from tank/mirrors.gd (drawn left-right flipped: read back).
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D mirror_tex : source_color, hint_default_black, filter_linear;
uniform float mirror_on = 0.0;
uniform vec3 room = vec3(0.004, 0.03, 0.045);  // the glass with nothing mirrored
uniform vec3 tint = vec3(0.70, 0.86, 0.95);
uniform float strength = 0.8;

void fragment() {
	vec3 m = texture(mirror_tex, vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y)).rgb;
	// (more mirror the more slanting the view: Fresnel, and total internal reflection past ~62 deg)
	float c = abs(dot(NORMAL, VIEW));
	float k = strength * mix(1.0, 0.35, smoothstep(0.3, 0.8, c)) * mirror_on;
	ALBEDO = mix(room, m * tint, k);
}
