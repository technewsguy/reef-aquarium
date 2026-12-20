## Moves a fish's eyes the way real fish eyes move. Add as a child of the fish's Skeleton3D.
##
## Fish have no eyelids, so the eyes are the only sign of attention. What this does:
## - saccades: the gaze jumps quickly (about 60 ms) to a new point, then holds still for
##   0.4-2.5 s with a slight drift;
## - the two eyes mostly move independently (a fish's eyes face opposite ways), but now and
##   then both swing forward together, as when the fish notices something ahead;
## - glances at `look_target` (another fish, the camera) when it is in an eye's field of view;
## - leads turns: the gaze swings into the turn before the body follows.
## It runs after the AnimationPlayer (SkeletonModifier3D), so the swim clips can keep their
## rest keys on the eye bones.
class_name EyeLook
extends SkeletonModifier3D

@export var max_yaw_deg := 28.0       ## gaze range forward/back from rest
@export var max_pitch_deg := 14.0     ## gaze range up/down from rest
@export var fixation_min := 0.4
@export var fixation_max := 2.5
@export_range(0.0, 1.0) var together_chance := 0.3   ## share of saccades both eyes make together
@export var look_target: Node3D        ## optional: something worth a glance
@export_range(0.0, 1.0) var target_chance := 0.35
@export var turn_lead := 0.25          ## radians of gaze per rad/s of body turn rate

const FORWARD := Vector3(0, 0, 1)     # glTF from Blender: the head is at +Z, up is +Y
const UP := Vector3(0, 1, 0)
const SACCADE_RATE := 45.0            # 1/s: a jump settles in about 60 ms

class Eye:
	var bone := -1
	var axis := Vector3.ZERO          # gaze at rest, skeleton space
	var yaw_axis := Vector3.ZERO      # rotation about it turns the gaze forward
	var pitch_axis := Vector3.ZERO    # rotation about it turns the gaze up
	var origin := Vector3.ZERO
	var yaw := 0.0; var pitch := 0.0             # current
	var goal_yaw := 0.0; var goal_pitch := 0.0   # where the current saccade is going
	var timer := 0.0
	var drift := Vector2.ZERO

var _eyes: Array[Eye] = []
var _rng := RandomNumberGenerator.new()
var _last_forward := Vector3.ZERO
var _turn_rate := 0.0


func _ready() -> void:
	_rng.randomize()


func _setup() -> void:
	_eyes.clear()
	var skel := get_skeleton()
	if skel == null:
		return
	for name in ["eye.L", "eye.R"]:
		var b := skel.find_bone(name)
		if b < 0:
			continue
		var rest := skel.get_bone_global_rest(b)
		var e := Eye.new()
		e.bone = b
		e.origin = rest.origin
		# Blender bones point along their local +Y, and eyes.py points the eye bone out along
		# the eye's axis; the glTF exporter keeps that, so the gaze is the rest basis' Y.
		e.axis = rest.basis.y.normalized()
		e.yaw_axis = e.axis.cross(FORWARD).normalized()
		e.pitch_axis = e.axis.cross(UP).normalized()
		e.timer = _rng.randf_range(0.0, fixation_max)
		_eyes.append(e)


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	if _eyes.is_empty():
		_setup()
		if _eyes.is_empty():
			return
	_update_turn_rate(skel, delta)

	var together := false
	for e in _eyes:
		e.timer -= delta
		if e.timer <= 0.0 and _rng.randf() < together_chance:
			together = true
	for e in _eyes:
		if e.timer <= 0.0 or together:
			_new_fixation(skel, e, together)

	var lead := clampf(_turn_rate * turn_lead, -0.35, 0.35)
	var k := 1.0 - exp(-SACCADE_RATE * delta)
	for e in _eyes:
		# slow drift during a fixation, then the fast jump towards the goal
		e.drift = e.drift.lerp(Vector2(_rng.randfn(0.0, 0.01), _rng.randfn(0.0, 0.006)), 2.0 * delta)
		e.yaw = lerpf(e.yaw, e.goal_yaw + e.drift.x, k)
		e.pitch = lerpf(e.pitch, e.goal_pitch + e.drift.y, k)
		var q := Quaternion(UP, lead) * Quaternion(e.yaw_axis, e.yaw) * Quaternion(e.pitch_axis, e.pitch)
		_apply(skel, e.bone, q)


func _new_fixation(skel: Skeleton3D, e: Eye, together: bool) -> void:
	e.timer = _rng.randf_range(fixation_min, fixation_max)
	var my := deg_to_rad(max_yaw_deg)
	var mp := deg_to_rad(max_pitch_deg)
	if together:
		# both eyes swing forward, as at something ahead
		e.goal_yaw = _rng.randf_range(0.5, 1.0) * my
		e.goal_pitch = _rng.randf_range(-0.4, 0.4) * mp
		return
	if look_target and _rng.randf() < target_chance:
		var to := skel.global_transform.affine_inverse() * look_target.global_position - e.origin
		var g := to.normalized()
		if g.dot(e.axis) > 0.2:                     # only when that eye can see it
			var t_yaw := e.yaw_axis.cross(e.axis).normalized()
			var t_pitch := e.pitch_axis.cross(e.axis).normalized()
			e.goal_yaw = clampf(atan2(g.dot(t_yaw), g.dot(e.axis)), -my, my)
			e.goal_pitch = clampf(atan2(g.dot(t_pitch), g.dot(e.axis)), -mp, mp)
			return
	# a random point, weighted towards the middle and a little forward
	e.goal_yaw = clampf(_rng.randfn(0.15, 0.45), -1.0, 1.0) * my
	e.goal_pitch = clampf(_rng.randfn(0.0, 0.4), -1.0, 1.0) * mp


func _update_turn_rate(skel: Skeleton3D, delta: float) -> void:
	var f := skel.global_transform.basis * FORWARD
	f.y = 0.0
	if f.length_squared() < 1e-8 or delta <= 0.0:
		return
	f = f.normalized()
	if _last_forward != Vector3.ZERO:
		var rate := _last_forward.signed_angle_to(f, Vector3.UP) / delta
		_turn_rate = lerpf(_turn_rate, rate, 1.0 - exp(-6.0 * delta))
	_last_forward = f


## Rotate the bone by q (skeleton space, about its own origin) on top of its rest pose.
func _apply(skel: Skeleton3D, bone: int, q: Quaternion) -> void:
	var rest_global := skel.get_bone_global_rest(bone).basis.get_rotation_quaternion()
	var rest_local := skel.get_bone_rest(bone).basis.get_rotation_quaternion()
	var local := rest_local * (rest_global.inverse() * q * rest_global)
	skel.set_bone_pose_rotation(bone, local)
