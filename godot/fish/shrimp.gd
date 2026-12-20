extends Node3D
## The skunk cleaner shrimp (Phase 5): a cleaning station. It walks on any surface, the sand or
## the rock at any angle: it stays on the surface (the zero level of the rock's distance field,
## or the sand plane) and turns its belly to it.
## States (species.yaml, picked by fish/brain.gd):
## - idle: still, antennae waving, rocking (the idle clip);
## - walk: a short walk on the sand about its home;
## - station: it climbs to one of its cleaning stations along one of the paths traced over the rock
##   up to it, waits there, cleans any fish that comes by (the clean clip), and climbs back down
##   the way it came when the state ends.
## Its stations (user 2026-12-15): the first arch's left leg and its right leg, facing into the
## window, and the low passage under the right-hand rock (the moray's second den); each has
## several ways up (climbs), and each visit it picks a station (usually another) and a way up,
## walking round the rock on the sand to its foot.
## Fish visit through world.cleaners (each picks the nearest free one): available(), client_spot(),
## arrive(), leave(). With 2 or 3 shrimp each starts on its own station and they do not share one.

const Brain := preload("res://fish/brain.gd")

var world: Node
var beh := {}
var bl := 0.05
var rng := RandomNumberGenerator.new()
var brain
var ap: AnimationPlayer
var home := Vector3.ZERO
var home_radius := 0.12
var station := Vector3.ZERO        # where it cleans now (the fish read these)
var station_n := Vector3.UP
var climb: Array[Vector3] = []     # the way up it is using: from the foot of the rock to the station
var stations: Array = []           # [{name, p, n, climbs: [Array[Vector3]...]}]
var _st := 0                       # the station it is at or going to
var path: Array[Vector3] = []      # what it is walking now
var at_station := false
var client: Node3D
var nrm := Vector3.UP
var fwd := Vector3(0, 0, 1)
var _walking := false
var _clip := ""
var _label: Label3D
var _model: Node3D                 # (drawn lifted onto the gravel's real surface on the sand)

## stations: [[name, near, rule], ...] (rule: "left" or "right" leg of the arch, "den" the passage)
func setup(w: Node, model: Node3D, home_: Vector3, near_station: Vector3, seed_: int, more: Array = []) -> void:
	world = w
	beh = world.behavior("cleaner_shrimp")
	bl = world.body_length("cleaner_shrimp")
	home_radius = float(beh.get("home_radius_cm", 12)) / 100.0
	rng.seed = seed_
	add_child(model)
	_model = model
	ap = model.find_children("*", "AnimationPlayer", true, false)[0]
	for n in ap.get_animation_list():
		ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for sd in [["arch left", near_station, "left"]] + more:
		var f := []
		var cl := []
		for c in _find_station(sd[1], sd[2]):          # the best spot that has ways up
			cl = _climbs(c[0], c[1], 4)
			if cl.size() >= 2: f = c; break
		if f.is_empty(): print("[shrimp] no spot with a way up for the %s station" % sd[0]); continue
		stations.append({"name": sd[0], "p": f[0], "n": f[1], "climbs": cl})
		print("[shrimp] station %s at %s (normal %s), %d ways up, feet %s" % [sd[0], f[0], f[1], cl.size(),
			cl.map(func(c): return "(%.2f, %.2f)" % [c[0].x, c[0].z])])
	var args := OS.get_cmdline_user_args()
	var fi := args.find("--shrimp-station")       # (debug: always this one)
	_force = int(args[fi + 1]) if fi >= 0 and fi + 1 < args.size() else -1
	var nth: int = world.cleaners.size()          # shrimp 2 and 3 start on the other stations
	_use((nth % maxi(1, stations.size())) if _force < 0 else _force, nth % 2)
	home = climb[0] + (climb[0] - Vector3(station.x, 0, station.z)).normalized() * 0.03 if not climb.is_empty() else home_
	home.y = 0.0
	position = home
	brain = Brain.new(beh, rng)
	world.cleaners.append(self)
	if world.cleaner == null: world.cleaner = self
	# it starts the day on its station
	brain.next(world.night())
	brain.state = "station"
	var tr: Array = beh.get("states", {}).get("station", {}).get("time", [30, 80])
	brain.time_left = rng.randf_range(float(tr[0]), float(tr[1]))
	position = station
	nrm = station_n
	at_station = true
	if true:
		_label = world.overlay_label(true)
		add_child(_label)

# --- the surface: the rock or the sand, whichever is nearer -------------------------------------

func surf(p: Vector3) -> float:
	return minf(world.bare_rock(p), p.y)

func surf_normal(p: Vector3) -> Vector3:
	var e := 0.01
	return Vector3(surf(p + Vector3(e, 0, 0)) - surf(p - Vector3(e, 0, 0)),
		surf(p + Vector3(0, e, 0)) - surf(p - Vector3(0, e, 0)),
		surf(p + Vector3(0, 0, e)) - surf(p - Vector3(0, 0, e))).normalized()

func project(p: Vector3) -> Vector3:
	for k in 5:
		p -= surf_normal(p) * surf(p)
	return p

var _force := -1

## a cleaning station: a spot on the rock facing into an opening, its height and side by the rule:
## "left" / "right": the inside of the arch's left leg (facing +x) or right leg (facing -x), or the
## underside, 10-26 cm up, within the window; "den": a side wall or the roof of the low passage,
## 3-14 cm up, off its middle (where the moray lies)
func _find_station(near: Vector3, rule: String) -> Array:
	var cands: Array = []                          # [score, p, n]
	for t in 600:
		var p: Vector3 = project(near + Vector3(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.12, 0.12), rng.randf_range(-0.12, 0.12)))
		if absf(world.bare_rock(p)) > 0.01: continue
		var n: Vector3 = world.rock_normal(p)
		var score := 0.0
		if rule == "den":
			if p.y < 0.03 or p.y > 0.14 or p.z < -0.2 or p.z > 0.03: continue
			if p.x > 0.57 and p.x < 0.77: continue    # (the moray's body lies through the middle)
			if n.y < -0.5: continue                   # (not on the passage's ceiling: upside down)
			score = absf(n.x) * 1.0 + maxf(0.0, -n.y) * 0.7 - absf(n.z) * 0.5 - absf(p.y - 0.08) * 3.0 + p.z * 2.0
		else:
			if p.y < 0.10 or p.y > 0.26 or absf(p.z) > 0.10: continue   # inside the window, not on the faces
			# (on the side of the leg, not under the overhang: hanging under it the shrimp looked
			# upside down, user 2026-12-15)
			if n.y < -0.2: continue
			var side := 1.0 if rule == "left" else -1.0
			score = n.x * side * 1.2 - absf(n.y) * 0.5 - absf(n.z) * 0.6 - absf(p.y - 0.18) * 3.0 + p.z * 3.0
		score -= 2.0 if world.rock(p + n * 0.02) < 0.01 else 0.0   # (a coral right on it)
		cands.append([score, p, n])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array = []                            # the best dozen, 3 cm apart
	for c in cands:
		if out.any(func(o): return (o[0] as Vector3).distance_to(c[1]) < 0.03): continue
		out.append([c[1], c[2]])
		if out.size() >= 12: break
	return out

## ways up to a station: from feet on the sand in front of it (under the arch, in the passage),
## crawling over the sand and up the rock toward it, each its own way; up to n that arrive, their
## feet at least 3 cm apart. (Walking down from it instead went round the outside of the leg: the
## stations face down into the opening.)
func _climbs(st: Vector3, sn: Vector3, n: int) -> Array:
	var out: Array = []
	var face := Vector3(sn.x, 0, sn.z).normalized()
	var lat := Vector3(-face.z, 0, face.x)
	for attempt in 50:
		var foot := Vector3(st.x, 0, st.z) + face * rng.randf_range(0.03, 0.12) + lat * rng.randf_range(-0.09, 0.09)
		foot.y = 0.0
		if world.rock(foot + Vector3(0, 0.01, 0)) < 0.012: continue      # (not in the rock or a coral)
		if absf(foot.z) > world.D * 0.5 - 0.03: continue
		if out.any(func(c): return (c[0] as Vector3).distance_to(foot) < 0.03): continue
		var up: Array[Vector3] = [foot]
		var q := foot
		var wob := rng.randf_range(0.0, TAU)
		var sway := rng.randf_range(0.2, 0.6)
		var best := q.distance_to(st)
		var since := 0
		var ok := false
		for k in 320:
			var on_rock: bool = world.bare_rock(q) < 0.03   # (the rock's foot curves in above the sand: a step across)
			var nn: Vector3 = world._bare_normal(q) if on_rock else surf_normal(q)
			var to := st - q
			var t := to - nn * to.dot(nn)
			if not on_rock:
				# on the sand (the station overhead): to the foot of the rock first, then up it
				var rn: Vector3 = world.rock_normal(q)
				var th := -Vector3(rn.x, 0, rn.z).normalized() + Vector3(to.x, 0, to.z).normalized() * 0.4
				t = th if th.length() > 1e-3 else Vector3(to.x, 0, to.z)
			if t.length() < 1e-4: break
			var side := nn.cross(t.normalized())
			q += (t.normalized() + side * sway * sin(wob + k * 0.12)).normalized() * 0.01
			q = _on_rock(q) if on_rock else project(q)
			up.append(q)
			var dd := q.distance_to(st)
			if dd < 0.015: ok = true; break
			best = minf(best, dd)
			if k % 30 == 29:                           # stuck: hardly moved in 30 steps
				if q.distance_to(up[maxi(0, up.size() - 30)]) < 0.03: break
		if not ok: continue
		up.append(st)
		out.append(up)
		if out.size() >= n: break
	return out

## onto the rock's surface (its own, not the sand's: at the foot of the rock the sand is nearer)
func _on_rock(q: Vector3) -> Vector3:
	for k in 4:
		q -= world._bare_normal(q) * world.bare_rock(q)
	q.y = maxf(q.y, 0.0)
	return q

## take station i by way up k
func _use(i: int, k: int) -> void:
	_st = i
	var sd: Dictionary = stations[i]
	station = sd.p; station_n = sd.n
	climb.assign(sd.climbs[k])

## the next station and its way up: usually another one
func _pick_station() -> void:
	var i := _st
	if _force >= 0: i = _force
	elif stations.size() > 1 and rng.randf() < 0.7:
		var taken := {}                        # the stations the other shrimp are on or going to
		for c in world.cleaners:
			if c != self: taken[c._st] = true
		var free := []
		for j in stations.size():
			if j != i and not taken.has(j): free.append(j)
		if not free.is_empty(): i = free[rng.randi() % free.size()]
	_use(i, rng.randi() % (stations[i].climbs as Array).size())
	home = climb[0]; home.y = 0.0
	if world.debug: print("[shrimp] t %.1f off to the %s station, way up %s" % [world.clock, stations[i].name, climb[0]])

# --- behaviour ------------------------------------------------------------------------------------

func _enter(s: String) -> void:
	if at_station and s != "station":
		_down_first()
	match s:
		"walk":
			if not path.is_empty():
				return                         # still on its way somewhere: it carries on
			_down_first()
			var p := home + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * home_radius
			p.y = 0.0
			if world.bare_rock(p) > 0.03:
				_extend_to(p)
		"station":
			if at_station or not path.is_empty():
				return                         # there already, or on its way
			_down_first()
			_pick_station()
			_extend_to(climb[0])
			path.append_array(climb.slice(1))

## if it is up on the rock (sitting there, or partway up or down a climb), the next thing starts
## with the walk back down the climb it is on. (Before, a new plan made while it was up there
## started from where it stood: it walked straight through the water to the next station,
## tipped over by the rock's pull from afar, the user saw it adrift upside down, 2026-12-15.)
func _down_first() -> void:
	if position.y <= 0.01:
		# still on the sand: just drop the part of the way that was going up
		var k := 0
		while k < path.size() and (path[k] as Vector3).y <= 0.01:
			k += 1
		path.resize(k)
		at_station = false
		return
	if climb.is_empty():
		return
	var best := 0
	var bd := 1e9
	for i in climb.size():
		var d := position.distance_to(climb[i])
		if d < bd:
			bd = d
			best = i
	path.clear()
	for i in range(best, -1, -1):
		path.append(climb[i])
	at_station = false
	_release()

## walk on the sand from the end of the current path (or from here) to p
func _extend_to(p: Vector3) -> void:
	var from: Vector3 = path[-1] if not path.is_empty() else position
	if from.y > 0.01:
		return                                 # still on the rock: the climb back down comes first
	# a step at a time toward it, round the rock and the corals at their foot (not through them)
	var q := from
	for k in 600:
		var to := Vector3(p.x - q.x, 0, p.z - q.z)
		if to.length() < 0.01:
			break
		q += to.normalized() * 0.01
		var r: float = world.rock(q + Vector3(0, 0.01, 0))
		if r < 0.02:
			var rn: Vector3 = world.rock_normal(q + Vector3(0, 0.01, 0))
			var h := Vector3(rn.x, 0, rn.z)
			if h.length() > 0.01:
				q += h.normalized() * (0.02 - r)
				var tg := Vector3(-h.z, 0, h.x).normalized()    # along the rock's foot, the way to the goal
				q += tg * (0.006 if tg.dot(to) > 0.0 else -0.006)
		q.y = 0.0
		path.append(q)
	path.append(p)

func available(f: Node3D) -> bool:
	return at_station and (client == null or client == f) and brain.time_left > 6.0

func client_spot(f_bl: float) -> Vector3:
	return station + station_n * (0.45 * f_bl + 0.03) + Vector3(0, 0.01, 0)

func arrive(f: Node3D) -> void:
	if world.debug and client != f: print("[shrimp] t %.1f %s cleans %s on the %s station" % [world.clock, name, f.name, stations[_st].name])
	client = f
func leave(f: Node3D) -> void:
	if client == f: client = null
func _release() -> void: client = null

func _process(delta: float) -> void:
	if world == null:
		return
	delta = minf(delta, 0.1)
	if brain.tick(delta):
		_enter(brain.next(world.night()))
	var spd := float(beh.get("walk_speed", 0.3)) * bl
	_walking = false
	if not path.is_empty():
		var target: Vector3 = path[0]
		var to := target - position
		if to.length() < 0.004:
			path.pop_front()
			if path.is_empty() and position.distance_to(station) < 0.02:
				at_station = true
				if world.debug: print("[shrimp] t %.1f on the %s station" % [world.clock, stations[_st].name])
		else:
			_walking = true
			var step := to.normalized() * minf(to.length(), spd * delta)
			position += step
			var t := step - nrm * step.dot(nrm)
			if t.length_squared() > 1e-10:
				fwd = fwd.slerp(t.normalized(), 1.0 - exp(-6.0 * delta)).normalized()
	var want_n: Vector3 = (surf_normal(position) if position.y > 0.004 or world.bare_rock(position) < 0.01 else Vector3.UP).normalized()
	# (a slerp between nearly equal vectors trips Godot's axis check and logs an error each frame, as in
	# fish.gd: below a hundredth of a degree, just take it)
	nrm = want_n if nrm.angle_to(want_n) < 2e-4 else nrm.slerp(want_n, 1.0 - exp(-8.0 * delta)).normalized()
	if at_station:
		# on the station: head up the rock, facing out a little
		var up_t := Vector3.UP - nrm * Vector3.UP.dot(nrm)
		if up_t.length_squared() > 1e-4:
			fwd = fwd.slerp(up_t.normalized(), 1.0 - exp(-2.0 * delta)).normalized()
	var f := fwd - nrm * fwd.dot(nrm)
	if f.length_squared() < 1e-6: f = nrm.cross(Vector3.RIGHT)
	basis = Basis.looking_at(f.normalized(), nrm, true)
	# it walks a flat floor at y = 0, the gravel has gentle mounds: on the sand, draw it on them
	# (eased out over its first 2 cm up the rock)
	var lift: float = world.sand_y(position.x, position.z) * clampf(1.0 - position.y / 0.02, 0.0, 1.0)
	_model.position = basis.inverse() * Vector3(0, lift, 0)
	# the clip: walking, cleaning a client, or idle
	var clip := "walk" if _walking else ("clean" if client != null or brain.state == "clean" else "idle")
	if clip != _clip:
		_clip = clip
		ap.play(clip, 0.3)
	ap.speed_scale = 1.0
	_label.visible = world.overlay
	if world.overlay:
		_label.position = position + nrm * 0.05
		_label.text = "shrimp\n%s %.0f s%s" % [brain.state, brain.time_left, " +client" if client else ""]
