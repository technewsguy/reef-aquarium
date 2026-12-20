extends Node3D
## The zebra moray (Phase 5): lives in the cave, a tunnel through the left pier with the mouth at
## the front and a back entrance. Its long body always lies along a path (fish/moray_body.gd):
## each spine bone where the head passed a moment before, so it snakes in and out like a real eel
## and its tail stays where its route left it (out of the back entrance after a tour).
## States (species.yaml):
## - lurk: head out of the cave mouth, breathing (the lurk clip keeps the jaw moving);
## - retreat: backs into the cave out of sight along its path, then comes out again;
## - trip (rare, more at night): one of
##   - peek: out onto the sand, a look about, then backing in the same way;
##   - arch: out, a loop through the arch to the back, and home through the back entrance;
##   - tour: the whole length of the tank along the bottom in front, round the end, back along
##     behind the rocks, and home through the back entrance;
##   - figure8: the tour, but back through the arch to the front, round the left end of the tank
##     and home through the back entrance: a figure 8 of the tank crossing at the arch.
##   Each trip has its own route (fish/moray_route.gd keeps the body off the rock, corals and the
##   anemone) and mood: calm, curious, or now and then excited, rushing in surges with a big
##   swimming wave. Small fish near its head take fright.
## Its home path (the tail out of the back) is planned on a worker thread at the start; until then
## the model sits in its rest pose.

const Brain := preload("res://fish/brain.gd")
const Body := preload("res://fish/moray_body.gd")
const Route := preload("res://fish/moray_route.gd")
const BACK := 0.14                 # m: how far in it goes to be out of sight
const MOODS := {                   # base speed m/s, swimming wave m (at the tail), route wiggle, chance
	"calm": [0.05, 0.012, 0.4, 0.40],
	"curious": [0.085, 0.02, 0.7, 0.42],
	"excited": [0.20, 0.034, 1.2, 0.18],
}
const KINDS := {"peek": 0.25, "arch": 0.2, "tour": 0.2, "figure8": 0.15, "den": 0.2}
# "den": its second hiding place, the low passage under the right-hand rock (user 2026-12-15): in
# from the back, the body along the passage, the head at its front mouth, lurking a while; then on
# out of the front, round the left end and home through the back
var _den := Vector3.INF            # the den's mouth, in the tank (planned with the trip)
var _h_den := -1.0                 # the head's place on the path there
var _den_in := 0.0                 # how far it has backed into the passage (from the shark)
var _den_done := false
var _den_flee := false             # bitten there: out, shark or no shark
const B := Vector3(-0.98, 0.07, -0.25)     # just outside the cave's back entrance

var world: Node
var rng := RandomNumberGenerator.new()
var brain
var ap: AnimationPlayer
var model: Node3D
var _snap := 0.0                   # s left of a snap at the shark (shark mode)
var _snap_cd := 0.0
var frozen := false                # the layout editor: no trips, it just takes up its home pose
var _in := 0.0                     # 0 lurking at the mouth .. 1 back in the cave
var _label: Label3D
var _body: SkeletonModifier3D
var _router
var _task := -1
var _job := ""                     # what the worker thread is doing: "home", "trip"
var _prng := RandomNumberGenerator.new()   # the worker thread's own
var _xf := Transform3D.IDENTITY             # this node's transform, for the worker thread
var _route := PackedVector3Array()
var _on_path := false              # the body follows _body.path (from the first home path on)
var _h_home := 0.0                 # the head's place on the path when lurking
var _trip := ""                    # "", "plan", "out", "pause", "back"
var _kind := ""
var _mood := "calm"
var _base := 0.05
var _amp := 0.012
var _phi := 0.0
var _h1 := 0.0
var _t := 0.0
var _v := 0.0
var _rest_t := 0.0
# shark mode: BITES bites kill it (each sends it off on an excited dash); dead, it lies where it
# died with cartoon crosses on its eyes until the shark has gone and the fish come back
const BITES := 10
const EYES := [Vector3(0.0159, 0.0087, 0.3276), Vector3(-0.0159, 0.0087, 0.3276)]   # (the model's eye centres, blender/moray.py)
const EYE_R := 0.0046
var hits := 0
var dead := false
var _excite := false                # the next trip goes excited (bitten while one was being planned)
var _xs: Array[Node3D] = []
var _die_at := -1.0                # --moray-die T: the tenth bite at T (debug)
var _force_trip := -1.0            # --moray-trip T [kind] [mood] (debug)
var _force_kind := ""
var _force_mood := ""

func setup(w: Node, m: Node3D, seed_: int) -> void:
	world = w
	world.moray = self
	model = m
	rng.seed = seed_
	add_child(model)
	ap = model.find_children("*", "AnimationPlayer", true, false)[0]
	for n in ap.get_animation_list():
		ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	ap.play("lurk")
	ap.seek(rng.randf() * 4.0, true)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).extra_cull_margin = 1.5     # the bones carry the body far from its rest
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	_body = SkeletonModifier3D.new()
	_body.set_script(Body)
	_body.holder = self
	_body.influence = 0.0
	sk.add_child(_body)
	_body.head_rest()                      # (worked out here, on the main thread)
	brain = Brain.new(world.behavior("zebra_moray"), rng)
	brain.next(0.0)
	brain.state = "lurk"
	_label = world.overlay_label(false)
	add_child(_label)
	_label.position = Vector3(0, 0.08, 0.35)
	var args := OS.get_cmdline_user_args()
	var di := args.find("--moray-die")
	if di >= 0 and di + 1 < args.size(): _die_at = float(args[di + 1])
	var i := args.find("--moray-trip")
	if i >= 0 and i + 1 < args.size():
		_force_trip = float(args[i + 1])
		for a in args.slice(i + 2, i + 4):
			if KINDS.has(a): _force_kind = a
			if MOODS.has(a): _force_mood = a
	_xf = transform
	_prng.seed = rng.randi()
	_job = "home"
	Route.cancel = false
	_task = WorkerThreadPool.add_task(_plan_home)

## the tank is closing: stop the planning on the worker thread and wait for it (a task still running
## after the scene is freed crashed the process on exit)
func _exit_tree() -> void:
	Route.cancel = true
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _head_tank() -> Vector3:
	return _xf * (_body.head_rest()[0] as Vector3)

## where the head is, in the tank (for a camera to follow)
func follow_point() -> Vector3:
	if _on_path:
		return transform * (_body.at(_body.h) as Vector3)
	return transform * (_body.head_rest()[0] as Vector3)

func _process(delta: float) -> void:
	if world == null:
		return
	delta = minf(delta, 0.1)
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _job == "home": _home_ready()
		elif _job == "trip":
			if dead: _trip = ""                   # (a trip planned just before it died: it stays put)
			else: _begin_trip()
		_job = ""
	if frozen:                                     # the layout editor: still, lurking at home
		if _on_path:
			_body.h = _h_home
			_body.influence = 1.0
			_body.wave_amp = 0.0015
			model.position = Vector3.ZERO
			_play("lurk")
		return
	if _die_at > 0.0 and world.clock >= _die_at:
		_die_at = -1.0; hits = BITES - 1; bitten()
	if dead:
		_body.wave_amp = lerpf(_body.wave_amp, 0.0, 1.0 - exp(-3.0 * delta))
		_label.visible = world.overlay
		if world.overlay: _label.text = "zebra moray\ndead"
		return
	if _force_trip > 0.0 and world.clock >= _force_trip and _on_path and _trip == "":
		_force_trip = -1.0
		brain.state = "trip"; brain.time_left = 999.0
	if _trip == "" and brain.tick(delta):
		brain.next(world.night())
		if world.shark != null and brain.state == "trip":
			brain.state = "lurk"                   # (it stays home while the shark is about)
		if brain.state == "trip" and not _on_path:
			brain.state = "lurk"                   # (no trips until the home path is ready)
	if brain.state == "trip" and _trip == "" and _in < 0.001 and _task < 0:
		_trip = "plan"
		brain.time_left = 999.0
		_prng.seed = rng.randi()
		_xf = transform
		_job = "trip"
		_task = WorkerThreadPool.add_task(_plan_trip)
	if _trip != "" and _trip != "plan":
		_trip_step(delta)
	else:
		var want := 1.0 if brain.state == "retreat" else 0.0
		var moving := absf(want - _in) > 0.01
		_in = move_toward(_in, want, delta / (2.5 if want > _in else 3.0))
		var back := BACK * smoothstep(0.0, 1.0, _in)
		if _on_path:
			_body.h = _h_home - back
			_body.influence = minf(1.0, _body.influence + delta / 1.5)
			model.position = model.position.lerp(Vector3.ZERO, minf(1.0, delta * 2.0))
		else:
			model.position = Vector3(0, 0, -back)
		var clip := "lurk"
		if moving: clip = "retreat" if want > _in else "swim"
		# shark mode: the shark's head near the cave mouth: a snap at it (a jab out, jaws working)
		if world.shark != null and _snap <= 0.0 and _snap_cd <= 0.0 and _in < 0.1:
			var sh: Node3D = world.shark
			if (sh.position + sh.heading * 0.27).distance_to(follow_point()) < 0.2:
				_snap = 0.4; _snap_cd = 2.5
				if world.debug: print("[moray] t %.1f snaps at the shark" % world.clock)
		_snap_cd = maxf(0.0, _snap_cd - delta)
		if _snap > 0.0:
			_snap = maxf(0.0, _snap - delta)
			var hp: Vector3 = _body.at(_body.h) if _on_path else (_body.head_rest()[0] as Vector3)
			var hb: Vector3 = _body.at(_body.h - 0.06) if _on_path else hp - Vector3(0, 0, 0.06)
			model.position = (hp - hb).normalized() * 0.035 * sin(PI * (1.0 - _snap / 0.4))
			_play("lurk", 5.0)
		else:
			_play(clip)
		_body.wave_amp = lerpf(_body.wave_amp, 0.004 if moving else 0.0015, 1.0 - exp(-2.0 * delta))
		_body.wave_phase += delta * (0.6 if moving else 0.15) * (-1.0 if want > _in else 1.0)
	_label.visible = world.overlay
	if world.overlay:
		_label.text = "zebra moray\n%s%s" % [brain.state, (" %s %s %s %.2f m/s" % [_kind, _mood, _trip, _v]) if _trip != "" else " %.0f s" % brain.time_left]

func _play(clip: String, rate := 1.0) -> void:
	if ap.current_animation != clip:
		ap.play(clip, 0.5)
	ap.speed_scale = rate

# --- paths --------------------------------------------------------------------------------------

## behind + the route (tank space, from the head on), resampled at STEP, in this node's space
func _compose(behind: PackedVector3Array, route: PackedVector3Array) -> PackedVector3Array:
	var pts := behind.duplicate()
	var inv := transform.affine_inverse()
	var carry := 0.0
	var a: Vector3 = pts[pts.size() - 1]
	for i in range(1, route.size()):
		var b := inv * route[i]
		var l := a.distance_to(b)
		if l < 1e-6: continue
		var u := Body.STEP - carry
		while u <= l:
			pts.append(a.lerp(b, u / l))
			u += Body.STEP
		carry = l - (u - Body.STEP)
		a = b
	return pts

## the stretch of the current path behind the head (where the body lies), STEP apart
func _behind() -> PackedVector3Array:
	var pts := PackedVector3Array()
	var s: float = _h_home - (_body.length + 0.25)
	while s < _h_home - 1e-6:
		pts.append(_body.at(s))
		s += Body.STEP
	pts.append(_body.at(_h_home))
	return pts

## worker thread: the router, then the home path (from behind the rock in through the back entrance)
func _plan_home() -> void:
	_router = Route.new(world)
	var S := _head_tank()
	var r := _prng
	for t in 4:
		var from := Vector3(r.randf_range(-0.75, -0.55), 0.05, r.randf_range(-0.26, -0.22))
		_route = _router.route([from, B, S], r.randi(), 0.3, false)
		if _route.size() > 3: return

func _home_ready() -> void:
	if _route.size() < 4:
		if world.debug: print("[moray] no home path; it stays in its rest pose")
		return
	# straight on behind the route's start for the rest of the body
	var inv := transform.affine_inverse()
	var p0 := inv * _route[0]
	var d0 := (inv * _route[1] - p0).normalized()
	var behind := PackedVector3Array()
	var s: float = _body.length + 0.25
	while s > 0.0:
		behind.append(p0 - d0 * s)
		s -= Body.STEP
	behind.append(p0)
	var pts := _compose(behind, _route)
	pts[pts.size() - 1] = inv * _head_tank()
	_body.path = pts
	_h_home = (pts.size() - 1) * Body.STEP
	_body.h = _h_home - BACK * smoothstep(0.0, 1.0, _in)
	_body.room = Callable(_router, "clear_at")
	_on_path = true
	if world.debug or "--moray-tail" in OS.get_cmdline_user_args():
		var lo := Vector3.INF; var hi := -Vector3.INF
		var s0: float = _h_home - _body.length
		for k in range(maxi(0, int(s0 / Body.STEP)), pts.size()):
			var q := transform * pts[k]
			lo = lo.min(q); hi = hi.max(q)
		print("[moray] t %.1f home path ready (%.2f m); body spans %s .. %s" % [world.clock, Route.length(_route), lo, hi])

## worker thread: pick the kind of trip and its mood, and plan its route
func _plan_trip() -> void:
	var r := _prng
	var want := _force_kind
	if want == "":
		var x := r.randf()
		for k in KINDS:
			x -= KINDS[k]
			if x <= 0.0: want = k; break
		if want == "": want = "peek"
	_mood = _force_mood
	if _mood == "":
		var x := r.randf()
		for m in MOODS:
			x -= MOODS[m][3]
			if x <= 0.0: _mood = m; break
		if _mood == "": _mood = "calm"
	_force_kind = ""; _force_mood = ""
	var mv: Array = MOODS[_mood]
	_base = mv[0] * r.randf_range(0.85, 1.15); _amp = mv[1]; _phi = r.randf() * TAU
	_route = PackedVector3Array()
	for kind in [want, want, want, want, "arch", "peek"]:
		var route: PackedVector3Array = _router.route(_waypoints(kind, r), r.randi(), mv[2])
		var l: float = Route.length(route)
		if route.size() > 3 and (kind != "peek" or (l >= 0.30 and l <= 0.80)):
			_route = route
			_kind = kind
			return

func _waypoints(kind: String, r: RandomNumberGenerator) -> Array:
	var S := _head_tank()
	var E := Vector3(r.randf_range(-0.78, -0.66), 0.05, r.randf_range(0.10, 0.20))      # out of the mouth
	var ax := r.randf_range(-0.58, -0.46)
	var AF := Vector3(ax, r.randf_range(0.05, 0.08), r.randf_range(0.12, 0.18))           # the arch, front
	var AB := Vector3(ax + r.randf_range(-0.04, 0.04), r.randf_range(0.05, 0.08), r.randf_range(-0.20, -0.16))
	var low := func() -> float: return r.randf_range(0.04, 0.07)                    # (at the sand: never mid-water)
	var pts: Array = [S]
	match kind:
		"peek":
			pts.append(Vector3(r.randf_range(-0.88, -0.52), r.randf_range(0.04, 0.09), r.randf_range(0.04, 0.24)))
			return pts
		"arch":
			pts.append_array([E, AF, AB, Vector3(r.randf_range(-0.85, -0.72), 0.05, -0.25), B, S])
			return pts
		"den":
			var mx := r.randf_range(0.60, 0.74)
			_den = Vector3(mx, 0.05, 0.03)
			pts.append_array([E, AF, AB])
			pts.append(Vector3(r.randf_range(-0.1, 0.2), r.randf_range(0.04, 0.08), r.randf_range(-0.25, -0.21)))
			pts.append_array([Vector3(mx, 0.05, -0.25), Vector3(mx, 0.05, -0.12), _den,
				Vector3(mx + r.randf_range(-0.05, 0.05), 0.05, r.randf_range(0.17, 0.22))])   # (out of the front)
			pts.append(Vector3(r.randf_range(0.0, 0.3), low.call(), r.randf_range(0.12, 0.24)))
			pts.append(Vector3(r.randf_range(-0.85, -0.75), 0.05, r.randf_range(0.20, 0.24)))   # past the cave mouth
			pts.append(Vector3(-1.24, 0.05, r.randf_range(0.05, 0.15)))                     # round the left end
			pts.append(Vector3(-1.24, 0.05, -0.18))
			pts.append_array([B, S])
			return pts
	pts.append(E)
	var n := r.randi_range(2, 4)
	for k in n:                                                                        # along the front
		pts.append(Vector3(lerpf(-0.4, 1.0, (k + r.randf_range(0.2, 0.8)) / n), low.call(), r.randf_range(0.04, 0.24)))
	pts.append(Vector3(1.2, 0.05, r.randf_range(0.0, 0.2)))                             # round the right end
	pts.append(Vector3(1.2, 0.05, -0.22))
	if kind == "tour":
		n = r.randi_range(2, 3)
		for k in n:                                                                    # back along behind the rocks
			pts.append(Vector3(lerpf(0.9, -0.6, (k + r.randf_range(0.2, 0.8)) / n), r.randf_range(0.04, 0.09), r.randf_range(-0.25, -0.20)))
		pts.append_array([B, S])
	else:                                                                              # figure8
		n = r.randi_range(1, 2)
		for k in n:
			pts.append(Vector3(lerpf(0.9, 0.0, (k + r.randf_range(0.2, 0.8)) / n), r.randf_range(0.04, 0.09), r.randf_range(-0.25, -0.20)))
		pts.append_array([AB, AF])                                                     # through the arch to the front
		pts.append(Vector3(r.randf_range(-0.85, -0.75), 0.05, r.randf_range(0.20, 0.24)))   # past the cave mouth
		pts.append(Vector3(-1.24, 0.05, r.randf_range(0.05, 0.15)))                     # round the left end
		pts.append(Vector3(-1.24, 0.05, -0.18))
		pts.append_array([B, S])
	return pts

# --- the trip ----------------------------------------------------------------------------------

func _begin_trip() -> void:
	if _route.size() < 4:
		if world.debug: print("[moray] t %.1f no route" % world.clock)
		_trip = ""
		brain.next(world.night())
		return
	var behind := _behind()
	var h0 := (behind.size() - 1) * Body.STEP
	var pts := _compose(behind, _route)
	if _kind != "peek":
		pts[pts.size() - 1] = transform.affine_inverse() * _head_tank()
	_body.path = pts
	_h_home = h0
	_body.h = h0
	_h1 = (pts.size() - 1) * Body.STEP
	_trip = "out"
	_t = 0.0
	_v = 0.0
	_rest_t = 0.0
	_h_den = -1.0; _den_done = false; _den_in = 0.0; _den_flee = false
	if _kind == "den" and _den != Vector3.INF:
		var bd := 1e9
		for i in range(behind.size(), pts.size()):
			var d: float = (transform * pts[i]).distance_to(_den)
			if d < bd: bd = d; _h_den = i * Body.STEP
		if bd > 0.06: _h_den = -1.0                # (the route never got to it: just the swim)
	if _excite:
		_excite = false
		_set_mood("excited")
	if world.debug:
		print("[moray] t %.1f %s, %s, %.2f m at %.2f m/s" % [world.clock, _kind, _mood, _h1 - h0, _base])
		var top := 0.0; var hi := 0
		for q in _route:
			top = maxf(top, q.y)
			if q.y > 0.10: hi += 1
		print("[moray] route: highest %.2f m, %d%% above 10 cm" % [top, 100 * hi / maxi(1, _route.size())])
		var run := []
		for q in _route:
			if q.y > 0.10: run.append(q)
			elif run.size() > 0:
				print("[moray]   high stretch x %.2f..%.2f z %.2f..%.2f, top %.2f" % [run[0].x, run[-1].x, run[0].z, run[-1].z, run.map(func(v): return v.y).max()])
				run = []

## how fast it wants to go now: the mood's speed, in surges when excited, slowing to stop at the end
func _want_v(left: float) -> float:
	var t: float = world.clock
	var m := 1.0 + 0.25 * sin(0.6 * t + _phi)
	if _mood == "excited":
		m = 0.55 + 0.9 * pow(maxf(0.0, sin(1.4 * t + _phi)), 0.6) + 0.2 * sin(3.1 * t)
	return _base * m * clampf(left / (0.06 + _base * 0.8), 0.12, 1.0)

func _trip_step(delta: float) -> void:
	_t += delta
	var b := _body
	var acc := _base * (2.5 if _mood == "excited" else 1.0)
	var rate := clampf(_v / maxf(_base, 0.01), 0.3, 1.6) * (1.8 if _mood == "excited" else 1.0)
	b.influence = 1.0
	match _trip:
		"out":
			var stop_at := _h1 if (_h_den < 0.0 or _den_done) else _h_den
			var left: float = stop_at - b.h
			var want := _want_v(left)
			if _h_den >= 0.0 and not _den_done and left < 0.002:
				_trip = "den"; _t = 0.0; _v = 0.0
				brain.time_left = rng.randf_range(25.0, 70.0) * (0.3 if _mood == "excited" else 1.0)
				if world.debug: print("[moray] t %.1f in the den at %s for %.0f s" % [world.clock, transform * b.at(b.h), brain.time_left])
				return
			if _kind != "peek" and _mood != "excited":
				# now and then it stops to look about on the way
				if _rest_t > 0.0:
					_rest_t -= delta; want = 0.0
				elif left > 0.8 and b.h - _h_home > 0.5 and rng.randf() < 0.025 * delta:
					_rest_t = rng.randf_range(2.0, 5.0)
			_v = move_toward(_v, want, acc * delta)
			b.h = minf(_h1, b.h + _v * delta)
			_play("lurk" if _v < 0.01 else "swim", 1.0 if _v < 0.01 else rate)
			if left < 0.002:
				_t = 0.0
				if _kind == "peek":
					_trip = "pause"
					brain.time_left = rng.randf_range(4.0, 10.0) * (0.4 if _mood == "excited" else 1.0)
				else:
					_h_home = _h1                     # home through the back: the tail stays out behind
					_end_trip()
					return
		"den":                                     # lurking in the second cave; backs in from the shark
			var sh: Node3D = world.shark
			var near: bool = not _den_flee and sh != null and (sh.position + sh.heading * 0.27).distance_to(transform * b.at(b.h)) < 0.25
			_den_in = move_toward(_den_in, 0.10 if near else 0.0, delta / (1.2 if near else 4.0))
			b.h = _h_den - _den_in
			_v = 0.0
			_play("lurk")
			if _t >= brain.time_left and _den_in < 0.005:
				_den_done = true; _trip = "out"; _t = 0.0
		"pause":                                   # looks about, breathing
			_v = move_toward(_v, 0.0, acc * delta)
			_play("lurk")
			if _t >= brain.time_left: _trip = "back"; _t = 0.0
		"back":
			var left: float = b.h - _h_home
			_v = move_toward(_v, _want_v(left) * 0.75, acc * delta)
			b.h = maxf(_h_home, b.h - _v * delta)
			_play("retreat", rate)
			if left < 0.002:
				_end_trip()
				return
	# the swimming wave: bigger and quicker the faster it goes, a slow ripple when still
	var k := clampf(_v / maxf(_base, 0.01), 0.0, 1.4)
	b.wave_amp = lerpf(b.wave_amp, _amp * (0.25 + 0.75 * k), 1.0 - exp(-2.0 * delta))
	b.wave_phase += delta * (0.2 + _v / Body.WAVE_LEN * 1.4) * (-1.0 if _trip == "back" else 1.0)
	if (_trip == "out" or _trip == "back") and _v > 0.01:
		world.startle_at(transform * b.at(b.h), 0.16 if _mood == "excited" else 0.09)   # small fish near its head take fright

func _set_mood(m: String) -> void:
	_mood = m
	_base = float(MOODS[m][0]) * rng.randf_range(0.9, 1.1); _amp = MOODS[m][1]

## shark mode: what the jaws can reach (the head and the front of the body, in the tank), none while
## it is back in the cave or dead
func bite_points() -> Array:
	if dead or _in > 0.3: return []
	if not _on_path: return [follow_point()]
	var out := []
	for k in [0.0, 0.05, 0.10, 0.16, 0.22, 0.28]:
		if _body.h - k >= 0.0: out.append(transform * (_body.at(_body.h - k) as Vector3))
	return out

## bitten by the shark: an excited dash about the tank (even with the shark there), or, the tenth
## time, dead. True when this bite killed it
func bitten() -> bool:
	if dead: return false
	hits += 1
	if hits >= BITES:
		_die()
		return true
	_snap = 0.0
	if _trip in ["out", "pause", "back", "den"]:
		_set_mood("excited")
		if _trip == "pause": _trip = "back"; _t = 0.0
		if _trip == "den": brain.time_left = 0.0; _den_flee = true   # (out of the den, now)
	elif _trip == "plan":
		_excite = true
	elif _on_path:
		_excite = true
		brain.state = "trip"; brain.time_left = 999.0
	if world.debug: print("[moray] t %.1f bitten (%d of %d), excited" % [world.clock, hits, BITES])
	return false

func _die() -> void:
	dead = true
	_snap = 0.0
	_excite = false
	_v = 0.0
	ap.pause()                              # (the body and jaw stay as they were)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var head := sk.find_bone("spine.00")
	var att := BoneAttachment3D.new()
	att.bone_name = "spine.00"
	sk.add_child(att)
	var inv := sk.get_bone_global_rest(head).affine_inverse()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.96, 0.95, 0.9)     # (white: black crosses were lost on its dark head)
	for e: Vector3 in EYES:
		var out := Vector3(signf(e.x), 0.30, 0.15).normalized()   # (where each eye looks: out, up, a little forward)
		var x := Node3D.new()
		att.add_child(x)
		var c: Vector3 = e + out * EYE_R * 1.0
		var up := Vector3.UP - out * out.dot(Vector3.UP)
		x.transform = inv * Transform3D(Basis.looking_at(-out, up.normalized()), c)
		for ang in [PI / 4.0, -PI / 4.0]:
			var bar := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.0042, EYE_R * 4.2, 0.002)
			bm.material = mat
			bar.mesh = bm
			bar.rotation = Vector3(0, 0, ang)
			x.add_child(bar)
	_xs.append(att)
	world.startle_at(follow_point(), 0.2, "shark")
	if world.debug: print("[moray] t %.1f dead at %s" % [world.clock, follow_point()])

## the shark has gone: it comes to, and back home if it died out of the cave
func revive() -> void:
	if not dead: return
	dead = false
	hits = 0
	for x in _xs: x.queue_free()
	_xs.clear()
	ap.play()
	_set_mood("calm")
	if _trip in ["out", "pause"]:
		_trip = "back"; _t = 0.0; _v = 0.0
	if world.debug: print("[moray] t %.1f comes to" % world.clock)

func _end_trip() -> void:
	_v = 0.0
	_trip = ""
	_body.h = _h_home
	brain.state = "lurk"
	brain.time_left = rng.randf_range(15.0, 40.0)
