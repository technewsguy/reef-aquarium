extends SceneTree
## Who's who: one of each animal, side on, with its name, saved as one PNG (for the user to name the
## fish when describing what they see). Run:
##   godot --path godot -s res://app/lineup.gd -- OUT.png [--print]
## --print: a greyscale sheet for US Letter at 300 dpi (2550 x 3300, half-inch margins), white paper,
## each animal outlined so the pale ones (yellow tang, shark, white eel) still show.
## Each animal is framed to fill its cell, so the cells are NOT to scale; the label gives the length.

const ReefLooks := preload("res://tank/looks.gd")
const COLS := 4
const CELL := Vector2i(640, 470)
const PIC := Vector2i(640, 360)
const HEAD := 110

# [model, name, key, where you see it]
const ANIMALS := [
	["ocellaris_clownfish", "Ocellaris clownfish", "ocellaris_clownfish", "lives in the bubble-tip anemone, in pairs"],
	["ocellaris_clownfish_alt", "Black-and-white clownfish", "every 3rd clownfish (2nd, 5th...)", "pairs with an orange one in the anemone"],
	["yellow_tang", "Yellow tang", "yellow_tang", "open water, swims the whole tank"],
	["blue_tang", "Blue tang", "blue_tang", "open water, swims the whole tank"],
	["royal_gramma", "Royal gramma", "royal_gramma", "under the big arch, left of centre"],
	["mandarin_dragonet", "Mandarin dragonet", "mandarin_dragonet", "on the sand, picking, each its own patch"],
	["firefish_goby", "Firefish goby", "firefish_goby", "hovers over its burrow, front left"],
	["green_chromis", "Green chromis", "green_chromis", "the school in mid-water"],
	["cleaner_shrimp", "Cleaner shrimp", "cleaner_shrimp", "climbs the arch legs; cleaning stations"],
	["zebra_moray", "Zebra moray", "zebra_moray", "cave lower left; trips round the tank"],
	["garden_eel", "Garden eels (3 patterns)", "garden_eel", "colony in the sand, right of centre"],
	["blacktip_reef_shark", "Blacktip reef shark", "shark mode", "only in shark mode (controller)"],
]

var board: SubViewport
var frames := 0
var out := "lineup.png"
var printing := false
var pics: Array = []          # print: [SubViewport, its container]

const P_COLS := 3
const P_PAGE := Vector2i(2550, 3300)
const P_MARGIN := 150
const P_HEAD := 230
const P_PIC := Vector2i(710, 450)

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0 and not a[0].begins_with("--"): out = a[0]
	if "--print" in a:
		printing = true
		_init_print()
		return
	var rows := int(ceil(ANIMALS.size() / float(COLS)))
	board = SubViewport.new()
	board.size = Vector2i(COLS * CELL.x, HEAD + rows * CELL.y)
	board.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	board.transparent_bg = false
	root.add_child(board)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.10, 0.12)
	bg.size = board.size
	board.add_child(bg)
	var title := _label("Reef Aquarium: who's who", 48, Color(1, 1, 1))
	title.position = Vector2(30, 22)
	board.add_child(title)
	var sub := _label("Each animal is scaled to fill its box (not to scale). Grey text = the name in settings and debug flags.", 22, Color(0.65, 0.68, 0.72))
	sub.position = Vector2(COLS * CELL.x - 1080, 40)
	board.add_child(sub)
	for i in ANIMALS.size():
		var e: Array = ANIMALS[i]
		var org := Vector2((i % COLS) * CELL.x, HEAD + (i / COLS) * CELL.y)
		var svc := SubViewportContainer.new()
		svc.position = org + Vector2(10, 0)
		svc.size = Vector2(PIC.x - 20, PIC.y)
		board.add_child(svc)
		var sv := SubViewport.new()
		sv.size = Vector2i(PIC.x - 20, PIC.y)
		sv.own_world_3d = true
		sv.msaa_3d = Viewport.MSAA_4X
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		svc.add_child(sv)
		_stage(sv, e[0])
		var n := _label("%d. %s" % [i + 1, e[1]], 30, Color(1, 1, 1))
		n.position = org + Vector2(20, PIC.y + 6)
		board.add_child(n)
		var k := _label(e[2], 20, Color(0.6, 0.63, 0.68))
		k.position = org + Vector2(22, PIC.y + 46)
		board.add_child(k)
		var w := _label(e[3], 20, Color(0.78, 0.82, 0.86))
		w.position = org + Vector2(22, PIC.y + 72)
		board.add_child(w)

func _init_print() -> void:
	var rows := int(ceil(ANIMALS.size() / float(P_COLS)))
	var cell := Vector2((P_PAGE.x - 2 * P_MARGIN) / P_COLS, (P_PAGE.y - 2 * P_MARGIN - P_HEAD) / rows)
	board = SubViewport.new()
	board.size = P_PAGE
	board.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(board)
	var bg := ColorRect.new()
	bg.color = Color.WHITE
	bg.size = board.size
	board.add_child(bg)
	var title := _label("Reef Aquarium: who's who", 80, Color.BLACK)
	title.position = Vector2(P_MARGIN, P_MARGIN - 10)
	board.add_child(title)
	var sub := _label("Not to scale: each animal fills its box.  Grey text = its name in settings and debug flags.", 34, Color(0.3, 0.3, 0.3))
	sub.position = Vector2(P_MARGIN + 4, P_MARGIN + 110)
	board.add_child(sub)
	var rule := ColorRect.new()
	rule.color = Color.BLACK
	rule.position = Vector2(P_MARGIN, P_MARGIN + P_HEAD - 40)
	rule.size = Vector2(P_PAGE.x - 2 * P_MARGIN, 4)
	board.add_child(rule)
	for i in ANIMALS.size():
		var e: Array = ANIMALS[i]
		var org := Vector2(P_MARGIN + (i % P_COLS) * cell.x, P_MARGIN + P_HEAD + (i / P_COLS) * cell.y)
		var box := ColorRect.new()                      # a thin grey frame round the picture
		box.color = Color(0.7, 0.7, 0.7)
		box.position = org + Vector2(10, 0)
		box.size = Vector2(cell.x - 20, P_PIC.y + 4)
		board.add_child(box)
		var inner := ColorRect.new()
		inner.color = Color.WHITE
		inner.position = box.position + Vector2(2, 2)
		inner.size = box.size - Vector2(4, 4)
		board.add_child(inner)
		var svc := SubViewportContainer.new()
		svc.position = org + Vector2((cell.x - P_PIC.x) * 0.5, 2)
		svc.size = Vector2(P_PIC)
		board.add_child(svc)
		var sv := SubViewport.new()
		sv.size = P_PIC
		sv.own_world_3d = true
		sv.transparent_bg = true
		sv.msaa_3d = Viewport.MSAA_4X
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		svc.add_child(sv)
		_stage(sv, e[0])
		pics.append([sv, svc])
		var n := _label("%d. %s" % [i + 1, e[1]], 48, Color.BLACK)
		n.position = org + Vector2(14, P_PIC.y + 14)
		board.add_child(n)
		var k := _label(e[2], 32, Color(0.42, 0.42, 0.42))
		k.position = org + Vector2(16, P_PIC.y + 80)
		board.add_child(k)
		var w := _label(e[3], 32, Color(0.12, 0.12, 0.12))
		w.position = org + Vector2(16, P_PIC.y + 122)
		w.size = Vector2(cell.x - 30, 80)
		w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		board.add_child(w)

## the animal in grey on white: grey from luminance, stretched so each one uses the full range,
## with a dark outline round it
func _to_print(src: Image) -> Image:
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var lum := PackedFloat32Array(); lum.resize(w * h)
	var alpha := PackedFloat32Array(); alpha.resize(w * h)
	var lo := 1.0
	var hi := 0.0
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			var l := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
			if c.a > 0.01: l /= c.a          # un-premultiply what the blend left
			l = clampf(l, 0.0, 1.0)
			lum[y * w + x] = l
			alpha[y * w + x] = c.a
			if c.a > 0.5:
				lo = minf(lo, l); hi = maxf(hi, l)
	var span := maxf(hi - lo, 0.05)
	# the outline: inside = alpha over a little; dilate it 3 px (separable max)
	var inside := PackedByteArray(); inside.resize(w * h)
	for i in w * h: inside[i] = 1 if alpha[i] > 0.2 else 0
	var R := 3
	var tmp := PackedByteArray(); tmp.resize(w * h)
	for y in h:
		for x in w:
			var v := 0
			for d in range(-R, R + 1):
				var xx := x + d
				if xx >= 0 and xx < w and inside[y * w + xx] == 1: v = 1; break
			tmp[y * w + x] = v
	var grown := PackedByteArray(); grown.resize(w * h)
	for y in h:
		for x in w:
			var v := 0
			for d in range(-R, R + 1):
				var yy := y + d
				if yy >= 0 and yy < h and tmp[yy * w + x] == 1: v = 1; break
			grown[y * w + x] = v
	var dst := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var i := y * w + x
			var g := 1.0
			if grown[i] == 1 and inside[i] == 0:
				g = 0.1
			else:
				var l := 0.06 + 0.86 * (lum[i] - lo) / span
				g = lerpf(1.0, clampf(l, 0.0, 1.0), clampf(alpha[i] * 1.2, 0.0, 1.0))
			dst.set_pixel(x, y, Color(g, g, g))
	return dst

func _label(t: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	return l

func _stage(sv: SubViewport, model: String) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR if printing else Environment.BG_COLOR
	env.background_color = Color(0.05, 0.16, 0.26)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.85)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.3
	sv.add_child(key)
	key.look_at_from_position(Vector3(-1, 1.5, 0.6), Vector3.ZERO)
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.4
	fill.light_color = Color(0.7, 0.85, 1.0)
	sv.add_child(fill)
	fill.look_at_from_position(Vector3(-0.5, -0.3, -1.0), Vector3.ZERO)
	var holder := Node3D.new()
	sv.add_child(holder)
	if model == "garden_eel":
		_eels(holder)
	else:
		var src := model.trim_suffix("_alt")
		var m: Node3D = load("res://models/fish/%s.glb" % src).instantiate()
		holder.add_child(m)
		ReefLooks.dress_fish(m, src)
		if model.ends_with("_alt"):
			_alt(m, "body_basecolor", "res://models/fish/ocellaris_clownfish_alt_body_basecolor.png")
			_alt(m, "fins_basecolor", "res://models/fish/ocellaris_clownfish_alt_fins_basecolor.png")
		for ap in m.find_children("*", "AnimationPlayer", true, false):
			ap.stop()
	var cam := Camera3D.new()
	cam.set_meta("holder", holder)
	sv.add_child(cam)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL

func _eels(holder: Node3D) -> void:
	holder.set_meta("eels", true)
	var ge := Node3D.new()
	ge.set_script(load("res://fish/garden_eels.gd"))
	var mesh: ArrayMesh = ge._tube()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://tank/garden_eel.gdshader")
	mat.set_shader_parameter("L", ge.L)
	mat.set_shader_parameter("R", ge.R)
	ge.free()
	for v in 3:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.extra_cull_margin = 0.4
		holder.add_child(mi)
		mi.position = Vector3(0, 0, (v - 1) * 0.045)
		# side on to the camera (which looks along +x), head toward the camera a little
		mi.basis = Basis.looking_at(Vector3(1, 0, 0.35), Vector3.UP)
		mi.set_instance_shader_parameter("emerge", 0.85)
		mi.set_instance_shader_parameter("bend", 1.0)
		mi.set_instance_shader_parameter("seed", 1.7 + v * 2.3)
		mi.set_instance_shader_parameter("variant", v)

func _alt(f: Node3D, which: String, tex_path: String) -> void:
	var tex: Texture2D = load(tex_path)
	for m in f.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var mat = m.get_surface_override_material(s)
			if mat == null: mat = m.get_active_material(s)
			if mat is StandardMaterial3D and mat.albedo_texture and which in mat.albedo_texture.resource_path:
				var nm: StandardMaterial3D = mat.duplicate()
				nm.albedo_texture = tex
				m.set_surface_override_material(s, nm)

func _frame(sv: SubViewport) -> void:
	var cam: Camera3D = sv.get_camera_3d()
	var holder: Node3D = cam.get_meta("holder")
	var box := AABB()
	var first := true
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if holder.has_meta("eels"):
		# garden eels: the shader raises them out of the burrow; the mesh box is the whole tube
		box = AABB(Vector3(-0.03, -0.005, -0.075), Vector3(0.06, 0.15, 0.15))
	var c := box.get_center()
	var aspect := float(sv.size.x) / sv.size.y
	cam.size = maxf(box.size.y, box.size.z / aspect) * 1.12
	cam.look_at_from_position(c - Vector3(2.0, 0, 0), c, Vector3.UP)
	cam.near = 0.01
	cam.far = 10.0

func _process(_d: float) -> bool:
	frames += 1
	if frames == 2:
		for sv in board.find_children("*", "SubViewport", true, false):
			if sv.get_camera_3d(): _frame(sv)
	if printing and frames == 12:
		for pr in pics:
			var tr := TextureRect.new()
			tr.texture = ImageTexture.create_from_image(_to_print(pr[0].get_texture().get_image()))
			tr.position = pr[1].position
			tr.size = pr[1].size
			board.add_child(tr)
			pr[1].queue_free()
		return false
	if printing and frames < 18:
		return false
	if frames >= 12:
		var img := board.get_texture().get_image()
		img.save_png(out)
		print("saved ", out, " ", img.get_size())
		return true
	return false
