extends SkeletonModifier3D
## Bends a fish's spine into its turns (Phase 5): a fish turning curls into a C, the tail swinging
## to the inside of the turn while the head leads along the new heading. Runs after the swim clips
## (it is a SkeletonModifier3D), adding a rotation about each spine bone's dorsal axis.
## `bend` is the total head-to-tail angle (rad); positive = a turn to the fish's left.
## The bones are spine.01 .. spine.NN behind the head (spine.00 is the head and stays on course).

@export var bend := 0.0
@export var axis := Vector3(0, 0, 1)      ## the bones' dorsal axis, in bone space
@export var sign := -1.0                  ## so a left turn puts the tail to the left

var _bones: Array[int] = []
var _w: Array[float] = []

func _ready() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var k := 1
	while sk.find_bone("spine.%02d" % k) >= 0:
		_bones.append(sk.find_bone("spine.%02d" % k))
		k += 1
	# most of the bend in the middle and rear of the body, less right behind the head
	var tot := 0.0
	for i in _bones.size():
		var t := float(i + 1) / _bones.size()
		var w := 0.5 + sin(t * PI * 0.9)
		_w.append(w); tot += w
	for i in _w.size(): _w[i] /= tot

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or absf(bend) < 1e-4:
		return
	for i in _bones.size():
		var b := _bones[i]
		sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b) * Quaternion(axis, sign * bend * _w[i]))
