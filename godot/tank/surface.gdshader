// The water's surface seen from below, open water all round (user 2026-12-18, godrays.mp4 as the
// guide). Looking up through water, the sky shows only within about 49 degrees of straight up
// (Snell's window); further over, the surface mirrors the water below, dark blue-green. We look at
// it from far over, so it is mostly that dark mirror, and the bright patches are where the waves
// tilt enough to open a window to the sky; round the point under the sun they glow white.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform vec3 sky = vec3(0.80, 0.95, 1.0);
uniform vec3 deep = vec3(0.004, 0.15, 0.23);   // the mirrored water
uniform vec3 sun = vec3(0.0, 1.15, -0.8);
uniform float follow = 0.85;                   // (as tank/sunrays.gdshader: the sun keeps up with the pan)
uniform float hot = 1.4;                       // the brightness round the point under the sun
uniform float hot_r = 0.9;                     // and how far it spreads (m)
uniform float tilt = 0.5;                      // how steep the waves are
uniform float speed = 0.35;
uniform vec3 light = vec3(1.0);                // the light cycle's tint (tank/lighting.gd)

// the waves' height: a few long swells and shorter chop crossing them, drifting
float hgt(vec2 p, float t) {
	return sin(dot(p, vec2(9.1, 4.3)) + t * 1.1) * 0.5
		+ sin(dot(p, vec2(-6.7, 11.2)) - t * 0.9) * 0.4
		+ sin(dot(p, vec2(23.3, -17.9)) + t * 1.9) * 0.22
		+ sin(dot(p, vec2(-31.1, -27.7)) - t * 2.3) * 0.16
		+ sin(dot(p, vec2(53.0, 41.0)) + t * 3.1) * 0.08
		+ sin(dot(p, vec2(-71.0, 63.0)) - t * 3.7) * 0.05;
}

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * speed * 3.0;
	float e = 0.01;
	float h0 = hgt(w.xz, t);
	vec2 g = vec2(hgt(w.xz + vec2(e, 0.0), t) - h0, hgt(w.xz + vec2(0.0, e), t) - h0) / e;
	vec3 n = normalize(vec3(-g.x * tilt * 0.1, -1.0, -g.y * tilt * 0.1));   // facing down, into the water
	vec3 v = normalize(w - CAMERA_POSITION_WORLD);                       // looking up at it
	// how far from straight up we look, against this bit of the surface: inside the window, sky
	float c = dot(v, -n);
	float aa = fwidth(c) * 1.5 + 0.01;
	float win = smoothstep(0.656 - aa, 0.656 + aa, c);                    // cos 49 deg
	vec3 s = sun + vec3(CAMERA_POSITION_WORLD.x * follow, 0.0, 0.0);
	vec2 d = w.xz - s.xz;
	float near_sun = exp(-dot(d, d) / (hot_r * hot_r));
	// (the mirror is not quite dark: it shows the lit water below, brighter near the sun)
	vec3 col = deep * (1.0 + 0.6 * h0 * 0.3 + 1.5 * near_sun);
	col = mix(col, sky * (0.55 + hot * near_sun), win);
	// near the sun the glare shows even through the steep part
	col += sky * hot * 0.35 * near_sun * near_sun * smoothstep(0.2, 0.6, c);
	ALBEDO = col * light;
}
