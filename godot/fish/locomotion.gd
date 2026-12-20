extends AnimationTree
## Locomotion (Phase 5): makes the body match how the fish moves. Built over the model's clips
## (blender/swim_clips.py):
## - a 2D blend: x is the turn (turn_left -1, turn_right +1), y the speed in body lengths/s
##   (hover at 0, cruise and burst at the species' speeds), so the spine bends into turns;
## - a time scale so the tail beats about once per 0.7 body lengths travelled (species.yaml
##   tail_beat_per_bl), never slower than the hover clip's pectoral sculling.
## The clips' own tail-beat rates (Hz): hover 0.5, cruise 1.25, burst 3.33.

const HZ_HOVER := 0.5
const HZ_CRUISE := 1.25
const HZ_BURST := 10.0 / 3.0

var cruise := 1.0
var burst := 4.0
var beats_per_bl := 1.43
var _turn := 0.0
var shots: Array[String] = []       # the one-shot clips this model has

## play a one-shot clip (bite, fast_turn) over the swimming
func shot(c: String) -> void:
	if c in shots:
		set("parameters/%s/request" % c, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
var _rate := 1.0

func setup(model: Node, beh: Dictionary) -> void:
	cruise = float(beh.get("cruise_speed", 1.0))
	burst = float(beh.get("burst_speed", 4.0))
	beats_per_bl = float(beh.get("tail_beat_per_bl", 1.43))
	var ap: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	for n in ap.get_animation_list():
		ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	ap.stop()
	var bs := AnimationNodeBlendSpace2D.new()
	bs.min_space = Vector2(-1, 0)
	bs.max_space = Vector2(1, burst)
	bs.auto_triangles = true
	for p in [["hover", Vector2(0, 0)], ["cruise", Vector2(0, cruise)], ["burst", Vector2(0, burst)],
			["turn_left", Vector2(-1, cruise)], ["turn_right", Vector2(1, cruise)],
			["hover", Vector2(-1, 0)], ["hover", Vector2(1, 0)], ["burst", Vector2(-1, burst)], ["burst", Vector2(1, burst)]]:
		var a := AnimationNodeAnimation.new()
		a.animation = p[0]
		bs.add_blend_point(a, p[1])
	var ts := AnimationNodeTimeScale.new()
	var bt := AnimationNodeBlendTree.new()
	bt.add_node("move", bs, Vector2(0, 0))
	bt.add_node("rate", ts, Vector2(200, 0))
	bt.connect_node("rate", 0, "move")
	# one-shot clips over the swimming, where the model has them (the shark: bite, fast_turn)
	var last := "rate"
	for c in ["fast_turn", "bite"]:
		if not ap.has_animation(c): continue
		var os := AnimationNodeOneShot.new()
		os.fadein_time = 0.08
		os.fadeout_time = 0.15
		var a := AnimationNodeAnimation.new()
		a.animation = c
		bt.add_node(c, os)
		bt.add_node(c + "_clip", a)
		bt.connect_node(c, 0, last)
		bt.connect_node(c, 1, c + "_clip")
		ap.get_animation(c).loop_mode = Animation.LOOP_NONE
		shots.append(c)
		last = c
	bt.connect_node("output", 0, last)
	tree_root = bt
	model.add_child(self)
	anim_player = get_path_to(ap)
	active = true
	set("parameters/move/blend_position", Vector2(0, cruise))
	set("parameters/rate/scale", 1.0)
	# start somewhere in the cycle, so fish of one species don't beat in step
	advance(randf() * 1.6)

## speed_bl: body lengths per second; yaw_rate: rad/s (positive = turning left)
func drive(speed_bl: float, yaw_rate: float, delta: float) -> void:
	var want := clampf(-yaw_rate / 1.6, -1.0, 1.0)
	_turn = lerpf(_turn, want, 1.0 - exp(-2.5 * delta))
	var s := clampf(speed_bl, 0.0, burst)
	set("parameters/move/blend_position", Vector2(_turn, s))
	var native: float
	if s < cruise: native = lerpf(HZ_HOVER, HZ_CRUISE, s / cruise)
	else: native = lerpf(HZ_CRUISE, HZ_BURST, (s - cruise) / maxf(0.01, burst - cruise))
	var want_hz := maxf(s * beats_per_bl, HZ_HOVER + absf(_turn) * 0.6)
	_rate = lerpf(_rate, clampf(want_hz / native, 0.4, 2.5), 1.0 - exp(-2.0 * delta))
	set("parameters/rate/scale", _rate)
