extends Node3D
## The player's shark in shark mode (app/shark_mode.gd): a juvenile blacktip reef shark, 60 cm.
## It always swims forward. `stick` steers it in screen terms (-1..1, as the left stick gives them):
## push right and it turns to swim right, push up and it climbs, let go and it swims on level.
## Front to back is looked after for it: it drifts to `depth_goal` (shark_mode sets it: the target's
## depth, or a fish just ahead of its nose, or the open water in front of the rock) and turns round
## through whichever side of the tank has room; at an end of the tank it turns round on its own.
## `burst` (0..1, the right trigger) speeds it up while its stamina lasts, bite() snaps its jaws.
## Only when it is close to the rock or glass is it eased away (the player never fights the help).
## The same locomotion as the fish (fish/locomotion.gd: tail beat tied to speed, the body bending into
## turns) plays its clips; bite and fast_turn are one-shots over them.

const Steer := preload("res://fish/steering.gd")
const Loco := preload("res://fish/locomotion.gd")
const SpineBend := preload("res://fish/spine_bend.gd")
const SIZE := 0.5                  # the model is built 60 cm long; shown at half that (user, 2026-12-15)
const HALF := 0.08 * SIZE          # m: half its body's width (it is a broad fish)
const YMAX := 0.6
const ZMAX := 0.12                 # (so close to the front glass it would fill the screen)
const ZPREF := 0.04                # open water in front of the rock

var species := "blacktip_reef_shark"
var world: Node
var beh := {}
var bl := 0.6
var heading := Vector3(1, 0, 0)
var speed := 0.0
var partner: Node3D = null         # (what the fish code asks of anything in world.fish)
class Hunting:                     # (a fleeing fish asks its chaser's brain: the shark is always hunting)
	var state := "chase"
var brain := Hunting.new()
var stick := Vector2.ZERO          # the player's steering: screen right and down, -1..1
var depth_goal := ZPREF            # z it keeps to
var _side := 1.0                   # the way it swims across the screen: +1 right, -1 left
var _turn_cd := 0.0
var _turn_dir := 0.0               # turning round: which way (+1 or -1), fixed for the whole turn
var _round := 0.0                  # turning round: +1 through the back of the tank, -1 the front
var _was_at := Vector3.ZERO        # where it was a second ago (a safety net if it ever gets wedged)
var _check_t := 0.0
var _unstick := 0.0
var _end_lock := 0.0               # +1/-1: turned round at that end, the stick can't send it back yet
var burst := 0.0                   # the player's boost (left trigger)
var hold := 0.0                    # 0..1: slows it right down (turning to face a target)
var dropping := false              # summoned: falling into the tank (drop())
var _drop_v := Vector3.ZERO
var _drop_dir := Vector3.RIGHT      # (level, the way it will swim off)
var homing := false                # boosting at a target: it turns harder
var leaving := false               # swimming off: out past the end of the tank (always out of view)
var stamina := 1.0                 # 0..1: bursts drain it, it refills while cruising
var loco
var _model: Node3D
var _spine: SkeletonModifier3D
var _yaw := 0.0
var _pitch := 0.0
var _yr := 0.0                     # turn rate (rad/s), smoothed
var _bank := 0.0
var _yaw_prev := 0.0
var _bite_cd := 0.0

func can_chase() -> bool: return false
func follow_point() -> Vector3: return position

func setup(w: Node, model: Node3D, pos: Vector3, dir: Vector3) -> void:
	world = w
	beh = world.behavior(species)
	bl = world.body_length(species) * SIZE
	_model = model
	model.scale = Vector3.ONE * SIZE
	add_child(model)
	loco = Loco.new()
	loco.setup(model, beh)
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if sks.size() > 0:
		_spine = SkeletonModifier3D.new()
		_spine.set_script(SpineBend)
		sks[0].add_child(_spine)
	position = pos
	heading = dir.normalized()
	_yaw = atan2(heading.x, heading.z)
	_pitch = 0.0
	speed = _cruise()
	_yaw_prev = _yaw
	_side = signf(heading.x) if absf(heading.x) > 0.01 else 1.0

## wedged: the most open way out, on screen (it looks all round itself in its plane)
func _open_way() -> Vector3:
	var best := Vector3(0, -signf(position.y - 0.42), 0)
	var bd := -1e9
	for i in 16:
		var a := TAU * i / 16.0
		var d := Vector3(cos(a), sin(a), 0)
		var q := position + d * 0.15
		var free: float = world.rock(q)
		if q.y < 0.14 or q.y > YMAX or absf(q.x) > world.W * 0.5 - 0.35: free -= 1.0
		if free > bd: bd = free; best = d
	return best

func _cruise() -> float: return float(beh.get("cruise_speed", 0.45)) * bl / SIZE
func _burst() -> float: return float(beh.get("burst_speed", 1.2)) * bl / SIZE

## where its jaws are
func mouth() -> Vector3:
	return position + heading * 0.27 * SIZE - basis.y * 0.02 * SIZE

## summoned: dropped in from the surface, nose down, slowed by the water till it swims off level
func drop(v: Vector3, swim_dir: Vector3) -> void:
	dropping = true
	_drop_v = v
	_drop_dir = Vector3(swim_dir.x, 0, swim_dir.z).normalized()
	_side = signf(_drop_dir.x) if absf(_drop_dir.x) > 0.01 else 1.0

func _drop(delta: float) -> void:
	_drop_v *= exp(-3.2 * delta)                 # the water's drag
	position += _drop_v * delta
	position.z = minf(position.z, ZMAX)
	# nose down while it falls fast, levelling out as it slows
	var w := clampf(-_drop_v.y / 1.1, 0.0, 0.9)
	heading = (_drop_dir * (1.0 - w) + Vector3.DOWN * w).normalized()
	_yaw = atan2(heading.x, heading.z); _yaw_prev = _yaw
	_pitch = asin(clampf(heading.y, -0.7, 0.7))
	speed = _cruise()
	var ahead: bool = _drop_v.length() > 0.01 and world.rock(position + _drop_v.normalized() * 0.08) < HALF + 0.03
	if _drop_v.length() < 0.3 or position.y < 0.3 or ahead:
		dropping = false
		heading = (_drop_dir + Vector3.DOWN * 0.15).normalized()
	basis = Basis.looking_at(heading, Vector3.UP if absf(heading.y) < 0.99 else Vector3.BACK, true)
	loco.drive(1.6, 0.0, delta)                  # (thrashing its tail)

## snap the jaws (the caller sees what it catches); false while the last bite is still going
func bite() -> bool:
	if _bite_cd > 0.0: return false
	_bite_cd = 0.75
	loco.shot("bite")
	return true

func _process(delta: float) -> void:
	if world == null: return
	delta = minf(delta, 0.1)
	_bite_cd = maxf(0.0, _bite_cd - delta)
	if dropping:
		_drop(delta)
		return
	# speed: cruise, or a burst while there is stamina (it drains in 3 s and refills in 6)
	var b := burst if stamina > 0.02 else 0.0
	stamina = clampf(stamina - b * delta / 3.0 + (1.0 - b) * delta / 6.0, 0.0, 1.0)
	var want_speed := lerpf(lerpf(_cruise(), 0.4 * _cruise(), hold), _burst(), b)
	speed = move_toward(speed, want_speed, (1.2 if want_speed > speed else 0.5) * delta)
	# where the player wants to go: which way across the screen (it keeps going the way it was if the
	# stick is up or down only), climbing or diving, and its depth looked after
	_turn_cd = maxf(0.0, _turn_cd - delta)
	var was := _side
	# an end: round it goes, and the stick can't send it back that way till it is well clear of it
	# (soon enough that its nose, half its length ahead, clears the glass while it turns, which takes
	# more room the faster it goes)
	var max_yr := deg_to_rad(float(beh.get("turn_rate", 80))) * (2.6 if homing else 1.8)
	var tight := max_yr * 2.0                  # turning round: a tight turn, slowed to a cruise
	var xend: float = world.W * 0.5 - 0.5 * bl - HALF - minf(speed, _cruise()) / tight - 0.03
	if not leaving and position.x * _side > xend: _end_lock = signf(position.x)
	if _end_lock != 0.0 and position.x * _end_lock < xend - 0.3: _end_lock = 0.0
	if absf(stick.x) > 0.3: _side = signf(stick.x)
	if _end_lock != 0.0: _side = -_end_lock
	var dz := clampf((depth_goal - position.z) * 3.0, -0.7, 0.7)
	var want_yaw := atan2(_side, dz)
	var err := wrapf(want_yaw - _yaw, -PI, PI)
	if absf(err) < 1.0: _round = 0.0; _turn_dir = 0.0
	if absf(err) > 2.0:
		# turning round: through the back of the tank (its tail to us) if there is room there, else
		# through the front (the turn is tight enough to stay off the front glass)
		if _round == 0.0:
			var room_b: float = world.rock(position + Vector3(0, 0, -0.16)) if position.z > -0.1 else -1.0
			var room_f: float = world.rock(position + Vector3(0, 0, 0.1)) if position.z < ZMAX - 0.05 else -1.0
			_round = 1.0 if room_b > 0.12 or room_b > room_f else -1.0
		# the way round is settled when the turn starts (deciding it again as it goes flips it
		# halfway, when it faces straight into the tank, and it would hang there)
		if _turn_dir == 0.0:
			_turn_dir = (signf(heading.x) if absf(heading.x) > 0.05 else -_side) * _round
		err = absf(err) * _turn_dir
		max_yr = tight
		speed = move_toward(speed, _cruise(), 1.5 * delta)
		if _side != was and _turn_cd <= 0.0:
			loco.shot("fast_turn")
			_turn_cd = 1.5
	var turning := absf(err) > 1.0
	_yr = lerpf(_yr, clampf(err * 3.0, -max_yr, max_yr), 1.0 - exp(-8.0 * delta))
	_yaw += _yr * delta
	_pitch = lerpf(_pitch, clampf(-stick.y, -1.0, 1.0) * 0.6, 1.0 - exp(-4.0 * delta))
	heading = Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	# eased away only when close: the rock just ahead, the back glass, the sand, the top of the view
	var push := Steer.avoid_rock(world, position, heading, speed, 0.2) * 0.6
	var zb: float = -world.D * 0.5 + 0.13
	if position.z < zb: push.z += (zb - position.z) / 0.08
	if position.y < 0.16: push.y += (0.16 - position.y) / 0.06
	if position.y > YMAX - 0.06: push.y -= (position.y - (YMAX - 0.06)) / 0.06
	if position.z > ZMAX - 0.04: push.z -= (position.z - (ZMAX - 0.04)) / 0.04
	# (no heading help while it turns round: the tank is as deep as it is long, so a turn always
	# brings its nose near a glass, and the help pushing it off undid the turn and left it facing
	# the glass; it is only kept inside the glass then)
	if push.length() > 0.05 and not turning:
		var want := (heading + push * 0.8).normalized()
		heading = heading.slerp(want, minf(1.0, 3.0 * delta)).normalized()
		_yaw = atan2(heading.x, heading.z)
		_pitch = asin(clampf(heading.y, -0.7, 0.7))
		heading = Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))   # (never steeper)
	# up against the rock: it glides along it instead of pressing into it (and stopping there)
	var dr0: float = world.rock(position + heading * 0.25 * bl)
	if dr0 < HALF + 0.06 and not turning:
		var n: Vector3 = world.rock_normal(position + heading * 0.25 * bl)
		var into := heading.dot(n)
		if into < 0.0:
			var along := heading - n * into * clampf((HALF + 0.06 - dr0) / 0.06, 0.0, 1.0)
			if along.length() > 0.2:
				var h := along.normalized()
				if absf(h.x) < 0.3: h.x = 0.3 * _side; h = h.normalized()   # (always on across the screen)
				heading = heading.slerp(h, minf(1.0, 10.0 * delta)).normalized()
				_yaw = atan2(heading.x, heading.z)
				_pitch = asin(clampf(heading.y, -0.7, 0.7))
				heading = Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	if _unstick > 0.0:
		# wedged somewhere: out toward the open water in the middle front of the tank
		_unstick -= delta
		var out := _open_way()                      # (on screen; its depth follows depth_goal)
		heading = heading.slerp(out, minf(1.0, 6.0 * delta)).normalized()
		_yaw = atan2(heading.x, heading.z)
		_pitch = asin(clampf(heading.y, -0.7, 0.7))
		position += out * 0.15 * delta
	position += heading * speed * delta
	var dr: float = world.rock(position)
	if dr < HALF + 0.02:
		var n2: Vector3 = world.rock_normal(position)
		position += n2 * (HALF + 0.02 - dr) * minf(1.0, 8.0 * delta)
	if not leaving: position = Steer.keep_body(world, position, heading, bl, delta, true, HALF)
	# in the frame: below the top of the view, and a little back from the front glass (so close it
	# would fill the screen); its 60 cm still reaches what swims higher
	position.y = clampf(position.y, 0.1, YMAX)
	position.z = minf(position.z, ZMAX)
	_check_t += delta
	if _check_t > 1.0:
		if position.distance_to(_was_at) < 0.03 and not leaving: _unstick = 1.0
		_was_at = position
		_check_t = 0.0
	# the body: along the heading, banked a little into turns, bending into them
	_bank = lerpf(_bank, clampf(_yr * 0.18, -0.3, 0.3), 1.0 - exp(-3.0 * delta))
	basis = Basis.looking_at(heading, Vector3.UP, true).rotated(heading, _bank)
	var yr := wrapf(_yaw - _yaw_prev, -PI, PI) / maxf(delta, 1e-4)
	_yaw_prev = _yaw
	if _spine:
		_spine.bend = clampf(yr * float(beh.get("bend", 0.45)), -0.9, 0.9)
	loco.drive(speed / bl, yr, delta)
