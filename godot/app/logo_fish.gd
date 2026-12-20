extends SceneTree
## The clownfish alone on a clear background, for icon/logo variations (user 2026-12-19: icon_2 from
## app/icons.gd, but without the side light that faded its rear end, and turned a little more toward
## the camera). Lit evenly from the camera's side, so the tail is as bright as the head.
##   godot --path godot -s res://app/logo_fish.gd -- OUT_DIR
## Writes OUT_DIR/fish_<n>.png (1024 x 1024, transparent), one per view in VIEWS.

const ReefLooks := preload("res://tank/looks.gd")
const S := 1024

# view direction (camera -> fish; the head is at +z in the model), how much of the frame it fills
const VIEWS := [
	[Vector3(1, -0.12, -0.9), 0.80],       # 1: icon_2's angle
	[Vector3(0.75, -0.12, -1.0), 0.78],    # 2: a little more head-on
	[Vector3(0.55, -0.10, -1.0), 0.76],    # 3: more head-on still
]

var out := "."
var frames := 0
var views: Array = []

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0: out = a[0]
	DirAccess.make_dir_recursive_absolute(out)
	for v in VIEWS:
		var sv := SubViewport.new()
		sv.size = Vector2i(S, S)
		sv.own_world_3d = true
		sv.transparent_bg = true
		sv.msaa_3d = Viewport.MSAA_8X
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(sv)
		_stage(sv, v)
		views.append(sv)

func _stage(sv: SubViewport, v: Array) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.85          # (a strong, even base: nothing falls into shade)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var fish: Node3D = load("res://models/fish/ocellaris_clownfish.glb").instantiate()
	var holder := Node3D.new()
	sv.add_child(holder)
	holder.add_child(fish)
	ReefLooks.dress_fish(fish, "ocellaris_clownfish")
	for ap in fish.find_children("*", "AnimationPlayer", true, false):
		ap.stop()
	var cam := Camera3D.new()
	cam.fov = 28.0
	cam.set_meta("holder", holder)
	cam.set_meta("view", v)
	sv.add_child(cam)
	# the key light rides on the camera (set in _frame), a soft one from above for shape
	var key := DirectionalLight3D.new()
	key.light_energy = 0.9
	key.name = "Key"
	sv.add_child(key)
	var top := DirectionalLight3D.new()
	top.light_energy = 0.25
	sv.add_child(top)
	top.look_at_from_position(Vector3(0, 1, 0.2), Vector3.ZERO)

func _frame(sv: SubViewport) -> void:
	var cam: Camera3D = sv.get_camera_3d()
	var holder: Node3D = cam.get_meta("holder")
	var v: Array = cam.get_meta("view")
	var dir: Vector3 = (v[0] as Vector3).normalized()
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
	var size := maxf(hi.x - lo.x, hi.y - lo.y) / float(v[1])
	cam.global_position += r * mid.x + u * mid.y
	var dist := size * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	cam.global_position = cam.global_position + dir * 2.0 - dir * dist
	cam.near = 0.01
	cam.far = 10.0
	var key: DirectionalLight3D = sv.get_node("Key")
	key.global_transform = cam.global_transform     # light along the view: even, no fading side

func _process(_d: float) -> bool:
	frames += 1
	if frames == 2:
		for sv in views: _frame(sv)
	if frames < 14:
		return false
	for i in views.size():
		var img: Image = views[i].get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		img.save_png("%s/fish_%d.png" % [out, i + 1])
	print("saved ", out)
	return true
