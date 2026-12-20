## Bubble-tip anemone and torch coral: puts the sway shader on the tentacle mesh of the imported
## GLB (any mesh named *tentacles); the rest gets its vertex colours.
extends Node3D

const TENTACLE_SHADER := preload("res://reef/anemone_tentacle.gdshader")

@export var current_dir := Vector3(1.0, 0.0, 0.35)
@export var current_strength := 0.22

func _ready() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = TENTACLE_SHADER
	mat.set_shader_parameter("current_dir", current_dir)
	mat.set_shader_parameter("current_strength", current_strength)
	for m in find_children("*", "MeshInstance3D", true, false):
		if String(m.name).contains("tentacles"):   # anemone and torch coral
			(m as MeshInstance3D).material_override = mat
		else:
			# the body: vertex colours as albedo
			var bm := StandardMaterial3D.new()
			bm.vertex_color_use_as_albedo = true
			bm.vertex_color_is_srgb = true
			bm.roughness = 0.5
			(m as MeshInstance3D).material_override = bm
