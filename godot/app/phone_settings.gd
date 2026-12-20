extends CanvasLayer
## The phone app's settings (user 2026-12-19: "we need a way to access the settings"): tap the tank
## and a panel opens with the lighting, the reflections, the bubbling sound and how many of each animal. Apply saves
## them (app/config.gd, user://reef.toml) and builds the tank again; Close leaves it as it was.
## A hint says so for the first few seconds.

const Config := preload("res://app/config.gd")
# [setting, name] in the order of the desktop tray widget
const ANIMALS := [["green_chromis", "Green chromis"], ["blue_tang", "Blue tang"], ["yellow_tang", "Yellow tang"],
	["ocellaris_clownfish", "Clownfish"], ["royal_gramma", "Royal gramma"], ["firefish_goby", "Firefish"],
	["mandarin_dragonet", "Mandarin dragonet"], ["garden_eel", "Garden eels"], ["cleaner_shrimp", "Cleaner shrimp"],
	["starfish", "Starfish"], ["zebra_moray", "Zebra moray"]]
const LIGHTS := [["clock", "Time of day"], ["day", "Day"], ["blue", "Dawn / dusk"], ["night", "Night"],
	["cycle", "A day in 24 minutes"]]

var cfg := {}
var panel: Control
var counts := {}                   # setting -> its count Label
var lighting: OptionButton
var reflections: Button
var bubbles: Button
var _sound := 2                    # SOUNDS index
const SOUNDS := ["", "water", "water2", "water3"]
var hint: Label
var _down_at := -1.0
var _down_pos := Vector2.ZERO

func _ready() -> void:
	layer = 10
	var th := Theme.new()
	var px := _px()
	th.default_font_size = int(px * 0.34)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = th
	add_child(root)
	hint = Label.new()
	hint.text = "Tap for settings"
	hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position.y -= px * 0.9
	root.add_child(hint)
	var tw := create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(hint, "modulate:a", 0.0, 1.5)
	panel = _build(px)
	root.add_child(panel)
	panel.visible = false

## a "touch unit": about a fingertip on this screen
func _px() -> float:
	return clampf(get_viewport().get_visible_rect().size.y / 9.0, 60.0, 240.0)

func _build(px: float) -> Control:
	var dim := ColorRect.new()                    # the tank dimmed behind the panel; a tap there closes it
	dim.color = Color(0, 0.02, 0.05, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e): if e is InputEventScreenTouch and not e.pressed: _close())
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.10, 0.16, 0.94)
	sb.set_corner_radius_all(int(px * 0.25))
	sb.set_content_margin_all(px * 0.3)
	box.add_theme_stylebox_override("panel", sb)
	box.set_anchors_preset(Control.PRESET_CENTER)
	dim.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(px * 0.15))
	box.add_child(v)
	var title := Label.new()
	title.text = "Reef Aquarium"
	title.add_theme_font_size_override("font_size", int(px * 0.45))
	title.add_theme_color_override("font_color", Color(1.0, 0.70, 0.28))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", int(px * 0.4))
	v.add_child(top)
	var ll := Label.new()
	ll.text = "Lighting"
	top.add_child(ll)
	lighting = OptionButton.new()
	for l in LIGHTS: lighting.add_item(l[1])
	lighting.custom_minimum_size = Vector2(px * 3.2, px * 0.7)
	lighting.get_popup().add_theme_font_size_override("font_size", int(px * 0.34))
	top.add_child(lighting)
	reflections = _button("", px, 3.2)            # (a toggle: Godot's switch picture doesn't scale up)
	reflections.toggle_mode = true
	reflections.toggled.connect(func(on): reflections.text = "Reflections: " + ("on" if on else "off"))
	top.add_child(reflections)
	bubbles = _button("", px, 3.2)                # (cycles: off, water 1, 2, 3)
	bubbles.pressed.connect(func(): _sound = (_sound + 1) % SOUNDS.size(); _show_sound())
	top.add_child(bubbles)
	var grid := GridContainer.new()                # the animals: two columns of name, -, count, +
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", int(px * 0.6))
	grid.add_theme_constant_override("v_separation", int(px * 0.05))
	v.add_child(grid)
	for a in ANIMALS:
		var row := HBoxContainer.new()
		var name := Label.new()
		name.text = a[1]
		name.custom_minimum_size.x = px * 3.6
		row.add_child(name)
		var minus := _button("−", px)
		var n := Label.new()
		n.custom_minimum_size.x = px * 0.8
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var plus := _button("+", px)
		var key: String = a[0]
		minus.pressed.connect(func(): _step(key, -1))
		plus.pressed.connect(func(): _step(key, 1))
		row.add_child(minus); row.add_child(n); row.add_child(plus)
		counts[key] = n
		grid.add_child(row)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", int(px * 0.5))
	v.add_child(buttons)
	var close := _button("Close", px, 2.2)
	close.pressed.connect(_close)
	var apply := _button("Apply", px, 2.2)
	apply.pressed.connect(_apply)
	buttons.add_child(close); buttons.add_child(apply)
	box.resized.connect(func(): box.position = (get_viewport().get_visible_rect().size - box.size) * 0.5)
	return dim

func _button(t: String, px: float, w := 0.8) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(px * w, px * 0.7)
	return b

func _open() -> void:
	cfg = Config.active()
	for k in counts: counts[k].text = str(cfg[k])
	lighting.selected = maxi(0, LIGHTS.map(func(l): return l[0]).find(String(cfg.lighting)))
	reflections.button_pressed = bool(cfg.reflections)
	reflections.text = "Reflections: " + ("on" if reflections.button_pressed else "off")
	_sound = 0 if not bool(cfg.bubbles_sound) else maxi(1, SOUNDS.find(String(cfg.water_sound)))
	_show_sound()
	hint.visible = false
	panel.visible = true

func _show_sound() -> void:
	bubbles.text = ["Sound: off", "Sound: water 1", "Sound: water 2", "Sound: water 3"][_sound]

func _close() -> void:
	panel.visible = false

func _step(k: String, d: int) -> void:
	cfg[k] = clampi(int(cfg[k]) + d, 0, Config.MOST[k])
	counts[k].text = str(cfg[k])

func _apply() -> void:
	cfg.lighting = LIGHTS[lighting.selected][0]
	cfg.reflections = reflections.button_pressed
	cfg.bubbles_sound = _sound != 0
	if _sound != 0: cfg.water_sound = SOUNDS[_sound]
	Config.save_config(cfg)
	panel.visible = false
	# (the tank is built from the settings at the start: the app starts again. Rebuilding the scene
	# in place, reload_current_scene, crashed in the Android engine, 2026-12-19; fine on the desktop)
	OS.set_restart_on_exit(true)
	get_tree().quit()

## a tap on the tank (short, hardly moved) opens the panel
func _unhandled_input(e: InputEvent) -> void:
	if panel.visible or not e is InputEventScreenTouch:
		return
	var t := Time.get_ticks_msec() / 1000.0
	if e.pressed:
		_down_at = t; _down_pos = e.position
	elif _down_at >= 0.0 and t - _down_at < 0.5 and e.position.distance_to(_down_pos) < _px() * 0.3:
		_down_at = -1.0
		_open()
