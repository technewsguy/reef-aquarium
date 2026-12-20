extends Node3D
## Close-up test of EyeLook on one fish. Run with
##   godot --path godot res://fish/eye_test.tscn -- --fish ocellaris_clownfish [--clip hover]
## A small sphere orbits slowly as a look target. Add --write-movie to film it.

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var sp := "ocellaris_clownfish"
	var i := args.find("--fish")
	if i >= 0: sp = args[i + 1]
	var clip := "hover"
	i = args.find("--clip")
	if i >= 0: clip = args[i + 1]
	var fish: Node3D = load("res://models/fish/%s.glb" % sp).instantiate()
	add_child(fish)
	var skel: Skeleton3D = fish.find_children("*", "Skeleton3D", true, false)[0]
	var eyes := EyeLook.new()
	eyes.look_target = $Target
	skel.add_child(eyes)
	var ap: AnimationPlayer = fish.find_children("*", "AnimationPlayer", true, false)[0]
	ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	ap.play(clip)
	# frame the head: eye bone position from the skeleton
	var e := skel.get_bone_global_rest(skel.find_bone("eye.L")).origin
	var head := skel.global_transform * e
	var length := 0.0
	for m in fish.find_children("*", "MeshInstance3D", true, false):
		length = maxf(length, (m as MeshInstance3D).get_aabb().size.z)
	var side := -1.0 if args.has("--right") else 1.0   # --right: film the fish's other side
	if side < 0: head = skel.global_transform * skel.get_bone_global_rest(skel.find_bone("eye.R")).origin
	$Camera3D.position = head + Vector3(side * 0.55 * length, 0.08 * length, 0.25 * length)
	$Camera3D.look_at(head - Vector3(0, 0, 0.05 * length))
	$Camera3D.near = 0.001
	$Target.set_meta("centre", head)
	$Target.set_meta("r", 0.8 * length)


func _process(_d: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var c: Vector3 = $Target.get_meta("centre", Vector3.ZERO)
	var r: float = $Target.get_meta("r", 0.1)
	$Target.position = c + Vector3(r * cos(0.4 * t), 0.2 * r * sin(0.9 * t), r * sin(0.4 * t))
