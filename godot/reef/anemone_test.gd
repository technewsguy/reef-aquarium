extends Node3D
## Film the anemone swaying: godot --path godot res://reef/anemone_test.tscn

func _ready() -> void:
	var a: Node3D = load("res://models/reef/bubble_tip_anemone.glb").instantiate()
	a.set_script(load("res://reef/anemone.gd"))
	add_child(a)
	a._ready()
	$Camera3D.position = Vector3(0.34, 0.20, 0.34)
	$Camera3D.look_at(Vector3(0, 0.09, 0))
	$Camera3D.near = 0.005
