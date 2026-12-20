extends RefCounted
## The firefish's long first dorsal fin (user 2026-12-18): up when it hovers alert or squares up to
## a rival, flicked now and then, laid back along the body when it darts or backs into its burrow,
## and always gently waving. The model has no bone for it, so its fins get tank/fin_flag.gdshader,
## which bends the fin in the mesh's own space; this sets how far, eased.

var mat: ShaderMaterial
var fold := 0.0
var _flick := 0.0                    # s left of a flick
var _next_flick := 5.0

## the fins of `model` swapped for the bending shader; false if it has none
func setup(model: Node3D, rng: RandomNumberGenerator) -> bool:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := mi.mesh
		var fin_s := -1
		var body_s := -1
		for s in mesh.get_surface_count():
			var n := String(mesh.surface_get_material(s).resource_name) if mesh.surface_get_material(s) else ""
			if n.begins_with("fish_fins"): fin_s = s
			elif n.begins_with("fish_body"): body_s = s
		if fin_s < 0 or body_s < 0: continue
		# the body's top and belly along its length, from its own vertices
		var bv: PackedVector3Array = mesh.surface_get_arrays(body_s)[Mesh.ARRAY_VERTEX]
		var fv: PackedVector3Array = mesh.surface_get_arrays(fin_s)[Mesh.ARRAY_VERTEX]
		var z0 := INF; var z1 := -INF
		for p in fv: z0 = minf(z0, p.z); z1 = maxf(z1, p.z)
		for p in bv: z0 = minf(z0, p.z); z1 = maxf(z1, p.z)
		var top := PackedFloat32Array(); top.resize(24); top.fill(-1.0)
		var bot := PackedFloat32Array(); bot.resize(24); bot.fill(1.0)
		for p in bv:
			var i := clampi(int(round((p.z - z0) / (z1 - z0) * 23.0)), 0, 23)
			top[i] = maxf(top[i], p.y); bot[i] = minf(bot[i], p.y)
		_fill(top, -1.0); _fill(bot, 1.0)
		# the dorsal's front root: the frontmost fin point clear above the back
		var piv := Vector3(0, 0, -INF)
		for p in fv:
			var i := clampi(int(round((p.z - z0) / (z1 - z0) * 23.0)), 0, 23)
			if p.y > top[i] + 0.003 and p.z > piv.z: piv = Vector3(0, top[i], p.z)
		var src: BaseMaterial3D = mi.get_active_material(fin_s)
		mat = ShaderMaterial.new()
		mat.shader = load("res://tank/fin_flag.gdshader")
		mat.set_shader_parameter("albedo_tex", src.albedo_texture)
		mat.set_shader_parameter("albedo_col", src.albedo_color)
		mat.set_shader_parameter("top", top)
		mat.set_shader_parameter("bot", bot)
		mat.set_shader_parameter("z0", z0)
		mat.set_shader_parameter("z1", z1)
		mat.set_shader_parameter("pivot", piv)
		mat.set_shader_parameter("phase", rng.randf() * TAU)
		mi.set_surface_override_material(fin_s, mat)
		_next_flick = rng.randf_range(3.0, 9.0)
		return true
	return false

## bins with no vertex take their neighbours'
static func _fill(a: PackedFloat32Array, empty: float) -> void:
	for i in a.size():
		if a[i] != empty: continue
		var j := i
		while j < a.size() and a[j] == empty: j += 1
		var k := i
		while k >= 0 and a[k] == empty: k -= 1
		a[i] = a[j] if j < a.size() else (a[k] if k >= 0 else 0.0)

## want: 0 up, 1 laid back, below 0 raised high; flicks: now and then a quick dip and up again
func drive(want: float, flicks: bool, delta: float, rng: RandomNumberGenerator) -> void:
	_next_flick -= delta
	if flicks and _next_flick <= 0.0:
		_flick = 0.45
		_next_flick = rng.randf_range(4.0, 11.0)
	if _flick > 0.0:
		_flick -= delta
		want = maxf(want, 0.75 * sin(PI * clampf(1.0 - _flick / 0.45, 0.0, 1.0)))
	var rate := 7.0 if want > fold else 4.0          # laid back fast, raised a bit slower
	fold = lerpf(fold, want, 1.0 - exp(-rate * delta))
	mat.set_shader_parameter("fold", fold)
