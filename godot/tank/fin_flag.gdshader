// The firefish's fins (fish/dorsal.gd): as its imported fin material (the fin texture, cut out at
// half alpha, lit through from behind), plus the long first dorsal raised, laid back and gently
// waving, and the anal fin waving with it (user 2026-12-18: it raises the dorsal when alert or
// showing off, lays it back to dart, and waves it as it hovers). The model has no dorsal bone: the
// fin is moved here, in the mesh's own space (the fish faces +Z, its back is +Y).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 albedo_col : source_color = vec4(1.0);
uniform float top[24];                // the body's top along the fish, z from z0 to z1
uniform float bot[24];                // and its belly
uniform float z0 = -0.04;
uniform float z1 = 0.04;
uniform vec3 pivot = vec3(0.0, 0.01, 0.004);   // the dorsal's front root
uniform float fold = 0.0;             // 0 raised as built, 1 laid back, below 0 raised higher
uniform float fold_max = 0.5;         // rad, laid back
uniform float wave = 1.0;
uniform float phase = 0.0;

float top_at(float z) {
	float t = clamp((z - z0) / (z1 - z0), 0.0, 1.0) * 23.0;
	int i = int(floor(t)); int j = min(i + 1, 23);
	return mix(top[i], top[j], t - float(i));
}
float bot_at(float z) {
	float t = clamp((z - z0) / (z1 - z0), 0.0, 1.0) * 23.0;
	int i = int(floor(t)); int j = min(i + 1, 23);
	return mix(bot[i], bot[j], t - float(i));
}

void vertex() {
	vec3 v = VERTEX;
	float hu = v.y - top_at(v.z);           // above the back
	float hd = bot_at(v.z) - v.y;           // below the belly
	float tail = smoothstep(z0 + 0.10 * (z1 - z0), z0 + 0.22 * (z1 - z0), v.z);   // not the tail fin
	if (hu > 0.0) {
		float w = smoothstep(0.0, 0.006, hu) * tail;
		float a = fold * fold_max * w;
		vec2 r = v.zy - pivot.zy;
		float c = cos(a), s = sin(a);
		// (positive turns it back toward the tail and down onto the body)
		vec2 rr = vec2(r.x * c - r.y * s, r.x * s + r.y * c);
		v.zy = pivot.zy + rr;
		v.x += hu * 0.22 * wave * sin(TIME * 2.3 + phase + v.z * 140.0) * tail;
	} else if (hd > 0.0) {
		v.x += hd * 0.18 * wave * sin(TIME * 2.3 + phase + 1.3 + v.z * 140.0) * tail;
	}
	VERTEX = v;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo_col;
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.45;
	BACKLIGHT = vec3(0.55);
}
