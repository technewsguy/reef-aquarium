extends Node3D
## The reef tank (Phase 4). Builds the scene in code:
## - water 2.6 m wide (x -1.3..1.3: about two screens, the camera pans across), 0.6 m deep (z -0.3..0.3, front glass at z = 0.3), 0.8 m tall
##   above the sand (y = 0);
## - the live-rock wall (models/reef/rockwork.glb) with its home-zone markers;
## - the sand bed, the glass, a back panel, light and fog;
## - every animal at its home, playing its resting clip (behaviour comes in Phase 5).
## Options after `--`: --report (print display/renderer and quit), --shot FILE [--at SECONDS]
## (save a screenshot after SECONDS, default 2, and quit), --pan SECONDS (one sweep left-right-left,
## default 120), --cam-x X (hold the camera still at X), --follow SPECIES (keep that fish in view;
## add --top to look down on it), --overlay (the fish tuning overlay; F3 toggles it), --debug (print
## what the fish do), --startle T / --spook T X Y Z (startle the school, or whatever is near X Y Z).
## Acceptance checks (2026-12-15): --audit SECONDS [--audit-states] (fish/audit.gd: clipping against the
## real rock and coral meshes, the glass, sand and other fish; prints a table and quits), --perf SECONDS
## (frame times with vsync off, and the time spent in the fish, school and eels), --follow NAME --close
## (a zoomed close-up through the glass), --seed N (the random seed; --config picks a new one each showing).
## REEF_CONFIG=FILE reads another settings file in place of ~/.config/reef/reef.toml (with --config).

const W := 2.6
const D := 0.6
const H := 0.8

const ReefLooks := preload("res://tank/looks.gd")   # fish, fin and coral materials
const Fish := preload("res://fish/fish.gd")
const School := preload("res://fish/school.gd")
var rng := RandomNumberGenerator.new()
var markers := {}
var lighting: Node                         # tank/lighting.gd: the day/dusk/night cycle
var world: Node                            # fish/world.gd: what the fish share (Phase 5)
var _glow_seen := {}
const BUBBLES_DB := 6.0                          # the bubbling water's level (the recording is quiet)

func _ready() -> void:
	# the random seed: fixed for test runs (so they repeat), new each time the screensaver shows
	# (--config, which `reef` passes), so no two showings play out alike; --seed N picks one
	var sargs := OS.get_cmdline_user_args()
	var si := sargs.find("--seed")
	if si >= 0 and si + 1 < sargs.size(): rng.seed = int(sargs[si + 1])
	elif "--config" in sargs or OS.has_feature("android"): rng.randomize()
	else: rng.seed = 5
	seed(rng.seed)
	var info := "display=%s renderer=%s adapter=%s api=%s" % [
		DisplayServer.get_name(),
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_api_version()]
	print(info)
	lighting = Node.new()
	lighting.name = "Lighting"
	lighting.set_script(load("res://tank/lighting.gd"))
	add_child(lighting)
	world = load("res://fish/world.gd").new()
	world.name = "World"
	world.lighting = lighting
	world.sand = sand_y
	add_child(world)
	if OS.has_feature("android"): _phone()
	_environment()
	_lights()
	_camera()
	_sand()
	_rock()
	_glass()
	await get_tree().physics_frame             # the rock's collision is in place: corals can find it
	await get_tree().physics_frame
	_corals()
	world.camera = camera
	_animals()
	_water()
	var args := OS.get_cmdline_user_args()
	var saver := Node.new()
	saver.name = "Screensaver"
	saver.set_script(load("res://app/screensaver.gd"))
	add_child(saver)
	saver.setup(self, "--screensaver" in args)
	var shark_mode := Node.new()                   # the easter egg: a game controller brings in a shark
	shark_mode.name = "SharkMode"
	shark_mode.set_script(load("res://app/shark_mode.gd"))
	add_child(shark_mode)
	shark_mode.setup(self, world)
	if bool(preload("res://app/config.gd").active().bubbles_sound):   # the bubbling water (user 2026-12-20: water.wav, water2.wav)
		var bub := AudioStreamPlayer.new()
		bub.name = "Bubbles"
		var which := String(preload("res://app/config.gd").active().water_sound)
		if not which in ["water", "water2", "water3"]: which = "water2"
		var st: AudioStreamOggVorbis = load("res://audio/%s.ogg" % which)
		st.loop = true
		bub.stream = st
		bub.volume_db = BUBBLES_DB
		add_child(bub)
		bub.play(randf() * st.get_length())          # (from anywhere in the loop, so no two showings start alike)
	if phone:                                      # tap the tank: the settings panel
		var ps := CanvasLayer.new()
		ps.name = "PhoneSettings"
		ps.set_script(load("res://app/phone_settings.gd"))
		add_child(ps)
	if "--prof-split" in args: _prof_split()
	if "--prof-gpu" in args: _prof_gpu()
	var ti := args.find("--time-scale")             # debug: run the tank faster
	if ti >= 0 and ti + 1 < args.size(): Engine.time_scale = float(args[ti + 1])
	if "--edit" in args and ResourceLoader.exists("res://app/editor.gd"):   # the layout editor (not in the public release)
		var ed := Node.new()
		ed.name = "Editor"
		ed.set_script(load("res://app/editor.gd"))
		add_child(ed)
		ed.setup(self, world)
		if "--vr" in args:                         # in VR (app/vr_editor.gd; the launcher adds --xr-mode on)
			var vr := Node3D.new()
			vr.name = "VREditor"
			vr.set_script(load("res://app/vr_editor.gd"))
			add_child(vr)
			vr.setup(ed, self)
	var ii := args.find("--icon")                   # the app icon (app/icon_shot.gd)
	if ii >= 0 and ii + 1 < args.size():
		var ic := Node.new()
		ic.set_script(load("res://app/icon_shot.gd"))
		add_child(ic)
		ic.setup(self, args[ii + 1])
	if "--report" in args:
		await get_tree().create_timer(0.5).timeout
		get_tree().quit()
	var i := args.find("--shot")
	if i >= 0 and i + 1 < args.size():
		var at := 2.0
		var j := args.find("--at")
		if j >= 0 and j + 1 < args.size(): at = float(args[j + 1])
		await get_tree().create_timer(at).timeout
		get_viewport().get_texture().get_image().save_png(args[i + 1])
		get_tree().quit()

## the Android build (user 2026-12-17: a Pixel 7 Pro, an app you open; Back closes it): the 3D drawn
## at part of the screen's resolution and scaled up, the frame rate capped, the screen kept on,
## and the frame rate in the log every 10 s (`adb logcat -s godot`)
const PHONE_SCALE := 0.5
const PHONE_FPS := 30
const PHONE_LOD := 4.0           # the corals' simpler levels of detail sooner (the default is 1 pixel)
var phone := false
func _phone() -> void:
	phone = true
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR   # (FSR is Forward+ only)
	vp.scaling_3d_scale = PHONE_SCALE
	Engine.max_fps = PHONE_FPS
	vp.mesh_lod_threshold = PHONE_LOD
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	DisplayServer.screen_set_keep_on(true)
	var t := Timer.new()
	t.wait_time = 10.0
	t.autostart = true
	var last := [Time.get_ticks_usec(), Engine.get_frames_drawn()]
	t.timeout.connect(func():
		var sz := vp.get_visible_rect().size
		var now := Time.get_ticks_usec(); var fr := Engine.get_frames_drawn()
		var n := maxf(1.0, fr - last[1])
		var ms := func(k: String) -> float: return float(world.prof.get(k, 0)) / n / 1000.0
		print("[phone] %.0f fps  screen %dx%d  3D at %.0f%%  video memory %d MB" % [Engine.get_frames_per_second(),
			sz.x, sz.y, PHONE_SCALE * 100.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])
		print("[phone] GPU %.1f ms  render thread %.1f ms" % [RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()),
			RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid())])
		print("[phone] per frame: process %.1f ms (fish %.1f school %.1f eels %.1f)  physics %.1f ms  draw calls %d  triangles %dk" % [
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, ms.call("fish"), ms.call("school"), ms.call("eels"),
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
		world.prof = {"fish": 0, "school": 0, "eels": 0}
		last[0] = now; last[1] = fr)
	world.prof = {"fish": 0, "school": 0, "eels": 0}
	add_child(t)

## --prof-split (debug): what the per-frame script time goes on: each part switched off in turn
func _prof_split() -> void:
	var avg := func() -> float:                  # (the median over 120 frames: steadier than the mean)
		var v: Array[float] = []
		for k in 120:
			await get_tree().process_frame
			v.append(Performance.get_monitor(Performance.TIME_PROCESS))
		v.sort()
		return v[60] * 1000.0
	await get_tree().create_timer(20.0).timeout
	var t0 := Time.get_ticks_usec(); var f0 := Engine.get_frames_drawn()
	await get_tree().create_timer(5.0).timeout
	print("[prof] frame %.1f ms  process %.1f ms  physics %.1f ms  nodes %d" % [(Time.get_ticks_usec() - t0) / 1000.0 / (Engine.get_frames_drawn() - f0),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	var groups := {
		"fish": world.fish, "school": [world.school], "moray": [world.moray], "shrimp": world.cleaners,
		"eels": [world.eels], "lighting": [lighting], "world": [world],
		"skeleton mods": find_children("*", "SkeletonModifier3D", true, false),
		"animation": find_children("*", "AnimationMixer", true, false),
		"particles": find_children("*", "GPUParticles3D", true, false)}
	var base: float = await avg.call()
	print("[prof] all on: %.2f ms" % base)
	groups["everything"] = groups.values().reduce(func(a, b): return a + b, [])
	for g in groups:
		base = await avg.call()
		var nodes: Array = groups[g].filter(func(n): return n != null)
		for n in nodes:
			if n is SkeletonModifier3D or n is AnimationMixer: n.active = false
			else: n.process_mode = Node.PROCESS_MODE_DISABLED
		var v: float = await avg.call()
		print("[prof] without %-14s %6.2f ms of %6.2f  (saves %.2f, %d nodes)" % [g, v, base, base - v, nodes.size()])
		for n in nodes:
			if n is SkeletonModifier3D or n is AnimationMixer: n.active = true
			else: n.process_mode = Node.PROCESS_MODE_INHERIT
	print("[prof] all on again: %.2f ms" % await avg.call())
	get_tree().quit()

## --prof-gpu (debug): what the drawing costs: the GPU's and the render thread's time per frame, with
## frame pacing off, as each part of the tank is hidden in turn
func _prof_gpu() -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var meas := func() -> Array:
		var g: Array[float] = []; var c: Array[float] = []; var f: Array[float] = []; var tri := 0
		for k in 60:
			await get_tree().process_frame
			g.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			c.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
			f.append(get_process_delta_time() * 1000.0)
			tri = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		g.sort(); c.sort(); f.sort()
		return [g[30], c[30], f[30], tri]
	await get_tree().create_timer(20.0).timeout
	var line := func(what: String, m: Array, b: Array) -> void:
		print("[gpu] %-22s gpu %5.1f ms (%+5.1f)  render cpu %5.1f  frame %5.1f  triangles %5dk" % [
			what, m[0], m[0] - b[0], m[1], m[2], m[3] / 1000])
	var b: Array = await meas.call()
	line.call("all", b, b)
	var toggles := {}
	var lamp: DirectionalLight3D = get_node("Lamp")
	var caus: Array = get_children().filter(func(c): return c is MeshInstance3D and c.material_override is ShaderMaterial \
		and "caustics" in String(c.material_override.shader.resource_path))
	var cheap := func(on: bool) -> void:
		lamp.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if on else DirectionalLight3D.SHADOW_ORTHOGONAL
		lamp.directional_shadow_max_distance = 4.0 if on else 2.5
		get_viewport().mesh_lod_threshold = 1.0 if on else 4.0
	for rep in 3:
		toggles["1 shadow pass + lod 4 #%d" % rep] = cheap
		toggles["that + no caustics #%d" % rep] = func(on: bool) -> void:
			cheap.call(on)
			for n in caus: n.visible = on
	for t in toggles:
		b = await meas.call()
		toggles[t].call(false)
		line.call(t, await meas.call(), b)
		toggles[t].call(true)
	print("[gpu] done")
func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR   # the room round the tank (set by tank/lighting.gd)
	env.background_color = Color(0.004, 0.02, 0.03)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.62, 0.68)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.fog_enabled = true                       # the water: a blue-green haze that grows with distance
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL   # (colour and thickness by tank/lighting.gd)
	env.fog_density = 0.09
	env.fog_light_color = Color(0.03, 0.25, 0.38)
	env.fog_sky_affect = 0.0
	env.ssao_enabled = true
	env.ssr_enabled = not phone                  # the back and end glass mirror the reef (_glass)
	env.ssr_max_steps = 96
	env.ssr_fade_in = 0.05
	env.ssr_fade_out = 1.0
	env.ssr_depth_tolerance = 0.3
	env.ssao_radius = 0.05
	env.ssao_intensity = 1.5
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.adjustment_enabled = true                # the water's haze greys colours: win some back
	env.adjustment_saturation = 1.25
	env.adjustment_contrast = 1.06
	lighting.env = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

func _lights() -> void:
	var sun := DirectionalLight3D.new()         # the tank's white LEDs, from above and a little in front
	sun.name = "Lamp"
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.light_energy = 1.7
	sun.shadow_enabled = true                   # (phone: the moon's shadows are off; with both off the frame rate did not move)
	sun.directional_shadow_max_distance = 4.0
	if phone:                                   # (one shadow pass, not four: the phone's GPU, 2026-12-18)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 2.5
	sun.rotation_degrees = Vector3(-72, 10, 0)
	add_child(sun)
	var blue := DirectionalLight3D.new()        # the blue LEDs, from above and behind
	blue.name = "Actinic"
	blue.light_color = Color(0.45, 0.6, 1.0)
	blue.light_energy = 0.5
	blue.rotation_degrees = Vector3(-60, 180, 0)
	add_child(blue)
	var moon := DirectionalLight3D.new()        # the night light: a dim blue, from above
	moon.name = "Moon"
	moon.light_color = Color(0.40, 0.55, 1.0)
	moon.light_energy = 0.0
	moon.shadow_enabled = not phone
	moon.directional_shadow_max_distance = 4.0
	moon.rotation_degrees = Vector3(-80, -20, 0)
	add_child(moon)
	lighting.lamp = sun
	lighting.actinic = blue
	lighting.moon = moon

func _camera() -> void:
	var cam := Camera3D.new()
	cam.fov = 46.0
	cam.near = 0.02
	cam.far = 20.0
	add_child(cam)
	# (low enough that the gravel's cut face shows along the bottom, the waterline still at the top)
	cam.position = Vector3(0, CAM_Y, 1.0)
	cam.look_at(Vector3(0, CAM_Y - 0.02, -0.3))
	camera = cam
	if "--wide" in OS.get_cmdline_user_args():    # debug: the whole tank in view, no pan
		cam.position = Vector3(0, 0.40, 2.35)
		cam.look_at(Vector3(0, 0.36, 0))
		hold_x = 0.0
	var args := OS.get_cmdline_user_args()
	var i := args.find("--pan")
	if i >= 0 and i + 1 < args.size(): pan_period = float(args[i + 1])
	i = args.find("--cam-x")
	if i >= 0 and i + 1 < args.size(): hold_x = float(args[i + 1])
	i = args.find("--perf")                        # acceptance check: frame rate (vsync off), then quit
	if i >= 0 and i + 1 < args.size():
		_perf_secs = float(args[i + 1])
		world.prof = {"fish": 0, "school": 0, "eels": 0}
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	i = args.find("--audit")                       # acceptance check: clipping, then quit
	if i >= 0 and i + 1 < args.size():
		var au := Node.new()
		au.set_script(load("res://fish/audit.gd"))
		add_child(au)
		au.setup(world, self, float(args[i + 1]))
	i = args.find("--cam-pos")                     # debug: put the camera here, looking at --cam-look
	if i >= 0 and i + 6 < args.size():
		cam.position = Vector3(float(args[i + 1]), float(args[i + 2]), float(args[i + 3]))
		cam.look_at(Vector3(float(args[i + 4]), float(args[i + 5]), float(args[i + 6])))
		hold_x = cam.position.x
	i = args.find("--follow")
	if i >= 0 and i + 1 < args.size(): follow = args[i + 1]

# the camera drifts slowly from one end of the tank to the other and back: a sine sweep, so it
# eases in and out at the ends
const PAN_REACH := W * 0.5 - 0.70             # the view is about 1.3 m wide at the rock; the ends show a little side glass
var camera: Camera3D
var pan_period := 120.0
var hold_x := NAN
var pan_t := 0.0
const CAM_Y := 0.31
var shark_cam: Node3D                           # shark mode: the camera follows it (app/shark_mode.gd)
var cam_nudge := Vector2.ZERO                   # the right stick's nudge, -1..1
var pan_hold := false                           # shark mode: the camera holds still while the shark swims off

## shark mode is over: the slow pan carries on from where the camera is (no jump)
func resume_pan() -> void:
	shark_cam = null
	pan_hold = false
	cam_nudge = Vector2.ZERO
	if is_nan(hold_x) and PAN_REACH > 0.0:
		pan_t = pan_period / TAU * acos(clampf(-camera.position.x / PAN_REACH, -1.0, 1.0))
var follow := ""                               # --follow SPECIES: the camera keeps that fish in view (for previews)

var _perf_secs := 0.0
var _perf_t := 0.0
var _perf_ms: PackedFloat32Array = []
var _perf_last := 0

## --perf: frame times after a 5 s warm-up; the average, the slowest 1 % and the worst
func _perf() -> void:
	var now := Time.get_ticks_usec()
	if _perf_last > 0 and _perf_t > 5.0:
		_perf_ms.append((now - _perf_last) / 1000.0)
	_perf_last = now
	if _perf_t > 5.0 + _perf_secs:
		var v := _perf_ms.duplicate(); v.sort()
		var tot := 0.0
		for x in v: tot += x
		var p99 := v[int(v.size() * 0.99)]
		print("[perf] %dx%d  %d frames  average %.2f ms (%.0f fps)  slowest 1%% %.2f ms (%.0f fps)  worst %.2f ms" % [
			get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y, v.size(),
			tot / v.size(), 1000.0 * v.size() / tot, p99, 1000.0 / p99, v[v.size() - 1]])
		var fr: int = Engine.get_process_frames()
		print("[perf] per frame: fish %.2f ms  school %.2f ms  eels %.2f ms  (all frames, warm-up included)" % [
			world.prof.fish / 1000.0 / fr, world.prof.school / 1000.0 / fr, world.prof.eels / 1000.0 / fr])
		get_tree().quit()

func _process(delta: float) -> void:
	if _perf_secs > 0.0:
		_perf_t += delta
		_perf()
	if camera == null or editing:
		return
	pan_t += delta
	if shark_cam != null and not "--cam-pos" in OS.get_cmdline_user_args():   # (--cam-pos holds it, debug)
		# shark mode: the camera keeps the shark in view, the right stick nudges it (it stays
		# behind the glass)
		var tx := clampf(shark_cam.position.x + cam_nudge.x * 0.3, -PAN_REACH - 0.1, PAN_REACH + 0.1)
		camera.position.x = lerpf(camera.position.x, tx, 1.0 - exp(-1.8 * delta))
		var up := clampf((shark_cam.position.y - 0.42) * 0.35, -0.03, 0.06)   # up a little with it
		camera.position.y = lerpf(camera.position.y, CAM_Y + up + cam_nudge.y * 0.08, 1.0 - exp(-2.0 * delta))
		return
	if pan_hold:
		pan_t -= delta
		return
	if absf(camera.position.y - CAM_Y) > 1e-4 and follow == "":
		camera.position.y = lerpf(camera.position.y, CAM_Y, 1.0 - exp(-2.0 * delta))
	if follow != "" and has_node(follow) and "--top" in OS.get_cmdline_user_args():
		# debug: from above, close over the followed fish (to judge how it bends in turns)
		var fp: Vector3 = get_node(follow).follow_point() if get_node(follow).has_method("follow_point") else get_node(follow).position
		var want := Vector3(fp.x, fp.y + 0.75, fp.z)
		camera.position = want if pan_t < 0.1 else camera.position.lerp(want, 1.0 - exp(-2.0 * delta))
		camera.look_at(camera.position + Vector3(0, -1, 0), Vector3(0, 0, -1))
		return
	if follow != "" and has_node(follow) and "--close" in OS.get_cmdline_user_args():
		# debug: a close-up through the front glass, zoomed in on the followed fish (to check the
		# fins, seams and skin as it bends)
		var cn := get_node(follow)
		var cp: Vector3 = cn.follow_point() if cn.has_method("follow_point") else cn.position
		var cw := Vector3(cp.x * 0.85, cp.y + 0.04, D * 0.5 + 0.22)
		var cbl: float = cn.bl if cn.get("bl") != null else 0.2
		camera.fov = clampf(rad_to_deg(2.0 * atan(0.8 * cbl / maxf(camera.position.distance_to(cp), 0.1))), 8.0, 60.0)
		camera.position = cw if pan_t < 0.1 else camera.position.lerp(cw, 1.0 - exp(-3.0 * delta))
		camera.look_at(cp)
		return
	if follow != "" and has_node(follow):
		var fn := get_node(follow)
		var fx: float = fn.follow_point().x if fn.has_method("follow_point") else fn.position.x
		camera.position.x = lerpf(camera.position.x, clampf(fx, -PAN_REACH, PAN_REACH), 1.0 - exp(-1.5 * delta))
		return
	camera.position.x = hold_x if not is_nan(hold_x) else -PAN_REACH * cos(TAU * pan_t / pan_period)

## the sand's height at (x, z): a gently uneven bed, low ripples and mounds
var _sand_noise: FastNoiseLite
func sand_y(x: float, z: float) -> float:
	if _sand_noise == null:
		_sand_noise = FastNoiseLite.new()
		_sand_noise.seed = 3
		_sand_noise.frequency = 2.2
	var edge := clampf(1.0 - absf(x) / (W * 0.5), 0.0, 1.0)
	var y := 0.012 * _sand_noise.get_noise_2d(x, z) + 0.004 * sin(x * 40.0 + z * 9.0) * edge
	# piled up against the rock: the rock's flat bottom is at 0 and the bed rolls about it, so where
	# the gravel dipped the rock's edge showed above it, floating (user 2026-12-17); under the rock and
	# within SKIRT_W of it the bed rises to cover its bottom SKIRT, feathered out
	if world != null:
		var d: float = world.bare_rock(Vector3(x, 0.006, z))
		if d < SKIRT_W:
			y = lerpf(y, maxf(y, SKIRT), smoothstep(SKIRT_W, 0.0, d))
	# banked up a little against the front glass, where its cut face shows (user's serene.png)
	return y + BANK * smoothstep(0.16, 0.3, z)

const SKIRT := 0.014                  # m: how much of the rock's foot the gravel covers
const SKIRT_W := 0.05                 # m: how far out from the rock that pile feathers away
const BANK := 0.05                    # m: how much the gravel rises against the front glass
const BED := 0.08                     # m: how far below the sand's level the gravel's cut face goes
const GRAVEL_TILE := 0.3              # m: one tile of the gravel texture (tools/make_gravel.py)

func _gravel_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://textures/gravel/gravel_albedo.png")
	m.normal_enabled = true
	m.normal_texture = load("res://textures/gravel/gravel_normal.png")
	m.normal_scale = 1.2
	m.roughness_texture = load("res://textures/gravel/gravel_rough.png")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.albedo_color = Color(0.85, 0.85, 0.85)      # (the pebbles show under the lamp and caustics)
	return m

## the gravel's cut face behind the front glass and the end glasses: from the gravel's top down to
## below the bottom of the picture, darker deeper down (less light gets in)
func _gravel_face() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z := D * 0.5 - 0.001
	var sides := [
		[Vector3(-W * 0.5, 0, z), Vector3(W * 0.5, 0, z), Vector3(0, 0, 1)],                   # front
		[Vector3(-W * 0.5 + 0.001, 0, -D * 0.5), Vector3(-W * 0.5 + 0.001, 0, z), Vector3(1, 0, 0)],   # left end
		[Vector3(W * 0.5 - 0.001, 0, z), Vector3(W * 0.5 - 0.001, 0, -D * 0.5), Vector3(-1, 0, 0)],    # right end
	]
	for sd in sides:
		var a: Vector3 = sd[0]
		var b: Vector3 = sd[1]
		var n: Vector3 = sd[2]
		var steps := int(a.distance_to(b) / 0.01)
		for k in steps:
			var p0 := a.lerp(b, float(k) / steps)
			var p1 := a.lerp(b, float(k + 1) / steps)
			var quad := []
			for q in [p0, p1]:
				var top := Vector3(q.x, sand_y(q.x, q.z), q.z)
				var bot := Vector3(q.x, -BED, q.z)
				quad.append([top, bot])
			var verts := [quad[0][0], quad[1][0], quad[1][1], quad[0][0], quad[1][1], quad[0][1]]
			if n.dot((quad[1][0] - quad[0][0]).cross(quad[0][1] - quad[0][0])) > 0:   # (Godot: clockwise is the front)
				verts = [quad[0][0], quad[1][1], quad[1][0], quad[0][0], quad[0][1], quad[1][1]]
			for v: Vector3 in verts:
				var along: float = v.x if absf(n.z) > 0.5 else v.z
				st.set_normal((n + Vector3.UP * 1.2).normalized())   # (lit from above like the top: it faces us, the lamp is overhead)
				st.set_uv(Vector2(along, -v.y) / GRAVEL_TILE)
				var depth := clampf((sand_y(v.x, v.z) - v.y) / 0.05, 0.0, 1.0)
				var c := lerpf(0.85, 0.6, depth)
				st.set_color(Color(c, c, c))
				st.add_vertex(v)
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "GravelFace"
	mi.mesh = st.commit()
	var m := _gravel_material()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true             # (the gravel's top would shadow its own face)
	mi.material_override = m
	add_child(mi)

func _sand() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(W, D)
	pm.subdivide_width = 260                     # 1 cm: fine enough for the pile against the rock
	pm.subdivide_depth = 60
	var st := SurfaceTool.new()                  # a gently uneven bed: low ripples and mounds
	st.create_from(pm, 0)
	var arr := st.commit_to_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for k in v.size():
		var p := v[k]
		p.y = sand_y(p.x, p.z)
		v[k] = p
	arr[Mesh.ARRAY_VERTEX] = v
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(am, 0)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "Sand"
	mi.mesh = st.commit()
	# crushed-coral gravel (our own texture, tools/make_gravel.py; was Poly Haven's shell_floor_01
	# sand until the user asked for gravel like serene.png, 2026-12-15)
	var m := _gravel_material()
	m.uv1_scale = Vector3(W / GRAVEL_TILE, D / GRAVEL_TILE, 1)
	m.albedo_color = Color(0.68, 0.68, 0.68)      # (the top is in the full lamp and the caustics)
	mi.material_override = m
	add_child(mi)
	_gravel_face()

func _rock() -> void:
	var r: Node3D = load("res://models/reef/rockwork.glb").instantiate()
	r.name = "Rock"
	add_child(r)
	for n in r.find_children("*", "Node3D", true, false):
		if n.get_class() == "Node3D":
			markers[String(n.name)] = n.global_position
		elif String(n.name).begins_with("rock_col"):
			n.visible = false
	print("markers: ", markers.keys())

## a glass pane's corners: centred on c at the floor, running along a, the tank's height
func _pane(c: Vector3, a: Vector3) -> Array:
	return [c - a * 0.5, c + a * 0.5, c - a * 0.5 + Vector3.UP * H, c + a * 0.5 + Vector3.UP * H]

func _glass() -> void:
	# the back: a lit blue-green panel, like open water seen through the tank (user 2026-12-18: vivid
	# teal like godrays.mp4, but an aquarium; was royal blue, serene.png); tank/backdrop.gdshader
	var back := MeshInstance3D.new()
	var bq := QuadMesh.new()
	bq.size = Vector2(W, H + 0.1)
	back.mesh = bq
	var bm := ShaderMaterial.new()
	bm.shader = load("res://tank/backdrop.gdshader")
	bm.set_shader_parameter("height", H)
	lighting.sky = bm
	back.material_override = bm
	back.position = Vector3(0, H * 0.5, -D * 0.5 - 0.002)
	back.name = "Backdrop"
	add_child(back)
	var gm := StandardMaterial3D.new()           # glass: almost clear, a faint sheen
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.8, 0.95, 1.0, 0.04)
	gm.roughness = 0.03
	gm.metallic_specular = 0.9
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var front := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(W, H)
	front.mesh = fq
	front.material_override = gm
	front.position = Vector3(0, H * 0.5, D * 0.5)
	add_child(front)
	# the ends: seen from inside at a slant, glass mirrors almost everything (total internal
	# reflection), so they show the reef again, dimly (user 2026-12-18, reflection.png). Drawn
	# opaque so the screen-space reflections land on them (desktop; the phone sees dark glass).
	var mirrors: Node = null
	if bool(preload("res://app/config.gd").active().reflections) and RenderingServer.get_current_rendering_method() != "gl_compatibility" and not "--no-mirrors" in OS.get_cmdline_user_args():   # (--no-mirrors: debug; the phone too since 2026-12-19, smaller)
		mirrors = Node.new()
		mirrors.name = "Mirrors"
		mirrors.set_script(load("res://tank/mirrors.gd"))
		add_child(mirrors)
		mirrors.setup(lighting.env)
		lighting.mirrors = mirrors
		mirrors.add(Plane(Vector3(0, 0, 1), -D * 0.5), bm, _pane(Vector3(0, 0, -D * 0.5), Vector3.RIGHT * W), back)
	for side in [-1.0, 1.0]:
		var em := ShaderMaterial.new()
		em.shader = load("res://tank/mirror_glass.gdshader")
		var g := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(D, H)
		g.mesh = q
		g.material_override = em
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.position = Vector3(side * W * 0.5, H * 0.5, 0)
		g.rotation_degrees = Vector3(0, 90, 0)
		add_child(g)
		if mirrors:
			mirrors.add(Plane(Vector3(-side, 0, 0), -W * 0.5), em,
				_pane(Vector3(side * W * 0.5, 0, 0), Vector3.BACK * D), g)
	# the black trim of a rimmed tank: along the top and down the four corners (so it reads as an
	# aquarium at the ends of the pan)
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.015, 0.015, 0.018)
	tm.roughness = 0.4
	var trims := [
		[Vector3(0, H + 0.015, D * 0.5 + 0.004), Vector3(W + 0.016, 0.03, 0.008)],
		[Vector3(0, H + 0.015, -D * 0.5 - 0.006), Vector3(W + 0.016, 0.03, 0.008)],
		[Vector3(-W * 0.5 - 0.004, H + 0.015, 0), Vector3(0.008, 0.03, D + 0.016)],
		[Vector3(W * 0.5 + 0.004, H + 0.015, 0), Vector3(0.008, 0.03, D + 0.016)],
	]
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			trims.append([Vector3(sx * (W * 0.5 + 0.002), H * 0.5, sz * (D * 0.5 + 0.002)), Vector3(0.012, H, 0.012)])
	for t in trims:
		var tr := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = t[1]
		tr.mesh = bx
		tr.material_override = tm
		tr.position = t[0]
		tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(tr)
	var surf := MeshInstance3D.new()             # the water's surface, seen from below
	var sp := PlaneMesh.new()                    
	sp.size = Vector2(W, D)
	surf.mesh = sp
	var sm := ShaderMaterial.new()
	sm.shader = load("res://tank/surface.gdshader")
	lighting.surface = sm
	surf.material_override = sm
	surf.position = Vector3(0, H, 0)
	surf.name = "Surface"
	add_child(surf)
	if "--top" in OS.get_cmdline_user_args():
		surf.visible = false                  # debug view from above: see through the top

# --- corals -----------------------------------------------------------------------------------
# Stocked in tiers like a mature reef tank (the user's layer.png, then better.png): stubby branching
# colonies crown the rock, polyp balls and brains on the slopes and low down, encrusting kinds on
# its faces. All procedural: blender/new_corals.py and blender/torch_coral.py. The Smithsonian scans
# (blender/corals.py) were swapped out on 2026-12-15 by tools/restock_corals.py; data/corals.json
# keeps every spot, so these lists only matter with --replace-corals.
const TOP := ["branch_red", "branch_red", "branch_orange", "branch_orange", "branch_purple", "branch_purple",
	"branch_pink", "branch_green", "branch_teal", "branch_blue_table", "polyp_ball_yellow"]
const MID := ["branch_red", "branch_orange", "branch_purple", "branch_green", "branch_green", "branch_teal",
	"polyp_ball_green", "polyp_ball_green", "polyp_ball_yellow", "polyp_ball_lime", "polyp_ball_purple",
	"brain_coral_green", "torch_coral"]
const LOW := ["brain_coral_green", "brain_coral_green", "polyp_ball_green", "maze_coral_purple", "polyp_ball_lime",
	"polyp_ball_purple", "torch_coral", "encrusting_red"]
const FACE := ["encrusting_red", "zoanthids", "sun_polyps", "polyp_ball_purple", "polyp_ball_lime", "polyp_ball_green",
	"maze_coral_purple", "brain_coral_green"]
# (name, x, z, scale): on the sand
const SAND := [["brain_coral_green", -0.30, 0.12, 0.8], ["brain_coral_green", 0.95, 0.14, 0.7],
	["maze_coral_purple", -1.20, -0.16, 1.0], ["polyp_ball_green", 1.16, 0.02, 0.8],
	["torch_coral", -0.05, 0.12, 0.8], ["polyp_ball_yellow", 0.42, 0.10, 0.7]]

var _coral_spots: Array[Vector3] = []
## corals taken out by the user (by placing order), their spots kept so the rest don't move
const REMOVED_CORALS: Array[int] = [7, 17, 18, 21, 37, 66, 71, 76, 86, 91, 95, 97]   # user, remove.png 2026-12-14: the right pile's front face

var _layout: Array = []                       # every coral's placement, for data/corals.json

func _coral(model: String, pos: Vector3, nrm: Vector3, lean: float, s: float, crng: RandomNumberGenerator) -> void:
	var rot := crng.randf()
	_layout.append([model, [pos.x, pos.y, pos.z], [nrm.x, nrm.y, nrm.z], lean, s, rot])
	_coral_at(model, pos, nrm, lean, s, rot)

## the bubble-tip anemone is in the layout too (user 2026-12-17: the VR editor could not pick it),
## so the editor can move it; _animals() puts the clownfish wherever it stands
const BUBBLE_TIP := "bubble_tip_anemone"

var editing := false                            # app/editor.gd has the camera
var coral_nodes := {}                           # layout index: its coral (for the editor)

## where a coral sits: standing on the surface (leaning its share toward the normal), turned, sized
static func coral_xf(pos: Vector3, nrm: Vector3, lean: float, s: float, rot: float) -> Transform3D:
	var up := Vector3.UP.lerp(nrm, lean).normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(side, up, side.cross(up)).rotated(up, rot * TAU).scaled(Vector3.ONE * s),
		pos - nrm * 0.008 * s)                  # sunk in a little, so no gap shows

func _coral_at(model: String, pos: Vector3, nrm: Vector3, lean: float, s: float, rot: float) -> void:
	var idx := _coral_spots.size()
	if idx in REMOVED_CORALS or s <= 0.0:     # (size 0: deleted in the editor)
		_coral_spots.append(pos)              # (its spot stays taken)
		return
	var bubble := model == BUBBLE_TIP           # (the clownfish's anemone: its own folder, no obstacle)
	var co: Node3D = load("res://models/reef/bubble_tip_anemone.glb" if bubble else "res://models/reef/corals/%s.glb" % model).instantiate()
	co.name = model
	var proc: bool = bubble or model == "torch_coral" or NEW_CORALS.any(func(c): return c[0] == model)
	if proc:
		co.set_script(load("res://reef/anemone.gd"))
	add_child(co)
	lighting.glowing.append_array(ReefLooks.coral_glow(co, _glow_seen))
	co.transform = coral_xf(pos, nrm, lean, s, rot)
	coral_nodes[idx] = co
	if proc:
		co._ready()
		_collect_tentacles(co)
	_coral_spots.append(pos)
	if "--coral-ids" in OS.get_cmdline_user_args():     # debug: each coral's number
		var lb := Label3D.new()
		lb.text = str(idx)
		lb.fixed_size = true
		lb.pixel_size = 0.0012
		lb.no_depth_test = true
		lb.font_size = 22
		lb.outline_size = 8
		lb.modulate = Color(1, 1, 0.2)
		add_child(lb)
		lb.position = pos + nrm * 0.03
		print("[coral] %d %s %s" % [idx, model, pos])
	_coral_register(idx)

## a coral's part in the fish's world: its round obstacle and its meshes for the moray's routes;
## again whenever the layout editor moves, sizes, turns or removes it (the animals live on there)
var _coral_obst := {}                          # layout index: its obstacle entry in the world
var _coral_cm := {}                            # layout index: its entries in world.coral_meshes
var _anemone_crown := 0.10
func _coral_register(idx: int) -> void:
	if _coral_obst.has(idx):
		world.remove_obstacle(_coral_obst[idx])
		_coral_obst.erase(idx)
	if _coral_cm.has(idx):                      # (a new array: the moray's planner may be reading the old one on its thread)
		var old: Array = _coral_cm[idx]
		world.coral_meshes = world.coral_meshes.filter(func(e): return not old.has(e))
		_coral_cm.erase(idx)
	var co: Node3D = coral_nodes.get(idx)
	if co == null or not co.visible: return
	var cm: Array = []
	for mi in co.find_children("*", "MeshInstance3D", true, false):
		cm.append([mi.mesh, mi.global_transform])
	if world.fish.is_empty(): world.coral_meshes.append_array(cm)
	else: world.coral_meshes = world.coral_meshes + cm
	_coral_cm[idx] = cm
	if co.name == BUBBLE_TIP:
		_anemone_moved(co)
		return                                  # (the clownfish live in it: no obstacle)
	# for the fish: a round obstacle a little smaller than the colony (branches are porous)
	var box := AABB()
	var first := true
	for mi in co.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		_coral_obst[idx] = world.add_obstacle(box.get_center(), 0.42 * maxf(box.size.x, maxf(box.size.y, box.size.z)))

## the bubble-tip anemone moved in the editor: its clownfish follow it home
func _anemone_moved(a: Node3D) -> void:
	if world.fish.is_empty(): return            # (at the start _animals() sets them up)
	var p := a.position
	for f in world.fish:
		if String(f.name).begins_with("ocellaris_clownfish") and f.nestle_point != Vector3.INF:
			f.home = p + Vector3(0, _anemone_crown * 1.1, 0)
			f.nestle_point = p + Vector3(0, _anemone_crown * 0.72, 0)
	if not world.moray_avoid.is_empty() and _anemone_avoid != null:
		_anemone_avoid[0] = p + Vector3(0, _anemone_crown * 0.4, 0)
var _anemone_avoid = null

func _collect_tentacles(root: Node) -> void:
	for mi in root.find_children("*tentacles*", "MeshInstance3D", true, false):
		var m = mi.material_override if mi.material_override else mi.get_surface_override_material(0)
		if m is ShaderMaterial:
			lighting.tentacles.append(m)

func _free_spot(p: Vector3, d: float) -> bool:
	for q in _coral_spots:
		if q.distance_to(p) < d:
			return false
	return true

## the corals: from data/corals.json, the layout frozen on 2026-12-14 so that changes to the rock
## do not move them (--replace-corals places them afresh on the rock by the old random scheme;
## --dump-corals writes that placement to the file)
const LAYOUT := "res://data/corals.json"
## an exported build cannot write res://, so its layout editor saves to user://corals.json
## (~/.local/share/reef/corals.json), and that copy wins over the built-in layout
const USER_LAYOUT := "user://corals.json"
static func layout_save_path() -> String:
	return LAYOUT if OS.has_feature("editor") else USER_LAYOUT
static func layout_load_path() -> String:
	var p := layout_save_path()
	return p if FileAccess.file_exists(p) else LAYOUT
func _corals() -> void:
	var args := OS.get_cmdline_user_args()
	if FileAccess.file_exists(LAYOUT) and not "--replace-corals" in args:
		var data: Array = JSON.parse_string(FileAccess.get_file_as_string(layout_load_path()))
		var have := {}
		for e in data:
			_layout.append(e)
			have[e[0]] = true
			_coral_at(e[0], Vector3(e[1][0], e[1][1], e[1][2]), Vector3(e[2][0], e[2][1], e[2][2]), e[3], e[4], e[5])
		if not have.has(NEW_CORALS[0][0]):
			_place_new_corals()           # not in the saved layout yet (--dump-corals saves them)
	else:
		_place_corals()
		_place_new_corals()
	if "--dump-corals" in args:
		var f := FileAccess.open(LAYOUT, FileAccess.WRITE)
		f.store_string(JSON.stringify(_layout, "", false, true))
		print("[corals] %d placements written to %s" % [_layout.size(), LAYOUT])

func _place_corals() -> void:
	var space := get_world_3d().direct_space_state
	var crng := RandomNumberGenerator.new()
	crng.seed = 2412
	var mouth := _m("cave_mouth", Vector3(-0.98, 0.09, 0.08))
	var arch := _m("overhang", Vector3(-0.52, 0.26, -0.04))
	# from above: the tops and upper slopes
	for i in 2500:
		if _coral_spots.size() >= 75:
			break
		var from := Vector3(crng.randf_range(-1.22, 1.22), 1.5, crng.randf_range(-0.24, 0.16))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 2.0))
		if not hit or hit.normal.y < 0.35:
			continue
		var p: Vector3 = hit.position
		if p.y < 0.03:
			continue
		var tier: Array = TOP if p.y > 0.24 else (MID if p.y > 0.11 else LOW)
		var s := crng.randf_range(0.75, 1.25) * (1.15 if tier == TOP else 0.9)
		if not _free_spot(p, 0.085 * s):
			continue
		_coral(tier[crng.randi() % tier.size()], p, hit.normal, 0.45, s, crng)
	# from the front: the rock faces, kept clear of the cave mouth and the space under the arch
	var placed := 0
	for i in 1500:
		if placed >= 28:
			break
		var from := Vector3(crng.randf_range(-1.20, 1.20), crng.randf_range(0.03, 0.30), 0.6)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.FORWARD * 1.2))
		if not hit or hit.normal.z < 0.3:
			continue
		var p: Vector3 = hit.position
		if Vector2(p.x - mouth.x, p.y - mouth.y).length() < 0.13:
			continue
		if absf(p.x - arch.x) < 0.22 and p.y < arch.y + 0.03:
			continue
		if p.x > -0.90 and p.x < -0.70 and p.y > 0.06 and p.y < 0.30:   # the shrimp's view into the arch
			continue
		var s := crng.randf_range(0.55, 0.85)
		if not _free_spot(p, 0.075 * s):
			continue
		_coral(FACE[crng.randi() % FACE.size()], p, hit.normal, 0.75, s, crng)
		placed += 1
	for c in SAND:
		_coral(c[0], Vector3(c[1], 0.0, c[2]), Vector3.UP, 0.0, c[3], crng)

## The sixteen added on 2026-12-15 (blender/new_corals.py, original models guided by the user's
## coral1-7 and anemone1-9 pictures): (model, where, scale). Where: "top" the rock's crown, "back"
## the crown towards the back (the tall fans, turned to face the glass), "mid" the lower slopes,
## "face" the rock's front faces, "sand" the sand in front.
const NEW_CORALS := [["sea_fan_orange", "back", 1.25], ["sea_fan_red", "back", 1.2],
	["soft_tree_pink", "top", 1.0], ["tube_sponge_red", "top", 1.0], ["toadstool_lavender", "top", 1.0],
	["brain_coral_yellow", "mid", 0.9], ["maze_coral_neon", "mid", 1.0], ["torch_coral_violet", "mid", 0.9],
	["anemone_green_tip", "mid", 0.9], ["anemone_white_disc", "mid", 0.8], ["beadlet_red", "mid", 1.0],
	["anemone_orange_group", "mid", 1.0], ["zoanthids", "face", 0.9], ["sun_polyps", "face", 0.9],
	["anemone_long_peach", "sand", 0.9], ["anemone_magnificent", "sand", 0.9]]

func _place_new_corals() -> void:
	var space := get_world_3d().direct_space_state
	var crng := RandomNumberGenerator.new()
	crng.seed = 1512
	var mouth := _m("cave_mouth", Vector3(-0.98, 0.09, 0.08))
	var arch := _m("overhang", Vector3(-0.52, 0.26, -0.04))
	var clown_home := Vector3(0.30, 0.0, 0.12)
	var eels := Vector3(0.62, 0.0, 0.12)            # the garden eels' colony (setup below)
	var burrow := _m("burrow", Vector3(-0.60, 0, 0.16))   # the firefish
	for c in NEW_CORALS:
		var model: String = c[0]
		var where: String = c[1]
		var s: float = c[2]
		var ok := false
		for i in 4000:
			var from: Vector3
			var dir := Vector3.DOWN
			match where:
				"back": from = Vector3(crng.randf_range(-1.15, 1.15), 1.5, crng.randf_range(-0.20, 0.0))
				"face":
					from = Vector3(crng.randf_range(-1.15, 1.15), crng.randf_range(0.04, 0.26), 0.6)
					dir = Vector3.FORWARD
				"sand": from = Vector3(crng.randf_range(-1.15, 1.15), 1.5, crng.randf_range(-0.04, 0.13))
				_: from = Vector3(crng.randf_range(-1.10, 1.10), 1.5, crng.randf_range(-0.12, 0.16))   # (the front half: seen)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 2.0))
			if where == "sand":
				# the sand has no collider: the spot is clear if the ray meets no rock above it
				if hit and hit.position.y > 0.01:
					continue
				hit = {"position": Vector3(from.x, 0.0, from.z), "normal": Vector3.UP}
			if not hit:
				continue
			var p: Vector3 = hit.position
			var n: Vector3 = hit.normal
			match where:
				"back", "top":
					if n.y < 0.5 or p.y < 0.20: continue
				"mid":
					if n.y < 0.45 or p.y < 0.04 or p.y > 0.30: continue
				"face":
					if n.z < 0.3: continue
				"sand":
					if p.y > 0.01 or Vector2(p.x - clown_home.x, p.z - clown_home.z).length() < 0.25: continue
					if Vector2(p.x - eels.x, p.z - eels.z).length() < 0.32 or Vector2(p.x - burrow.x, p.z - burrow.z).length() < 0.2: continue
			if Vector2(p.x - mouth.x, p.y - mouth.y).length() < 0.15:
				continue
			if absf(p.x - arch.x) < 0.24 and p.y < arch.y + 0.03 and where != "back":
				continue
			if p.x > -0.90 and p.x < -0.70 and p.y > 0.06 and p.y < 0.30:   # the shrimp's view into the arch
				continue
			var room: float = {"back": 0.08, "sand": 0.12, "face": 0.065}.get(where, 0.07) * s
			if not _free_spot(p, room):
				continue
			if where == "back":
				# the fans stand upright, turned to face the glass
				var rot := crng.randf_range(-0.05, 0.05) + (0.5 if crng.randf() < 0.5 else 0.0)
				_layout.append([model, [p.x, p.y, p.z], [n.x, n.y, n.z], 0.1, s, rot])
				_coral_at(model, p, n, 0.1, s, rot)
			else:
				_coral(model, p, n, 0.75 if where == "face" else (0.0 if where == "sand" else 0.4), s, crng)
			ok = true
			break
		if not ok:
			push_warning("[corals] no room for %s (%s)" % [model, where])

# --- animals ----------------------------------------------------------------------------------

func _place(species: String, pos: Vector3, facing: Vector3, clip: String, scale_ := 1.0) -> Node3D:
	var f: Node3D = load("res://models/fish/%s.glb" % species).instantiate()
	add_child(f)
	if species != "cleaner_shrimp":
		ReefLooks.dress_fish(f, species)
	f.position = pos
	f.look_at(pos + facing.normalized(), Vector3.UP, true)   # the models face +Z
	f.scale = Vector3.ONE * scale_
	var aps := f.find_children("*", "AnimationPlayer", true, false)
	if aps.size() > 0:
		var ap: AnimationPlayer = aps[0]
		var name := clip if ap.has_animation(clip) else String(ap.get_animation_list()[0])
		ap.get_animation(name).loop_mode = Animation.LOOP_LINEAR
		ap.play(name)
		ap.seek(rng.randf() * ap.current_animation_length, true)
	return f

func _m(name: String, fallback: Vector3) -> Vector3:
	return markers.get(name, fallback)

## how many of a species to put in (the settings, with --config)
var _cfg := {}
func _n(species: String) -> int:
	if _cfg.is_empty(): _cfg = preload("res://app/config.gd").active()
	return int(_cfg.get(species, 1))

## an alternate colour pattern on the same model: its body texture swapped (user's photo
## assets/photos/ocellaris_clownfish_alt/altclown.png, painted by tools/paint_alt_clown.py)
func _alt_pattern(f: Node3D, which: String, tex_path: String) -> void:
	var tex: Texture2D = load(tex_path)
	for mi in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for s in m.mesh.get_surface_count():
			var mat = m.get_surface_override_material(s)
			if mat == null: mat = m.get_active_material(s)
			if mat is StandardMaterial3D and mat.albedo_texture and which in mat.albedo_texture.resource_path:
				var nm: StandardMaterial3D = mat.duplicate()
				nm.albedo_texture = tex
				m.set_surface_override_material(s, nm)

## a spot of open sand by the rock for an extra mandarin
func _sand_spot() -> Vector3:
	for t in 40:
		var p := Vector3(rng.randf_range(-1.0, 1.0), 0.014, rng.randf_range(0.13, 0.22))
		var r: float = world.rock(p)
		if r > 0.06 and world._coral(p) > 0.06: return p
	return Vector3(0.62, 0.014, 0.18)

## a free spot of open water for an extra fish
func _open_water(y0: float, y1: float) -> Vector3:
	for t in 30:
		var p := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(y0, y1), rng.randf_range(-0.15, 0.2))
		if world.bare_rock(p) > 0.12 and world._coral(p) > 0.05: return p
	return Vector3(0, y1, 0.1)

func _animals() -> void:
	# the anemone and its clownfish pair (Phase 5: they live in it)
	var a: Node3D = null
	for i in coral_nodes:
		if coral_nodes[i].name == BUBBLE_TIP: a = coral_nodes[i]; break
	if a == null and not _layout.any(func(e): return e[0] == BUBBLE_TIP):
		# not in the layout yet (a layout saved before 2026-12-17): where the rock's marker says
		var p := _m("anemone", Vector3(0.30, 0, 0.12))
		_layout.append([BUBBLE_TIP, [p.x, p.y, p.z], [0.0, 1.0, 0.0], 0.0, 1.0, 0.0])
		_coral_at(BUBBLE_TIP, p, Vector3.UP, 0.0, 1.0, 0.0)
		a = coral_nodes.get(_coral_spots.size() - 1)
	var an_pos: Vector3 = a.position if a else _m("anemone", Vector3(0.30, 0, 0.12))   # (deleted: the clowns keep its spot)
	var crown := 0.10
	if a:
		for mi in a.find_children("*", "MeshInstance3D", true, false):
			crown = maxf(crown, (mi.global_transform * mi.get_aabb()).end.y - an_pos.y)
	_anemone_crown = crown
	var clown_home := an_pos + Vector3(0, crown * 1.1, 0)
	_anemone_avoid = [an_pos + Vector3(0, crown * 0.4, 0), maxf(0.08, crown * 0.75)]
	world.moray_avoid.append(_anemone_avoid)
	var clowns: Array[Node3D] = []
	for k in _n("ocellaris_clownfish"):                # in pairs, all at home in the anemone
		var at := Vector3(-0.05, crown + 0.03, 0.03) if k == 0 else Vector3(0.06, crown + 0.02, -0.02) if k == 1 \
			else Vector3(rng.randf_range(-0.08, 0.08), crown + rng.randf_range(0.02, 0.08), rng.randf_range(-0.06, 0.06))
		# in each pair the female is the bigger one
		var csize := rng.randf_range(1.06, 1.16) if k % 2 == 0 else rng.randf_range(0.82, 0.92)
		var c := _swimmer("ocellaris_clownfish", an_pos + at, Vector3(rng.randf_range(-1, 1), 0, 0.5), clown_home, csize)
		if k % 3 == 1:                             # every third, from the second: the black-and-white one
			_alt_pattern(c, "body_basecolor", "res://models/fish/ocellaris_clownfish_alt_body_basecolor.png")
			_alt_pattern(c, "fins_basecolor", "res://models/fish/ocellaris_clownfish_alt_fins_basecolor.png")
			c.name = "ocellaris_clownfish_alt"
		c.nestle_point = an_pos + Vector3(0, crown * 0.72, 0)
		clowns.append(c)
	for k in range(1, clowns.size(), 2):
		clowns[k - 1].partner = clowns[k]
		clowns[k].partner = clowns[k - 1]
	# open water: the tangs
	for k in _n("yellow_tang"):
		_swimmer("yellow_tang", Vector3(-0.70, 0.50, 0.10) if k == 0 else _open_water(0.35, 0.6), Vector3(1, 0, 0.15))
	for k in _n("blue_tang"):
		_swimmer("blue_tang", Vector3(0.62, 0.55, -0.02) if k == 0 else _open_water(0.35, 0.6), Vector3(-1, 0, 0.2))
	# the royal gramma under the arch, the mandarin on the bottom, the firefish over their burrow
	var arch := _m("overhang", Vector3(-0.52, 0.26, -0.04))
	for k in _n("royal_gramma"):                      # along under the arch
		var off := Vector3(0.0, 0.0, 0.0) if k == 0 else Vector3(rng.randf_range(-0.10, 0.22), rng.randf_range(-0.06, 0.0), rng.randf_range(-0.06, 0.05))
		_swimmer("royal_gramma", arch + Vector3(0, -0.05, 0.12) + off, Vector3(-1, 0, 0.6), arch + Vector3(0, -0.08, 0.12) + off)
	for k in _n("mandarin_dragonet"):                 # each its own patch of sand
		var sp := _sand_spot()
		# a fifth bigger than life: at 6 cm on the sand it was too easy to miss (user 2026-12-14)
		_swimmer("mandarin_dragonet", sp, Vector3(rng.randf_range(-1, 1), 0, 0.5), sp, clampf(1.2 + rng.randfn(0.0, 0.07), 1.08, 1.32))
	# the firefish: pairs, each pair its own burrow (user 2026-12-18: alone or in pairs, they keep
	# close to their burrow and chase off other firefish); the first by the rock's burrow marker
	var burrows: Array[Vector3] = [_m("burrow", Vector3(-0.60, 0, 0.16))]
	var mate: Node3D = null
	for k in _n("firefish_goby"):
		var bi := k / 2
		while burrows.size() <= bi:
			var b := _sand_spot()
			for t in 30:
				var ok := true
				for o in burrows:
					if Vector2(b.x - o.x, b.z - o.z).length() < 0.35: ok = false
				if ok: break
				b = _sand_spot()
			burrows.append(Vector3(b.x, 0, b.z))
		var bur := burrows[bi]
		var off := Vector3(rng.randf_range(-0.04, 0.04), rng.randf_range(0.05, 0.09), rng.randf_range(-0.03, 0.03))
		var ff := _swimmer("firefish_goby", bur + off, Vector3(rng.randf_range(0.4, 1.0), 0, rng.randf_range(0.4, 1.0)), bur + Vector3(0, 0.07, 0))
		ff.hole = bur + Vector3(0.011 if k % 2 == 1 else -0.011, 0, 0)   # (side by side, a mate each)
		if k % 2 == 1 and mate:
			ff.partner = mate; mate.partner = ff
		mate = ff
		if k % 2 == 0: _burrow_hole(bur)
	if _n("green_chromis") > 0:
		_school()
	for k in _n("cleaner_shrimp"): _shrimp(arch, k)
	if _n("garden_eel") > 0:
		# the colony: on the sand cleared in front of the right-hand pile (user, 2026-12-14)
		var ge := Node3D.new()
		ge.set_script(load("res://fish/garden_eels.gd"))
		ge.name = "garden_eels"
		add_child(ge)
		ge.setup(world, self, Vector3(0.62, 0.0, 0.12), _n("garden_eel"), rng.randi())
	if _n("zebra_moray") > 0: _moray()
	if _n("starfish") > 0:
		# sea stars on the glass, mostly the front pane (user 2026-12-18, starfish.png)
		var sf := Node3D.new()
		sf.set_script(load("res://fish/starfish.gd"))
		sf.name = "starfish"
		add_child(sf)
		sf.setup(world, self, _n("starfish"), rng.randi())

## a firefish burrow's mouth: a dark dimple in the sand
func _burrow_hole(p: Vector3) -> void:
	var c := CylinderMesh.new()
	c.top_radius = 0.02; c.bottom_radius = 0.02; c.height = 0.001; c.radial_segments = 20
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.10, 0.08)
	m.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = m
	mi.scale = Vector3(1.0, 1.0, 0.7)
	mi.position = Vector3(p.x, sand_y(p.x, p.z) + 0.0006, p.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "burrow"
	add_child(mi)

func _shrimp(arch: Vector3, k: int = 0) -> void:
	# the cleaner shrimp: its station is up the inside of the arch's left leg
	var shrimp_model: Node3D = load("res://models/fish/cleaner_shrimp.glb").instantiate()
	var sh := Node3D.new()
	sh.set_script(load("res://fish/shrimp.gd"))
	sh.name = "cleaner_shrimp" if k == 0 else "cleaner_shrimp%d" % (k + 1)
	add_child(sh)
	# (and two more, user 2026-12-15: the same arch's right leg, and the low passage under the
	# right-hand rock)
	sh.setup(world, shrimp_model, _m("shrimp", Vector3(-0.74, 0, 0.08)), arch + Vector3(-0.18, -0.10, 0.02), rng.randi(),
		[["arch right", arch + Vector3(0.18, -0.10, 0.02), "right"], ["passage", Vector3(0.68, 0.08, -0.08), "den"]])

func _moray() -> void:
	# the moray in its cave: the node is where its head rests, lurking
	var mouth := _m("cave_mouth", Vector3(-0.98, 0.09, 0.10))
	var mo := Node3D.new()
	mo.set_script(load("res://fish/moray.gd"))
	mo.name = "zebra_moray"
	add_child(mo)
	mo.position = mouth + Vector3(0, -0.01, -0.35)
	var mm: Node3D = load("res://models/fish/zebra_moray.glb").instantiate()
	ReefLooks.dress_fish(mm, "zebra_moray")
	mo.setup(world, mm, rng.randi())

# --- the water: caustics, light shafts, bubbles, drifting specks ---------------------------------

const AIR_STONE := Vector3(1.10, 0.0, -0.20)

func _water() -> void:
	# caustics: one full-screen pass over everything (Forward+: from the normal buffer; Mobile,
	# the Android build: the normals from the depth)
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		var cq := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1, 1)
		cq.mesh = qm
		cq.custom_aabb = AABB(Vector3(-100, -100, -100), Vector3(200, 200, 200))
		var cm := ShaderMaterial.new()
		cm.shader = load("res://tank/caustics.gdshader")
		# (1 mm inside the back and end glass, so the glass itself gets none: on an upright pane the
		# pattern smears into thin streaks that flickered on the end glass, user 2026-12-19)
		cm.set_shader_parameter("tank_min", Vector3(-W * 0.5 + 0.001, -0.05, -D * 0.5 + 0.001))
		cm.set_shader_parameter("tank_max", Vector3(W * 0.5 - 0.001, H, D * 0.5))
		cm.render_priority = -100
		lighting.caustics = cm                # first of the transparent things, so glass and bubbles draw over it
		cq.material_override = cm
		cq.extra_cull_margin = 16384.0
		add_child(cq)
	# sun rays (desktop): shafts fanning down from a sun above the water, through the whole volume
	# (tank/sunrays.gdshader; user 2026-12-18, godrays.mp4). The phone keeps the cheaper cards.
	if not phone and RenderingServer.get_current_rendering_method() != "gl_compatibility" and not "--no-rays" in OS.get_cmdline_user_args():   # (--no-rays: debug)
		var rq := MeshInstance3D.new()
		var rqm := QuadMesh.new()
		rqm.size = Vector2(1, 1)
		rq.mesh = rqm
		rq.custom_aabb = AABB(Vector3(-100, -100, -100), Vector3(200, 200, 200))
		rq.extra_cull_margin = 16384.0
		var rm := ShaderMaterial.new()
		rm.shader = load("res://tank/sunrays.gdshader")
		rm.set_shader_parameter("surface_y", H)
		rm.set_shader_parameter("tank_min", Vector3(-W * 0.5, -0.05, -D * 0.5))   # (the tank's water)
		rm.set_shader_parameter("tank_max", Vector3(W * 0.5, H, D * 0.5))
		rm.set_shader_parameter("strength", 2.0)
		rm.render_priority = -99                  # (just after the caustics)
		lighting.add_shaft(rm)
		rq.material_override = rm
		rq.name = "SunRays"
		add_child(rq)
	# light shafts (the phone): soft cards slanting down from the surface, along the lamp
	var shader := load("res://tank/shaft.gdshader")
	for k in (12 if phone else 0):
		var card := MeshInstance3D.new()
		var q := QuadMesh.new()
		var wid := rng.randf_range(0.07, 0.18)
		q.size = Vector2(wid, 0.9)
		q.center_offset = Vector3(0, -0.45, 0)   # hangs from its top edge
		card.mesh = q
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("phase", rng.randf() * TAU)
		m.set_shader_parameter("strength", rng.randf_range(0.06, 0.12))
		lighting.add_shaft(m)
		card.material_override = m
		add_child(card)
		card.position = Vector3(rng.randf_range(-W * 0.5 + 0.1, W * 0.5 - 0.1), H, rng.randf_range(-0.25, 0.05))
		card.rotation = Vector3(deg_to_rad(-12.0), rng.randf_range(-0.25, 0.25), deg_to_rad(rng.randf_range(-6.0, 6.0)))
	# the air stone and its stream of bubbles
	var stone := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.012
	cy.bottom_radius = 0.014
	cy.height = 0.018
	stone.mesh = cy
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.55, 0.55, 0.58)
	sm.roughness = 1.0
	stone.material_override = sm
	stone.position = AIR_STONE + Vector3(0, 0.006, 0)
	add_child(stone)
	var bub := GPUParticles3D.new()
	bub.amount = 272                           # (160 until the user asked for 70% more, 2026-12-20)
	bub.lifetime = 3.6
	bub.preprocess = 4.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.008
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = 0.12
	pm.initial_velocity_max = 0.22
	pm.gravity = Vector3(0, 0.05, 0)          # buoyancy: they speed up a little as they rise
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 1.5
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.06
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	bub.process_material = pm
	var sphere := SphereMesh.new()
	sphere.radius = 0.0018
	sphere.height = 0.0036
	sphere.radial_segments = 10
	sphere.rings = 6
	var bm := ShaderMaterial.new()
	bm.shader = load("res://tank/bubble.gdshader")
	sphere.material = bm
	bub.draw_pass_1 = sphere
	bub.visibility_aabb = AABB(Vector3(-0.2, -0.05, -0.2), Vector3(0.4, H + 0.1, 0.4))
	bub.position = AIR_STONE + Vector3(0, 0.016, 0)
	add_child(bub)
	# drifting specks: tiny pale motes all through the water
	var sp := GPUParticles3D.new()
	sp.amount = 500
	sp.lifetime = 30.0
	sp.preprocess = 30.0
	var spm := ParticleProcessMaterial.new()
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	spm.emission_box_extents = Vector3(W * 0.5, H * 0.5, D * 0.5)
	spm.direction = Vector3(1, 0, 0.3)
	spm.spread = 180.0
	spm.initial_velocity_min = 0.002
	spm.initial_velocity_max = 0.008
	spm.gravity = Vector3(0, -0.0008, 0)
	spm.turbulence_enabled = true
	spm.turbulence_noise_strength = 0.3
	spm.turbulence_influence_min = 0.002
	spm.turbulence_influence_max = 0.006
	spm.scale_min = 0.4
	spm.scale_max = 1.2
	sp.process_material = spm
	var mote := QuadMesh.new()
	mote.size = Vector2(0.0012, 0.0012)
	var mm := StandardMaterial3D.new()
	mm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.albedo_color = Color(0.85, 0.92, 0.9, 0.35)
	mote.material = mm
	sp.draw_pass_1 = mote
	sp.visibility_aabb = AABB(Vector3(-W, -0.1, -D), Vector3(2 * W, H + 0.2, 2 * D))
	sp.position = Vector3(0, H * 0.5, 0)
	add_child(sp)

# --- the green chromis school: one MultiMesh, swimming in the vertex shader ---------------------

func _swimmer(species: String, pos: Vector3, facing: Vector3, home := Vector3.INF, size := 0.0) -> Node3D:
	var model: Node3D = load("res://models/fish/%s.glb" % species).instantiate()
	ReefLooks.dress_fish(model, species)
	var f := Node3D.new()
	f.set_script(Fish)
	f.name = species
	f.size = size if size > 0.0 else clampf(1.0 + rng.randfn(0.0, 0.07), 0.86, 1.14)   # no two quite alike
	add_child(f)
	f.setup(world, species, model, pos, facing, rng.randi(), home)
	return f

func _school() -> void:
	var src: Node3D = load("res://models/fish/green_chromis.glb").instantiate()
	var mi: MeshInstance3D = src.find_children("*", "MeshInstance3D", true, false)[0]
	var mesh: ArrayMesh = mi.mesh.duplicate()
	var aabb := mesh.get_aabb()
	var shader := load("res://tank/chromis.gdshader")
	for s in mesh.get_surface_count():
		var sm: StandardMaterial3D = mi.get_active_material(s)
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("albedo_tex", sm.albedo_texture)
		m.set_shader_parameter("albedo_col", sm.albedo_color)
		m.set_shader_parameter("fins", String(sm.resource_name).begins_with("fish_fins"))
		m.set_shader_parameter("eye", String(sm.resource_name).begins_with("fish_eye"))
		m.set_shader_parameter("z_head", aabb.end.z)
		m.set_shader_parameter("z_tail", aabb.position.z)
		mesh.surface_set_material(s, m)
	src.free()
	var school := MultiMeshInstance3D.new()
	school.set_script(School)
	school.name = "chromis_school"
	add_child(school)
	school.setup(world, mesh, _n("green_chromis"), Vector3(0.1, 0.55, 0.0), rng.randi())

