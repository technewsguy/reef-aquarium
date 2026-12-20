extends RefCounted
## Materials for the imported models (Phase 4 step 4), made from the glTF's own materials:
## - fish bodies: a wet clear-coat and a soft rim of light (light through the thin edges);
##   the blue and green species a little more specular, for their sheen;
## - fins: two-sided, glowing where light comes through from behind (backlight);
## - eyes: glossy;
## - corals: fluorescence, their colour emitted under blue light (the light cycle sets how much).

const SHEEN := ["blue_tang", "green_chromis", "royal_gramma", "mandarin_dragonet"]

static func dress_fish(root: Node, species: String) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for s in m.mesh.get_surface_count():
			var src = m.get_active_material(s)
			if not (src is StandardMaterial3D):
				continue
			var mat: StandardMaterial3D = src.duplicate()
			var n := String(src.resource_name)
			if n.begins_with("fish_fins"):
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				mat.backlight_enabled = true
				mat.backlight = mat.albedo_color.darkened(0.2) * Color(0.8, 0.8, 0.8)
				if mat.albedo_texture:
					mat.backlight = Color(0.55, 0.55, 0.55)
				mat.roughness = 0.45
			elif n.begins_with("fish_eye"):
				mat.roughness = 0.05
				mat.clearcoat_enabled = true
				mat.clearcoat = 1.0
				mat.clearcoat_roughness = 0.02
			elif n.ends_with("mouth") or n.ends_with("teeth"):
				continue
			else:
				mat.clearcoat_enabled = true
				mat.clearcoat = 0.5 if species != "zebra_moray" else 0.8
				mat.clearcoat_roughness = 0.25
				mat.rim_enabled = true
				mat.rim = 0.25
				mat.rim_tint = 0.6
				if species in SHEEN:
					mat.metallic_specular = 0.75
					mat.roughness = minf(mat.roughness, 0.35)
			m.set_surface_override_material(s, mat)

## the materials of one coral model, set to fluoresce; returns them so the light cycle can drive
## them (they are shared by every copy of that model)
static func coral_glow(root: Node, seen: Dictionary) -> Array[BaseMaterial3D]:
	var out: Array[BaseMaterial3D] = []
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for s in m.mesh.get_surface_count():
			var mat = m.get_active_material(s)
			if not (mat is StandardMaterial3D) or seen.has(mat):
				continue
			seen[mat] = true
			var sm: StandardMaterial3D = mat
			if sm.vertex_color_use_as_albedo and sm.albedo_texture == null:
				# (emission can't take the vertex colours: it glowed a flat grey, so at dawn and dusk
				# these corals turned white, user 2026-12-19; an unshaded added pass in their colours)
				var g := StandardMaterial3D.new()
				g.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				g.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				g.vertex_color_use_as_albedo = true
				g.vertex_color_is_srgb = sm.vertex_color_is_srgb
				g.cull_mode = sm.cull_mode
				g.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
				g.albedo_color = Color(0.1, 0.1, 0.1)
				g.set_meta("glow_pass", true)
				sm.next_pass = g
				out.append(g)
				continue
			sm.emission_enabled = true
			sm.emission = Color(0.55, 0.55, 0.55)
			if sm.albedo_texture:
				sm.emission_texture = sm.albedo_texture
				sm.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
				sm.emission = Color(1, 1, 1)
			sm.emission_energy_multiplier = 0.2
			out.append(sm)
	return out
