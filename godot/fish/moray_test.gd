extends Node3D
## Test of the zebra moray's clips. Run with
##   godot --path godot res://fish/moray_test.tscn -- [--clip swim] [--head|--front]
## Without --clip it plays lurk, swim and retreat in turn (4 s each). --head frames the head.

var clips: Array[String] = ["lurk", "swim", "retreat"]
var ap: AnimationPlayer

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--clip")
	if i >= 0: clips = [args[i + 1]]
	var eel: Node3D = load("res://models/fish/zebra_moray.glb").instantiate()
	add_child(eel)
	ap = eel.find_children("*", "AnimationPlayer", true, false)[0]
	for c in ap.get_animation_list(): ap.get_animation(c).loop_mode = Animation.LOOP_LINEAR
	ap.play(clips[0])
	# glTF: the eel lies along Z, head at +Z, about 0.7 m long
	if args.has("--front"):                  # three-quarter front, as on the user's photo
		$Camera3D.position = Vector3(0.10, 0.04, 0.42)
		$Camera3D.look_at(Vector3(0, -0.003, 0.31))
	elif args.has("--head"):
		$Camera3D.position = Vector3(0.19, 0.03, 0.27)
		$Camera3D.look_at(Vector3(0, 0, 0.29))
	else:
		$Camera3D.position = Vector3(0.75, 0.45, 0.0)
		$Camera3D.look_at(Vector3(0, 0, 0))


var t := 0.0

func _process(d: float) -> void:
	t += d                                   # frame time, so --write-movie timing is exact
	var k := int(t / 4.0) % clips.size()
	if ap.current_animation != clips[k]: ap.play(clips[k])
