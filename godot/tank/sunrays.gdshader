// Sun rays: sunlight streaming down through the water from a sun above the surface, in shafts that
// fan out from it (user 2026-12-18, godrays.mp4 as the guide; our own method and pattern). A
// full-screen pass after the caustics: along each pixel's view ray through the water (from the
// front glass to whatever the pixel shows, or the back) it adds up the light scattered towards the
// eye. The light at a point is the pattern on the surface where the line from the sun through that
// point crosses it: bright, slowly drifting patches there become shafts that spread as they go
// down, fade with depth and are brightest near the sun.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled, blend_add;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float strength = 2.0;                   // (lighting.gd: by the time of day)
uniform vec3 tint = vec3(0.62, 0.88, 1.0);
uniform vec3 sun = vec3(0.0, 1.15, -0.8);       // just above the surface, behind the tank: the shafts
                                                // fan out wide and come towards us (as tank/surface.gdshader)
uniform float follow = 0.85;                    // how far the sun keeps up with the camera's pan
uniform float surface_y = 0.8;
uniform vec3 tank_min = vec3(-1.3, -0.05, -0.3);
uniform vec3 tank_max = vec3(1.3, 0.8, 0.3);
uniform float spread = 0.9;                     // how far from under the sun the shafts reach (m)
uniform float reach = 0.55;                     // how deep they reach (m, e-folding)
uniform int steps = 28;
uniform float fade = 2.6;                       // m: how far off the shafts still show
uniform float glow = 0.35;                      // the sun's haze: brightest looking straight at it

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// the light coming through the surface at q (x, z): bright patches a few cm across, drifting and
// changing slowly; each makes a beam from the sun down through the water. (A pattern over the whole
// surface, not by the direction round the sun alone: that makes flat sheets, a line seen edge-on.)
float pattern(vec2 q, vec2 s, float t) {
	float a = vnoise(q * 11.0 + vec2(t * 0.09, -t * 0.06));
	float b = vnoise(q * 23.0 + vec2(-t * 0.15, t * 0.11));
	float v = a * 0.6 + b * 0.4;
	v = smoothstep(0.5, 0.85, v);
	v *= v;
	vec2 d = q - s;
	return v * exp(-dot(d, d) / (spread * spread));
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	v.xyz /= v.w;
	vec3 w = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	vec3 ro = CAMERA_POSITION_WORLD;
	vec3 rd = normalize(w - ro);
	float t_hit = length(w - ro);
	// where the view ray is in the water: the tank's box
	vec3 inv = 1.0 / rd;
	vec3 t0 = (tank_min - ro) * inv, t1 = (tank_max - ro) * inv;
	vec3 tn = min(t0, t1), tf = max(t0, t1);
	float a = max(max(tn.x, tn.y), max(tn.z, 0.0));
	float b = min(min(tf.x, tf.y), min(tf.z, t_hit));
	vec3 col = vec3(0.0);
	if (b > a) {
		vec3 s = sun + vec3(ro.x * follow, 0.0, 0.0);
		float t = TIME;
		float ds = (b - a) / float(steps);
		// (a little jitter per pixel, so the steps do not band)
		float j = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		float sum = 0.0;
		for (int k = 0; k < steps; k++) {
			vec3 p = ro + rd * (a + (float(k) + j) * ds);
			float f = (s.y - surface_y) / max(s.y - p.y, 1e-3);
			vec2 q = s.xz + (p.xz - s.xz) * f;          // where the light reaching p came through
			float below = surface_y - p.y;
			// (and fainter the further from us: over metres of open water it would fog everything)
			sum += pattern(q, s.xz, t) * exp(-below / reach) * exp(-(a + float(k) * ds) / fade);
		}
		col = tint * sum * ds * strength;
		// the haze round the sun: forward scattering, strongest looking towards it
		float c = max(dot(rd, normalize(s - ro)), 0.0);
		col += tint * glow * strength * pow(c, 60.0) * min(b - a, 0.6);
	}
	ALBEDO = col;
}
