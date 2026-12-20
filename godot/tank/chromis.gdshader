// The green chromis school drawn as one MultiMesh (Phase 4 step 4): each fish swims in the vertex
// shader, a travelling wave down the body that grows toward the tail (the technique of Godot's
// "animating thousands of fish" docs). INSTANCE_CUSTOM.x is the tail-beat phase (0..1, advanced
// by fish/school.gd at a rate set by the fish's speed), .y the sweep's size (0..1.5), .z the
// body's bend into a turn (rad head to tail, positive = turning left: the tail swings to +X).
// The model faces +Z: z_head is its snout, z_tail its tail tip.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec4 albedo_col : source_color = vec4(1.0);
uniform bool fins = false;                     // alpha-tested, back-lit
uniform bool eye = false;
uniform float z_head = 0.04;
uniform float z_tail = -0.04;
uniform float amp = 0.10;                      // tail sweep, as a share of the length
uniform float waves = 1.1;                     // wavelengths along the body

void vertex() {
	float len = z_head - z_tail;
	float s = clamp((z_head - VERTEX.z) / len, 0.0, 1.0);    // 0 at the snout, 1 at the tail
	float ph = INSTANCE_CUSTOM.x * 6.2831;
	float w = (0.12 + s * s) * INSTANCE_CUSTOM.y;
	float a = sin(ph - s * waves * 6.2831);
	VERTEX.x += amp * len * w * a;
	VERTEX.x += INSTANCE_CUSTOM.z * len * 0.5 * s * s;   // curled into the turn: head on course, tail to the inside
	// turn the normals with the body's local angle
	float slope = amp * w * cos(ph - s * waves * 6.2831) * waves * 6.2831 * 0.3;
	NORMAL = normalize(NORMAL + vec3(slope * NORMAL.z, 0.0, -slope * NORMAL.x));
}

void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo_col;
	ALBEDO = c.rgb;
	if (fins) {
		if (c.a < 0.5) discard;
		BACKLIGHT = c.rgb * 0.6;
		ROUGHNESS = 0.45;
	} else if (eye) {
		ROUGHNESS = 0.05;
		CLEARCOAT = 1.0;
		CLEARCOAT_ROUGHNESS = 0.02;
	} else {
		ROUGHNESS = 0.32;
		SPECULAR = 0.75;
		CLEARCOAT = 0.5;
		CLEARCOAT_ROUGHNESS = 0.25;
		RIM = 0.25;
		RIM_TINT = 0.6;
	}
}
