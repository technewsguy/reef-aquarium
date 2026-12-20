extends MultiMeshInstance3D
## The green chromis school (Phase 5): one MultiMesh (tank/chromis.gdshader swims each body),
## steered as boids: separation, alignment and cohesion with the neighbours, a pull toward the
## school's goal (a point of mid-water that moves on every so often, so the school roams the
## whole tank), and the same rock, glass and height-band avoidance as the single fish. When the
## rock comes between them the school splits round it and re-forms. At night it slows and sinks.
## A big fish swimming at the school startles the fish it comes at: they bolt in a fast C-turn,
## and each neighbour bolts a moment after the one beside it, so the startle ripples through.

const Steer := preload("res://fish/steering.gd")

var world: Node
var beh := {}
var bl := 0.07
var n := 0
var pos: Array[Vector3] = []
var head: Array[Vector3] = []
var spd: Array[float] = []
var phase: Array[float] = []
var sdir: Array[Vector3] = []     # each fish's desired direction, smoothed
var drift: Array[Vector3] = []    # each fish's sideways spacing drift, smoothed
var omega: Array[float] = []      # each fish's turn speed, ramped
var curl: Array[float] = []       # each fish's body bend (rad), into its turns
var scare: Array[float] = []      # s left of each fish's startle (0 = calm)
var scare_age: Array[float] = []  # s since it was startled
var scare_cd: Array[float] = []   # s before it can be startled again
var size: Array[float] = []       # each fish's own size (no two alike)
var gone: Array[bool] = []        # eaten in shark mode (parked out of the way until it comes back)
const LIMBO := Vector3(0, -5, 0)
var flee: Array[Vector3] = []     # which way it bolts
var src: Array[Vector3] = []      # what startled it
const SPREAD_DELAY := 0.07        # s for a startle to pass from one fish to the next (a visible ripple)
var _label: Label3D
var _wave := 0                    # fish startled in the current wave (debug)
var _wave_t := 0.0
var _marker: MeshInstance3D
var goal := Vector3.ZERO
var goal_time := 0.0
var rng := RandomNumberGenerator.new()
var ymin := 0.3
var ymax := 0.7
var _jh: Array[Vector3] = []
var _jp: Array[Vector3] = []

func setup(w: Node, mesh: Mesh, count: int, centre: Vector3, seed_: int) -> void:
	world = w
	beh = world.behavior("green_chromis")
	bl = world.body_length("green_chromis")
	var dep: Array = beh.get("depth", [0.3, 0.7])
	ymin = float(dep[0]); ymax = float(dep[1])
	rng.seed = seed_
	n = count
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	multimesh = mm
	for k in n:
		pos.append(centre + Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.06, 0.06), rng.randf_range(-0.1, 0.1)))
		head.append(Vector3(1, 0, rng.randf_range(-0.3, 0.3)).normalized())
		spd.append(_cruise() * rng.randf_range(0.8, 1.0))
		phase.append(rng.randf())
		sdir.append(head[-1])
		drift.append(Vector3.ZERO)
		omega.append(0.0)
		curl.append(0.0)
		scare.append(0.0); scare_age.append(0.0); scare_cd.append(0.0)
		flee.append(Vector3.ZERO); src.append(Vector3.ZERO)
		size.append(clampf(1.0 + rng.randfn(0.0, 0.08), 0.84, 1.18))
		gone.append(false)
	goal = centre
	_new_goal()
	world.school = self
	_label = world.overlay_label(true)
	add_child(_label)
	_marker = MeshInstance3D.new()
	_marker.mesh = ImmediateMesh.new()
	var mm2 := StandardMaterial3D.new()
	mm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm2.no_depth_test = true
	mm2.vertex_color_use_as_albedo = true
	_marker.material_override = mm2
	_marker.top_level = true
	add_child(_marker)

func centre() -> Vector3:
	var c := Vector3.ZERO
	var k := 0
	for i in n:
		if not gone[i]: c += pos[i]; k += 1
	return c / k if k > 0 else goal

## shark mode: fish i is eaten (hidden, out of the school until it comes back)
func eat(i: int) -> void:
	gone[i] = true
	pos[i] = LIMBO
	scare[i] = 0.0
	multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.0001), LIMBO))

## and back: it swims in at p, heading dir, and finds the school again
func revive(i: int, p: Vector3, dir: Vector3) -> void:
	gone[i] = false
	pos[i] = p; head[i] = dir; sdir[i] = dir
	spd[i] = _cruise()
	drift[i] = Vector3.ZERO; omega[i] = 0.0; curl[i] = 0.0
	scare_cd[i] = 2.0

## startle the fish within r of p (the nearest one if none is that close); it spreads from there
func startle(p: Vector3, r := 0.12, by := "") -> void:
	var best := -1; var bd := 1e9
	for i in n:
		if gone[i]: continue
		var d := pos[i].distance_to(p)
		if d < r: _scare(i, p, Vector3.ZERO, by)
		if d < bd: bd = d; best = i
	if best >= 0 and bd < r * 2.0: _scare(best, p, Vector3.ZERO, by)

func _scare(i: int, from: Vector3, along: Vector3, by := "") -> void:
	if scare[i] > 0.0 or scare_cd[i] > 0.0:
		return
	var away := Steer.level((pos[i] - from).normalized())
	if along != Vector3.ZERO:
		away = Steer.level((away + along * 0.8).normalized())   # bolt the way the neighbour did
	flee[i] = away
	src[i] = from
	scare[i] = rng.randf_range(0.7, 1.1)
	scare_age[i] = 0.0
	scare_cd[i] = rng.randf_range(6.0, 9.0)
	if _wave == 0: _wave_t = world.clock
	_wave += 1
	sdir[i] = away
	omega[i] = deg_to_rad(float(beh.get("turn_rate", 200))) * 1.5
	if by != "":
		world.note_startle("green_chromis", pos[i], by)

func _cruise() -> float: return float(beh.get("cruise_speed", 1.5)) * bl

func _new_goal() -> void:
	var g := goal
	for t in 10:
		g = world.random_free(rng, ymin, ymax, 0.10)
		if absf(g.x - goal.x) > 0.5:
			break
	goal = g
	var gt: Array = beh.get("school", {}).get("goal_time", [8, 18])
	goal_time = rng.randf_range(float(gt[0]), float(gt[1]))

func _process(delta: float) -> void:
	if world == null or world.prof.is_empty(): _tick(delta); return
	var t0 := Time.get_ticks_usec()
	_tick(delta)
	world.prof["school"] += Time.get_ticks_usec() - t0

func _tick(delta: float) -> void:
	if world == null:
		return
	delta = minf(delta, 0.1)
	goal_time -= delta
	var centre := centre()
	if goal_time <= 0.0 or centre.distance_to(goal) < 0.12:
		_new_goal()
	var night: float = world.night()
	var sch: Dictionary = beh.get("school", {})
	var sep_r := float(sch.get("separation_cm", 6)) / 100.0
	var nb_r := float(sch.get("neighbour_cm", 18)) / 100.0
	var w_coh := float(sch.get("cohesion", 1.0))
	var w_ali := float(sch.get("alignment", 1.0))
	var turn_rate := deg_to_rad(float(beh.get("turn_rate", 200)))
	var accel := float(beh.get("accel", 3)) * bl
	var cruise := _cruise() * lerpf(1.0, 0.45, night)
	var lo := lerpf(ymin, 0.12, night); var hi := lerpf(ymax, 0.40, night)
	var burst := float(beh.get("burst_speed", 6)) * bl
	# a big fish swimming at the school startles the fish it comes at
	for t in world.fish:
		if t.bl < 2.0 * bl or t.speed < 0.09:
			continue
		for i in n:
			if scare[i] == 0.0 and scare_cd[i] == 0.0 and world.threatens(t, pos[i], bl):
				if rng.randf() < 0.4:
					_scare(i, t.position, Vector3.ZERO, t.species)
				else:
					scare_cd[i] = 3.0                 # it saw the tang coming and let it pass
	for i in n:
		scare_cd[i] = maxf(0.0, scare_cd[i] - delta)
		if scare[i] > 0.0:
			scare[i] = maxf(0.0, scare[i] - delta)
			scare_age[i] += delta
	for i in n:
		if gone[i]: continue
		var p := pos[i]
		var sep := Vector3.ZERO; var ali := Vector3.ZERO; var coh := Vector3.ZERO
		var cnt := 0
		for j in n:
			if j == i: continue
			var d := p - pos[j]
			var l := d.length()
			if l < nb_r:
				ali += head[j]; coh += pos[j]; cnt += 1
				if l < sep_r and l > 1e-4:
					sep += d / l * (sep_r - l) / sep_r
				# the startle spreads: a neighbour bolting a moment ago sets this one off
				if scare[j] > 0.0 and scare_age[j] > SPREAD_DELAY and scare_age[j] < 0.45 and l < nb_r * 0.8:
					_scare(i, src[j], head[j])
		var dir := head[i]
		if cnt > 0:
			dir += (ali / cnt) * w_ali * 0.8
			dir += ((coh / cnt) - p).normalized() * w_coh * 0.6
		dir += sep * 1.0
		dir += (goal - p).normalized() * 0.5
		var push := Steer.avoid_rock(world, p, head[i], spd[i], bl)
		push += Steer.walls(world, p, 0.06)
		push += Steer.band(p.y, lo, hi)
		var scared := scare[i] > 0.0
		if scared:
			dir = flee[i] * 3.0 + sep               # bolt: the school's pull is forgotten for a moment
		dir = (dir + push).normalized()
		sdir[i] = sdir[i].slerp(dir, 1.0 - exp(-delta / (0.06 if scared else 0.35))).normalized() if sdir[i].dot(dir) > -0.95 else dir
		dir = sdir[i]
		var rate := turn_rate * (0.4 + 0.6 * clampf(spd[i] / maxf(1e-4, cruise), 0.0, 1.0))
		if scared: rate = turn_rate * 2.2
		var y0 := Steer.yaw(head[i])
		var tr := Steer.turn_smooth(head[i], dir, omega[i], rate, delta, 0.04 if scared else 0.15)
		head[i] = tr[0]; omega[i] = tr[1]
		var yr := wrapf(Steer.yaw(head[i]) - y0, -PI, PI) / maxf(delta, 1e-4)
		curl[i] = lerpf(curl[i], clampf(yr * float(beh.get("bend", 0.65)), -1.1, 1.1), 1.0 - exp(-delta / 0.1))
		# a fish that falls behind speeds up a little; one ahead eases off
		var catch_up := clampf((centre - p).dot(head[i]) * 3.0, -0.3, 0.4)
		var want := cruise * (1.0 + catch_up) * (0.5 + 0.5 * clampf(head[i].dot(dir.normalized()), 0.0, 1.0))
		if push.length() > 0.8: want = maxf(want, cruise * 0.6)
		var acc := accel
		if scared:
			want = burst * (0.5 + 0.5 * clampf(scare[i] / 0.8, 0.0, 1.0))
			acc = accel * 6.0
		spd[i] = move_toward(spd[i], lerpf(spd[i], want, 1.0 - exp(-delta / (0.1 if scared else 0.5))), acc * delta)
		p += head[i] * spd[i] * delta
		drift[i] = drift[i].lerp(sep * 2.4 * bl, 1.0 - exp(-delta / 0.5))
		p += drift[i] * delta                     # personal space, kept directly (turning alone stacks them up)
		var dr: float = world.rock(p)
		if dr < 0.3 * bl: p += world.rock_normal(p) * (0.3 * bl - dr) * minf(1.0, 8.0 * delta)
		p.x = clampf(p.x, -world.W * 0.5 + 0.03, world.W * 0.5 - 0.03)
		p.z = clampf(p.z, -world.D * 0.5 + 0.03, world.D * 0.5 - 0.03)
		p.y = clampf(p.y, 0.03, world.H - 0.03)
		var reach := 1.3 * bl + 0.01
		for j in n:                               # bodies never cross (the audit's check)
			if j != i and p.distance_squared_to(pos[j]) < reach * reach:
				p += Steer.body_gap(p, head[i], bl * size[i], pos[j], head[j], bl * size[j]) * minf(1.0, 5.0 * delta)   # (gently: the school's spacing does most)
		for t in world.fish:                      # and a chromis gives way to the others entirely
			var rt: float = 0.6 * (bl * 1.2 + t.bl) + 0.01
			if p.distance_squared_to(t.position) < rt * rt:
				p += 2.0 * Steer.body_gap(p, head[i], bl * size[i], t.position, t.heading, t.bl) * minf(1.0, 12.0 * delta)
		p = Steer.keep_body(world, p, head[i], bl * size[i], delta, dr < bl + 0.02)
		pos[i] = p
		# the tail: about 1.4 beats per body length, never below 1 beat/s (pectoral sculling)
		var hz := maxf(spd[i] / bl * float(beh.get("tail_beat_per_bl", 1.43)), 1.0)
		phase[i] = fmod(phase[i] + hz * delta, 1.0)
		var sweep := clampf(0.5 + spd[i] / maxf(1e-4, _cruise()) * 0.6, 0.5, 1.5)
		multimesh.set_instance_transform(i, Transform3D(Basis.looking_at(head[i], Vector3.UP, true).scaled_local(Vector3.ONE * size[i]), p))
		multimesh.set_instance_custom_data(i, Color(phase[i], sweep, curl[i], 0))
		if world.jitter_secs > 0.0:
			if _jh.size() < 2 * n:
				_jh.append(head[i]); _jh.append(head[i]); _jp.append(p); _jp.append(p)
			else:
				world.record("green_chromis", absf(head[i].angle_to(_jh[2 * i + 1]) - _jh[2 * i + 1].angle_to(_jh[2 * i])),
					(p - 2.0 * _jp[2 * i + 1] + _jp[2 * i]).length())
				_jh[2 * i] = _jh[2 * i + 1]; _jh[2 * i + 1] = head[i]; _jp[2 * i] = _jp[2 * i + 1]; _jp[2 * i + 1] = p
	if _wave > 0:
		var calm := true
		for i in n: if scare[i] > 0.0: calm = false
		if calm:
			if world.debug: print("[wave] t %.1f  %d of %d chromis bolted" % [_wave_t, _wave, n])
			_wave = 0
	_overlay(centre)

## where a startle is under way within r of p (the thing that set it off), or INF
func scared_near(p: Vector3, r: float) -> Vector3:
	for i in n:
		if scare[i] > 0.0 and scare_age[i] < 0.3 and pos[i].distance_to(p) < r:
			return src[i]
	return Vector3.INF

func _overlay(c: Vector3) -> void:
	var on: bool = world.overlay
	_label.visible = on
	_marker.visible = on
	if not on:
		return
	var sc := 0
	for i in n: if scare[i] > 0.0: sc += 1
	_label.position = c + Vector3(0, 0.08, 0)
	_label.modulate = Color(1, 0.55, 0.45) if sc > 0 else Color.WHITE
	_label.text = "green chromis x%d\nschool %.0f s%s" % [n, goal_time, ("  startled %d" % sc) if sc > 0 else ""]
	var im: ImmediateMesh = _marker.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var col := Color(1, 0.9, 0.2)
	im.surface_set_color(col); im.surface_add_vertex(c)
	im.surface_set_color(col); im.surface_add_vertex(goal)
	var r := 0.015
	for a in [Vector3(r, 0, 0), Vector3(0, r, 0), Vector3(0, 0, r)]:
		im.surface_set_color(col); im.surface_add_vertex(goal - a)
		im.surface_set_color(col); im.surface_add_vertex(goal + a)
	for i in n:
		if scare[i] > 0.0:
			var rc := Color(1, 0.4, 0.3)
			im.surface_set_color(rc); im.surface_add_vertex(pos[i])
			im.surface_set_color(rc); im.surface_add_vertex(pos[i] + flee[i] * 0.05)
	im.surface_end()
