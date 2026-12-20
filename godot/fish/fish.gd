extends Node3D
## One free-swimming fish (Phase 5): brain -> goal -> steering -> body. The model (an imported
## fish GLB, facing +Z) is a child; this node's transform is the fish's.
## The states it knows (fish/brain.gd picks them by the weights in species.yaml):
## - cruise: laps across the tank to a far point of open water, at cruise speed;
## - wander: short trips to nearby open water, slower;
## - hover: nearly still, the pectoral fins sculling;
## - graze: to a spot on a rock face the camera sees, facing it, pecking in and out;
## - rest: still for the night, against the rock (or on the sand for bottom dwellers);
## home-zone fish (home set by the tank):
## - home: short trips about the home point, within home_radius_cm;
## - nestle: down into the anemone's tentacles, wriggling (clownfish);
## - dart: a quick burst to another point of the home zone;
## - pick: hop a few cm along the bottom, stop, pick (mandarin);
## - hide: a dart to a crevice low in the rock near home, tucked in against it;
## - burrow: back tail first down its burrow, stay hidden, peek out head first, come up (firefish:
##   also its cover when startled, and where it sleeps);
## - visit: to the cleaner shrimp's station, hovering nose-in while it cleans (fish/shrimp.gd).
## chases (started by fish/world.gd now and then, by day):
## - chase: after another fish, close behind it, fast;
## - flee: away from its chaser, to open water far from it, picking a new way every second.
## Startle: a fish twice its size swimming at a small fish makes it flinch away (a fast C-turn)
## and take cover: the firefish backing down its burrow, the clownfish into the anemone, the gramma
## against the arch. At night everything moves more slowly. The eyes (fish/eye_look.gd) glance
## at nearby fish, the camera, or whatever startled them.

const Brain := preload("res://fish/brain.gd")
const Steer := preload("res://fish/steering.gd")
const Loco := preload("res://fish/locomotion.gd")
const SpineBend := preload("res://fish/spine_bend.gd")
const EyeLookS := preload("res://fish/eye_look.gd")
const Dorsal := preload("res://fish/dorsal.gd")
const CURRENT := Vector3(1.0, 0.0, 0.35)       # the tank's flow (as the anemone sways in it)

var species := ""
var world: Node
var beh := {}
var bl := 0.1                      # body length (m)
var rng := RandomNumberGenerator.new()
var brain
var loco
var heading := Vector3(0, 0, 1)
var speed := 0.0                   # m/s
var goal := Vector3.ZERO
var goal_speed := 0.0              # m/s
var face := Vector3.ZERO           # when not zero: the way to face on arrival
var arrived := false
var ymin := 0.1
var ymax := 0.7
var home := Vector3.INF            # home-zone fish: the centre of their zone
var home_radius := 0.3
var nestle_point := Vector3.INF    # clownfish: down in the anemone
var partner: Node3D                # clownfish: the other of the pair
var size := 1.0                    # this fish's own size (no two quite alike); set before setup
var rival: Node3D                  # chase: the fish it is after; flee: the fish after it
var _free := Vector3.INF           # where it slides to when wedged
var _stuck := 0.0                  # s its centre has been inside the rock or a coral
var _repick := 0.0                 # flee: s until it picks a new way to run
var _spot := []                    # [point, normal] for graze and rest
var _t := 0.0                      # time in the current state's arrival (pecks, wriggles, hops)
var _bank := 0.0
var _yaw_prev := 0.0
var _yaw_rate := 0.0
var _up := Vector3.UP
var _dir := Vector3(0, 0, 1)       # the desired direction, smoothed (fish have inertia)
var _omega := 0.0                  # turn speed (rad/s), ramped
var _spine: SkeletonModifier3D     # curls the body into turns (fish/spine_bend.gd)
var _turn_now := 0.0               # signed turn rate (rad/s), lightly smoothed, for the bend
var _panic := 0.0                  # s left of a startle's flinch: fast turn, fast start
var _scare_cd := 0.0               # s before it can be startled again
var _eyes: SkeletonModifier3D
var _look_t := 0.0                 # s until the eyes pick something new to look at
var _marker: MeshInstance3D        # overlay: the goal, and a line to it
var _model: Node3D
var _belly := -1.0                 # m below its centre the body reaches (from the mesh, at first use)
var _top := -1.0                   # m above its centre its back and dorsal fin reach (the same)
var _label: Label3D
# the firefish (user 2026-12-18): hovering over its burrow, its long dorsal, the burrow itself
var hole := Vector3.INF            # its burrow's mouth in the sand (set by the tank; else under home)
var _dorsal                        # fish/dorsal.gd, for a dorsal_flag species
var _hp := 0.0                     # the head raised while hovering (rad)
var _hold := 0.0                   # s to hold still over the burrow before the next move
var _snap := false                 # the move is a snap at drifting food
var _bphase := 0                   # burrow: 0 going to it, 1 backing down, 2 hidden, 3 peeking, 4 coming up
var _bwait := 0.0
var _bt := 0.0
var _bfast := false                # frightened: in fast
var _bpitch := 0.0
var _rival_t := 0.0                # s until it next looks for a rival over its burrow
var _jh := [Vector3.ZERO, Vector3.ZERO]   # the last two headings and positions, for --jitter
var _jp := [Vector3.ZERO, Vector3.ZERO]

func setup(w: Node, sp: String, model: Node3D, pos: Vector3, dir: Vector3, seed_: int, home_ := Vector3.INF) -> void:
	world = w
	species = sp
	beh = world.behavior(sp)
	rng.seed = seed_
	bl = world.body_length(sp) * size
	var dep: Array = beh.get("depth", [0.1, 0.7])
	ymin = float(dep[0]); ymax = float(dep[1])
	home = home_
	home_radius = float(beh.get("home_radius_cm", 30)) / 100.0
	model.scale *= size
	# level_deg (species.yaml): a model built nose-up is turned level (+ = nose down); the firefish
	# mesh sat 14 deg nose-up, which with the swim pitch on top stood it almost on its tail
	model.rotate_x(deg_to_rad(float(beh.get("level_deg", 0.0))))
	add_child(model)
	_model = model
	loco = Loco.new()
	loco.setup(model, beh)
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if sks.size() > 0:
		_spine = SkeletonModifier3D.new()
		_spine.set_script(SpineBend)
		sks[0].add_child(_spine)
		if sks[0].find_bone("eye.L") >= 0:
			_eyes = EyeLookS.new()
			sks[0].add_child(_eyes)
	position = pos
	heading = Steer.level(dir.normalized())
	speed = float(beh.get("cruise_speed", 1.0)) * bl * 0.3
	_yaw_prev = Steer.yaw(heading)
	if beh.get("dorsal_flag", false):
		_dorsal = Dorsal.new()
		if not _dorsal.setup(model, rng): _dorsal = null
	brain = Brain.new(beh, rng)
	world.fish.append(self)
	_enter(brain.next(world.night()))
	if true:                               # the tuning overlay (F3), hidden until asked for
		_marker = MeshInstance3D.new()
		_marker.mesh = ImmediateMesh.new()
		var mm := StandardMaterial3D.new()
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mm.no_depth_test = true
		mm.vertex_color_use_as_albedo = true
		_marker.material_override = mm
		_marker.top_level = true
		_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_marker)
		_label = world.overlay_label(true)
		add_child(_label)

## slower at night: the reef's day fish idle about in the dark
func _cruise() -> float: return float(beh.get("cruise_speed", 1.0)) * bl * lerpf(1.0, 0.55, world.night())
func _burst() -> float: return float(beh.get("burst_speed", 4.0)) * bl
func _turn_rate() -> float: return deg_to_rad(float(beh.get("turn_rate", 150)))
func _accel() -> float: return float(beh.get("accel", 2.0)) * bl * (5.0 if _panic > 0.0 else 1.0)
func _bottom() -> bool: return ymax < 0.15
func _hoverer() -> bool: return beh.get("archetype", "") == "burrow_hoverer" and home != Vector3.INF

## the firefish: a spot to hover at, just over its burrow
func _hover_spot() -> Vector3:
	return world.random_free(rng, maxf(ymin, home.y - 0.025), minf(ymax, home.y + 0.03), 0.6 * bl, home, 0.07)

## its burrow's mouth
func _burrow_mouth() -> Vector3:
	var h := hole if hole != Vector3.INF else Vector3(home.x, 0.0, home.z)
	h.y = float(world.sand_y(h.x, h.z))
	return h

## hidden in its burrow, or on the way down (shark mode: safe there)
func in_burrow() -> bool:
	return brain.state == "burrow" and _bphase >= 1

## a point of free water in the home zone (or anywhere, for fish without one)
func _home_point(clear: float) -> Vector3:
	if home == Vector3.INF:
		return world.random_free(rng, ymin, ymax, clear, position, 0.35)
	var lo := maxf(ymin, home.y - home_radius * 0.5)
	var hi := minf(ymax, home.y + home_radius * 0.6)
	return world.random_free(rng, lo, hi, clear, home, home_radius)

var _cleaner: Node3D                # the cleaner shrimp this fish is visiting (or last visited)
## the shrimp to visit: the nearest one that is free on its station (else the nearest)
func _pick_cleaner() -> Node3D:
	var best: Node3D = null
	var bd := INF
	for free in [true, false]:
		for c in world.cleaners:
			if free and not c.available(self): continue
			var d: float = position.distance_to(c.station)
			if d < bd: bd = d; best = c
		if best: return best
	return world.cleaner

func _enter(s: String) -> void:
	if _cleaner and s != "visit":
		_cleaner.leave(self)
	if s == "visit":
		_cleaner = _pick_cleaner()
	if s != "chase" and s != "flee":
		rival = null
	arrived = false
	face = Vector3.ZERO
	_spot = []
	_t = 0.0
	match s:
		"cruise":
			var p: Vector3 = position
			for t in 10:
				p = world.random_free(rng, ymin, ymax, 1.2 * bl)
				if absf(p.x - position.x) > 0.8:
					break
			goal = p
			goal_speed = _cruise()
		"wander":
			if _hoverer():                    # (the firefish keeps to its own patch)
				goal = _home_point(0.6 * bl)
				goal_speed = _cruise() * 0.5
			else:
				goal = world.random_free(rng, ymin, ymax, 1.0 * bl, position, 0.35)
				goal_speed = _cruise() * 0.6
		"hover":
			goal = position + heading * 0.3 * bl
			goal_speed = 0.0
		"home":
			if _hoverer():                    # to a spot over the burrow, gently
				goal = _hover_spot()
				goal_speed = _cruise() * 0.35
				_snap = false
			else:
				goal = _home_point(0.6 * bl)
				goal_speed = _cruise() * 0.5
		"burrow":
			if home == Vector3.INF:
				_switch("hover"); return
			_bfast = _panic > 0.0 or world.shark != null
			var m := _burrow_mouth()
			_bphase = 0
			goal = m + Vector3.UP * (0.45 * bl + 0.012)
			goal_speed = _burst() * 0.6 if _bfast else _cruise() * 0.5
			# frightened close by: straight back down it, no turning round first
			if _bfast and position.distance_to(goal) < 0.15:
				_bphase = 1
				_bpitch = 0.0
		"dart":
			goal = _home_point(0.6 * bl)
			goal_speed = _burst()
		"nestle":
			if nestle_point == Vector3.INF:
				_switch("home"); return
			goal = nestle_point + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 0.015
			goal_speed = _cruise() * 0.5
		"pick":
			_hop()
		"visit":
			var c: Node3D = _cleaner
			if c == null or not c.available(self):
				_switch("home" if home != Vector3.INF else "wander"); return
			goal = c.client_spot(bl)
			goal_speed = _cruise() * 0.6
		"chase":
			goal = rival.position
			goal_speed = _burst() * 0.5
		"flee":
			goal = _flee_point()
			goal_speed = _burst() * 0.55
			_repick = 1.0
		"hide":
			if home == Vector3.INF:
				_switch("hover"); return
			_spot = world.rock_spot(rng, home, maxf(home_radius, 0.2), 0.015, true)
			if _spot.is_empty():
				_switch("home"); return
			goal = _spot[0] + _spot[1] * 0.4 * bl
			goal_speed = _burst() * 0.6
		"graze", "rest":
			if s == "rest" and _bottom():
				goal = Vector3(position.x, 0.012, position.z)
				goal_speed = _cruise() * 0.5
				return
			var low := s == "rest"
			var near: Vector3 = home if home != Vector3.INF else position + Vector3(0, -0.1 if low else 0.0, 0)
			# a spot with room for the whole body: in a hollow the rock round about can be nearer
			# than the spot's own rock (the clipping audit: tangs rested with their tails in it)
			for t in 6:
				_spot = world.rock_spot(rng, near, home_radius if home != Vector3.INF else 0.5, 0.04 if low else 0.10, true)
				if _spot.is_empty(): break
				goal = _spot[0] + _spot[1] * (0.7 if low else 0.55) * bl + Vector3(0, 0.3 * bl if _spot[1].y > -0.5 else 0.0, 0)
				if world.rock(goal) > (0.55 if low else 0.45) * bl: break
			if _spot.is_empty():
				_switch("home" if home != Vector3.INF else "wander"); return
			goal_speed = _cruise() * (0.4 if low else 0.6)

func _switch(s: String) -> void:
	brain.state = s
	_enter(s)

## chases: world.gd pairs a chaser with the fish it goes after
func can_chase() -> bool:
	return _panic == 0.0 and not brain.state in ["rest", "hide", "visit", "chase", "flee", "burrow"]

func start_chase(t: Node3D, secs: float) -> void:
	rival = t
	brain.state = "chase"; brain.time_left = secs
	_enter("chase")

func start_flee(c: Node3D, secs: float) -> void:
	rival = c
	brain.state = "flee"; brain.time_left = secs
	_enter("flee")
	if _eyes:
		_eyes.look_target = _eye_point(c.position)
		_look_t = 1.0

## open water away from the chaser: the farthest of a few points ahead of it
func _flee_point() -> Vector3:
	if rival == null:
		return world.random_free(rng, ymin, ymax, 1.0 * bl, position, 0.4)
	var away := (position - rival.position)
	away.y *= 0.3
	away = away.normalized() if away.length() > 1e-3 else heading
	var best := position + away * 0.3
	var far := -1.0
	for t in 8:
		var p: Vector3 = world.random_free(rng, ymin, ymax, 1.0 * bl, position + away * 0.75, 0.45)
		var d := p.distance_to(rival.position) - 0.5 * absf((p - position).normalized().dot(-away) - 1.0)
		if d > far: far = d; best = p
	return best

## something big came at it from `from`: flinch away, then take cover (by species)
func startle(from: Vector3, by := "") -> void:
	if _scare_cd > 0.0 or in_burrow():
		return
	_scare_cd = rng.randf_range(8.0, 14.0)
	var cover := ""
	if brain.states.has("burrow") and home != Vector3.INF:
		cover = "burrow"                            # firefish: backing down its burrow
	elif brain.states.has("hide"):
		cover = "hide"
	elif nestle_point != Vector3.INF:
		cover = "nestle"                            # clownfish: into the anemone
	elif beh.get("belly_to_rock", false):
		cover = "rest"                              # gramma: against the arch
	if cover == "":
		if by != "shark":
			return                                  # (the mandarin trusts its slime; tangs fear nothing here)
		# ...but a shark landing in the tank sends everything darting away (shark mode's splash)
		world.note_startle(species, position, by)
		_panic = 1.0
		_dir = Steer.level((position - from).normalized())
		_omega = _turn_rate() * 1.5
		goal_speed = _burst()
		return
	world.note_startle(species, position, by)
	_panic = 0.6
	var away := Steer.level((position - from).normalized())
	_dir = away                                     # the flinch: no easing into this one
	_omega = _turn_rate() * 1.5
	_switch(cover)
	goal_speed = _burst()
	brain.time_left = rng.randf_range(3.0, 7.0)
	if _eyes:
		_eyes.look_target = _eye_point(from)
		_look_t = 1.5
	if partner and partner.has_method("startle"):
		partner.startle(from, species)              # the pair go together

## shark mode (app/shark_mode.gd): while the shark is in the tank, the clownfish keep to their
## anemone, the gramma and firefish to their holes, and the rest flee when it comes near (small
## fish also take fright as it swims at them, through world.threatens, as from any big fish)
func _fear() -> void:
	var sh: Node3D = world.shark
	var d := position.distance_to(sh.position)
	if nestle_point != Vector3.INF:
		if brain.state != "nestle": _switch("nestle")
	elif home != Vector3.INF and species != "mandarin_dragonet":
		var cover := "burrow" if brain.states.has("burrow") else "hide"
		if brain.state != cover and _panic == 0.0: _switch(cover)
	elif d < 0.75 and not (brain.state == "flee" and rival == sh):
		start_flee(sh, 2.5)

## shark mode: eaten (gone until it comes back)
func eat() -> void:
	visible = false
	set_process(false)
	world.fish.erase(self)

## and back: it swims in at p, heading dir
func revive(p: Vector3, dir: Vector3) -> void:
	position = p
	heading = Steer.level(dir.normalized())
	_dir = heading
	speed = _cruise()
	_yaw_prev = Steer.yaw(heading)
	visible = true
	set_process(true)
	if not world.fish.has(self): world.fish.append(self)
	_switch("cruise" if beh.get("states", {}).has("cruise") else brain.next(world.night()))

## mandarin: the next short hop along the bottom
func _hop() -> void:
	var c: Vector3 = home if home != Vector3.INF else position
	for t in 12:
		var a := heading.rotated(Vector3.UP, rng.randf_range(-1.2, 1.2))
		var p := position + Vector3(a.x, 0, a.z).normalized() * rng.randf_range(0.04, 0.10)
		p.y = 0.014
		if p.distance_to(c) > home_radius:
			p = c + (p - c).limit_length(home_radius * 0.8)
			p.y = 0.014
		if world.rock(p) > 0.02 and absf(p.x) < world.W * 0.5 - 0.05 and p.z > 0.06 and p.z < world.D * 0.5 - 0.04:
			goal = p
			goal_speed = _cruise()
			arrived = false
			return
	goal = Vector3(c.x, 0.014, c.z)
	goal_speed = _cruise()

## how far below its centre the body reaches (fins too), level, in the tank's metres
func _measure_belly() -> float:
	var low := 0.0
	var high := 0.0
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		var xf := mi.transform
		var n := mi.get_parent()
		while n != null and n != self:
			if n is Node3D: xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var f := mi.mesh.get_faces()
		for i in range(0, f.size(), maxi(1, f.size() / 600)):
			low = minf(low, (xf * f[i]).y)
			high = maxf(high, (xf * f[i]).y)
	_top = high
	if world and world.debug: print("[fish] %s %s belly %.1f mm, top %.1f mm" % [species, name, -low * 1000.0, high * 1000.0])
	return -low

func _process(delta: float) -> void:
	if world == null or world.prof.is_empty(): _tick(delta); return
	var t0 := Time.get_ticks_usec()
	_tick(delta)
	world.prof["fish"] += Time.get_ticks_usec() - t0

func _tick(delta: float) -> void:
	if world == null:
		return
	delta = minf(delta, 0.1)
	_panic = maxf(0.0, _panic - delta)
	_scare_cd = maxf(0.0, _scare_cd - delta)
	if brain.state == "burrow" and _bphase >= 1:
		_burrow_tick(delta)                     # down it, hidden, peeking: moved by hand
		_look(delta)
		return
	if brain.tick(delta):
		_enter(brain.next(world.night()))
	if world.shark != null: _fear()
	if _scare_cd == 0.0 and bl < 0.10:
		for t in world.fish:
			if t != self and world.threatens(t, position, bl):
				if rng.randf() < 0.5: startle(t.position, t.species)
				else: _scare_cd = 3.0
				break
		# fear is catching: chromis bolting close by set it off too
		if _scare_cd == 0.0 and world.school:
			var s: Vector3 = world.school.scared_near(position, 0.18)
			if s != Vector3.INF:
				startle(s, "green_chromis")
	_think(delta)
	_look(delta)
	_move(delta)

func _think(delta: float) -> void:
	var d := position.distance_to(goal)
	var st: String = brain.state
	_t += delta
	var reach := maxf(1.2 * bl, 0.02)
	if _hoverer() and st in ["home", "burrow"]: reach = 0.012   # (small moves: arrive where it meant)
	if not arrived and d < reach:
		arrived = true
		_t = 0.0
		if _hoverer() and st == "home":
			# hold still there, into the current; a snap at food is over quickly
			goal_speed = 0.0
			_hold = rng.randf_range(0.3, 0.8) if _snap else rng.randf_range(2.5, 7.0)
			_snap = false
			return
		if st == "burrow":
			_bphase = 1                   # over the hole: back down into it
			_bpitch = 0.0
			return
		match st:
			"cruise", "wander", "home":
				_enter(st)            # on to the next point until the state ends
				return
			"dart":
				_switch("home"); return
			"visit":
				var c: Node3D = _cleaner
				if c == null or not c.available(self):
					_switch("home" if home != Vector3.INF else "wander"); return
				c.arrive(self)
				var n: Vector3 = c.station_n
				face = -Vector3(n.x, 0, n.z).normalized()
				if face.length_squared() < 0.5: face = Vector3(heading.x, 0, heading.z).normalized()
			"hide":
				if not _spot.is_empty():
					var hn: Vector3 = _spot[1]
					face = Vector3(-hn.z, 0, hn.x).normalized()
				if face.length_squared() < 0.5: face = Vector3(heading.x, 0, heading.z).normalized()
			"graze", "rest":
				if not _spot.is_empty():
					var n: Vector3 = _spot[1]
					face = -Vector3(n.x, 0, n.z).normalized() if st == "graze" else Vector3(-n.z, 0, n.x).normalized()
				if face.length_squared() < 0.5: face = Vector3(heading.x, 0, heading.z).normalized()
	match st:
		"chase":
			if rival == null or not is_instance_valid(rival) or rival.brain.state != "flee":
				brain.time_left = minf(brain.time_left, 0.0)
			else:
				goal = rival.position + rival.heading * rival.speed * 0.5    # where it is heading
				goal_speed = _burst() * 0.5
				arrived = false
		"flee":
			_repick -= delta
			if _repick <= 0.0 or position.distance_to(goal) < 0.15:
				goal = _flee_point()
				_repick = rng.randf_range(1.2, 2.0)
			arrived = false
			if rival == null or not is_instance_valid(rival) or rival.brain.state != "chase":
				brain.time_left = minf(brain.time_left, 0.6)
		"graze":
			if arrived:
				var p: Vector3 = _spot[0]; var n: Vector3 = _spot[1]
				var k := 0.30 + 0.25 * (0.5 + 0.5 * cos(_t * TAU / 1.3))
				goal = p + n * k * bl + Vector3(0, 0.3 * bl, 0)
				goal_speed = _cruise() * 0.35
		"rest", "hover":
			if arrived or st == "hover": goal_speed = 0.0
		"nestle":
			if arrived and _t > 0.7:           # wriggle about among the tentacles
				_t = 0.0
				goal = nestle_point + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.5), rng.randf_range(-1, 1)) * 0.018
				goal_speed = _cruise() * 0.6
				arrived = false
		"pick":
			if arrived:
				goal_speed = 0.0
				if _t > rng.randf_range(1.2, 3.0):
					_hop()
		"hide":
			if arrived:
				goal_speed = 0.0
		"visit":
			if arrived:
				goal = _cleaner.client_spot(bl)
				goal_speed = _cruise() * 0.2      # holds still by the shrimp, fins sculling
			elif _cleaner and not _cleaner.available(self):
				_switch("home" if home != Vector3.INF else "wander")
	# firefish face into the current while hovering at home
	if species == "firefish_goby" and st == "home":
		face = CURRENT.normalized()
	if _hoverer() and st == "home":
		if arrived and _t > _hold:
			arrived = false
			_t = 0.0
			if rng.randf() < 0.45:
				# a snap at something drifting by: a quick little lunge forward and up
				var f := Vector3(heading.x, 0, heading.z).normalized()
				goal = position + f * rng.randf_range(0.022, 0.04) + Vector3.UP * rng.randf_range(-0.004, 0.012)
				goal.y = clampf(goal.y, ymin, ymax)
				goal_speed = _burst() * 0.3
				_snap = true
			else:
				goal = _hover_spot()          # a small shift of place
				goal_speed = _cruise() * 0.3
		# its patch: another firefish (not its mate) hanging over the burrow is chased off
		_rival_t -= delta
		if _rival_t <= 0.0:
			_rival_t = 0.6
			for o in world.fish:
				if o == self or o == partner or o.species != species or not is_instance_valid(o): continue
				if o.position.distance_to(home) < 0.10 and o.brain.state != "burrow" and o.can_chase() and can_chase():
					start_chase(o, rng.randf_range(0.8, 1.5))
					o.start_flee(self, 1.6)
					break

func _move(delta: float) -> void:
	var to := goal - position
	var dist := to.length()
	var want_dir := to / dist if dist > 1e-4 else heading
	var want_speed := goal_speed * clampf(dist / (2.0 * bl), 0.0, 1.0)
	# close to the goal the direction to it swings fast: keep the heading instead of chasing it
	if dist < 1.5 * bl:
		want_dir = heading.slerp(want_dir, clampf(dist / (1.5 * bl), 0.0, 1.0)).normalized()
	if face != Vector3.ZERO:
		# turn to face it gradually as the goal nears (a switch would flick the fish round)
		var fw := 1.0 if (arrived or goal_speed == 0.0) else clampf(1.0 - (dist - 1.0 * bl) / (2.0 * bl), 0.0, 1.0)
		want_dir = want_dir.slerp((face + to * 4.0).normalized(), fw).normalized()
	if goal_speed == 0.0 and face == Vector3.ZERO:
		want_dir = heading
		want_speed = 0.06 * bl * (1.0 if dist > 0.5 * bl else 0.0)
	var push := Vector3.ZERO
	var close: bool = brain.state in ["graze", "visit", "rest", "nestle", "hide", "pick"] and dist < 4.0 * bl
	var near_home: bool = (home != Vector3.INF and brain.state in ["nestle", "hide", "rest", "pick"]) or \
		(brain.state == "visit" and position.distance_to(goal) < 3.0 * bl)
	if not near_home or brain.state == "pick":
		var av := Steer.avoid_rock(world, position, heading, speed, bl, close)
		# over the coral tops near the top of its band: go round, not up to the surface
		if av.y > 0.0 and position.y > ymax - 0.06:
			var hz := Vector3(av.x, 0, av.z)
			av = hz.normalized() * av.length() if hz.length() > 0.05 * av.length() else Vector3(av.x, av.y * 0.2, av.z)
		push += av
	push += Steer.walls(world, position, 0.05 + bl * 0.5, minf(0.05 + bl * 0.5, maxf(0.004, ymin * 0.6)))
	push += Steer.separation(self, world.fish, position, bl)
	if brain.state in ["cruise", "wander", "hover", "home", "dart", "chase", "flee"]:
		push += Steer.band(position.y, ymin, ymax)
	if partner and brain.state in ["home", "dart"]:
		var pd := partner.position - position
		if pd.length() > 0.07: push += pd.normalized() * 0.5
	var dir := (want_dir + push).normalized()
	var tau := 0.08 if _panic > 0.0 else 0.35
	_dir = _dir.slerp(dir, 1.0 - exp(-delta / tau)).normalized() if _dir.dot(dir) > -0.95 else dir
	dir = _dir
	var rate := _turn_rate() * (0.35 + 0.65 * clampf(speed / maxf(1e-4, _cruise()), 0.0, 1.0))
	if _panic > 0.0: rate = _turn_rate() * 2.0
	# max_pitch_deg (species.yaml): climbs and dives held shallower than the usual 20 deg (the
	# firefish, in its thin band over the sand, otherwise bobbed up and down at the limit); the
	# wanted direction is capped, so the turn itself stays shallow
	var mp: float = deg_to_rad(float(beh.get("max_pitch_deg", 0.0)))
	if mp > 0.0: dir = _cap_pitch(dir, mp)
	var tr := Steer.turn_smooth(heading, dir, _omega, rate, delta, 0.04 if _panic > 0.0 else 0.15)
	heading = tr[0]; _omega = tr[1]
	if mp > 0.0 and absf(heading.y) > sin(mp):
		# a wide turn can arc above the cap: eased back under it, not snapped (a snap is a twitch)
		heading = heading.slerp(_cap_pitch(heading, mp), 1.0 - exp(-delta / 0.25)).normalized()
	var sharp := clampf(heading.dot(dir.normalized()), 0.0, 1.0)
	want_speed *= 0.4 + 0.6 * sharp
	if push.length() > 0.8:
		want_speed = maxf(want_speed, _cruise() * 0.4)
	# speed eases toward the target (no sudden changes), within the species' acceleration
	var eased := lerpf(speed, want_speed, 1.0 - exp(-delta / 0.4))
	speed = move_toward(speed, eased, _accel() * delta)
	position += heading * speed * delta
	var dr: float = world.rock(position)
	var keep := 0.15 * bl if close else 0.3 * bl
	if dr < keep and not near_home:
		position += (world.rock_normal(position) * (keep - dr) * minf(1.0, 8.0 * delta)).limit_length(Steer.FIX_SPEED * delta)   # eased out, not snapped
	# the centre kept 3 cm off the glass and the surface: eased back from Steer.SOFT before that (a
	# clamp alone snapped a darting fish 6-7 mm in one frame, a skip); the clamp stays as the backstop
	var lim := Vector3(world.W * 0.5 - 0.03, world.H - 0.03, world.D * 0.5 - 0.03)
	var soft := lim - Vector3.ONE * Steer.SOFT
	var back := Vector3(clampf(position.x, -soft.x, soft.x), clampf(position.y, 0.004, soft.y), clampf(position.z, -soft.z, soft.z)) - position
	position += (back * minf(1.0, 10.0 * delta)).limit_length(Steer.FIX_SPEED * delta)
	position.x = clampf(position.x, -lim.x, lim.x)
	position.z = clampf(position.z, -lim.z, lim.z)
	position.y = clampf(position.y, 0.004, lim.y)
	# wedged (a pocket where a coral meets the rock, the pushes out cancel): straight out, and away
	var inside := dr
	if dr < bl: inside = minf(dr, minf(world.rock(position + heading * 0.45 * bl), world.rock(position - heading * 0.4 * bl)))
	if inside < 0.0 and not near_home:
		_stuck += delta
		if _stuck > 0.5:                          # slide out toward open water, at a swim (was 30 cm/s: a skip)
			if _free == Vector3.INF: _free = world.random_free(rng, maxf(ymin, 0.08), ymax, 0.6 * bl, position, 0.3)
			position = position.move_toward(_free, Steer.FIX_SPEED * delta)
			if world.debug and _stuck - delta <= 0.5: print("[stuck] t %.1f %s sliding out to %s" % [world.clock, name, _free])
	else:
		if _stuck > 0.5: _switch(brain.state)     # free: its current activity afresh, with a new goal
		_stuck = 0.0
		_free = Vector3.INF
	for o in world.fish:                          # bodies never cross (the audit's check)
		var reach: float = 0.6 * (bl + o.bl) + 0.01
		if o == self or position.distance_squared_to(o.position) > reach * reach: continue
		if not (o == partner and near_home):
			position += Steer.body_gap(position, heading, bl, o.position, o.heading, o.bl) * minf(1.0, 12.0 * delta)
	if _belly < 0.0: _belly = _measure_belly()
	position = Steer.keep_body(world, position, heading, bl, delta, dr < bl + _top + 0.02, -1.0, _belly, _top)
	# the body: along the heading, banked into turns; belly to the rock for the gramma
	var y := Steer.yaw(heading)
	var yr := wrapf(y - _yaw_prev, -PI, PI) / maxf(delta, 1e-4)
	_yaw_prev = y
	_yaw_rate = lerpf(_yaw_rate, yr, 1.0 - exp(-4.0 * delta))
	# the bend leads the turn (a fish turns by curling), so it follows the turn rate closely
	_turn_now = lerpf(_turn_now, yr, 1.0 - exp(-delta / 0.1))
	if _spine:
		_spine.bend = clampf(_turn_now * float(beh.get("bend", 0.65)), -1.1, 1.1)
	# a slight lean into ordinary turns; none in a startle's flinch (fish stay upright when they bolt)
	var want_bank := 0.0 if _panic > 0.0 or speed > _cruise() * 1.5 else clampf(_yaw_rate * 0.12, -0.2, 0.2)
	_bank = lerpf(_bank, want_bank, 1.0 - exp(-4.0 * delta))
	var want_up := Vector3.UP
	# the gramma turns its belly to the rock, but only when it has settled by it (never in flight),
	# and only so far: tilted at most about 30 degrees, so it never lies on its side
	if beh.get("belly_to_rock", false) and _panic == 0.0 and speed < _cruise() * 0.8:
		var d2: float = world.bare_rock(position)
		if d2 < 2.5 * bl:
			var n: Vector3 = world._bare_normal(position)
			var w := clampf(1.0 - d2 / (2.5 * bl), 0.0, 1.0)
			want_up = Vector3.UP.slerp(n, w).normalized()
			if want_up.angle_to(Vector3.UP) > 0.5:
				want_up = Vector3.UP.slerp(want_up, 0.5 / want_up.angle_to(Vector3.UP)).normalized()
	# (a slerp between nearly equal vectors trips Godot's axis check: below a hundredth of a degree, just take it)
	if _up.angle_to(want_up) < 2e-4: _up = want_up
	else: _up = _up.slerp(want_up, 1.0 - exp(-(4.0 if want_up == Vector3.UP else 1.0) * delta)).normalized()
	var up := (_up - heading * _up.dot(heading))
	if up.length_squared() < 1e-4: up = Vector3.UP
	heading = heading.normalized()
	basis = Basis.looking_at(heading, up.normalized(), true).rotated(heading, _bank)
	# hover_pitch_deg (the firefish): its head a little raised while it hovers, level as it swims
	if beh.has("hover_pitch_deg"):
		var hp: float = deg_to_rad(float(beh.hover_pitch_deg)) * (1.0 - clampf(speed / (0.6 * _cruise()), 0.0, 1.0))
		_hp = lerpf(_hp, hp, 1.0 - exp(-2.0 * delta))
		basis = basis * Basis(Vector3.RIGHT, -_hp)
	if _dorsal: _fin(delta)
	loco.drive(speed / bl, _yaw_rate, delta)
	if world.jitter_secs > 0.0:
		var fwd := basis.z
		if _jh[1] != Vector3.ZERO:
			world.record(species, absf(fwd.angle_to(_jh[1]) - _jh[1].angle_to(_jh[0])), (position - 2.0 * _jp[1] + _jp[0]).length())
			if world.debug and (position - 2.0 * _jp[1] + _jp[0]).length() > 0.002:
				print("[jump] %s %s state %s speed %.3f rock %.3f y %.3f" % [species, name, brain.state, speed, world.rock(position), position.y])
		_jh = [_jh[1], fwd]; _jp = [_jp[1], position]
	_overlay()

## the dorsal: up and flicking as it hovers, raised high to see off a rival, half down as it swims,
## laid back to dart
func _fin(delta: float) -> void:
	var want := 0.3
	var hovering := speed < 0.4 * _cruise() and _panic == 0.0
	if _panic > 0.0 or speed > 1.6 * _cruise(): want = 0.9
	elif brain.state == "chase": want = -0.35
	elif hovering: want = 0.0
	_dorsal.drive(want, hovering, delta, rng)

## the burrow, moved by hand: backing down it tail first (head up), hidden a while, peeking out
## head first, then up into the water over it
func _burrow_tick(delta: float) -> void:
	var m := _burrow_mouth()
	var flat := Vector3(heading.x, 0, heading.z)
	flat = flat.normalized() if flat.length_squared() > 1e-6 else Vector3(0, 0, 1)
	var want_pitch := 0.0
	var fold := 0.9
	match _bphase:
		1:
			want_pitch = deg_to_rad(55.0)
			var v := 0.16 if _bfast else 0.035
			var down := Vector3(m.x, m.y - 0.75 * bl, m.z)
			position = position.move_toward(down, v * delta)
			if position.distance_to(down) < 0.002:
				_bphase = 2
				_bwait = maxf(brain.time_left, 2.0)
				brain.time_left = 1e6
				_model.visible = false
		2:
			want_pitch = deg_to_rad(55.0)
			_bwait -= delta
			if _bwait <= 0.0:
				if world.shark != null or (world.night() > 0.6 and rng.randf() < 0.85):
					_bwait = rng.randf_range(8.0, 20.0)   # (asleep, or the shark about: stays put)
				else:
					_bphase = 3; _bt = 0.0; _bwait = rng.randf_range(2.0, 5.0)
					_model.visible = true
					flat = flat.rotated(Vector3.UP, rng.randf_range(-1.5, 1.5))   # (turned round down there)
		3:
			want_pitch = deg_to_rad(70.0)
			fold = 0.3
			var peek := Vector3(m.x, m.y - 0.22 * bl, m.z)
			position = position.move_toward(peek, 0.02 * delta)
			if position.distance_to(peek) < 0.002:
				_bt += delta
				if _bt > _bwait:
					var scared := world.shark != null
					for o in world.fish:
						if o != self and o.bl > 1.5 * bl and o.position.distance_to(m) < 0.15: scared = true
					if scared:
						_bphase = 1; _bfast = false             # back down again
					else:
						_bphase = 4
		4:
			fold = 0.0
			var up := Vector3(m.x, lerpf(m.y, home.y, 0.6), m.z) + flat * 0.01
			want_pitch = deg_to_rad(70.0) * clampf((up.y - position.y) / maxf(0.01, up.y - m.y), 0.0, 1.0)
			position = position.move_toward(up, 0.035 * delta)
			if position.distance_to(up) < 0.002:
				_bphase = 0
				heading = flat
				_dir = flat
				speed = 0.0
				_hp = deg_to_rad(float(beh.get("hover_pitch_deg", 0.0)))
				_switch("home")
	_bpitch = lerpf(_bpitch, want_pitch, 1.0 - exp(-(10.0 if _bfast else 3.0) * delta))
	heading = flat
	speed = 0.0
	var dir := (flat * cos(_bpitch) + Vector3.UP * sin(_bpitch)).normalized()
	basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else flat, true)
	if _spine: _spine.bend = lerpf(_spine.bend, 0.0, 1.0 - exp(-4.0 * delta))
	if _dorsal: _dorsal.drive(fold, false, delta, rng)
	loco.drive(0.3 if _bphase != 2 else 0.0, 0.0, delta)
	_overlay()

## v with its climb or dive held to at most mp (rad), its compass direction kept
static func _cap_pitch(v: Vector3, mp: float) -> Vector3:
	if absf(v.normalized().y) <= sin(mp): return v
	var hf := Vector3(v.x, 0.0, v.z)
	hf = hf.normalized() if hf.length_squared() > 1e-8 else Vector3(0, 0, 1)
	return (hf * cos(mp) + Vector3.UP * sin(mp) * signf(v.y)).normalized()

## the eyes: every few seconds something new to look at (a fish nearby, the camera, or nothing)
func _look(delta: float) -> void:
	if _eyes == null:
		return
	_look_t -= delta
	if _look_t > 0.0:
		return
	var n: float = world.night()
	_look_t = rng.randf_range(1.5, 4.0) * (1.0 + n)
	_eyes.fixation_max = lerpf(2.5, 4.5, n)          # a sleepier gaze at night
	_eyes.target_chance = 0.35
	var best: Node3D = null
	var bd := 0.35
	for f in world.fish:
		if f != self and f.position.distance_to(position) < bd:
			bd = f.position.distance_to(position); best = f
	if brain.state == "visit" and _cleaner:
		best = _cleaner; _eyes.target_chance = 0.6
	if best == null and world.camera and rng.randf() < 0.4:
		best = world.camera
	_eyes.look_target = best

## a node at a point, for the eyes to look at
var _eye_pt: Node3D
func _eye_point(p: Vector3) -> Node3D:
	if _eye_pt == null:
		_eye_pt = Node3D.new(); _eye_pt.top_level = true; add_child(_eye_pt)
	_eye_pt.global_position = p
	return _eye_pt

## the tuning overlay (F3): species, state, time left and speed over the fish; a line to its goal
func _overlay() -> void:
	var on: bool = world.overlay
	_label.visible = on
	_marker.visible = on
	if not on:
		return
	_label.position = position + Vector3(0, 0.6 * bl + 0.02, 0)
	_label.modulate = Color(1, 0.55, 0.45) if _panic > 0.0 or _scare_cd > 6.0 else Color.WHITE
	_label.text = "%s\n%s %.0f s  %.1f bl/s" % [world.short_name(species), brain.state, brain.time_left, speed / bl]
	var im: ImmediateMesh = _marker.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var c := Color(1, 0.9, 0.2) if not arrived else Color(0.4, 1, 0.5)
	im.surface_set_color(c); im.surface_add_vertex(position)
	im.surface_set_color(c); im.surface_add_vertex(goal)
	var r := 0.012
	for a in [Vector3(r, 0, 0), Vector3(0, r, 0), Vector3(0, 0, r)]:
		im.surface_set_color(c); im.surface_add_vertex(goal - a)
		im.surface_set_color(c); im.surface_add_vertex(goal + a)
	if face != Vector3.ZERO:
		im.surface_set_color(Color(0.5, 0.8, 1)); im.surface_add_vertex(position)
		im.surface_set_color(Color(0.5, 0.8, 1)); im.surface_add_vertex(position + face.normalized() * bl)
	im.surface_end()
