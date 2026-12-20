// A sea star (fish/starfish.gd), after the user's starfish.png and reflection.png (guides only).
// Underside, pressed to the glass and what we see through the front pane: cream plates in a fine red
// net, a dark red groove down each arm lined with white tube feet, white spines fringing the arms.
// Top side: red, with rows of white beads. The arm tips lift and feel about (curl, per arm).
shader_type spatial;
render_mode cull_disabled;

uniform float R = 0.065;                       // arm length (m)
uniform float seed = 0.0;
uniform float curl[5];                         // how far each arm's tip lifts (fish/starfish.gd)
uniform vec3 cream : source_color = vec3(0.93, 0.86, 0.82);
uniform vec3 red : source_color = vec3(0.70, 0.10, 0.18);
uniform vec3 groove : source_color = vec3(0.45, 0.04, 0.10);
uniform vec3 bead : source_color = vec3(0.96, 0.90, 0.94);

varying vec3 lp;
varying vec2 arm;                              // along 0-1, which arm (-1: the disc)
varying vec2 xs;                               // across -1..1, top +1 / underside -1

void vertex() {
	lp = VERTEX;
	arm = UV;
	xs = UV2;
	if (UV.y >= 0.0) {
		int k = int(UV.y + 0.5);
		float u = UV.x;
		float c = curl[k];
		// the arm bends up from about a third of the way out, the tip most
		float b = smoothstep(0.3, 1.0, u);
		VERTEX.y += R * c * b * b * 0.9;
		VERTEX.xz *= 1.0 - 0.12 * c * b * b;
	}
}

vec2 h2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p + seed) * 43758.5453);
}

// distances to the nearest and the next cell centre
vec2 cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0, d2 = 8.0;
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec2 g = vec2(float(x), float(y));
		vec2 o = 0.15 + 0.7 * h2(i + g);
		float d = length(g + o - f);
		if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
	}
	return vec2(d1, d2);
}

void fragment() {
	vec2 q = lp.xz / R * 16.0;
	vec2 c = cells(q);
	float net = 1.0 - smoothstep(0.06, 0.17, c.y - c.x);       // the red net between the plates
	float across = abs(xs.x);
	float on_arm = arm.y >= 0.0 ? 1.0 : 0.0;
	float along = arm.x * R;                                   // m out along the arm
	float mottle = h2(floor(q * 0.5)).x;                       // the groove's red in patches
	float bump = 1.0 - smoothstep(0.0, 0.55, c.x);            // each plate a low bead
	vec3 col;
	if (xs.y < 0.0) {
		// the underside
		col = mix(cream, red, net);
		float g = on_arm * (1.0 - smoothstep(0.24, 0.40, across)) * (1.0 - smoothstep(0.92, 0.99, arm.x));
		col = mix(col, mix(groove, red, mottle * 0.6), g);
		// tube feet: two rows of white dots down the groove
		float fd = length(vec2((fract(along / 0.0032) - 0.5) * 0.9, (across - 0.17) / 0.07));
		float feet = on_arm * (1.0 - smoothstep(0.25, 0.45, fd)) * step(0.05, arm.x);
		col = mix(col, bead, feet);
		bump = mix(bump * (1.0 - g), 1.0 - smoothstep(0.25, 0.45, fd), feet);
		// spines along the edges
		float sd = length(vec2((fract(along / 0.003 + 0.5) - 0.5), (across - 0.93) / 0.08));
		col = mix(col, bead, on_arm * (1.0 - smoothstep(0.3, 0.5, sd)));
	} else {
		// the top: red, white beads in rows, a pale net
		col = mix(red, cream * 0.85, net * 0.5);
		float b = 1.0 - smoothstep(0.22, 0.36, c.x);
		float rows = on_arm * smoothstep(0.35, 0.6, across);       // most beads along the sides
		col = mix(col, bead, b * mix(0.45, 0.95, rows));
	}
	// the beads' relief (a bump from the pattern: no tangents needed)
	float hgt = bump * 0.0012;
	vec3 dpx = dFdx(VERTEX), dpy = dFdy(VERTEX);
	vec3 r1 = cross(dpy, NORMAL), r2 = cross(NORMAL, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dFdx(hgt) * r1 + dFdy(hgt) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad);
	ALBEDO = col;
	ROUGHNESS = 0.5;
	SPECULAR = 0.4;
	// (a little light through its edges)
	BACKLIGHT = vec3(0.25, 0.05, 0.06);
}
