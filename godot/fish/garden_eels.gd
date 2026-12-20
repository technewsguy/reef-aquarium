extends Node3D
## A colony of spotted garden eels (from the user's photo assets/photos/garden_eel/), each in its
## own burrow in open sand: no two alike (size, lean, how far out, and three patterns from the
## photo). By day they rise part-way out, faces toward the glass, swaying, now and then jabbing at food going by. When a fish of any size comes close, or the
## moray, or something startles the reef, the eels near it drop down their burrows, then creep up
## again a while after. At night they sleep down in them. The eel itself: tank/garden_eel.gdshader
## on a tube built here.

const L := 0.36
const R := 0.0062
const CURRENT := Vector3(1.0, 0.0, 0.35)      # (as fish.gd): they face into it
const CLEAR := 0.008                          # m: the gap kept between an eel's skin and the rock or a coral
const SWAY_AMP := 0.12                        # rad: as tank/garden_eel.gdshader's sway_amp
const OUT := 0.55                             # as the shader's OUT: the most of L above the sand
const SHY := 0.13                             # m: a fish this close sends an eel down

var world: Node
var main: Node
var rng := RandomNumberGenerator.new()
var eels: Array = []                          # {mi, e, want, down_t, phase, w, jab, jab_t, bend}

func setup(w: Node, m: Node, centre: Vector3, count: int, seed_: int) -> void:
	world = w; main = m
	rng.seed = seed_
	var mesh := _tube()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://tank/garden_eel.gdshader")
	mat.set_shader_parameter("L", L)
	mat.set_shader_parameter("R", R)
	var hole := CylinderMesh.new()
	hole.top_radius = 0.0072; hole.bottom_radius = 0.0072; hole.height = 0.001; hole.radial_segments = 16
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.36, 0.31, 0.25)       # a dimple in the sand, the eel's burrow
	hm.roughness = 1.0
	# each burrow with the eel's own size, facing, lean and reach, chosen together: a spot is kept
	# only if the whole eel clears the rock and corals in every pose it takes (fully out, leaning,
	# jabbing, both ends of its sway). Checking the sand alone let one sway through the rock behind
	# it (user 2026-12-17).
	var spots: Array = []
	for t in 600:
		if spots.size() >= count: break
		var a := rng.randf() * TAU
		var p := centre + Vector3(cos(a), 0, sin(a) * 0.6) * sqrt(rng.randf()) * (0.06 + 0.02 * count)
		var yaw := rng.randf_range(-0.8, 0.8)
		var sc := rng.randf_range(0.85, 1.15)
		var bend := rng.randf_range(0.8, 1.3)
		var out := rng.randf_range(0.5, 1.0)
		if absf(p.z) > world.D * 0.5 - 0.04 or absf(p.x) > world.W * 0.5 - 0.05: continue
		var ok := true
		for q in spots:
			if Vector2(q.p.x - p.x, q.p.z - p.z).length() < 0.045: ok = false; break
		if not ok: continue
		p.y = main.sand_y(p.x, p.z)
		var b := Basis.looking_at(-Vector3(0, 0, 1).rotated(Vector3.UP, yaw), Vector3.UP).scaled(Vector3.ONE * sc)
		if clearance(p, b, bend, out) < CLEAR: continue
		spots.append({"p": p, "b": b, "bend": bend, "out": out})
	for sp in spots:
		var p: Vector3 = sp.p
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.extra_cull_margin = 0.4
		add_child(mi)
		mi.position = p
		# facing the glass, each turned its own way: eyes and faces toward the viewer, three-quarter on
		mi.basis = sp.b
		mi.set_instance_shader_parameter("seed", rng.randf() * 10.0)
		var x := rng.randf()                           # mostly the spotted white kind
		mi.set_instance_shader_parameter("variant", 0 if x < 0.55 else (1 if x < 0.78 else 2))
		var hmi := MeshInstance3D.new()
		hmi.mesh = hole; hmi.material_override = hm
		add_child(hmi)
		hmi.position = p + Vector3(0, -0.0002, 0)
		eels.append({"mi": mi, "e": 0.0, "want": rng.randf_range(0.55, 1.0), "down_t": 0.0,
			"phase": rng.randf() * TAU, "w": rng.randf_range(1.3, 2.0), "jab": 0.0, "jab_t": rng.randf_range(2.0, 9.0),
			"bend": sp.bend, "out": sp.out})
	world.eels = self

## the smallest gap (m) between the eel's skin and the rock or corals over the poses it can take:
## its spine as tank/garden_eel.gdshader bends it (keep the two in step), fully out to `out`, with
## and without a jab, at eight points of its sway
func clearance(p: Vector3, b: Basis, bend: float, out: float) -> float:
	var o := out * OUT * L
	var worst := 1e9
	for jab: float in [0.0, 1.0]:
		for k in 8:
			var sway_t := TAU * k / 8.0
			var pos := Vector3.ZERO
			var steps := 12
			for i in steps:
				var qm := (float(i) + 0.5) * o / steps
				var kk := smoothstep(0.25 * o, o, qm)
				var th := bend * 1.25 * kk * kk + jab * 0.7 * kk * kk * kk
				var ph := SWAY_AMP * sin(sway_t - qm * 16.0) * (qm / maxf(o, 1e-3))
				pos += Vector3(sin(ph), cos(th) * cos(ph), sin(th) * cos(ph)).normalized() * (o / steps)
				if i % 2 == 1:
					var wp := p + b * pos
					worst = minf(worst, world.rock(wp) - R * b.x.length())
	return worst

## a tube along +Y, tail at 0, a rounded snout at L; UV.x round it from the front (+Z), UV.y along
func _tube() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 44
	var segs := 14
	var ss: Array[float] = []
	for i in rings + 1:
		var t := float(i) / rings
		ss.append(L * (1.0 - pow(1.0 - t, 1.6)))   # denser toward the head
	for i in rings + 1:
		var s: float = ss[i]
		var r := R
		var cap := 0.014                          # a short tapered snout
		if s > L - cap:
			r = R * sqrt(maxf(0.0, 1.0 - (s - (L - cap)) / cap))
		r *= 1.0 + 0.08 * exp(-pow((s - (L - 0.022)) / 0.012, 2.0))   # a slightly fuller head
		for j in segs + 1:
			var a := TAU * j / segs
			var n := Vector3(sin(a), 0.0, cos(a))
			if s > L - cap:
				var k := (s - (L - cap)) / cap
				n = (n + Vector3(0, R / (2.0 * cap * sqrt(maxf(1.0 - k, 0.02))), 0)).normalized()
			st.set_normal(n)
			st.set_uv(Vector2(float(j) / segs, s / L))
			st.add_vertex(Vector3(sin(a) * r, s, cos(a) * r))
	for i in rings:
		for j in segs:
			var a := i * (segs + 1) + j
			var b := a + segs + 1
			st.add_index(a); st.add_index(b); st.add_index(a + 1)
			st.add_index(a + 1); st.add_index(b); st.add_index(b + 1)
	return st.commit()

## something startling at p (radius r): the eels near it drop down
func alarm(p: Vector3, r: float) -> void:
	for e in eels:
		var q: Vector3 = e.mi.position
		if Vector2(q.x - p.x, q.z - p.z).length() < r + 0.06:
			e.down_t = maxf(e.down_t, rng.randf_range(4.0, 9.0))

func _process(delta: float) -> void:
	if world == null or world.prof.is_empty(): _tick(delta); return
	var t0 := Time.get_ticks_usec()
	_tick(delta)
	world.prof["eels"] += Time.get_ticks_usec() - t0

func _tick(delta: float) -> void:
	if world == null: return
	delta = minf(delta, 0.1)
	var night: float = world.night()
	var threats: Array[Vector3] = []
	for f in world.fish:
		threats.append(f.position)
	var mo := main.get_node_or_null("zebra_moray")
	if mo and mo.has_method("follow_point"):
		threats.append(mo.follow_point())
	for e in eels:
		var q: Vector3 = e.mi.position
		for t in threats:
			if t.y < q.y + 0.30 and Vector2(t.x - q.x, t.z - q.z).length() < SHY:
				e.down_t = maxf(e.down_t, rng.randf_range(3.0, 8.0))
				break
		e.down_t = maxf(0.0, e.down_t - delta)
		var want: float = 0.0 if (e.down_t > 0.0 or night > 0.5) else e.out
		if want < e.e:
			e.e = move_toward(e.e, want, delta * 2.5)            # down fast
		else:
			e.e = move_toward(e.e, want, delta * 0.08)           # up slowly, a little at a time
		e.phase += delta * e.w
		e.jab_t -= delta
		if e.jab_t <= 0.0 and e.e > 0.3:
			e.jab = 1.0; e.jab_t = rng.randf_range(3.0, 12.0)
		e.jab = move_toward(e.jab, 0.0, delta * 2.2)
		var mi: MeshInstance3D = e.mi
		mi.set_instance_shader_parameter("emerge", e.e)
		mi.set_instance_shader_parameter("bend", e.bend)
		mi.set_instance_shader_parameter("sway_t", e.phase)
		mi.set_instance_shader_parameter("jab", sin(e.jab * PI))
