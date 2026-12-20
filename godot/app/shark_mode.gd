extends Node
## Shark mode (PLAN.md "Easter egg: shark mode"): move a game controller while the tank shows and a
## player-steered blacktip reef shark (fish/shark.gd) swims in and can eat the other fish.
## - The lure: moving a stick left and right pans the camera along the tank, and each change of
##   direction plays the low strings' two-note figure (E, F, a semitone apart) faster, louder and
##   fuller, like a machine speeding up. After 5 to 7 waggles (a different number each time) it races
##   to a climax and the shark swims in; stop waggling and the music dies away and nothing comes.
##   Controller input never closes the tank (keyboard and mouse still do).
## - When the shark comes in (from the side, within about 2 s) the camera follows it.
## - Controls: left stick steers (in screen terms; it always swims forward). RB targets: the nearest
##   fish, then each tap the next nearest (a ring marks it; with the stick let go the shark turns to
##   it). LT boosts: squeeze to speed toward the target (it steers itself), release to stop; the
##   boost drains a stamina bar that refills. RT bites: tap for one snap, hold to keep biting
##   (Cross / A bites too). Right stick nudges the camera a little.
## - The fish take fright (fish.gd _fear): clownfish into the anemone, gramma and firefish into
##   their holes, tangs flee, the chromis scatter, the garden eels drop, the moray stays home and snaps
##   at the shark if it comes too close. A fish caught goes in a quick chomp with a puff of sand and
##   bubbles and a cloud of blood; a light rumble; a small counter in the corner tallies them.
## - 60 s without controller input, or the PS / Guide button: the shark swims off and the tank goes
##   back to normal. The fish it ate come back one at a time over a couple of minutes, swimming in
##   from the ends of the tank.
## - While the shark is about, the screen is kept on (KWin doesn't count controller input as activity).
## Sound (godot/audio/, sources in SOURCES.md): the strings and the stab when the shark arrives are
## synthesised by tools/synth_shark_audio.py; a bite that misses chomps and a catch crunches
## (chomp.wav, crunch.wav: cut from the user's own recordings).
## Debug: --shark T starts the lure T s in, waggled by the autopilot, which then plays (it hunts the
## nearest fish), for filming without a controller; --shark-for S ends its game after S s (default 40).

const Shark := preload("res://fish/shark.gd")
const ReefLooks := preload("res://tank/looks.gd")
const IDLE_OUT := 60.0             # s without controller input before the shark leaves
const DEAD := 0.25                 # stick dead zone
const Config := preload("res://app/config.gd")

var main: Node3D
var world: Node
var shark: Node3D
var state := "off"                 # off; lure (waggling, the music building); in (swimming in); on (the
                                   # player's); out (leaving)
var eaten := 0                     # this session
var _hits := {}                    # fish (or chromis index): bites it has taken so far
var _dev := -1                     # the controller in use
var _idle := 0.0
var _t := 0.0
var _exit_x := 1.2                 # the end of the tank it leaves by (the one away from the view)
var _locked_out := false           # Guide pressed: it leaves, and controller input waits till it has gone
var _back: Array = []              # what it ate, to come back: a fish node, or a chromis index
var _back_t := 0.0
var _keep_awake := false
var _hud: CanvasLayer
var _label: Label
var _bar: ColorRect
var _bar_bg: ColorRect
var _hud_a := 0.0
var _demo_at := -1.0
var _demo_for := 40.0
var _demo := false
var _rng := RandomNumberGenerator.new()
# the controls: a target (RB), boost (LT), bite (RT)
const TRIG := 0.35                 # a trigger counts as pulled past this
var target = null                  # a fish node, or a chromis index; null: none
var _ring: Sprite3D
var _rt_was := false
var _lt_was := false
var _aiming := false               # RB: turning to face the target (slowed right down)
var _chasing := false              # then LT: on its way to it by itself (boosting while LT is held)
var _hint: Label
var _hint_t := 0.0
var _tp_prev := Vector3.INF
# the lure
var _waggles := 0
var _need := 6                     # waggles before it comes (5 to 7)
var _last_dir := 0
var _lure_idle := 0.0
var _demo_ph := 0.0
var _climax := -1.0                # s since the last waggle set the climax going (-1: not yet)
# the music: a pulse alternating E and F
const SND := "res://audio/"
var _player: AudioStreamPlayer
var _pb: AudioStreamPlaybackPolyphonic
var _snd := {}
var _pulse_iv := 1.0               # s between notes now
var _pulse_target := 1.0
var _pulse_db := -20.0
var _pulse_full := 0.0             # 0..1: how much of the full section plays with the low strings
var _fuel := 0.0                   # s the pulse runs on without a new waggle
var _next_note := 0.0
var _note := 0                     # 0: E, 1: F

func setup(m: Node3D, w: Node) -> void:
	main = m; world = w
	_rng.randomize()
	_keep_awake = bool(Config.active().get("keep_awake", false))
	var args := OS.get_cmdline_user_args()
	var i := args.find("--shark")
	if i >= 0 and i + 1 < args.size(): _demo_at = float(args[i + 1])
	i = args.find("--shark-for")
	if i >= 0 and i + 1 < args.size(): _demo_for = float(args[i + 1])
	_make_hud()
	for k in ["ost_low_E", "ost_low_F", "ost_full_E", "ost_full_F", "ost_stab", "chomp", "crunch", "splash"]:
		_snd[k] = load(SND + k + ".wav")
	_player = AudioStreamPlayer.new()
	var poly := AudioStreamPolyphonic.new()
	poly.polyphony = 32
	_player.stream = poly
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback()

func _exit_tree() -> void:
	if _player: _player.stop()
	_pb = null
	_snd.clear()

func _sound(k: String, db: float, pitch := 1.0) -> void:
	if _pb: _pb.play_stream(_snd[k], 0.0, db, pitch)

func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton and e.pressed:
		if e.button_index == JOY_BUTTON_GUIDE:
			if state == "in" or state == "on": _leave(true)
			elif state == "lure": _lure_end()
			return
		_activity(e.device)
		if e.button_index == JOY_BUTTON_A and (state == "on" or state == "in"): _bite()
		if e.button_index == JOY_BUTTON_RIGHT_SHOULDER and (state == "on" or state == "in"): _next_target()
	elif e is InputEventJoypadMotion and absf(e.axis_value) > DEAD:
		_activity(e.device)

func _activity(dev: int) -> void:
	_dev = dev
	_idle = 0.0
	_demo = false
	if _locked_out: return
	if state == "off": _lure_begin()
	elif state == "out": state = "on"; main.shark_cam = shark; main.pan_hold = false; shark.leaving = false   # back before it left

func _lure_begin() -> void:
	state = "lure"
	_waggles = 0
	_need = _rng.randi_range(5, 7)
	_last_dir = 0
	_lure_idle = 0.0
	_climax = -1.0
	_fuel = 0.0
	_pulse_iv = 1.0; _pulse_target = 1.0; _pulse_db = -20.0; _pulse_full = 0.0
	main.pan_hold = true
	DisplayServer.screen_set_keep_on(true)
	if world.debug: print("[shark] t %.1f lure: %d waggles to bring it" % [world.clock, _need])

## nothing came: the music has died away, the tank carries on
func _lure_end() -> void:
	state = "off"
	_fuel = 0.0
	DisplayServer.screen_set_keep_on(_keep_awake)
	main.resume_pan()
	if world.debug: print("[shark] t %.1f lure given up" % world.clock)

## the stick's left-right (either stick), or the autopilot's waggling
func _stick_x() -> float:
	if _demo: return _demo_x()
	if _dev < 0: return 0.0
	var a := Input.get_joy_axis(_dev, JOY_AXIS_LEFT_X)
	var b := Input.get_joy_axis(_dev, JOY_AXIS_RIGHT_X)
	return a if absf(a) > absf(b) else b

func _demo_x() -> float:
	return 1.0 if sin(_demo_ph) >= 0.0 else -1.0

func _lure(delta: float) -> void:
	if _demo: _demo_ph += delta * PI / lerpf(1.4, 0.6, float(_waggles) / _need)   # (waggling faster)
	var x := _stick_x()
	# the camera goes where the stick points
	if absf(x) > DEAD:
		var reach: float = main.PAN_REACH + 0.1
		main.camera.position.x = clampf(main.camera.position.x + x * 0.4 * delta, -reach, reach)
	var dir := 0
	if absf(x) > 0.55: dir = int(signf(x))
	if dir != 0 and dir != _last_dir and _climax < 0.0:
		_last_dir = dir
		_waggle()
	_lure_idle += delta
	if _climax >= 0.0:
		if _climax > 0.9 and shark == null: _start()
	elif _lure_idle > 5.0:
		_lure_end()

## a change of direction: the figure faster, louder, fuller; the last one sets it racing
func _waggle() -> void:
	_waggles += 1
	_lure_idle = 0.0
	var k := float(_waggles - 1) / maxf(_need - 1, 1)      # 0 at the first, 1 at the last
	_pulse_target = 1.0 * pow(0.3, k)                     # 60 BPM, then quicker each time
	_pulse_db = lerpf(-20.0, -7.0, k)
	_pulse_full = clampf((k - 0.3) / 0.7, 0.0, 1.0)
	if _fuel <= 0.0: _next_note = 0.0                     # (it starts at once)
	_fuel = maxf(_fuel, 2.2 * _pulse_target + 1.2)
	if _waggles >= _need:
		_climax = 0.0
		_fuel = 99.0
	if world.debug: print("[shark] t %.1f waggle %d of %d: a note every %.2f s" % [world.clock, _waggles, _need, _pulse_target])

## the pulse: E, F, E, F ..., the gap closing toward the target (and on the climax, racing)
func _music(delta: float) -> void:
	if _fuel <= 0.0: return
	_fuel -= delta
	if _climax >= 0.0:
		_climax += delta
		_pulse_target = maxf(0.11, 0.3 * pow(0.5, _climax / 1.1))
		_pulse_db = minf(-1.0, -7.0 + _climax * 4.0)
		_pulse_full = 1.0
	_pulse_iv = lerpf(_pulse_iv, _pulse_target, 1.0 - exp(-1.5 * delta))
	_next_note -= delta
	if _next_note > 0.0: return
	_next_note += _pulse_iv
	if _next_note < -0.2: _next_note = 0.0
	var n := "E" if _note == 0 else "F"
	_note = 1 - _note
	var acc := 1.5 if _note == 1 else 0.0                 # (a little weight on the E)
	_sound("ost_low_" + n, _pulse_db + acc)
	if _pulse_full > 0.01: _sound("ost_full_" + n, _pulse_db + acc + linear_to_db(_pulse_full) - 2.0)

## the shark is here: the last hit, and the figure stops
func _arrive() -> void:
	_hint_t = 7.0                                  # the controls, for a few seconds
	_fuel = 0.0
	_climax = -1.0
	_sound("ost_stab", 0.0)

func _start() -> void:
	var model: Node3D = load("res://models/fish/blacktip_reef_shark.glb").instantiate()
	ReefLooks.dress_fish(model, "blacktip_reef_shark")
	shark = Node3D.new()
	shark.set_script(Shark)
	shark.name = "shark"
	main.add_child(shark)
	# dropped in from the surface at a random spot in view, over open water (user, 2026-12-15)
	var cx: float = main.camera.position.x
	var p := Vector3(cx, 0.8, 0.02)
	var tries := 0
	for k in 40:
		tries += 1
		var q := Vector3(clampf(cx + _rng.randf_range(-0.6, 0.6), -1.0, 1.0), 0.8, _rng.randf_range(-0.08, 0.1))
		var clear := true
		for y in [0.76, 0.7]:                     # (over the reef too: it stops falling short of the corals)
			if world.rock(Vector3(q.x, y, q.z)) < 0.08: clear = false
		if clear: p = q; break
	var side := -signf(p.x - cx) if absf(p.x - cx) > 0.05 else (1.0 if _rng.randf() < 0.5 else -1.0)
	shark.setup(world, model, p, Vector3(side, -1.0, 0))
	shark.drop(Vector3(side * 0.25, -1.45, _rng.randf_range(-0.1, 0.1)), Vector3(side, 0, 0.1))
	_splash(p)
	world.shark = shark
	world.fish.append(shark)
	main.shark_cam = shark
	DisplayServer.screen_set_keep_on(true)
	state = "in"
	_t = 0.0
	_idle = 0.0
	_arrive()                                      # (the last hit of the music with the splash)
	if world.debug: print("[shark] t %.1f dropped in at (%.2f, %.2f), camera at %.2f, %d tries" % [world.clock, p.x, p.z, cx, tries])

## it swims off (Guide: at once, and the controller can't call it back till it has gone)
func _leave(quick: bool) -> void:
	if state == "off" or state == "out": return
	state = "out"
	_t = 0.0
	_locked_out = quick
	main.shark_cam = null                      # the camera holds still while it swims off out of view
	main.cam_nudge = Vector2.ZERO
	main.pan_hold = true
	_exit_x = 2.0 if main.camera.position.x < 0.0 else -2.0
	shark.leaving = true
	if world.debug: print("[shark] t %.1f leaving (%s)" % [world.clock, "Guide" if quick else "idle"])

func _end() -> void:
	target = null
	_hits.clear()
	world.fish.erase(shark)
	world.shark = null
	shark.queue_free()
	shark = null
	state = "off"
	_locked_out = false
	DisplayServer.screen_set_keep_on(_keep_awake)
	main.resume_pan()
	_back_t = 8.0
	if world.debug: print("[shark] t %.1f gone; %d eaten, coming back one at a time" % [world.clock, _back.size()])

func _bite() -> void:
	if shark == null or not shark.bite(): return
	get_tree().create_timer(0.22, false).timeout.connect(_catch)    # when the jaws close

## bites to kill: the bigger the fish, the more (a chromis or a firefish one, a tang three; the moray
## its own ten, fish/moray.gd)
func _bites_for(who) -> int:
	if who is int: return 1
	if who == world.moray: return world.moray.BITES
	return 1 + int(who.bl * 100.0 / 9.0)

## the jaws close: the nearest fish within reach of them takes a bite, and is eaten on its last
func _catch() -> void:
	if shark == null: return
	var m: Vector3 = shark.mouth()
	var best = null
	var bd := 1e9
	var mo = world.moray
	var mo_at := Vector3.ZERO
	if mo:
		for q: Vector3 in mo.bite_points():
			var d: float = ((m - q) * Vector3(1, 1, 0.6)).length() - 0.012
			if d < 0.07 and d < bd: bd = d; best = mo; mo_at = q
	for f in world.fish:
		if f == shark or _safe(f): continue
		var d: float = ((m - f.position) * Vector3(1, 1, 0.6)).length() - 0.3 * f.bl
		if d < 0.07 and d < bd: bd = d; best = f
	var s = world.school
	if s:
		for i in s.n:
			if s.gone[i]: continue
			var d: float = ((m - s.pos[i]) * Vector3(1, 1, 0.6)).length() - 0.02
			if d < 0.06 and d < bd: bd = d; best = i
	if best == null:
		_sound("chomp", -5.0, _rng.randf_range(0.95, 1.05))   # (jaws shutting on nothing)
		return
	_sound("crunch", -2.0, _rng.randf_range(0.94, 1.06))  # (a little different each time)
	var where: Vector3
	if mo != null and typeof(best) == TYPE_OBJECT and best == mo:
		_blood(mo_at)
		if _dev >= 0: Input.start_joy_vibration(_dev, 0.5, 0.8, 0.3)
		if mo.bitten():
			_back.append(mo)                       # (it comes to when the shark has gone)
			if typeof(target) == TYPE_OBJECT and target == mo: target = null
			eaten += 1
			_label.text = "Eaten %d" % eaten
			if world.debug: print("[shark] t %.1f killed the moray (%d)" % [world.clock, eaten])
		return
	var hit: int = _hits.get(best, 0) + 1
	if hit < _bites_for(best):                         # bitten, not eaten: it bleeds and bolts
		_hits[best] = hit
		if best is int:
			where = s.pos[best]
			s.startle(where, 0.08, "shark")
		else:
			where = best.position
			best.startle(shark.position, "shark")
		_blood(where)
		if _dev >= 0: Input.start_joy_vibration(_dev, 0.3, 0.5, 0.18)
		world.startle_at(where, 0.15, "shark")
		if world.debug: print("[shark] t %.1f bit %s (%d of %d)" % [world.clock, ("chromis %d" % best) if best is int else String(best.species), hit, _bites_for(best)])
		return
	_hits.erase(best)
	if best is int:
		where = s.pos[best]
		s.eat(best)
	else:
		where = best.position
		best.eat()
	_back.append(best)
	if typeof(best) == typeof(target) and best == target: target = null
	eaten += 1
	_label.text = "Eaten %d" % eaten
	_puff(where)
	if _dev >= 0: Input.start_joy_vibration(_dev, 0.45, 0.7, 0.25)
	world.startle_at(where, 0.25)
	if world.debug: print("[shark] t %.1f ate %s (%d)" % [world.clock, ("chromis %d" % best) if best is int else String(best.species), eaten])

func _process(delta: float) -> void:
	if world == null: return
	_t += delta
	if _demo_at > 0.0 and world.clock >= _demo_at and state == "off":
		_demo_at = -1.0
		_demo = true
		_lure_begin()
	match state:
		"in":
			if not shark.dropping:
				state = "on"; _t = 0.0
		"on":
			if _demo:
				_hunt()
				if _t > _demo_for: _leave(false)
			else:
				_steer(delta)
				_idle += delta
				if _idle > IDLE_OUT: _leave(false)
		"out":
			# away to the far end; gone once it is out of view (or after 25 s whatever happens)
			shark.stamina = 1.0                    # (it leaves at a good clip)
			_autopilot(Vector3(_exit_x, 0.52, 0.1), 1.0 if _locked_out else 0.6)   # (in front of the rock piles)
			var cam: Camera3D = main.camera
			var seen := cam.is_position_in_frustum(shark.position + shark.heading * 0.5 * shark.bl) or cam.is_position_in_frustum(shark.position - shark.heading * 0.5 * shark.bl)
			if (not seen and _t > 1.0) or _t > 25.0: _end()
		"lure":
			_lure(delta)
		"off":
			_comeback(delta)
	_music(delta)
	_hud_update(delta)
	if shark and OS.has_environment("REEF_SHARK_TRACE") and int(world.clock * 30) % 10 == 0:
		print("[trace] %.1f p %.2f %.2f %.2f h %.2f %.2f %.2f v %.2f stick %.2f %.2f side %d zg %.2f" % [world.clock, shark.position.x, shark.position.y, shark.position.z, shark.heading.x, shark.heading.y, shark.heading.z, shark.speed, shark.stick.x, shark.stick.y, shark._side, shark.depth_goal])

## the player's controller
func _steer(_delta: float) -> void:
	var dz := func(v: float) -> float: return 0.0 if absf(v) < DEAD else signf(v) * (absf(v) - DEAD) / (1.0 - DEAD)
	var stick := Vector2(dz.call(Input.get_joy_axis(_dev, JOY_AXIS_LEFT_X)), dz.call(Input.get_joy_axis(_dev, JOY_AXIS_LEFT_Y)))
	var lt := clampf(Input.get_joy_axis(_dev, JOY_AXIS_TRIGGER_LEFT), 0.0, 1.0)
	var rt := Input.get_joy_axis(_dev, JOY_AXIS_TRIGGER_RIGHT) > TRIG
	main.cam_nudge = Vector2(dz.call(Input.get_joy_axis(_dev, JOY_AXIS_RIGHT_X)), -dz.call(Input.get_joy_axis(_dev, JOY_AXIS_RIGHT_Y)))
	_drive(stick, lt, rt)

## the controls, from the player or the demo: the stick steers; RB picks a target and turns the shark
## to face it; LT then sends it after it by itself (boosting while held); the bite trigger snaps
## (held: again and again); moving the stick takes the steering back
func _drive(stick: Vector2, lt: float, rt: bool) -> void:
	var tp = _target_pos()
	var boosting := lt > TRIG
	shark.burst = lt if boosting else 0.0
	shark.homing = false
	shark.hold = 0.0
	if tp == null or stick.length() > 0.5:          # the stick takes over again (or nothing to go for)
		_aiming = false; _chasing = false
	if tp != null and boosting and not _lt_was:      # LT: on its way
		_chasing = true; _aiming = false
	_lt_was = boosting
	if tp != null:
		# where it is going: its speed from the last frame, and the time the shark needs to get there
		var dt := maxf(get_process_delta_time(), 1e-3)
		var v: Vector3 = (tp - _tp_prev) / dt if _tp_prev != Vector3.INF else Vector3.ZERO
		if v.length() > 1.0: v = Vector3.ZERO           # (a new target)
		_tp_prev = tp
		var d: float = shark.mouth().distance_to(tp)
		tp = tp + v * clampf(d / maxf(shark.speed, 0.1), 0.0, 0.6)
	else:
		_tp_prev = Vector3.INF
	if tp != null and (_aiming or _chasing):
		# RB: it turns to face the target, slowed right down; LT: it goes for it by itself, boosting
		# while LT is held, then at a cruise, till it is eaten, gone, or the stick takes over
		_autopilot(tp, shark.burst if _chasing else 0.0)
		shark.homing = _chasing
		shark.hold = 1.0 if _aiming else 0.0
		shark.depth_goal = clampf(tp.z, -0.05, Shark.ZMAX)   # (not into the rock after it: the bite reaches)
	else:
		shark.stick = stick
		shark.depth_goal = _aim_depth()
	if rt and (not _rt_was or shark._bite_cd <= 0.0): _bite()   # (a tap snaps once, held it keeps on)
	_rt_was = rt

## RB: the next fish to go for: the nearest first, then on to the next nearest each tap
func _next_target() -> void:
	var m: Vector3 = shark.mouth()
	var c: Array = []
	for f in world.fish:
		if f != shark and not _safe(f): c.append([m.distance_to(f.position), f])
	if world.moray and not world.moray.bite_points().is_empty():
		c.append([m.distance_to(world.moray.follow_point()), world.moray])
	var s = world.school
	if s:
		for i in s.n:
			if not s.gone[i]: c.append([m.distance_to(s.pos[i]), i])
	if c.is_empty(): target = null; return
	c.sort_custom(func(a, b): return a[0] < b[0])
	var at := -1
	for k in c.size():
		if typeof(c[k][1]) == typeof(target) and c[k][1] == target: at = k
	target = c[(at + 1) % c.size()][1]
	_aiming = true; _chasing = false
	if world.debug: print("[shark] t %.1f target %s" % [world.clock, _target_name()])

func _target_name() -> String:
	if target == null: return "none"
	if typeof(target) == TYPE_OBJECT and target == world.moray: return "zebra moray"
	return ("chromis %d" % target) if target is int else String(target.species)

## where the target is now (null if it has none, or it was eaten, or it has gone into hiding)
func _target_pos():
	if target == null: return null
	if target is int:
		if world.school == null or world.school.gone[target]: target = null; return null
		return world.school.pos[target]
	if is_instance_valid(target) and target == world.moray:
		if world.moray.bite_points().is_empty(): target = null; return null
		return world.moray.follow_point()
	if not is_instance_valid(target) or not world.fish.has(target) or _safe(target):
		target = null; return null
	return target.position

## the player only steers on screen, so front to back it goes for the fish just ahead of its nose
## (on screen: in front, a little above or below), or keeps to the open water
func _aim_depth() -> float:
	var m: Vector3 = shark.mouth()
	var side: float = shark._side
	var best := Shark.ZPREF
	var bd := 1e9
	var cands: Array = []
	for f in world.fish:
		if f != shark: cands.append(f.position)
	var s = world.school
	if s:
		for i in s.n:
			if not s.gone[i]: cands.append(s.pos[i])
	for q: Vector3 in cands:
		var ahead := (q.x - m.x) * side
		if ahead < -0.03 or ahead > 0.35 or absf(q.y - m.y) > 0.12: continue
		var d := ahead + absf(q.y - m.y)
		if d < bd: bd = d; best = q.z
	return clampf(best, -0.15, Shark.ZMAX)

## a fish home in its hiding place (clownfish in the anemone, gramma and firefish in their holes) is safe
func _safe(f) -> bool:
	if f.has_method("in_burrow") and f.in_burrow(): return true     # (the firefish, down its burrow)
	return f.brain.state in ["nestle", "hide"] and f.position.distance_to(f.goal) < 0.08

## steer toward a point (the swim in and out, and the demo)
func _autopilot(t: Vector3, b: float) -> void:
	var p: Vector3 = shark.position
	shark.stick = Vector2(clampf((t.x - p.x) * 4.0, -1.0, 1.0), -clampf((t.y - p.y) * 5.0, -1.0, 1.0))
	shark.depth_goal = clampf(t.z, -0.15, Shark.ZMAX)
	shark.burst = b

## the demo's game, with the player's controls: RB for a target (again if it is low by the rock, or
## out of reach for long), LT to close in while there is stamina, RT when it is in reach
var _demo_chase := 0.0
func _hunt() -> void:
	_demo_chase += get_process_delta_time()
	if "moray" in OS.get_cmdline_user_args() and world.moray and not world.moray.dead and \
			not world.moray.bite_points().is_empty():   # (--shark-target moray: the demo goes for the moray, debug)
		target = world.moray; _demo_chase = 0.0
	var tp = _target_pos()
	if tp == null or (tp.y < 0.15 and not (typeof(target) == TYPE_OBJECT and target == world.moray)) or _demo_chase > 6.0:
		_next_target(); _demo_chase = 0.0
		tp = _target_pos()
	var d: float = shark.mouth().distance_to(tp) if tp != null else 9.0
	var lt := 1.0 if shark.stamina > 0.3 or d < 0.3 else 0.0
	_drive(Vector2.ZERO, lt, d < 0.13)

## after the shark has gone, what it ate comes back, one at a time, in from an end of the tank
func _comeback(delta: float) -> void:
	if _back.is_empty(): return
	_back_t -= delta
	if _back_t > 0.0: return
	_back_t = clampf(100.0 / maxf(_back.size(), 1), 5.0, 15.0) * _rng.randf_range(0.7, 1.3)
	var who = _back.pop_front()
	if typeof(who) == TYPE_OBJECT and who == world.moray:
		who.revive()
		return
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var p := Vector3(side * 1.18, 0.45, _rng.randf_range(-0.05, 0.18))
	if who is int:
		world.school.revive(who, p, Vector3(-side, 0, 0))
	else:
		p.y = clampf(p.y, who.ymin + 0.03, who.ymax - 0.03)
		if not world.is_free(p, 0.6 * who.bl): p = world.random_free(_rng, who.ymin, who.ymax, 0.6 * who.bl, p, 0.25)
		who.revive(p, Vector3(-side, 0, 0))
	if world.debug: print("[shark] t %.1f %s back" % [world.clock, ("chromis %d" % who) if who is int else String(who.name)])

## the blood: soft dark red wisps that spread, curl and fade
static var _blood_mat: StandardMaterial3D

func _blood(p: Vector3) -> void:
	if _blood_mat == null:
		var soft := Gradient.new()                        # a round soft-edged puff
		soft.set_color(0, Color(1, 1, 1, 1)); soft.set_color(1, Color(1, 1, 1, 0))
		soft.add_point(0.45, Color(1, 1, 1, 0.55))
		var tex := GradientTexture2D.new()
		tex.gradient = soft
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5); tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64; tex.height = 64
		_blood_mat = StandardMaterial3D.new()
		_blood_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_blood_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blood_mat.vertex_color_use_as_albedo = true
		_blood_mat.vertex_color_is_srgb = true
		_blood_mat.albedo_texture = tex
		_blood_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		_blood_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		_blood_mat.roughness = 1.0
		_blood_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var g := GPUParticles3D.new()
	g.one_shot = true
	g.explosiveness = 0.85
	g.amount = 26
	g.lifetime = 6.0
	g.randomness = 0.4
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.015
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.04; pm.initial_velocity_max = 0.11
	pm.damping_min = 0.03; pm.damping_max = 0.06          # (m/s²: they drift some 10 cm before they stop)
	pm.turbulence_enabled = true                          # (wisps that curl as they spread)
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 4.0
	pm.turbulence_influence_min = 0.02; pm.turbulence_influence_max = 0.06
	pm.gravity = Vector3(0, -0.004, 0)                    # (it hangs and drifts, sinking a little)
	pm.angle_min = 0.0; pm.angle_max = 360.0
	pm.scale_min = 0.6; pm.scale_max = 1.3
	var grow := Curve.new()                               # a small burst that spreads to a haze
	grow.add_point(Vector2(0.0, 0.2)); grow.add_point(Vector2(0.2, 0.8)); grow.add_point(Vector2(1.0, 2.4))
	var gt := CurveTexture.new(); gt.curve = grow
	pm.scale_curve = gt
	var ramp := Gradient.new()                            # deep red, thinning out as it spreads
	ramp.set_color(0, Color(0.22, 0.01, 0.02, 0.0))
	ramp.set_color(1, Color(0.16, 0.02, 0.03, 0.0))
	ramp.add_point(0.04, Color(0.24, 0.01, 0.02, 0.45))
	ramp.add_point(0.4, Color(0.2, 0.015, 0.025, 0.18))
	var rt := GradientTexture1D.new(); rt.gradient = ramp
	pm.color_ramp = rt
	g.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.08, 0.08)
	q.material = _blood_mat
	g.draw_pass_1 = q
	g.visibility_aabb = AABB(Vector3(-0.5, -0.5, -0.5), Vector3(1, 1, 1))
	g.sorting_offset = 1.0
	main.add_child(g)
	g.global_position = p
	g.emitting = true
	get_tree().create_timer(6.0, false).timeout.connect(g.queue_free)

## the chomp: a puff of sand and bubbles, and blood
func _puff(p: Vector3) -> void:
	_blood(p)
	for kind in ["bubbles", "sand"]:
		var g := GPUParticles3D.new()
		g.one_shot = true
		g.explosiveness = 0.92
		g.amount = 36 if kind == "bubbles" else 28
		g.lifetime = 2.2 if kind == "bubbles" else 1.6
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.02
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 180.0
		pm.damping_min = 0.4; pm.damping_max = 0.8
		var mesh := SphereMesh.new()
		if kind == "bubbles":
			pm.initial_velocity_min = 0.04; pm.initial_velocity_max = 0.12
			pm.gravity = Vector3(0, 0.12, 0)
			pm.scale_min = 0.6; pm.scale_max = 1.8
			mesh.radius = 0.0025; mesh.height = 0.005
			var bm := ShaderMaterial.new()
			bm.shader = load("res://tank/bubble.gdshader")
			mesh.material = bm
		else:
			pm.initial_velocity_min = 0.05; pm.initial_velocity_max = 0.14
			pm.gravity = Vector3(0, -0.06, 0)
			pm.scale_min = 0.5; pm.scale_max = 1.5
			mesh.radius = 0.0022; mesh.height = 0.0044
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color(0.86, 0.78, 0.62)
			sm.roughness = 1.0
			mesh.material = sm
		mesh.radial_segments = 8; mesh.rings = 4
		g.process_material = pm
		g.draw_pass_1 = mesh
		g.visibility_aabb = AABB(Vector3(-0.4, -0.4, -0.4), Vector3(0.8, 0.8, 0.8))
		main.add_child(g)
		g.global_position = p
		g.emitting = true
		get_tree().create_timer(3.0, false).timeout.connect(g.queue_free)

## the shark hits the water at p: the splash, bubbles all round it, and every fish near scatters
func _splash(p: Vector3) -> void:
	_sound("splash", 0.0)
	world.startle_at(Vector3(p.x, 0.55, p.z), 0.65, "shark")
	get_tree().create_timer(0.35, false).timeout.connect(func():
		if shark: world.startle_at(shark.position, 0.5, "shark"))
	var bubble := ShaderMaterial.new()
	bubble.shader = load("res://tank/bubble.gdshader")
	# a burst where it went in, and a cloud that follows it down
	for kind in ["burst", "cloud"]:
		var g := GPUParticles3D.new()
		g.one_shot = kind == "burst"
		g.explosiveness = 0.85 if kind == "burst" else 0.0
		g.amount = 260 if kind == "burst" else 420
		g.lifetime = 3.2
		g.local_coords = false
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.09 if kind == "burst" else 0.11
		pm.direction = Vector3(0, -1, 0) if kind == "burst" else Vector3(0, 1, 0)
		pm.spread = 70.0 if kind == "burst" else 180.0
		pm.initial_velocity_min = 0.1 if kind == "burst" else 0.02
		pm.initial_velocity_max = 0.5 if kind == "burst" else 0.12
		pm.damping_min = 0.6; pm.damping_max = 1.4
		pm.gravity = Vector3(0, 0.18, 0)          # (they rise)
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 0.4
		pm.turbulence_noise_scale = 3.0
		# (as gentle as the air stone's: at Godot's default influence, 0.1, the picture froze from the
		# drop on while the tank ran on; filmed 2026-12-15)
		pm.turbulence_influence_min = 0.02; pm.turbulence_influence_max = 0.06
		pm.scale_min = 0.5; pm.scale_max = 2.6
		g.process_material = pm
		var mesh := SphereMesh.new()
		mesh.radius = 0.0028; mesh.height = 0.0056
		mesh.radial_segments = 8; mesh.rings = 4
		mesh.material = bubble
		g.draw_pass_1 = mesh
		g.visibility_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
		if kind == "burst":
			main.add_child(g)
			g.global_position = p + Vector3(0, -0.04, 0)
		else:
			shark.add_child(g)                    # (it follows the shark down; the bubbles stay behind)
		g.emitting = true
		if kind == "cloud":
			get_tree().create_timer(1.3, false).timeout.connect(func(): if is_instance_valid(g): g.emitting = false)
		get_tree().create_timer(5.0, false).timeout.connect(func(): if is_instance_valid(g): g.queue_free())

func _make_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 10
	add_child(_hud)
	_label = Label.new()
	_label.text = "Eaten 0"
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_label.add_theme_constant_override("outline_size", 8)
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_label.offset_left = -230; _label.offset_right = -30; _label.offset_top = 26; _label.offset_bottom = 66
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud.add_child(_label)
	_bar_bg = ColorRect.new()
	_bar_bg.color = Color(0, 0, 0, 0.35)
	_bar_bg.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_bar_bg.offset_left = -150; _bar_bg.offset_right = -30; _bar_bg.offset_top = 74; _bar_bg.offset_bottom = 80
	_hud.add_child(_bar_bg)
	_bar = ColorRect.new()
	_bar.color = Color(0.75, 0.9, 1.0, 0.85)
	_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_bar.offset_left = -150; _bar.offset_right = -30; _bar.offset_top = 74; _bar.offset_bottom = 80
	_hud.add_child(_bar)
	_set_hud_alpha(0.0)
	_hint = Label.new()
	_hint.text = "RB  target      LT  go      RT  bite"
	_hint.add_theme_font_size_override("font_size", 26)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1))
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_hint.add_theme_constant_override("outline_size", 8)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -400; _hint.offset_right = 400; _hint.offset_top = -90; _hint.offset_bottom = -50
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate.a = 0.0
	_hud.add_child(_hint)

func _set_hud_alpha(a: float) -> void:
	_label.modulate.a = a; _bar.modulate.a = a; _bar_bg.modulate.a = a
	_hud.visible = a > 0.001

func _make_ring() -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)   # a thin bright ring
	for y in 64:
		for x in 64:
			var r := Vector2(x - 31.5, y - 31.5).length()
			var a := clampf(1.0 - absf(r - 26.0) / 2.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_ring = Sprite3D.new()
	_ring.texture = ImageTexture.create_from_image(img)
	_ring.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_ring.shaded = false
	_ring.no_depth_test = true
	_ring.modulate = Color(1.0, 0.9, 0.55, 0.85)
	_ring.pixel_size = 0.0014
	_ring.visible = false
	main.add_child(_ring)

func _ring_update() -> void:
	if _ring == null: _make_ring()
	var tp = _target_pos() if shark else null
	_ring.visible = tp != null
	if tp == null: return
	_ring.global_position = tp
	var bl: float = 0.06 if target is int else (0.12 if target == world.moray else target.bl)
	var pulse := 1.0 + 0.08 * sin(world.clock * 6.0)
	_ring.scale = Vector3.ONE * maxf(bl, 0.05) / 0.06 * pulse

func _hud_update(delta: float) -> void:
	_ring_update()
	if _hint:
		_hint_t = maxf(0.0, _hint_t - delta)
		_hint.modulate.a = clampf(_hint_t, 0.0, 1.0) * 0.85
	var want := 1.0 if state == "in" or state == "on" else 0.0
	_hud_a = move_toward(_hud_a, want, delta / (0.5 if want > _hud_a else 2.0))
	_set_hud_alpha(_hud_a)
	if shark: _bar.offset_right = -150.0 + 120.0 * shark.stamina
