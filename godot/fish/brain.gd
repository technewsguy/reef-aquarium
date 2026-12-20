extends RefCounted
## A fish's brain (Phase 5): picks what to do next. Each species lists its states in
## species.yaml (behavior.states: weight by day, night_weight, time [min, max]); the brain draws one
## by weight (blended toward the night weights as the tank darkens), runs it for a random time
## from its range, then draws again. The fish (fish/fish.gd) turns the state into a goal: where
## to go, how fast, which way to face.

var states := {}
var state := ""
var time_left := 0.0
var rng: RandomNumberGenerator

func _init(beh: Dictionary, r: RandomNumberGenerator) -> void:
	states = beh.get("states", {"wander": {"weight": 1, "time": [4, 10]}})
	rng = r

## pick the next state; `night` is 0..1
func next(night: float) -> String:
	var total := 0.0
	var w := {}
	for s in states:
		var d: Dictionary = states[s]
		var day_w := float(d.get("weight", 1))
		var night_w := float(d.get("night_weight", day_w))
		w[s] = lerpf(day_w, night_w, night)
		total += w[s]
	var pick := rng.randf() * total
	for s in w:
		pick -= w[s]
		if pick <= 0.0:
			state = s
			break
	var tr: Array = states[state].get("time", [4, 10])
	time_left = rng.randf_range(float(tr[0]), float(tr[1]))
	return state

## counts down; true when the state is over
func tick(delta: float) -> bool:
	time_left -= delta
	return time_left <= 0.0
