// A spotted garden eel (Heteroconger hassi, from the user's photo assets/photos/garden_eel/):
// a thin tube along +Y (tail at 0, snout at L), bent here along its spine: down its burrow below
// the sand (cut away there), up out of it and curving forward (+Z) into the current like a
// question mark, swaying, now and then jabbing at plankton. Painted here too: pale, densely
// spotted in black, a black blotch behind the head and another lower down, yellow eyes.
shader_type spatial;
render_mode cull_back;

uniform float L = 0.36;          // m, snout to tail
uniform float R = 0.0062;        // m, body radius
instance uniform float emerge = 0.0;    // 0 down the burrow .. 1 as far out as it goes (OUT of L)
instance uniform float bend = 1.0;      // how far its head leans forward
instance uniform float sway_t = 0.0;    // the sway's phase (rad)
instance uniform float sway_amp = 0.12;
instance uniform float jab = 0.0;       // 0..1: a jab forward at a speck of food
instance uniform float seed = 0.0;      // its own spots
instance uniform int variant = 0;       // 0 white, densely spotted; 1 tan with a dark leopard network;
                                        // 2 plain beige, faintly speckled (all three in the user's photo)
const float OUT = 0.55;

varying float local_y;
varying vec2 pat;

float lean(float q, float o) {
	float k = smoothstep(0.25 * o, o, q);
	return bend * 1.25 * k * k + jab * 0.7 * k * k * k;
}
float side(float q, float o) {
	return sway_amp * sin(sway_t - q * 16.0) * (q / max(o, 1e-3));
}
vec3 dir_at(float q, float o) {
	float th = lean(q, o), ph = side(q, o);
	return normalize(vec3(sin(ph), cos(th) * cos(ph), sin(th) * cos(ph)));
}
// the rotation taking +Y to t, applied to v (Rodrigues)
vec3 turn(vec3 v, vec3 t) {
	vec3 ax = cross(vec3(0.0, 1.0, 0.0), t);
	float sn = length(ax), cs = t.y;
	if (sn < 1e-5) return v;
	ax /= sn;
	return v * cs + cross(ax, v) * sn + ax * dot(ax, v) * (1.0 - cs);
}

void vertex() {
	float s = VERTEX.y;
	float o = emerge * OUT * L;
	float q = s - (L - o);
	vec3 P = vec3(0.0, q, 0.0);
	vec3 T = vec3(0.0, 1.0, 0.0);
	if (q > 0.0) {
		P = vec3(0.0);
		for (int i = 0; i < 12; i++) {
			float qm = (float(i) + 0.5) * q / 12.0;
			P += dir_at(qm, o) * (q / 12.0);
		}
		T = dir_at(q, o);
	}
	vec3 ring = turn(vec3(VERTEX.x, 0.0, VERTEX.z), T);
	VERTEX = P + ring;
	NORMAL = turn(NORMAL, T);
	local_y = VERTEX.y;
	pat = vec2(UV.x, s);
}

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p + seed * 17.0) * 43758.5453);
}

void fragment() {
	if (local_y < -0.0015) discard;              // down the burrow: out of sight under the sand
	float u = pat.x, s = pat.y;
	float circ = 6.2832 * R;
	vec3 col = variant == 1 ? vec3(0.62, 0.52, 0.36) : (variant == 2 ? vec3(0.90, 0.85, 0.72) : vec3(0.97, 0.94, 0.84));
	// spots, densely set: their nearest centre (and the second nearest, for the network)
	vec2 c = vec2(u * 11.0, s / 0.0034);
	vec2 cell = floor(c);
	float d1 = 9.0, d2 = 9.0, rr = 0.3;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = cell + vec2(float(i), float(j));
		vec2 h = hash2(vec2(mod(g.x, 11.0), g.y));
		vec2 ctr = g + 0.2 + 0.6 * h;
		vec2 d = c - ctr; d.x *= circ / 11.0 / 0.0034;
		float l = length(d);
		if (l < d1) { d2 = d1; d1 = l; rr = 0.24 + 0.12 * h.x; } else if (l < d2) { d2 = l; }
	}
	float head = smoothstep(L - 0.004, L - 0.012, s);
	vec3 ink = vec3(0.05, 0.045, 0.04);
	if (variant == 0) {
		col = mix(col, ink, (1.0 - smoothstep(rr * 0.8, rr, d1)) * head);
	} else if (variant == 1) {
		// a dark network between pale-centred cells, like a leopard's
		float net = 1.0 - smoothstep(0.06, 0.16, d2 - d1);
		float ring = smoothstep(rr * 0.55, rr * 0.75, d1) * (1.0 - smoothstep(rr * 0.95, rr * 1.15, d1));
		col = mix(col, vec3(0.08, 0.06, 0.04), max(net, ring * 0.8) * head);
	} else {
		col = mix(col, vec3(0.45, 0.40, 0.32), (1.0 - smoothstep(rr * 0.35, rr * 0.5, d1)) * 0.6 * head);
	}
	// the two black blotches on each side
	float lat = min(abs(u - 0.25), abs(u - 0.75)) * circ;
	float b1 = length(vec2(lat / 0.0055, (s - (L - 0.055)) / 0.010));
	float b2 = length(vec2(lat / 0.0050, (s - (L - 0.19)) / 0.012));
	col = mix(col, vec3(0.03), 1.0 - smoothstep(0.8, 1.0, min(b1, b2)));
	// the eyes: yellow round a black pupil, on the sides, a little forward
	float eu = min(abs(u - 0.22), abs(u - 0.78)) * circ * 0.8;
	float er = length(vec2(eu, s - (L - 0.016)));
	if (er < 0.0021) col = mix(vec3(0.02), vec3(0.95, 0.82, 0.12), smoothstep(0.0008, 0.0011, er));
	ALBEDO = col;
	ROUGHNESS = er < 0.0021 ? 0.1 : 0.45;
	SPECULAR = 0.5;
}
