extends SceneTree
## App icon candidates (user 2026-12-18: the first icon, a crop of a tank close-up, cut off the
## clownfish's head). Renders each design at 512 x 512, square and full bleed, and a sheet showing
## each one large and as the launcher shows it (a circle, the outer third or so cut away).
##   godot --path godot -s res://app/icons.gd -- OUT_DIR
## Writes OUT_DIR/icon_<n>.png and OUT_DIR/sheet.png.

const ReefLooks := preload("res://tank/looks.gd")
const S := 512

# [name, model(s), view direction (camera -> fish), how much of the frame the fish fills, background]
const DESIGNS := [
	["1 clownfish, side", ["ocellaris_clownfish"], Vector3(1, 0, 0), 0.80, "deep", false],
	["2 clownfish, three-quarter", ["ocellaris_clownfish"], Vector3(1, -0.12, -0.9), 0.74, "deep", true],
	["3 clownfish, face close-up", ["ocellaris_clownfish"], Vector3(0.55, -0.05, -1.0), -1.0, "deep", true],
	["4 clownfish pair", ["ocellaris_clownfish", "ocellaris_clownfish_alt"], Vector3(1, 0, 0), 0.84, "deep", false],
	["5 clownfish over its anemone", ["ocellaris_clownfish", "anemone"], Vector3(1, -0.45, 0.15), 0.78, "deep", true],
	["6 blue tang", ["blue_tang"], Vector3(1, 0, 0), 0.82, "light", false],
	["7 zebra moray head", ["zebra_moray"], Vector3(1, -0.1, 0.45), 0.0, "dark", true],
]

var out := "."
var frames := 0
var views: Array = []           # SubViewports, one per design

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0: out = a[0]
	DirAccess.make_dir_recursive_absolute(out)
	for d in DESIGNS:
		var sv := SubViewport.new()
		sv.size = Vector2i(S, S)
		sv.own_world_3d = true
		sv.transparent_bg = true
		sv.msaa_3d = Viewport.MSAA_8X
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(sv)
		_stage(sv, d)
		views.append(sv)

func _stage(sv: SubViewport, d: Array) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.85, 0.95)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.4
	sv.add_child(key)
	key.look_at_from_position(Vector3(-0.6, 1.5, 0.5), Vector3.ZERO)
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.45
	fill.light_color = Color(0.7, 0.85, 1.0)
	sv.add_child(fill)
	fill.look_at_from_position(Vector3(-0.8, -0.2, -1.0), Vector3.ZERO)
	var holder := Node3D.new()
	sv.add_child(holder)
	var models: Array = d[1]
	for i in models.size():
		var name: String = models[i]
		var m: Node3D
		if name == "anemone":
			m = load("res://models/reef/bubble_tip_anemone.glb").instantiate()
			holder.add_child(m)
			m.scale = Vector3.ONE * 0.55
			m.position = Vector3(0, -0.11, 0.0)
			continue
		var src := name.trim_suffix("_alt")
		m = load("res://models/fish/%s.glb" % src).instantiate()
		holder.add_child(m)
		ReefLooks.dress_fish(m, src)
		if name.ends_with("_alt"):
			_alt(m, "body_basecolor", "res://models/fish/ocellaris_clownfish_alt_body_basecolor.png")
			_alt(m, "fins_basecolor", "res://models/fish/ocellaris_clownfish_alt_fins_basecolor.png")
		for ap in m.find_children("*", "AnimationPlayer", true, false):
			ap.stop()
		if models.size() == 2 and models[1] != "anemone":       # the pair: one behind, a little up
			m.position = Vector3(0.03 if i == 1 else 0.0, 0.022 if i == 1 else -0.016, -0.028 if i == 1 else 0.012)
			if i == 1: m.rotate_y(0.18)
	var cam := Camera3D.new()
	cam.set_meta("holder", holder)
	cam.set_meta("design", d)
	sv.add_child(cam)
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE if d[5] else Camera3D.PROJECTION_ORTHOGONAL
	cam.fov = 28.0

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

## the camera along the design's direction, the subject fitted to the wanted share of the frame
func _frame(sv: SubViewport) -> void:
	var cam: Camera3D = sv.get_camera_3d()
	var holder: Node3D = cam.get_meta("holder")
	var d: Array = cam.get_meta("design")
	var dir: Vector3 = (d[2] as Vector3).normalized()
	var pts: Array[Vector3] = []
	for mi: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		for k in 8: pts.append(b.get_endpoint(k))
	var c := Vector3.ZERO
	for p in pts: c += p
	c /= pts.size()
	cam.look_at_from_position(c - dir * 2.0, c, Vector3.UP)
	var r := cam.global_transform.basis.x
	var u := cam.global_transform.basis.y
	var lo := Vector2(INF, INF); var hi := -lo
	for p in pts:
		var q := Vector2((p - c).dot(r), (p - c).dot(u))
		lo = lo.min(q); hi = hi.max(q)
	var mid := (lo + hi) * 0.5
	var fill: float = d[3]
	var size := maxf(hi.x - lo.x, hi.y - lo.y) / maxf(fill, 0.01)
	var model := String((d[1] as Array)[0])
	if fill < 0.0:
		# the face: the front third of the fish fills the frame (the head is at +z in the model)
		var tip := (pts.reduce(func(a, b): return a if a.z > b.z else b) as Vector3)
		var hc := Vector3(c.x, c.y + 0.002, lerpf(c.z, tip.z, 0.55))
		mid = Vector2((hc - c).dot(r), (hc - c).dot(u))
		size = (hi.y - lo.y) * 1.05
	elif fill == 0.0:
		# the moray: only its head (at +z in its rest pose), big
		var tip := (pts.reduce(func(a, b): return a if a.z > b.z else b) as Vector3)
		var hc := Vector3(c.x, c.y, tip.z - 0.06)
		mid = Vector2((hc - c).dot(r), (hc - c).dot(u))
		size = 0.15
	cam.global_position += r * mid.x + u * mid.y
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		cam.size = size
	else:
		# back off along the view until the subject spans `size` at the fov
		var dist := size * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
		var aim := cam.global_position + dir * 2.0
		cam.global_position = aim - dir * dist
	cam.near = 0.01
	cam.far = 10.0

func _bg(kind: String) -> Image:
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var top: Color; var bot: Color; var glow: Color
	match kind:
		"light":
			top = Color(0.20, 0.62, 0.78); bot = Color(0.04, 0.24, 0.45); glow = Color(0.55, 0.85, 0.95)
		"dark":
			top = Color(0.06, 0.22, 0.38); bot = Color(0.01, 0.05, 0.12); glow = Color(0.20, 0.45, 0.60)
		_:
			top = Color(0.10, 0.42, 0.70); bot = Color(0.02, 0.10, 0.30); glow = Color(0.35, 0.70, 0.90)
	for y in S:
		for x in S:
			var fy := float(y) / S
			var col := top.lerp(bot, fy)
			var dx := (x - S * 0.5) / S; var dy := (y - S * 0.25) / S
			var g := exp(-(dx * dx + dy * dy) * 6.0)
			# soft light shafts slanting down from the top
			var sh := 0.5 + 0.5 * sin((x + y * 0.35) / S * 18.0)
			col = col.lerp(glow, 0.45 * g + 0.06 * sh * (1.0 - fy))
			img.set_pixel(x, y, col)
	return img

## Android's themed (monochrome) icon: the side-on clownfish as a silhouette, its white bands
## and black edges cut out, inside the launcher's safe zone; saved as OUT_DIR/mono.png (432 px, for app/android_icon_mono.png)
func _mono(fg: Image) -> void:
	var used := fg.get_used_rect()
	var m := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var c := fg.get_pixel(x, y)
			var orange := clampf((c.r - c.b - 0.25) / 0.2, 0.0, 1.0)     # (the white bands and black edges cut)
			m.set_pixel(x, y, Color(1, 1, 1, c.a * orange))
	var sub := m.get_region(used)
	var w := int(432 * 0.58)
	sub.resize(w, int(float(used.size.y) / used.size.x * w), Image.INTERPOLATE_LANCZOS)
	var o := Image.create(432, 432, false, Image.FORMAT_RGBA8)
	o.blit_rect(sub, Rect2i(Vector2i.ZERO, sub.get_size()), (Vector2i(432, 432) - sub.get_size()) / 2)
	o.save_png("%s/mono.png" % out)

## (the launcher's view) a circle, outside it transparent
func _circle(src: Image, d: int) -> Image:
	var img := src.duplicate() as Image
	img.resize(d, d, Image.INTERPOLATE_LANCZOS)
	img.convert(Image.FORMAT_RGBA8)
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - d * 0.5, y + 0.5 - d * 0.5).length()
			var a := clampf(d * 0.5 - dist, 0.0, 1.0)
			var c := img.get_pixel(x, y)
			c.a *= a
			img.set_pixel(x, y, c)
	return img

func _process(_d: float) -> bool:
	frames += 1
	if frames == 2:
		for sv in views: _frame(sv)
	if frames < 14:
		return false
	var icons: Array[Image] = []
	for i in views.size():
		var d: Array = DESIGNS[i]
		var fg: Image = views[i].get_texture().get_image()
		fg.convert(Image.FORMAT_RGBA8)
		var img := _bg(d[4])
		img.blend_rect(fg, Rect2i(0, 0, S, S), Vector2i.ZERO)
		img.save_png("%s/icon_%d.png" % [out, i + 1])
		if i == 0: _mono(fg)
		icons.append(img)
	# the sheet: per design, the square (as an image) and two launcher circles
	var cw := 300; var ch := 470
	var sheet := Image.create(cw * icons.size(), ch, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.93, 0.93, 0.95))
	for i in icons.size():
		var sq := icons[i].duplicate() as Image
		sq.resize(260, 260, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(sq, Rect2i(0, 0, 260, 260), Vector2i(i * cw + 20, 20))
		var big := _circle(icons[i], 120)
		sheet.blend_rect(big, Rect2i(0, 0, 120, 120), Vector2i(i * cw + 20, 300))
		var small := _circle(icons[i], 64)
		sheet.blend_rect(small, Rect2i(0, 0, 64, 64), Vector2i(i * cw + 170, 328))
	sheet.save_png("%s/sheet.png" % out)
	print("saved ", out)
	return true
