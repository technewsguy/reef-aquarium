// Bubble-tip anemone tentacles swaying in the tank current.
// Mesh data from blender/anemone.py: t = 0 at a tentacle's base to 1 at its tip (glTF flips V,
// so in Godot UV.y = 1 - t), UV.x = a
// random phase per tentacle, UV2.x = the tentacle's length (m), COLOR = its colour.
// Each tentacle bends as a whole (displacement grows with t squared, so the base stays put),
// following a slowly turning current plus its own wobble; the pink tips glow faintly.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 current_dir = vec3(1.0, 0.0, 0.35);   // in the anemone's own space
uniform float current_strength = 0.22;             // bend at the tip, as a share of the length
uniform float wobble = 0.12;
uniform float speed = 0.7;
uniform float tip_glow = 0.12;
uniform float roughness_val = 0.35;

varying float v_t;

void vertex() {
	float t = 1.0 - UV.y;   // glTF export flips V
	float ph = UV.x * 6.2831;
	float len = UV2.x;
	vec3 c = normalize(vec3(current_dir.x, 0.0, current_dir.z));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), c));
	float tm = TIME * speed;
	// the current surges slowly; each tentacle lags it a little and adds its own wobble
	float surge = 0.6 + 0.4 * sin(tm * 0.8 + UV.x * 1.5);
	float w1 = sin(tm * 1.9 + ph) * wobble;
	float w2 = sin(tm * 1.3 + ph * 1.7) * wobble;
	vec3 d = c * current_strength * surge + side * w1 + vec3(0.0, 1.0, 0.0) * w2 * 0.4;
	float bend = t * t;
	VERTEX += d * len * bend;
	VERTEX.y -= len * bend * 0.08 * length(d) / max(current_strength, 0.001);   // keep length roughly
	v_t = t;
}

void fragment() {
	// Godot passes glTF vertex colours as sRGB: back to linear for ALBEDO
	// (clamped first: on the thin tentacles the blended colour can dip a hair below zero, and pow
	// of a negative number is NaN; the glow spread that one pixel into a white "photo flash" on
	// the orange sun polyps, user's flash.png / 127.png, 2026-12-15)
	vec3 c = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	ALBEDO = c;
	ROUGHNESS = roughness_val;
	SSS_STRENGTH = 0.4;
	EMISSION = c * tip_glow * smoothstep(0.8, 0.95, v_t);
}
