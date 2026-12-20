extends Node
## What every fish shares (Phase 5): the tank's bounds, the rock's signed distance field
## (data/rock_sdf.bin, from blender/rock_sdf.py), the species tuning (data/species.json, from
## tools/species_json.py), the list of fish for separation, and whether it is night.

const W := 2.6
const D := 0.6
const H := 0.8

var species := {}
var fish: Array[Node3D] = []                  # every free-swimming agent (not the school)
var lighting: Node                             # tank/lighting.gd, for the hour
var markers := {}
var cleaner: Node3D                            # fish/shrimp.gd: the first cleaning station, if any
var cleaners: Array = []                       # every cleaner shrimp (the tray allows up to 3, one per station)
var school: Node                               # fish/school.gd
var eels: Node                                 # fish/garden_eels.gd, if any
var moray: Node3D                              # fish/moray.gd, if any (the shark can bite it)
var shark: Node3D                              # app/shark_mode.gd: the player's shark while it is in the tank
var prof := {}                                 # --perf: µs spent in each kind of agent
var sand: Callable                             # main.gd's sand_y(x, z): the bed is not flat

## the sand's height at (x, z)
func sand_y(x: float, z: float) -> float:
	return sand.call(x, z) if sand.is_valid() else 0.0
var camera: Node3D                             # fish glance at it now and then
var coral_meshes: Array = []                    # [mesh, global transform] of every coral and the anemone (the moray's route keeps clear of them)
var moray_avoid: Array = []                     # [centre, radius]: what the moray's route goes round (the anemone)
var startles := 0                              # how many startles so far (for tuning)
# --jitter SECONDS: measure how smoothly the fish move, print it and quit (for tuning)
var jitter_secs := 0.0
var _jt := 0.0
var _stats := {}                               # species: [frames, heading jerk, position jerk]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--jitter")
	if i >= 0 and i + 1 < args.size(): jitter_secs = float(args[i + 1])
	i = args.find("--startle")
	if i >= 0 and i + 1 < args.size(): _startle_t = float(args[i + 1])
	_crng.seed = 11 if not ("--config" in args or OS.has_feature("android")) or "--seed" in args else randi()   # (main.gd seeds randi)
	i = args.find("--chase")
	if i >= 0 and i + 1 < args.size(): _chase_in = float(args[i + 1])
	i = args.find("--spook")
	if i >= 0 and i + 4 < args.size():
		_spook_t = float(args[i + 1]); _spook_p = Vector3(float(args[i + 2]), float(args[i + 3]), float(args[i + 4]))

## heading jerk: change of turn per frame (rad); position jerk: second difference (mm)
func record(species_: String, dh: float, dp: float) -> void:
	if jitter_secs <= 0.0: return
	var st: Array = _stats.get(species_, [0, 0.0, 0.0, 0, 0])
	st[0] += 1; st[1] += dh; st[2] += dp * 1000.0
	if dp > 0.002: st[3] += 1                  # a jump of over 2 mm
	if dh > 0.02: st[4] += 1                   # a twitch of over 1 degree
	_stats[species_] = st

var clock := 0.0                                # simulated seconds since the start
var _startle_t := -1.0                          # --startle T: startle the school T s in
var _spook_t := -1.0                            # --spook T X Y Z: startle whatever is near X Y Z, T s in
var _spook_p := Vector3.ZERO
var chases := 0                                # how many chases so far (for tuning)
var _chase_in := 30.0                          # s until the next chase
var _crng := RandomNumberGenerator.new()
const CHASERS := ["yellow_tang", "blue_tang", "royal_gramma", "ocellaris_clownfish"]

## now and then by day, a fish chases another round the tank: a tang, gramma or clownfish after
## one its size or smaller (most often one of its own kind); now and then the chased one turns
## round and chases back. --chase T starts one T s in.
func _chases(delta: float) -> void:
	_chase_in -= delta * (1.0 - night())
	if _chase_in > 0.0:
		return
	_chase_in = _crng.randf_range(20.0, 60.0)
	var chasers := fish.filter(func(f): return f.species in CHASERS and f.can_chase())
	if chasers.is_empty(): return
	var c: Node3D = chasers[_crng.randi() % chasers.size()]
	var best: Node3D = null
	var bw := 0.0
	for t in fish:
		if t == c or t.species == "mandarin_dragonet" or not t.can_chase() or t.bl > c.bl * 1.4:
			continue
		if c.partner == t: continue
		var w := (3.0 if t.species == c.species else 1.0) * _crng.randf() / (0.3 + t.position.distance_to(c.position))
		if w > bw: bw = w; best = t
	if best == null: return
	var secs := _crng.randf_range(6.0, 12.0)
	c.start_chase(best, secs)
	best.start_flee(c, secs + 1.0)
	chases += 1
	if "--follow-chase" in OS.get_cmdline_user_args() and camera:      # (previews)
		camera.get_parent().follow = String(c.name)
	if debug: print("[chase] t %.1f %s chases %s for %.1f s" % [clock, c.species, best.species, secs])
	if _crng.randf() < 0.3:                       # the tables turned: it chases back afterwards
		get_tree().create_timer(secs + 0.5, false).timeout.connect(func():
			if is_instance_valid(best) and is_instance_valid(c) and best.can_chase() and c.can_chase() and best.species in CHASERS:
				best.start_chase(c, secs * 0.6)
				c.start_flee(best, secs * 0.6 + 1.0)
				if debug: print("[chase] t %.1f %s chases back" % [clock, best.species]))

func _process(delta: float) -> void:
	_chases(delta)
	clock += delta
	if _spook_t > 0.0 and clock >= _spook_t:
		_spook_t = -1.0
		startle_at(_spook_p, 0.22)
	if _startle_t > 0.0 and clock >= _startle_t and school:
		_startle_t = -1.0
		var c: Vector3 = school.centre()
		startle_at(c + Vector3(0.1, 0, 0), 0.08)
	if jitter_secs <= 0.0: return
	_jt += delta
	if _jt >= jitter_secs:
		print("[startles] %d in %.0f s" % [startles, _jt])
		for k in _stats:
			var st: Array = _stats[k]
			print("[jitter] %-22s heading %.4f rad/frame  position %.3f mm/frame  jumps %d  twitches %d  (of %d)" % [k, st[1] / st[0], st[2] / st[0], st[3], st[4], st[0]])
		get_tree().quit()
var debug := "--debug" in OS.get_cmdline_user_args()   # print what the fish do
var overlay := "--overlay" in OS.get_cmdline_user_args()   # the tuning overlay: state, goal, speed over each fish (F3 toggles)

## a label for the tuning overlay: the same size on screen whatever the distance
func overlay_label(top: bool) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0009
	l.font_size = 22
	l.outline_size = 8
	l.top_level = top
	l.visible = overlay
	return l

## a species' common name, for the overlay
func short_name(sp: String) -> String:
	return String(species.get(sp, {}).get("common", sp)).to_lower()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F3:
		overlay = not overlay

## is `t` a threat to a fish of body length `bl` at `p`: a fish at least twice its size, swimming
## at it (not just past it) from close by
static func threatens(t: Node3D, p: Vector3, bl: float) -> bool:
	if t.bl < 2.0 * bl or t.speed < 0.09:
		return false
	var rel: Vector3 = p - t.position
	var d := rel.length()
	return d < 0.35 * t.bl + 0.05 and d > 1e-4 and t.heading.dot(rel / d) > 0.6

## something startling at `p` (debug: --startle T; the shark's splash): every small fish within r reacts
func startle_at(p: Vector3, r := 0.15, by := "debug") -> void:
	if eels: eels.alarm(p, r)
	for f in fish:
		if f.has_method("startle") and f.position.distance_to(p) < r:
			f.startle(p, by)
	if school:
		school.startle(p, r, by)

func note_startle(who: String, p: Vector3, by: String) -> void:
	startles += 1
	if debug:
		print("[startle] t %.1f %s at (%.2f, %.2f, %.2f) by %s" % [clock, who, p.x, p.y, p.z, by])

var _n := Vector3i.ZERO
var _o := Vector3.ZERO
var _cell := 0.02
var _d := PackedFloat32Array()
# the corals (placed in Godot, so not in the field): spheres [centre, radius], binned by x
const BIN := 0.25
var _obst := {}

## add a coral (or anything else) as a round obstacle
func add_obstacle(c: Vector3, r: float) -> Array:
	var e := [c, r]
	for b in range(int(floor((c.x - r) / BIN)), int(floor((c.x + r) / BIN)) + 1):
		if not _obst.has(b): _obst[b] = []
		_obst[b].append(e)
	return e

## (the layout editor moved or removed a coral) take its obstacle out again
func remove_obstacle(e: Array) -> void:
	var c: Vector3 = e[0]; var r: float = e[1]
	for b in range(int(floor((c.x - r) / BIN)), int(floor((c.x + r) / BIN)) + 1):
		if _obst.has(b): _obst[b].erase(e)

func _coral(p: Vector3) -> float:
	var best := 1e9
	for o in _obst.get(int(floor(p.x / BIN)), []):
		best = smin(best, p.distance_to(o[0]) - float(o[1]), 0.03)
	return best

## smooth minimum: like min, but rounded where the two meet, so the direction away from the
## nearest obstacle turns smoothly instead of jumping (a jump makes the fish twitch)
static func smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)

func _init() -> void:
	species = JSON.parse_string(FileAccess.get_file_as_string("res://data/species.json"))
	var f := FileAccess.open("res://data/rock_sdf.bin", FileAccess.READ)
	_n = Vector3i(f.get_32(), f.get_32(), f.get_32())
	_o = Vector3(f.get_float(), f.get_float(), f.get_float())
	_cell = f.get_float()
	_d = f.get_buffer(f.get_length() - f.get_position()).to_float32_array()

func behavior(name: String) -> Dictionary:
	return species.get(name, {}).get("behavior", {})

func body_length(name: String) -> float:
	return float(species.get(name, {}).get("length_cm", 10)) / 100.0

## 0 by day, 1 at night (blended through dusk), from the light cycle
func night() -> float:
	if lighting == null:
		return 0.0
	var h: float = lighting.hour
	if h >= 9.0 and h <= 18.5: return 0.0
	if h >= 21.0 or h <= 6.5: return 1.0
	if h < 9.0: return 1.0 - (h - 6.5) / 2.5
	return (h - 18.5) / 2.5

func _at(i: int, j: int, k: int) -> float:
	i = clampi(i, 0, _n.x - 1); j = clampi(j, 0, _n.y - 1); k = clampi(k, 0, _n.z - 1)
	return _d[(k * _n.y + j) * _n.x + i]

## distance (m) from p to the nearest rock or coral, negative inside
func rock(p: Vector3) -> float:
	return smin(bare_rock(p), _coral(p), 0.03)

## distance (m) from p to the rock alone, negative inside it (trilinear in the field)
func bare_rock(p: Vector3) -> float:
	var g := (p - _o) / _cell
	var i := int(floor(g.x)); var j := int(floor(g.y)); var k := int(floor(g.z))
	var f := g - Vector3(i, j, k)
	var c00 := lerpf(_at(i, j, k), _at(i + 1, j, k), f.x)
	var c10 := lerpf(_at(i, j + 1, k), _at(i + 1, j + 1, k), f.x)
	var c01 := lerpf(_at(i, j, k + 1), _at(i + 1, j, k + 1), f.x)
	var c11 := lerpf(_at(i, j + 1, k + 1), _at(i + 1, j + 1, k + 1), f.x)
	return lerpf(lerpf(c00, c10, f.y), lerpf(c01, c11, f.y), f.z)

## the direction away from the rock and corals at p: the bare rock's slope from the field (over
## 2 cm, as it always was, so it turns smoothly), the corals' from their spheres directly, blended as
## rock() blends them (about half the cost of six rock() calls; it runs for every fish, every frame)
func rock_normal(p: Vector3) -> Vector3:
	var e := 0.02
	var gb := Vector3(bare_rock(p + Vector3(e, 0, 0)) - bare_rock(p - Vector3(e, 0, 0)),
		bare_rock(p + Vector3(0, e, 0)) - bare_rock(p - Vector3(0, e, 0)),
		bare_rock(p + Vector3(0, 0, e)) - bare_rock(p - Vector3(0, 0, e))).normalized()
	var best := 1e9
	var gc := Vector3.ZERO
	for o in _obst.get(int(floor(p.x / BIN)), []):
		var v: Vector3 = p - o[0]
		var l := v.length()
		if l < 1e-5: continue
		var d := l - float(o[1])
		var h := clampf(0.5 + 0.5 * (d - best) / 0.03, 0.0, 1.0)      # (as smin: the weight on the best so far)
		gc = gc * h + (v / l) * (1.0 - h)
		best = lerpf(d, best, h) - 0.03 * h * (1.0 - h)
	var h2 := clampf(0.5 + 0.5 * (best - bare_rock(p)) / 0.03, 0.0, 1.0)
	var g := gb * h2 + gc * (1.0 - h2)
	return g.normalized() if g.length_squared() > 1e-10 else gb

func _bare_normal(p: Vector3) -> Vector3:
	var e := _cell
	return Vector3(bare_rock(p + Vector3(e, 0, 0)) - bare_rock(p - Vector3(e, 0, 0)),
		bare_rock(p + Vector3(0, e, 0)) - bare_rock(p - Vector3(0, e, 0)),
		bare_rock(p + Vector3(0, 0, e)) - bare_rock(p - Vector3(0, 0, e))).normalized()

## free water: at least `clear` from the rock, the glass, the sand and the surface
func is_free(p: Vector3, clear: float) -> bool:
	return absf(p.x) < W * 0.5 - clear and absf(p.z) < D * 0.5 - clear and p.y > clear \
		and p.y < H - clear and rock(p) > clear

## a random point of free water in the given height band (tries a few times)
func random_free(rng: RandomNumberGenerator, ymin: float, ymax: float, clear: float, near := Vector3.INF, radius := 0.0) -> Vector3:
	for t in 40:
		var p: Vector3
		if near == Vector3.INF:
			p = Vector3(rng.randf_range(-W * 0.5, W * 0.5), rng.randf_range(ymin, ymax), rng.randf_range(-D * 0.5, D * 0.5))
		else:
			p = near + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * radius
			p.y = clampf(p.y, ymin, ymax)
		if is_free(p, clear):
			return p
	return Vector3(0, (ymin + ymax) * 0.5, 0.15)

## a point on the rock's surface near `near` (for grazing and resting): random points pulled onto
## the surface along the field's gradient; returns [point, outward normal] or [] if none found
func rock_spot(rng: RandomNumberGenerator, near: Vector3, radius: float, ymin := 0.03, front_only := true) -> Array:
	for t in 30:
		var p := near + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)) * radius
		for s in 6:
			var d := bare_rock(p)
			p -= _bare_normal(p) * d
		if absf(bare_rock(p)) > _cell or p.y < ymin or _coral(p) < 0.04:
			continue
		var n := _bare_normal(p)
		if front_only and n.z < 0.1:              # a face the camera can see
			continue
		if absf(p.x) > W * 0.5 - 0.05 or absf(p.z) > D * 0.5 - 0.03:
			continue
		return [p, n]
	return []
