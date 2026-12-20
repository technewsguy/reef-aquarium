@tool
extends EditorScenePostImport
## Post-import for models with see-through parts (the cleaner shrimp): blended materials also
## write depth, so a leg behind the body is hidden by it instead of drawn over it.

func _post_import(scene: Node) -> Object:
	_fix(scene)
	return scene

func _fix(n: Node) -> void:
	if n is MeshInstance3D and n.mesh:
		for i in n.mesh.get_surface_count():
			var m: Material = (n as MeshInstance3D).mesh.surface_get_material(i)
			if m is BaseMaterial3D and m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	for c in n.get_children():
		_fix(c)
