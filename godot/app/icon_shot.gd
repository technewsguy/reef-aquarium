extends Node
## The app icon, from the tank itself (user 2026-12-18, their mock-up: a tank screenshot of the
## clownfish over the red, green-centred polyps, the reef behind, without the other clownfish).
## Holds the big orange clownfish still there, hides the other animals and frames it square.
##   godot --path godot --resolution 768x768 -- --icon OUT_DIR
## Writes OUT_DIR/shot_<n>.png, one per framing in SHOTS, then quits. godot/icon.png is shot 2 at
## 512 px; app/android_icon_bg.png is shot 4 at 432 (with a clear
## app/android_icon_fg.png over it). (Not in the Android build.)

# the clownfish: in front of the red, green-centred polyps above the anemone (as in the mock-up)
const SPOT := Vector3(0.34, 0.24, 0.07)
# [camera offset from the clownfish, where it looks (offset from the clownfish), fov]
const SHOTS := [
	[Vector3(-0.02, 0.06, 0.20), Vector3(0, -0.02, 0), 40.0],
	[Vector3(-0.015, 0.05, 0.16), Vector3(0.004, -0.004, 0), 40.0],
	[Vector3(-0.012, 0.045, 0.14), Vector3(0.004, -0.002, 0), 40.0],
	# the chosen one (2) again, 1.5x wider: Android's adaptive icon background, whose middle two thirds
	# the launcher shows (2 * atan(1.5 * tan(20 deg)))
	[Vector3(-0.015, 0.05, 0.16), Vector3(0.004, -0.004, 0), 57.36],
]

var main: Node3D
var out := "."

func setup(m: Node3D, dir: String) -> void:
	main = m
	out = dir
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(3.0).timeout
	var an: Node3D = null
	for i in main.coral_nodes:
		if main.coral_nodes[i].name == main.BUBBLE_TIP: an = main.coral_nodes[i]
	var clown: Node3D = null
	for c in main.get_children():
		var s: Script = c.get_script()
		if s == null or not s.resource_path.begins_with("res://fish/") or not c is Node3D: continue
		if clown == null and String(c.name) == "ocellaris_clownfish":
			clown = c
			continue
		c.visible = false                          # every other animal out of the picture
		c.process_mode = Node.PROCESS_MODE_DISABLED
	if an == null or clown == null:
		push_error("icon: no anemone or clownfish"); get_tree().quit(); return
	# the clownfish just over the front of the anemone's crown, swimming right, a little toward us
	var p: Vector3 = SPOT
	clown.process_mode = Node.PROCESS_MODE_DISABLED
	clown.position = p
	clown.basis = Basis.looking_at(Vector3(1, 0.04, 0.32).normalized(), Vector3.UP, true)
	main.pan_hold = true
	var cam: Camera3D = main.camera
	for k in SHOTS.size():
		var sh: Array = SHOTS[k]
		cam.fov = sh[2]
		cam.position = p + sh[0]
		cam.look_at(p + sh[1])
		for f in 8: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/shot_%d.png" % [out, k + 1])
	print("icon: saved ", out)
	get_tree().quit()
