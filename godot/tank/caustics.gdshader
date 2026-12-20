// Caustics: the rippling light that the water's surface focuses onto everything below it.
// A full-screen pass (drawn first among the transparent objects): each pixel's world position
// and normal are rebuilt from the depth and normal buffers, and two moving layers of bright
// cell-edge lines are added, scaled by how much the surface faces up, stronger nearer the top.
// Our own pattern (animated Voronoi edges), no outside code.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;   // (no mipmaps: only the full-size level is read)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
uniform sampler2D nr_tex : hint_normal_roughness_texture, filter_nearest;
#endif
uniform float strength = 1.6;
uniform float scale = 7.0;                    // cells per metre
uniform float speed = 0.22;
uniform vec3 tank_min = vec3(-1.3, -0.05, -0.299);
uniform vec3 tank_max = vec3(1.3, 0.8, 0.3);
uniform vec2 slant = vec2(0.10, 0.30);        // the light comes from above and a little in front

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// distance to the nearest cell edge (F2 - F1) of a Voronoi field whose points circle slowly
float edge(vec2 p, float t) {
	vec2 i = floor(p), f = fract(p);
	float d1 = 8.0, d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 h = hash2(i + g);
			vec2 o = 0.5 + 0.42 * sin(t + 6.2831 * h);
			float d = length(g + o - f);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return d2 - d1;
}

void fragment() {
	vec3 col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	v.xyz /= v.w;
	vec3 w = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(texture(nr_tex, SCREEN_UV).xyz * 2.0 - 1.0, 0.0)).xyz);
#else
	// (the Mobile renderer, Android: no normal buffer; the surface's slope from the depth)
	vec3 n = normalize(cross(dFdy(w), dFdx(w)));
	n *= sign(dot(n, CAMERA_POSITION_WORLD - w) + 1e-6);
#endif
	float inside = step(tank_min.x, w.x) * step(w.x, tank_max.x) * step(tank_min.y, w.y)
		* step(w.y, tank_max.y) * step(tank_min.z, w.z) * step(w.z, tank_max.z);
	float up = clamp(n.y * 0.8 + 0.2, 0.0, 1.0);
	float near_top = mix(0.55, 1.0, clamp(w.y / tank_max.y, 0.0, 1.0));
	// (fading out over the far floor, where the haze hides it: else it would light up the haze)
	float far = exp(-max(length(w - CAMERA_POSITION_WORLD) - 1.6, 0.0) / 1.5);
	float k = strength * up * near_top * inside * far;
	ALBEDO = col;
	if (k > 0.002) {                              // (the pattern only where it lights something)
		vec2 p = (w.xz + (tank_max.y - w.y) * slant) * scale;
		float t = TIME * speed;
		float l1 = 1.0 - smoothstep(0.0, 0.09, edge(p, t * 2.3));
		float l2 = 1.0 - smoothstep(0.0, 0.10, edge(p * 1.37 + vec2(3.1, 7.7), -t * 1.7));
		float c = 0.55 * (l1 + l2) + 1.2 * l1 * l2;
		ALBEDO = col * (1.0 + k * c);
	}
	ALPHA = 1.0;                                  // keeps it in the transparent pass, after the scene
}
