extends Node3D
## Test of the cleaner shrimp's clips. Run with
##   godot --path godot res://fish/shrimp_test.tscn -- [--clip swim] [--head]
## Without --clip it plays idle, walk and clean in turn (4 s each). --head frames the head.

var clips: Array[String] = ["idle", "walk", "clean"]
var ap: AnimationPlayer

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--clip")
	if i >= 0: clips = [args[i + 1]]
	var eel: Node3D = load("res://models/fish/cleaner_shrimp.glb").instantiate()
	add_child(eel)
	ap = eel.find_children("*", "AnimationPlayer", true, false)[0]
	for c in ap.get_animation_list(): ap.get_animation(c).loop_mode = Animation.LOOP_LINEAR
	ap.play(clips[0])
	# glTF: the shrimp faces +Z, stands on y = 0, 5 cm long without its antennae
	if args.has("--top"):                    # from above and a little behind: the back's stripes
		$Camera3D.position = Vector3(0.0, 0.10, -0.045)
		$Camera3D.look_at(Vector3(0, 0.01, 0.0))
	elif args.has("--side"):                 # a flat side view, like the reference image
		$Camera3D.position = Vector3(0.11, 0.012, 0.0)
		$Camera3D.look_at(Vector3(0, 0.012, 0.0))
	elif args.has("--head"):
		$Camera3D.position = Vector3(0.055, 0.03, 0.06)
		$Camera3D.look_at(Vector3(0, 0.012, 0.01))
	else:
		$Camera3D.position = Vector3(0.12, 0.05, 0.03)
		$Camera3D.look_at(Vector3(0, 0.01, 0.0))
	$Camera3D.near = 0.002


var t := 0.0

func _process(d: float) -> void:
	t += d                                   # frame time, so --write-movie timing is exact
	var k := int(t / 4.0) % clips.size()
	if ap.current_animation != clips[k]: ap.play(clips[k])
