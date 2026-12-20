extends Node3D
## Sea stars on the glass (user 2026-12-18, starfish.png and reflection.png as guides: a red-and-white
## netted star, its underside pressed to the front pane). They spend their time on the glass, mostly
## the front pane where they show best, now and then an end or the back: gliding slowly with one arm
## leading, resting a while, the arm tips lifting and feeling about. Going round a corner they pass
## from one pane to the next. Body: five tapered arms and a disc built here; tank/starfish.gdshader
## paints them and moves the arms.
##
## Where a star is: a spot on the glass "unrolled" (s round the tank from the front left corner:
## front, right end, back, left end; y up the pane).

const ARMS := 5
const GAP := 0.003                            # m: the glass's inner face to the star's underside

var main: Node
var world: Node
var rng := RandomNumberGenerator.new()
var stars: Array = []                         # {node, mat, r, s, y, ts, ty, rest, spin, speed, phase}
var W: float
var D: float
var H: float
var P: float                                  # the way round

func setup(w: Node, m: Node, count: int, seed_: int) -> void:
	world = w; main = m
	W = m.W; D = m.D; H = m.H
	P = 2.0 * (W + D)
	rng.seed = seed_
	var shader: Shader = load("res://tank/starfish.gdshader")
	for k in count:
		var r := rng.randf_range(0.055, 0.075)         # arm length (m): 11-15 cm across
		var mi := MeshInstance3D.new()
		mi.mesh = _body(r)
		mi.name = "star%d" % k
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("R", r)
		mat.set_shader_parameter("seed", rng.randf() * 100.0)
		mi.material_override = mat
		add_child(mi)
		var st := {"node": mi, "mat": mat, "r": r, "rest": rng.randf_range(0.0, 20.0), "speed": 0.0,
			"spin": rng.randf() * TAU, "phase": rng.randf() * 100.0, "pace": rng.randf_range(0.006, 0.010),
			"curl": PackedFloat32Array([0, 0, 0, 0, 0])}
		var spot := _pick(st)
		st.s = spot.x; st.y = spot.y; st.ts = spot.x; st.ty = spot.y
		stars.append(st)
		_put(st, 0.0)

## a spot to go to: the front pane most of the time, clear of the sand, the surface, the rock, the others
func _pick(st: Dictionary) -> Vector2:
	var r: float = st.r
	for t in 40:
		var u := rng.randf()
		var s: float
		if u < 0.75: s = rng.randf_range(r, W - r)                         # the front
		elif u < 0.85: s = W + rng.randf_range(r, D - r)                  # the right end
		elif u < 0.95: s = 2.0 * W + D + rng.randf_range(r, D - r)        # the left end
		else: s = W + D + rng.randf_range(r, W - r)                       # the back
		var lo := _floor(s, r)
		var hi := H - r - 0.03
		if hi <= lo: continue
		var y := rng.randf_range(lo, hi) if rng.randf() < 0.7 else rng.randf_range(lo, lerpf(lo, hi, 0.3))
		var p: Vector3 = _frame(s).pos + Vector3.UP * y
		if world.has_method("rock") and world.rock(p) < r * 1.2: continue
		var crowded := false
		for o in stars:
			if o == st: continue
			if Vector2(_ds(s, o.s), y - o.y).length() < 2.6 * r or Vector2(_ds(s, o.ts), y - o.ty).length() < 2.6 * r:
				crowded = true; break
		if crowded: continue
		return Vector2(s, y)
	return Vector2(st.get("s", W * 0.5), st.get("y", H * 0.5))

## the lowest a star goes at s: its arms clear of the sand
func _floor(s: float, r: float) -> float:
	var p: Vector3 = _frame(s).pos
	return float(main.sand_y(p.x, p.z)) + r + 0.015

## the shorter way round from a to b
func _ds(a: float, b: float) -> float:
	return wrapf(b - a, -P * 0.5, P * 0.5)

## the glass at s: the point on it (y 0), the way into the tank, and the way s grows; near a corner
## the last two turn from one pane's to the next
func _frame(s: float) -> Dictionary:
	s = fposmod(s, P)
	var pos: Vector3
	if s < W: pos = Vector3(-W * 0.5 + s, 0, D * 0.5)
	elif s < W + D: pos = Vector3(W * 0.5, 0, D * 0.5 - (s - W))
	elif s < 2.0 * W + D: pos = Vector3(W * 0.5 - (s - W - D), 0, -D * 0.5)
	else: pos = Vector3(-W * 0.5, 0, -D * 0.5 + (s - 2.0 * W - D))
	var corners := [0.0, W, W + D, 2.0 * W + D, P]
	var normals := [Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)]
	var tangents := [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 0, 1)]
	var b := 0.05
	var n := Vector3.ZERO
	var e := Vector3.ZERO
	for i in 4:                                    # the pane s is on, blended with the next near a corner
		if s >= corners[i] and s < corners[i + 1]:
			n = normals[i + 1]; e = tangents[i + 1]
			if s - corners[i] < b:
				var t: float = 0.5 + 0.5 * (s - corners[i]) / b
				n = normals[i].lerp(normals[i + 1], t).normalized()
				e = tangents[i].lerp(tangents[i + 1], t).normalized()
			elif corners[i + 1] - s < b:
				var t: float = 0.5 - 0.5 * (corners[i + 1] - s) / b
				n = normals[i + 1].lerp(normals[(i + 2) % 5 if i < 3 else 1], t).normalized()
				e = tangents[i + 1].lerp(tangents[(i + 2) % 5 if i < 3 else 1], t).normalized()
			break
	return {"pos": pos, "n": n, "e": e}

func _process(delta: float) -> void:
	for st in stars:
		_step(st, delta)
		_put(st, delta)

func _step(st: Dictionary, dt: float) -> void:
	var r: float = st.r
	if st.rest > 0.0:
		st.rest -= dt
		st.speed = maxf(0.0, st.speed - dt * 0.01)
		if st.rest <= 0.0:
			var t := _pick(st)
			st.ts = t.x; st.ty = t.y
		return
	var d := Vector2(_ds(st.s, st.ts), st.ty - st.y)
	var dist := d.length()
	if dist < 0.004:
		st.rest = rng.randf_range(8.0, 45.0)        # a long rest now and then
		return
	for o in stars:                                # another star in the way: stop and choose again
		if o == st: continue
		var to := Vector2(_ds(st.s, o.s), o.y - st.y)
		if to.length() < 2.2 * r and to.dot(d) > 0.0:
			st.rest = rng.randf_range(2.0, 6.0)
			return
	st.speed = minf(st.pace, st.speed + dt * 0.004)
	var v := d / dist * minf(st.speed, dist / maxf(dt, 1e-3))
	st.s = fposmod(st.s + v.x * dt, P)
	st.y = clampf(st.y + v.y * dt, _floor(st.s, r), H - r - 0.03)
	# one arm leads: the body turns slowly to put the nearest arm to the way it goes
	var want := atan2(d.y, d.x)
	var step := TAU / ARMS
	var off := wrapf(want - st.spin, -step * 0.5, step * 0.5)
	st.spin += clampf(off, -dt * 0.08, dt * 0.08)

func _put(st: Dictionary, dt: float) -> void:
	var f := _frame(st.s)
	var n: Vector3 = f.n
	var e: Vector3 = f.e
	var up := n.cross(e).normalized()             # up the pane, as seen in the pane's plane
	if up.y < 0.0: up = -up
	var x := (e * cos(st.spin) + up * sin(st.spin)).normalized()
	var z := x.cross(n).normalized()
	var node: MeshInstance3D = st.node
	node.global_transform = Transform3D(Basis(x, n, z), f.pos + Vector3.UP * st.y + n * GAP)
	# the arms: the tips lift and feel about, the leading one most while it goes
	st.phase += dt
	var moving: float = clampf(st.speed / st.pace, 0.0, 1.0)
	var c: PackedFloat32Array = st.curl
	for k in ARMS:
		var lift := 0.12 + 0.10 * sin(st.phase * 0.31 + k * 2.1) + 0.06 * sin(st.phase * 0.73 + k * 4.4)
		if k == 0: lift += 0.25 * moving
		c[k] = lift
	st.curl = c
	st.mat.set_shader_parameter("curl", c)

## the body: five tapered, rounded arms and a low disc, the underside at y 0, the top up (+Y).
## UV: (along the arm 0-1, which arm); UV2: (across the arm -1..1, top +1 / underside -1)
func _body(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nu := 30
	var na := 16
	var base := 0
	for k in ARMS:
		var th := TAU * k / ARMS
		var dir := Vector3(cos(th), 0, sin(th))
		var side := Vector3(-sin(th), 0, cos(th))
		for i in nu + 1:
			var u := float(i) / nu
			var w := r * (0.10 * pow(1.0 - u, 0.9) + 0.055) * sqrt(maxf(0.0, 1.0 - pow(u, 16.0)))
			var ht := w * 0.80
			var hb := w * 0.30
			for j in na:
				var a := TAU * j / na
				var ca := cos(a)
				var sa := sin(a)
				var y := hb + (sa * ht if sa > 0.0 else sa * hb)
				st.set_uv(Vector2(u, k))
				st.set_uv2(Vector2(ca, 1.0 if sa >= 0.0 else -1.0))
				st.add_vertex(dir * (u * r) + side * (ca * w) + Vector3.UP * y)
		for i in nu:
			for j in na:
				var a0 := base + i * na + j
				var a1 := base + i * na + (j + 1) % na
				var b0 := a0 + na
				var b1 := a1 + na
				st.add_index(a0); st.add_index(b0); st.add_index(a1)
				st.add_index(a1); st.add_index(b0); st.add_index(b1)
		base += (nu + 1) * na
	# the disc: a low dome over the arms' roots
	var rd := r * 0.24
	var rings := 8
	var segs := 30
	for i in rings + 1:
		var phi := PI * float(i) / rings                # top to bottom
		for j in segs:
			var th := TAU * j / segs
			var cy := cos(phi)
			var y := r * 0.045 + (cy * r * 0.075 if cy > 0.0 else cy * r * 0.045)
			st.set_uv(Vector2(0.0, -1.0))
			st.set_uv2(Vector2(sin(phi) * cos(th * ARMS * 0.5), 1.0 if cy >= 0.0 else -1.0))
			st.add_vertex(Vector3(cos(th) * sin(phi) * rd, y, sin(th) * sin(phi) * rd))
	for i in rings:
		for j in segs:
			var a0 := base + i * segs + j
			var a1 := base + i * segs + (j + 1) % segs
			st.add_index(a0); st.add_index(a1); st.add_index(a0 + segs)
			st.add_index(a1); st.add_index(a1 + segs); st.add_index(a0 + segs)
	st.generate_normals()
	return st.commit()
