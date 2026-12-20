extends Node3D
## Test of the blacktip shark's clips. Run with
##   godot --path godot res://fish/shark_test.tscn -- [--clip swim] [--head | --side | --mouth | --below]
## Without --clip it plays cruise, fast_turn, cruise and bite in turn (4 s each). --head frames the head.

var clips: Array[String] = ["cruise", "fast_turn", "cruise", "bite"]
var ap: AnimationPlayer

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--clip")
	if i >= 0: clips = [args[i + 1]]
	var eel: Node3D = load("res://models/fish/blacktip_reef_shark.glb").instantiate()
	add_child(eel)
	ap = eel.find_children("*", "AnimationPlayer", true, false)[0]
	for c in ap.get_animation_list(): ap.get_animation(c).loop_mode = Animation.LOOP_LINEAR
	ap.play(clips[0])
	# glTF: the shark faces +Z, about 0.6 m long; looking down a little from its left side
	if args.has("--mouth"):                  # level with the mouth, close (the bite)
		$Camera3D.position = Vector3(0.26, -0.05, 0.30)
		$Camera3D.look_at(Vector3(0, -0.035, 0.22))
	elif args.has("--below"):                  # under the head: the throat behind the jaw
		$Camera3D.position = Vector3(0.22, -0.22, 0.26)
		$Camera3D.look_at(Vector3(0, -0.04, 0.20))
	elif args.has("--side"):                   # as the user's photo (shark.png): level, from the left
		$Camera3D.position = Vector3(0.85, 0.06, 0.02)
		$Camera3D.look_at(Vector3(0, 0.03, 0.02))
	elif args.has("--head"):
		$Camera3D.position = Vector3(0.30, -0.03, 0.36)
		$Camera3D.look_at(Vector3(0, 0, 0.18))
	else:
		$Camera3D.position = Vector3(0.95, 0.55, 0.0)
		$Camera3D.look_at(Vector3(0, 0, 0))


var t := 0.0

func _process(d: float) -> void:
	t += d                                   # frame time, so --write-movie timing is exact
	var k := int(t / 2.0) % clips.size()
	if ap.current_animation != clips[k]: ap.play(clips[k])
