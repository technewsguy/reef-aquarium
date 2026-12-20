extends Node
## The tank's light cycle, tied to the local clock, as on a real reef tank's LED controller:
## - day (10:00-17:00): white plus blue LEDs, bright, caustics strong;
## - dawn and dusk (around 08:00 and 19:30): blue (actinic) only; the corals fluoresce;
## - night (21:30-06:00): dim moonlight blue; the corals still glow faintly.
## Between the keys everything is blended. --hour H holds the clock at H (0-24);
## --cycle SECONDS runs a whole day in that many seconds (for previews), from --from H (default 12).

# hour: the look at that hour. Colours are linear.
const KEYS := [
	[0.0, "night"], [6.0, "night"], [8.0, "dusk"], [10.0, "day"],
	[17.0, "day"], [19.5, "dusk"], [21.5, "night"], [24.0, "night"],
]
const LOOKS := {
	"day": {
		"lamp": 1.9, "actinic": 0.6, "moon": 0.0,
		# (vivid blue-green water, like the user's godrays.mp4, 2026-12-18; was royal blue, serene.png)
		"ambient": Color(0.50, 0.62, 0.85), "ambient_e": 0.70,
		"bg": Color(0.001, 0.085, 0.13), "bg_glow": Color(0.004, 0.45, 0.56), "fog": Color(0.005, 0.25, 0.33), "fog_d": 0.09,
		"caustics": 1.6, "shafts": 1.0, "fluo": 0.12, "exposure": 1.05,
		"surface": Color(1.0, 1.0, 1.0),
	},
	"dusk": {
		"lamp": 0.12, "actinic": 1.5, "moon": 0.0,
		"ambient": Color(0.22, 0.32, 0.85), "ambient_e": 0.45,
		"bg": Color(0.002, 0.025, 0.09), "bg_glow": Color(0.006, 0.08, 0.24), "fog": Color(0.01, 0.07, 0.24), "fog_d": 0.10,
		"caustics": 1.0, "shafts": 0.45, "fluo": 0.7, "exposure": 1.15,
		"surface": Color(0.09, 0.13, 0.36),
	},
	"night": {
		"lamp": 0.0, "actinic": 0.10, "moon": 0.35,
		"ambient": Color(0.18, 0.26, 0.60), "ambient_e": 0.16,
		"bg": Color(0.002, 0.006, 0.02), "bg_glow": Color(0.004, 0.015, 0.05), "fog": Color(0.006, 0.02, 0.06), "fog_d": 0.12,
		"caustics": 0.5, "shafts": 0.04, "fluo": 0.05, "exposure": 1.2,
		"surface": Color(0.03, 0.05, 0.12),
	},
}

var env: Environment
var lamp: DirectionalLight3D
var actinic: DirectionalLight3D
var moon: DirectionalLight3D
var caustics: ShaderMaterial
var sky: ShaderMaterial                        # the tank's back panel (tank/backdrop.gdshader)
var mirrors: Node                              # tank/mirrors.gd (desktop)
var surface: ShaderMaterial                    # the water's surface (unshaded: tinted here)
var shafts: Array[ShaderMaterial] = []
var shaft_base: Array[float] = []
const GLOW_PASS := 0.6                         # the vertex-coloured corals' glow, against fluo
var glowing: Array[BaseMaterial3D] = []       # coral materials that fluoresce
var tentacles: Array[ShaderMaterial] = []     # anemone and torch tentacles (tip glow)
var hold_hour := NAN
var cycle_seconds := 0.0
var cycle_start := 12.0
var t := 0.0
var hour := 12.0                               # what the tank shows now

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--hour")
	if i >= 0 and i + 1 < args.size(): hold_hour = float(args[i + 1])
	i = args.find("--cycle")
	if i >= 0 and i + 1 < args.size(): cycle_seconds = float(args[i + 1])
	i = args.find("--from")
	if i >= 0 and i + 1 < args.size(): cycle_start = float(args[i + 1])
	if is_nan(hold_hour) and cycle_seconds <= 0.0:          # the settings' choice (reef.toml)
		match String(preload("res://app/config.gd").active().lighting):
			"day": hold_hour = 13.0
			"blue": hold_hour = 8.0
			"night": hold_hour = 1.0
			"cycle":
				cycle_seconds = 24.0 * 60.0
				var d := Time.get_time_dict_from_system()
				cycle_start = d.hour + d.minute / 60.0

func add_shaft(m: ShaderMaterial) -> void:
	shafts.append(m)
	shaft_base.append(float(m.get_shader_parameter("strength")))

func _clock() -> float:
	if not is_nan(hold_hour):
		return hold_hour
	if cycle_seconds > 0.0:
		return fmod(cycle_start + 24.0 * t / cycle_seconds, 24.0)
	var d := Time.get_time_dict_from_system()
	return d.hour + d.minute / 60.0 + d.second / 3600.0

func look_at_hour(h: float) -> Dictionary:
	for k in KEYS.size() - 1:
		var a = KEYS[k]
		var b = KEYS[k + 1]
		if h >= a[0] and h <= b[0]:
			var f := smoothstep(0.0, 1.0, (h - a[0]) / maxf(0.001, b[0] - a[0]))
			var la: Dictionary = LOOKS[a[1]]
			var lb: Dictionary = LOOKS[b[1]]
			var out := {}
			for key in la:
				out[key] = lerp(la[key], lb[key], f)
			return out
	return LOOKS["night"]

func _process(delta: float) -> void:
	t += delta
	hour = _clock()
	var L := look_at_hour(hour)
	if lamp:
		lamp.light_energy = L.lamp
		lamp.visible = L.lamp > 0.005
	if actinic:
		actinic.light_energy = L.actinic
	if moon:
		moon.light_energy = L.moon
		moon.visible = L.moon > 0.005
	if env:
		env.ambient_light_color = L.ambient
		env.ambient_light_energy = L.ambient_e
		env.background_color = L.bg * 0.25        # the room round the tank, dim
		env.fog_light_color = L.fog
		env.fog_density = L.fog_d
		env.tonemap_exposure = L.exposure
	if sky:
		sky.set_shader_parameter("edge", L.bg)
		sky.set_shader_parameter("glow", L.bg_glow)
		sky.set_shader_parameter("top", L.bg_glow * 1.5 + Color(0.12, 0.12, 0.12) * (L.lamp / 1.9))
	if mirrors:                                 # (where the mirrors see no reef: the back's water)
		mirrors.set_background(L.bg.lerp(L.bg_glow, 0.5))
	if caustics:
		caustics.set_shader_parameter("strength", L.caustics)
	for k in shafts.size():
		shafts[k].set_shader_parameter("strength", shaft_base[k] * L.shafts)
	if surface:
		surface.set_shader_parameter("light", L.surface)
	for m in glowing:
		if m.has_meta("glow_pass"):           # (vertex-coloured corals: an added pass in their own colours)
			m.albedo_color = Color(1, 1, 1) * L.fluo * GLOW_PASS
		else:
			m.emission_energy_multiplier = L.fluo
	for m in tentacles:
		m.set_shader_parameter("tip_glow", 0.10 + 0.5 * L.fluo)
