extends Node
## --audit SECONDS: a clipping audit (acceptance check: "no fish clips through rock, another fish
## or the glass in a 30-minute run"). Fifteen times a second it tests three points along every fish
## (snout, middle, tail; a ball of the body's half-width) against the real rock and coral meshes,
## the sand, the glass, the surface and every other fish. It counts each time something starts to
## overlap (an event), how long it lasts and how deep it gets, prints a table and quits.

const HZ := 15.0
const HALF := 0.06          # body half-width, in body lengths
var world: Node
var main: Node
var secs := 0.0
var _t := 0.0
var _acc := 0.0
var _space: PhysicsDirectSpaceState3D
var _ball := SphereShape3D.new()
var _q := PhysicsShapeQueryParameters3D.new()
var _now := {}              # key: true while overlapping this sample
var _st := {}               # key: [events, samples, worst mm, first time, where]
var _last := {}             # key: last time seen overlapping
var samples := 0

func setup(w: Node, m: Node, s: float) -> void:
	world = w; main = m; secs = s
	# built once the rock, corals and animals are in (main.gd adds the corals after two physics frames)

var _ready_ := false
var _wait := 0
var _t0 := 0
func _build() -> void:
	_t0 = Time.get_ticks_msec()
	var n := 0
	for mi in main.get_node("Rock").find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("rock_col"): continue
		_body(mi.mesh, mi.global_transform, "rock"); n += 1
	for cm in world.coral_meshes:
		var t: Transform3D = cm[1]
		var anem: bool = t.origin.distance_to(Vector3(0.30, 0, 0.12)) < 0.08
		_body(cm[0], t, "anemone" if anem else "coral"); n += 1
	_q.shape = _ball
	print("[audit] %d meshes, %d triangles, %.0f s, built in %d ms" % [n, tris, secs, Time.get_ticks_msec() - _t0])
	_ready_ = true

var tris := 0
func _body(mesh: Mesh, t: Transform3D, kind: String) -> void:
	var t0 := Time.get_ticks_msec()
	for k in mesh.get_surface_count():
		tris += (mesh.surface_get_array_index_len(k) if mesh.surface_get_array_index_len(k) > 0 else mesh.surface_get_array_len(k)) / 3
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	sb.add_child(cs)
	sb.set_meta("kind", kind)
	add_child(sb)
	sb.global_transform = t
	if Time.get_ticks_msec() - t0 > 200: print("[audit] slow mesh %s %d ms" % [kind, Time.get_ticks_msec() - t0])

func _agents() -> Array:
	var a := []
	for f in world.fish:
		if f.get("heading") == null: continue
		a.append([String(f.name), "%s[%s]" % [f.species, f.brain.state] if "--audit-states" in OS.get_cmdline_user_args() else f.species, f.position, f.heading, f.bl])
	var s = world.school
	if s:
		for i in s.n:
			if s.gone[i]: continue
			a.append(["chromis%d" % i, "green_chromis", s.pos[i], s.head[i], s.bl * s.size[i]])
	return a

## the real shape against the sand ("fish clip out of the bottom", user 2026-12-15): the three-ball
## test above treats a fish as a thin rod, so a deep body's belly, a fin or a tilted snout under the
## sand passed it. Each agent's mesh vertices (rest pose, up to 400), placed where it is now.
var _verts := {}            # node or "chromis": PackedVector3Array, in its own space
func _shape(n: Node) -> PackedVector3Array:
	var out := PackedVector3Array()
	var mis: Array = n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D: mis.append(n)
	for mi: MeshInstance3D in mis:
		if mi.mesh == null or not mi.is_visible_in_tree(): continue
		var f := mi.mesh.get_faces()
		var to: Transform3D = (n as Node3D).global_transform.affine_inverse() * mi.global_transform
		var step := maxi(1, f.size() / 400)
		for i in range(0, f.size(), step): out.append(to * f[i])
	return out

func _sand_shape() -> void:
	var list := []
	for f in world.fish:
		if not (f is Node3D) or f.get("species") == null: continue
		list.append([f, String(f.species), (f as Node3D).global_transform])
	for k in list:
		if not _verts.has(k[0]): _verts[k[0]] = _shape(k[0])
		var low := 9.0; var at := Vector3.ZERO
		for v in _verts[k[0]]:
			var g: Transform3D = k[2]
			var w: Vector3 = g * v
			var d: float = main.sand_y(w.x, w.z) - w.y
			if d > 0.0 and -d < low: low = -d; at = w
		if low < 0.0: _hit("%s | sand (shape)" % k[1], -low, at)
	var s = world.school
	if s and s.multimesh and s.multimesh.mesh:
		if not _verts.has("chromis"):
			var f: PackedVector3Array = s.multimesh.mesh.get_faces(); var o := PackedVector3Array()
			for i in range(0, f.size(), maxi(1, f.size() / 400)): o.append(f[i])
			_verts["chromis"] = o
		for i in s.n:
			if s.gone[i]: continue
			var g: Transform3D = s.global_transform * s.multimesh.get_instance_transform(i)
			for v in _verts["chromis"]:
				var w: Vector3 = g * v
				var d: float = main.sand_y(w.x, w.z) - w.y
				if d > 0.0:
					_hit("green_chromis | sand (shape)", d, w); break

func _hit(key: String, depth: float, where: Vector3) -> void:
	var st: Array = _st.get(key, [0, 0, 0.0, _t, where])
	if _t - float(_last.get(key, -9.0)) > 0.5:
		st[0] += 1
	if not _now.has(key): st[1] += 1          # once a sample, however many points touch
	_now[key] = true
	if depth > 0.005 and st[2] <= 5.0 and "--audit-states" in OS.get_cmdline_user_args():
		print("[audit] first deep: %s t %.1f at (%.3f, %.3f, %.3f) depth %.1fmm  field: rock %.3f bare %.3f coral %.3f" % [key, _t, where.x, where.y, where.z, depth * 1000.0, world.rock(where), world.bare_rock(where), world._coral(where)])
	if depth * 1000.0 > st[2]:
		st[2] = depth * 1000.0; st[4] = where
	_st[key] = st
	_last[key] = _t

func _physics_process(delta: float) -> void:
	if not _ready_:
		_wait += 1
		if _wait == 20: _build()
		return
	_t += delta
	_acc += delta
	if _acc < 1.0 / HZ: return
	_acc = 0.0
	samples += 1
	_now.clear()
	_space = get_viewport().world_3d.direct_space_state
	var ag := _agents()
	_sand_shape()
	var pts := []
	for a in ag:
		var p: Vector3 = a[2]; var h: Vector3 = a[3]; var bl: float = a[4]
		pts.append([p + h * 0.45 * bl, p, p - h * 0.4 * bl])
	for k in ag.size():
		var a = ag[k]; var r: float = HALF * float(a[4])
		for p: Vector3 in pts[k]:
			# glass, surface, sand
			var over := maxf(absf(p.x) + r - world.W * 0.5, absf(p.z) + r - world.D * 0.5)
			if over > 0.0:
				if over > 0.004 and "--audit-states" in OS.get_cmdline_user_args():
					print("[audit] glass: %s point %d of %s centre %s heading %s bl %.3f over %.1fmm" % [a[0], (pts[k] as Array).find(p), a[1], a[2], a[3], a[4], over * 1000.0])
				_hit("%s | glass" % a[1], over, p)
			if p.y + r > world.H: _hit("%s | surface" % a[1], p.y + r - world.H, p)
			var sy: float = main.sand_y(p.x, p.z)
			if p.y - r < sy - 0.002: _hit("%s | sand" % a[1], sy - (p.y - r), p)
			# rock and corals (the real meshes)
			_ball.radius = r
			_q.transform = Transform3D(Basis(), p)
			for res in _space.intersect_shape(_q, 4):
				if not res.collider.has_meta("kind"): continue        # the rock's own rough collision (the mesh is tested instead)
				var kind: String = res.collider.get_meta("kind")
				if kind == "anemone" and String(a[1]).begins_with("ocellaris_clownfish"): continue   # its home
				var depth: float = r - world.bare_rock(p) if kind == "rock" else r
				_hit("%s | %s" % [a[1], kind], maxf(depth, 0.0), p)
		# other fish
		for j in range(k + 1, ag.size()):
			var b = ag[j]
			if (pts[k][1] as Vector3).distance_to(pts[j][1]) > 0.5 * (a[4] + b[4]) + 0.05: continue
			var rr: float = r + HALF * float(b[4])
			var dmin := 9.0
			for p: Vector3 in pts[k]:
				for q: Vector3 in pts[j]:
					dmin = minf(dmin, p.distance_to(q))
			if dmin < rr:
				var names := [a[1], b[1]]; names.sort()
				_hit("%s | %s" % names, rr - dmin, pts[k][1])
	if samples % 150 == 0: print("[audit] t %.0f (%d ms wall)" % [_t, Time.get_ticks_msec() - _t0])
	if _t >= secs: _report()

func _report() -> void:
	print("[audit] %.0f s, %d samples, %d fish" % [_t, samples, _agents().size()])
	var keys := _st.keys()
	keys.sort_custom(func(x, y): return _st[x][1] > _st[y][1])
	print("[audit] %-44s %7s %8s %8s  %s" % ["what | into", "events", "seconds", "deepest", "first at, deepest where"])
	for k in keys:
		var st: Array = _st[k]
		var w: Vector3 = st[4]
		print("[audit] %-44s %7d %8.1f %6.1fmm  t %.0f, (%.2f, %.2f, %.2f)" % [k, st[0], st[1] / HZ, st[2], st[3], w.x, w.y, w.z])
	if keys.is_empty(): print("[audit] no overlaps")
	get_tree().quit()
