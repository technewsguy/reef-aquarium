extends Node
## Screensaver mode (Phase 6), `reef --screensaver`: fullscreen on every screen, the mouse
## hidden, and gone at the first key, click or mouse move (after a 1 s grace, so the launch
## itself does not close it). Controllers don't close it (shark mode will use them).
## Screens (multi_monitor in reef.toml):
## - span: two screens side by side show one wide tank, the camera's view split between them
##   (each half its own off-centre frustum, so the picture runs on across the seam);
## - mirror: every screen shows the same view;
## - primary: only the first screen.
## Plasma's lock and screen-off timers still work unless keep_awake is set. On battery it runs at
## 30 fps. `--span-half left|right` renders one half of the span view in the ordinary window
## (to check the seam without taking over the screens).

const Config := preload("res://app/config.gd")
const SPAN_FOV := 25.8                     # deg, vertical: across 32:9 the tank's width fills the view
const SPAN_POS := Vector3(0, 0.37, 1.55)
const SPAN_LOOK := Vector3(0, 0.335, -0.05)

var main: Node3D
var cfg := {}
var _t := 0.0
var _moved := Vector2.ZERO
var _cams: Array[Camera3D] = []            # the extra screens' cameras, following the main one
var _span := false

func setup(m: Node3D, saver: bool) -> void:
	main = m
	cfg = Config.load_config()
	var args := OS.get_cmdline_user_args()
	var i := args.find("--span-half")
	if i >= 0 and i + 1 < args.size():
		_span_camera(main.camera, args[i + 1] == "right", 16.0 / 9.0)
		return
	var qi := args.find("--quit-at")
	if qi >= 0 and qi + 1 < args.size():
		_quit_at = float(args[qi + 1]); set_process(true)
	if not saver:
		return
	DisplayServer.screen_set_keep_on(bool(cfg.keep_awake))
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	if _on_battery(): Engine.max_fps = 30
	elif int(cfg.max_fps) > 0: Engine.max_fps = int(cfg.max_fps)
	var screens := range(DisplayServer.get_screen_count())
	screens.sort_custom(func(a, b): return DisplayServer.screen_get_position(a).x < DisplayServer.screen_get_position(b).x)
	var mode: String = cfg.multi_monitor
	if screens.size() < 2 or not DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS):
		mode = "primary"
	var win := get_window()
	if mode == "primary":
		screens = [DisplayServer.get_primary_screen()]
	win.current_screen = screens[0]
	win.mode = Window.MODE_FULLSCREEN
	get_viewport().gui_embed_subwindows = false
	_span = mode == "span" and screens.size() == 2
	if _span:
		var s0 := DisplayServer.screen_get_size(screens[0])
		_span_camera(main.camera, false, float(s0.x) / s0.y)
	for k in range(1, screens.size()):
		if mode == "span" and k > 1: break
		var w := Window.new()
		w.title = "Reef"
		w.current_screen = screens[k]
		w.mode = Window.MODE_FULLSCREEN
		w.borderless = true
		add_child(w)
		w.window_input.connect(_on_input)
		var c := Camera3D.new()
		w.add_child(c)
		c.current = true
		if _span:
			var s := DisplayServer.screen_get_size(screens[k])
			_span_camera(c, true, float(s.x) / s.y)
		else:
			c.fov = main.camera.fov
		c.near = main.camera.near; c.far = main.camera.far
		_cams.append(c)
	set_process(true)
	set_process_input(true)

## one half of a view twice as wide as a screen of this aspect: an off-centre frustum
func _span_camera(c: Camera3D, right: bool, aspect: float) -> void:
	main.camera.fov = SPAN_FOV
	main.camera.position = SPAN_POS
	main.camera.look_at(SPAN_LOOK)
	main.hold_x = 0.0
	var h := 2.0 * c.near * tan(deg_to_rad(SPAN_FOV) * 0.5)    # near-plane height
	c.projection = Camera3D.PROJECTION_FRUSTUM
	c.keep_aspect = Camera3D.KEEP_HEIGHT
	c.size = h
	c.frustum_offset = Vector2((0.5 if right else -0.5) * h * aspect, 0.0)

func _ready() -> void:
	set_process(false)
	set_process_input(false)

var _quit_at := -1.0                       # --quit-at T: a fake mouse move T s in, which quits it (debug)

func _process(delta: float) -> void:
	_t += delta
	if _quit_at > 0.0 and _t >= _quit_at:
		_quit_at = -1.0
		print("[saver] a fake mouse move (--quit-at)")
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(40, 0)
		Input.parse_input_event(mm)
	for c in _cams:
		c.global_transform = main.camera.global_transform
		if not _span: c.fov = main.camera.fov

func _input(e: InputEvent) -> void:
	_on_input(e)

func _on_input(e: InputEvent) -> void:
	if _t < 1.0:
		return
	var quit := false
	if e is InputEventKey or e is InputEventMouseButton or e is InputEventScreenTouch:
		quit = e.is_pressed()
	elif e is InputEventMouseMotion:
		_moved += (e as InputEventMouseMotion).relative
		quit = _moved.length() > 12.0
	if quit:
		_quit()

## quit, and make sure of it: on the real display Godot's shutdown has been seen to hang (the window
## gone, the process left waiting), so a watchdog ends the process if it is still here 3 s later
## (nothing needs saving). The watchdog is a separate little process, not a thread in here: a thread's
## script is freed with the scene, and waking after that it crashed Godot (a core dump and a crash
## report on every slow exit, user 2026-12-15). SIGKILL leaves no core dump.
var _watchdog := false
func _quit() -> void:
	if _watchdog: return
	_watchdog = true
	OS.create_process("/bin/sh", ["-c", "sleep 3; kill -KILL %d 2>/dev/null" % OS.get_process_id()])
	get_tree().quit()

static func _on_battery() -> bool:
	var d := DirAccess.open("/sys/class/power_supply")
	if d == null: return false
	for n in d.get_directories():
		if not n.begins_with("BAT"): continue
		var f := FileAccess.open("/sys/class/power_supply/%s/status" % n, FileAccess.READ)
		if f and f.get_as_text().strip_edges() == "Discharging": return true
	return false
