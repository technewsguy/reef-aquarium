extends RefCounted
## The screensaver's settings (Phase 6): ~/.config/reef/reef.toml, a small TOML subset
## (key = value lines; strings in quotes, numbers, true/false; # comments; [sections] ignored).
## Anything missing or unreadable keeps its default. The tank uses the fish counts and the lighting
## only when started with --config (the `reef` command passes it; test runs get the defaults).

const PATH := "~/.config/reef/reef.toml"
const DEFAULTS := {
	"timeout": 300,              # s of idle before the tank appears (the launcher reads this)
	"multi_monitor": "span",     # span: one wide tank across two side-by-side screens; mirror; primary
	"keep_awake": false,         # true: hold off Plasma's screen-off and lock while the tank runs
	"max_fps": 0,                # 0 = the screen's rate; on battery it drops to 30
	"skip_steamvr": true,        # the launcher: don't start while SteamVR runs
	"lighting": "clock",         # clock: follows the time of day; day; blue; night; cycle: a day in 24 minutes
	# fish (how many of each)
	"green_chromis": 14,
	"yellow_tang": 1,
	"blue_tang": 1,
	"ocellaris_clownfish": 2,
	"royal_gramma": 1,
	"firefish_goby": 2,
	"mandarin_dragonet": 1,
	"cleaner_shrimp": 1,
	"zebra_moray": 1,
	"garden_eel": 6,
	"starfish": 1,
}
## the most of each the tank takes (the tray widget offers the same; shrimp 0-3, one per station; moray 0 or 1)
const MOST := {"green_chromis": 30, "yellow_tang": 10, "blue_tang": 10, "ocellaris_clownfish": 10,
	"royal_gramma": 10, "firefish_goby": 10, "mandarin_dragonet": 10, "cleaner_shrimp": 3, "zebra_moray": 1, "garden_eel": 10,
	"starfish": 10}

## what the tank uses: the settings with --config, the defaults without
static func active() -> Dictionary:
	var c := load_config() if "--config" in OS.get_cmdline_user_args() else DEFAULTS.duplicate()
	for k in MOST:
		c[k] = clampi(int(c[k]), 0, MOST[k])
	return c

static func path() -> String:
	if OS.get_environment("REEF_CONFIG") != "":          # tests: another settings file
		return OS.get_environment("REEF_CONFIG")
	return PATH.replace("~", OS.get_environment("HOME"))

static func load_config() -> Dictionary:
	var c := DEFAULTS.duplicate()
	var f := FileAccess.open(path(), FileAccess.READ)
	if f == null:
		return c
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		var hash_ := line.find("#")
		if hash_ >= 0 and line.count("\"", 0, hash_) % 2 == 0:
			line = line.substr(0, hash_).strip_edges()
		if line == "" or line.begins_with("[") or line.find("=") < 0:
			continue
		var k := line.get_slice("=", 0).strip_edges()
		var v := line.substr(line.find("=") + 1).strip_edges()
		if not c.has(k):
			continue
		if v.begins_with("\"") and v.ends_with("\"") and v.length() >= 2:
			c[k] = v.substr(1, v.length() - 2)
		elif v == "true" or v == "false":
			c[k] = v == "true"
		elif v.is_valid_int():
			c[k] = v.to_int()
		elif v.is_valid_float():
			c[k] = v.to_float()
	return c

