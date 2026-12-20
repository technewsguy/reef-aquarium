extends Node
## The tank's back and end glass mirror the reef (user 2026-12-18, reflection.png: from inside, glass
## seen at a slant mirrors almost everything, so the ends show the reef again; the back a little).
## Each pane has a camera mirrored through its plane, drawing into its own half-size image, and the
## pane's shader (tank/mirror_glass.gdshader, tank/backdrop.gdshader) shows that image where the
## pane is on screen. A pane's mirror is drawn only while the pane is in view. The phone too, smaller.

const LAYER0 := 17                            # the panes' own render layers (18, 19, ...): each mirror skips its own
const SCALE := 0.5                            # the mirror images' size, of the screen's
const PHONE_SCALE := 0.25                     # (the phone: its GPU is the limit; at 50% 3D this is half its picture)

var _turn := 0
var _visible := 0
var panes: Array = []                         # {plane, mat, vp, cam, corners}
var env: Environment                          # the mirrors' own: the same water, no glow, no SSAO
var main_env: Environment

## (the mirror pictures are shown in the tank, which tone-maps them: so they are drawn linear, without
## the colour adjustment, else the mirrored reef would be tone-mapped twice)
func setup(e: Environment) -> void:
	main_env = e
	env = e.duplicate()
	env.ssao_enabled = false
	env.ssr_enabled = false
	env.glow_enabled = false
	env.adjustment_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.background_mode = Environment.BG_COLOR

## a pane: the plane it lies in (normal into the tank), its material (takes "mirror_tex"), corners
func add(plane: Plane, mat: ShaderMaterial, corners: Array, mesh_node: VisualInstance3D) -> void:
	var layer := 1 << (LAYER0 + panes.size())
	mesh_node.layers = layer
	var vp := SubViewport.new()
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.positional_shadow_atlas_size = 0
	if OS.get_name() == "Android":           # (the phone: coarser models in the small, blurred mirror pictures)
		vp.mesh_lod_threshold = 12.0
	add_child(vp)
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~layer
	cam.environment = env
	vp.add_child(cam)
	mat.set_shader_parameter("mirror_tex", vp.get_texture())
	panes.append({"plane": plane, "mat": mat, "vp": vp, "cam": cam, "corners": corners})

func _process(_delta: float) -> void:
	var main_cam := get_viewport().get_camera_3d()
	var xr := get_viewport().use_xr
	var size := Vector2i((get_viewport().get_visible_rect().size * (PHONE_SCALE if OS.has_feature("android") else SCALE)).round())
	var phone := OS.get_name() == "Android"
	_turn += 1
	var shown := 0
	if phone:                                 # (how many panes are in view: the phone draws one a frame)
		_visible = 0
		for p in panes:
			if main_cam != null and _in_view(main_cam, p.corners): _visible += 1
	for p in panes:
		var vp: SubViewport = p.vp
		var on := main_cam != null and not xr and _in_view(main_cam, p.corners)
		# (the phone: the panes in view take turns, one drawn a frame, the rest keep their last picture)
		var draw := on and (not phone or shown == _turn % maxi(1, _visible))
		if on: shown += 1
		if phone:
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE if draw else SubViewport.UPDATE_DISABLED
		else:
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		p.mat.set_shader_parameter("mirror_on", 1.0 if on else 0.0)
		if not on:
			continue
		if vp.size != size: vp.size = size
		var pl: Plane = p.plane
		var cam: Camera3D = p.cam
		cam.fov = main_cam.fov
		cam.near = main_cam.near
		cam.far = main_cam.far
		# the camera reflected through the pane; its side axis turned back so it is a proper camera
		# (the picture comes out left-right flipped: the shaders read it flipped back)
		var xf := main_cam.global_transform
		var n := pl.normal
		var o := xf.origin - 2.0 * pl.distance_to(xf.origin) * n
		var b := xf.basis
		var rx := b.x - 2.0 * b.x.dot(n) * n
		var ry := b.y - 2.0 * b.y.dot(n) * n
		var rz := b.z - 2.0 * b.z.dot(n) * n
		cam.global_transform = Transform3D(Basis(-rx, ry, rz), o)
	if env and main_env:
		env.fog_light_color = main_env.fog_light_color
		env.fog_density = main_env.fog_density
		env.ambient_light_color = main_env.ambient_light_color
		env.ambient_light_energy = main_env.ambient_light_energy

func set_background(c: Color) -> void:
	if env: env.background_color = c

## is any of the pane in the view (its corners and middle)
func _in_view(cam: Camera3D, corners: Array) -> bool:
	var mid := Vector3.ZERO
	for c in corners:
		if cam.is_position_in_frustum(c): return true
		mid += c
	return cam.is_position_in_frustum(mid / corners.size())
