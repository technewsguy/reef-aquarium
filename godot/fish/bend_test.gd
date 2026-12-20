extends Node3D
## Test: a blue tang seen from above, bent with fish/spine_bend.gd (--bend RAD, default 0.8 =
## a left turn: the tail should swing to the fish's left).
func _ready() -> void:
	var b := 0.8
	var args := OS.get_cmdline_user_args()
	var i := args.find("--bend")
	if i >= 0: b = float(args[i + 1])
	var f: Node3D = load("res://models/fish/blue_tang.glb").instantiate()
	add_child(f)
	var ap: AnimationPlayer = f.find_children("*", "AnimationPlayer", true, false)[0]
	ap.play("turn_left" if "--clip-left" in args else "hover")
	var sk: Skeleton3D = f.find_children("*", "Skeleton3D", true, false)[0]
	var m := SkeletonModifier3D.new()
	m.set_script(load("res://fish/spine_bend.gd"))
	sk.add_child(m)
	m.bend = b
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 0.45, 0.0)
	cam.look_at(Vector3.ZERO, Vector3(0, 0, -1))   # from above, the fish's nose (+Z) at the bottom of the frame
	var l := DirectionalLight3D.new(); add_child(l); l.rotation_degrees = Vector3(-60, 30, 0)
	var we := WorldEnvironment.new(); we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR; we.environment.background_color = Color(0.8, 0.8, 0.8)
	we.environment.ambient_light_color = Color.WHITE; we.environment.ambient_light_energy = 0.6
	add_child(we)
