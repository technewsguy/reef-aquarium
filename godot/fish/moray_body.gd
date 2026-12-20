extends SkeletonModifier3D
## Lays the zebra moray's spine along a path (Phase 5, its trip out of the cave): each spine bone
## sits where the head passed a moment earlier ("follow the leader"), so the long body snakes out
## of the cave along the head's route and backs in along it, with a sideways swimming wave on top.
## The path is in the moray node's space, `STEP` apart; `h` is how far along it the head
## (spine.00) is. The swim clips still play underneath: the jaw keeps breathing.

const STEP := 0.005
const WAVE_LEN := 0.30             # m: one sideways wave along the body

var holder: Node3D                 # the moray node: the path's space
var path := PackedVector3Array()
var h := 0.0
var wave_amp := 0.0                # m, at the tail (less toward the head)
var wave_phase := 0.0              # turns; moray.gd advances it (backward when backing in)
var room := Callable()             # tank point -> room (m) around it; the wave keeps off the rock and corals
const HALF := 0.03                 # m: the body's half-width

var _bones: Array[int] = []
var _d: Array[float] = []          # each bone's distance behind the head bone
var length := 0.0                  # head bone to the last bone
var _amp: Array[float] = []        # each bone's swing now: eased toward what the room allows
var _us := 0                        # when the last pose was laid (for the easing)
var _o0 := Vector3.ZERO            # the head bone's rest place, node space
var _f0 := Vector3(0, 0, 1)        # rest forward (toward the head), node space

func rest_info() -> void:
	var sk := get_skeleton()
	if sk == null or not _bones.is_empty():
		return
	var S := holder.global_transform.affine_inverse() * sk.global_transform
	var prev := Vector3.INF
	var k := 0
	while sk.find_bone("spine.%02d" % k) >= 0:
		var b := sk.find_bone("spine.%02d" % k)
		var o := S * sk.get_bone_global_rest(b).origin
		_bones.append(b)
		_d.append(0.0 if prev == Vector3.INF else _d[-1] + o.distance_to(prev))
		if k == 0: _o0 = o
		prev = o
		k += 1
	length = _d[-1]
	_f0 = (_o0 - (S * sk.get_bone_global_rest(_bones[1]).origin)).normalized()

## the head bone's rest place and forward direction, in the moray node's space
func head_rest() -> Array:
	rest_info()
	return [_o0, _f0]

func at(s: float) -> Vector3:
	var f := clampf(s / STEP, 0.0, path.size() - 1.001)
	var i := int(f)
	return path[i].lerp(path[i + 1], f - i)

static func frame(f: Vector3, u: Vector3) -> Basis:
	var x := u.cross(f).normalized()
	return Basis(x, f.cross(x).normalized(), f)

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or path.size() < 2:
		return
	rest_info()
	var S := holder.global_transform.affine_inverse() * sk.global_transform
	var Si := S.affine_inverse()
	var RS := S.basis.orthonormalized()
	var n := _bones.size()
	# the swing near rock, coral or glass: eased down and back, never snapped (the room changes in
	# steps, and the tail used to jump the whole swing in one frame, 3.5 cm, popping out of the rock
	# into view; user 2026-12-15)
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _us) / 1e6, 0.0, 0.1) if _us > 0 else 0.0
	_us = now
	if _amp.size() != n:
		_amp.resize(n); _amp.fill(0.0)
	var P: Array[Vector3] = []
	for k in n:
		var s := h - _d[k]
		var t := (at(s + 0.01) - at(s - 0.01)).normalized()
		var side := Vector3.UP.cross(t).normalized()
		var amp := wave_amp * (0.25 + 0.75 * _d[k] / length)
		if room.is_valid():
			amp = minf(amp, maxf(0.0, float(room.call(holder.transform * at(s))) - HALF))
		_amp[k] = move_toward(_amp[k], amp, dt * (0.12 if amp < _amp[k] else 0.04))   # (in fast, out slowly)
		P.append(at(s) + side * _amp[k] * sin(TAU * (_d[k] / WAVE_LEN - wave_phase)))
	var F0 := frame(_f0, Vector3.UP).inverse()
	for k in n:
		var f: Vector3
		if k == 0: f = P[0] - P[1]
		elif k == n - 1: f = P[k - 1] - P[k]
		else: f = P[k - 1] - P[k + 1]
		var R := frame(f.normalized(), Vector3.UP) * F0           # rest -> now, node space
		var Rs := RS.inverse() * R * RS                            # the same, skeleton space
		var b := _bones[k]
		sk.set_bone_global_pose(b, Transform3D(Rs * sk.get_bone_global_rest(b).basis, Si * P[k]))
