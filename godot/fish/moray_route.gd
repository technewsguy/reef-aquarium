extends RefCounted
## Route planning for the zebra moray's trips (Phase 5): A* on a 2 cm grid, kept low (it swims
## along the bottom; up to 30 cm when it must go over), never closer than CLEAR to the rock or to
## any coral or the anemone (their meshes are sampled into the grid, so the body cannot pass
## through a branch), with each trip's own random cost field so no two routes are the same.
## Routes are smoothed into wide bends (a tight one pinches the skin). `clear_at` tells the body
## how much room it has, to keep its swimming wave off the rock and corals.

const CELL := 0.02
const CLEAR := 0.032               # m from the rock or a coral to the body's axis (the body is 5.5 cm wide, 7 tall)
const JMIN := 2                    # rows: 4 cm above the sand ..
const JMAX := 15                   # .. 30 cm

var world: Node
## set when the tank is closing: the planning on the worker thread gives up at once (moray.gd waits
## for it in _exit_tree, so nothing runs on a thread after the scene is gone)
static var cancel := false
var nx := 0; var ny := 0; var nz := 0
var o := Vector3.ZERO
var free := PackedByteArray()      # 1 where the body fits
var near := PackedFloat32Array()   # distance to the rock (for the costs)
var clear := PackedFloat32Array()  # room: distance to the rock or the nearest coral, capped
var noise := FastNoiseLite.new()
var noise_w := 0.6                 # how much the random field bends routes

func _init(w: Node) -> void:
	world = w
	nx = int(round(world.W / CELL)) + 1
	ny = JMAX + 1
	nz = int(round(world.D / CELL)) + 1
	o = Vector3(-world.W * 0.5, 0.0, -world.D * 0.5)
	free.resize(nx * ny * nz); near.resize(nx * ny * nz); clear.resize(nx * ny * nz)
	clear.fill(0.08)
	_corals()
	for k in nz:
		if cancel: return
		for j in ny:
			for i in nx:
				var p := pt(i, j, k)
				var d: float = world.bare_rock(p)
				var id := (k * ny + j) * nx + i
				near[id] = d
				var inside: bool = absf(p.x) < world.W * 0.5 - 0.035 and absf(p.z) < world.D * 0.5 - 0.035
				clear[id] = minf(clear[id], d)
				var ok: bool = j >= JMIN and inside and clear[id] >= CLEAR
				for a in world.moray_avoid:
					if ok and p.distance_to(a[0]) < float(a[1]) + CLEAR: ok = false
				free[id] = 1 if ok else 0
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = 6.0

## the corals and the anemone into `clear`: points sampled from their meshes, each stamping its
## distance over the cells within 3 cells
func _corals() -> void:
	var occ := PackedByteArray(); occ.resize(nx * ny * nz)
	for cm in world.coral_meshes:
		if cancel: return
		var mesh: Mesh = cm[0]; var xf: Transform3D = cm[1]
		if mesh == null: continue
		for sfc in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(sfc)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var stride := maxi(1, v.size() / 6000)
			for t in range(0, v.size(), stride):
				var c := cell(xf * v[t])
				occ[idx(c)] = 1
	var R := 3
	for id in occ.size():
		if occ[id] == 0: continue
		var ci := id % nx; var cj := (id / nx) % ny; var ck := id / (nx * ny)
		for dk in range(-R, R + 1):
			var k := ck + dk
			if k < 0 or k >= nz: continue
			for dj in range(-R, R + 1):
				var j := cj + dj
				if j < 0 or j >= ny: continue
				for di in range(-R, R + 1):
					var i := ci + di
					if i < 0 or i >= nx: continue
					var d := maxf(0.0, Vector3(di, dj, dk).length() * CELL - CELL * 0.5)
					var q := (k * ny + j) * nx + i
					if d < clear[q]: clear[q] = d

## room around p (m): to the rock or the nearest coral, at most 8 cm
func clear_at(p: Vector3) -> float:
	var g := (p - o) / CELL
	if g.x < 0 or g.z < 0 or g.x > nx - 1 or g.z > nz - 1 or p.y < 0.0:
		return 0.0
	if g.y > ny - 1:
		return 0.08
	return clear[idx(cell(p))]

func pt(i: int, j: int, k: int) -> Vector3:
	return o + Vector3(i, j, k) * CELL

func cell(p: Vector3) -> Vector3i:
	return Vector3i(clampi(roundi((p.x - o.x) / CELL), 0, nx - 1), clampi(roundi(p.y / CELL), 0, ny - 1), clampi(roundi((p.z - o.z) / CELL), 0, nz - 1))

func idx(c: Vector3i) -> int:
	return (c.z * ny + c.y) * nx + c.x

## the free cell nearest p (within 10 cm), or (-1,-1,-1)
func nearest_free(p: Vector3) -> Vector3i:
	var c := cell(p)
	var best := Vector3i(-1, -1, -1); var bd := 1e9
	for dk in range(-5, 6):
		for dj in range(-5, 6):
			for di in range(-5, 6):
				var q := c + Vector3i(di, dj, dk)
				if q.x < 0 or q.y < 0 or q.z < 0 or q.x >= nx or q.y >= ny or q.z >= nz: continue
				if free[idx(q)] == 0: continue
				var d := pt(q.x, q.y, q.z).distance_squared_to(p)
				if d < bd: bd = d; best = q
	return best

func is_free(p: Vector3) -> bool:
	var c := cell(p)
	return free[idx(c)] == 1

func _cost(i: int) -> float:
	var j := (i / nx) % ny
	var p := pt(i % nx, j, i / (nx * ny))
	# stay low, between things: climbing costs more and more, so it winds round a coral or an
	# anemone at the sand rather than arching over the top of it (user's overtop.png, 2026-12-15)
	# (not for the way home: the cave's tunnel is a little above the sand, and at this price the
	# path went round the outside and in at the mouth, the head facing in: the moray turned round
	# at the start; user 2026-12-15)
	var up := float(j - JMIN)
	var c := 1.0 + up * 0.45 + up * up * 0.1 if keep_low else 1.0 + up * 0.25
	if near[i] < 0.07: c *= 0.8                               # morays keep to the rock
	if clear[i] < 0.05: c *= 1.4                              # not too tight a squeeze
	return c * (1.0 + noise_w * (0.5 + 0.5 * noise.get_noise_3dv(p)))

## the cheapest way from a to b (both snapped to free cells); empty if there is none
func leg(a: Vector3, b: Vector3) -> PackedVector3Array:
	var s := nearest_free(a); var g := nearest_free(b)
	if s.x < 0 or g.x < 0:
		return PackedVector3Array()
	var n := nx * ny * nz
	var gs := PackedFloat32Array(); gs.resize(n); gs.fill(1e9)
	var par := PackedInt32Array(); par.resize(n); par.fill(-1)
	var done := PackedByteArray(); done.resize(n)
	var hf := PackedFloat32Array(); var hi := PackedInt32Array()
	var si := idx(s); var gi := idx(g)
	var gp := pt(g.x, g.y, g.z)
	gs[si] = 0.0
	hf.append(0.0); hi.append(si)
	var offs: Array[Vector3i] = []
	var lens: Array[float] = []
	for a2 in [-1, 0, 1]:
		for b2 in [-1, 0, 1]:
			for c2 in [-1, 0, 1]:
				if a2 != 0 or b2 != 0 or c2 != 0:
					offs.append(Vector3i(a2, b2, c2)); lens.append(Vector3(a2, b2, c2).length() * CELL)
	while hf.size() > 0:
		if cancel: return PackedVector3Array()
		var u := hi[0]
		# pop
		var lf := hf[hf.size() - 1]; var li := hi[hi.size() - 1]
		hf.resize(hf.size() - 1); hi.resize(hi.size() - 1)
		var m := hf.size()
		if m > 0:
			var q := 0
			while true:
				var l := 2 * q + 1; var r := l + 1; var best := q; var bf := lf
				if l < m and hf[l] < bf: best = l; bf = hf[l]
				if r < m and hf[r] < bf: best = r
				if best == q: break
				hf[q] = hf[best]; hi[q] = hi[best]; q = best
			hf[q] = lf; hi[q] = li
		if done[u] == 1: continue
		done[u] = 1
		if u == gi: break
		var ux := u % nx; var uy := (u / nx) % ny; var uz := u / (nx * ny)
		var cu := _cost(u)
		for t in offs.size():
			var v := Vector3i(ux, uy, uz) + offs[t]
			if v.x < 0 or v.y < 0 or v.z < 0 or v.x >= nx or v.y >= ny or v.z >= nz: continue
			var vi := idx(v)
			if free[vi] == 0 or done[vi] == 1: continue
			var nd := gs[u] + lens[t] * 0.5 * (cu + _cost(vi))
			if nd < gs[vi]:
				gs[vi] = nd; par[vi] = u
				var f := nd + 0.8 * pt(v.x, v.y, v.z).distance_to(gp)
				# push
				var q := hf.size()
				hf.append(f); hi.append(vi)
				while q > 0:
					var pq := (q - 1) / 2
					if hf[pq] <= f: break
					hf[q] = hf[pq]; hi[q] = hi[pq]; q = pq
				hf[q] = f; hi[q] = vi
	if par[gi] < 0 and gi != si:
		return PackedVector3Array()
	var out: Array[Vector3] = []
	var c := gi
	while c >= 0:
		out.push_front(pt(c % nx, (c / nx) % ny, c / (nx * ny)))
		if c == si: break
		c = par[c]
	return PackedVector3Array(out)

## a whole route through the waypoints, legs joined, smoothed; empty if any leg fails
var keep_low := true                # climbing dear (the trips); false: the gentle old price (home)

func route(points: Array, seed_: int, wiggle := 0.6, low := true) -> PackedVector3Array:
	keep_low = low
	noise.seed = seed_
	noise_w = wiggle
	var pts: Array[Vector3] = []
	for i in range(1, points.size()):
		keep_low = low and i > 1 and i < points.size() - 1   # (out of the cave and back into it: the tunnel)
		var l := leg(points[i - 1], points[i])
		if cancel: return PackedVector3Array()
		if l.size() < 2:
			if world.debug: print("[moray] no way from %s to %s" % [points[i - 1], points[i]])
			return PackedVector3Array()
		for k in l.size():
			if k == 0 and not pts.is_empty(): continue
			pts.append(l[k])
	pts[0] = points[0]
	pts[-1] = points[-1]
	for it in 120:
		for i in range(1, pts.size() - 1):
			var q := pts[i].lerp((pts[i - 1] + pts[i + 1]) * 0.5, 0.5)
			if q.y >= 0.036 and clear_at(q) >= CLEAR * 0.85 and is_free(q):
				pts[i] = q
	return PackedVector3Array(pts)

static func length(r: PackedVector3Array) -> float:
	var l := 0.0
	for i in range(1, r.size()): l += r[i].distance_to(r[i - 1])
	return l
