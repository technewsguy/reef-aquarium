extends RefCounted
## Steering (Phase 5): where a fish wants to go next. Pure functions shared by the single fish
## (fish/fish.gd) and the chromis school (fish/school.gd). Each returns a push to add to the
## desired direction; fish/fish.gd then turns and speeds up within the species' limits.

## m/s: the fastest a fish is ever moved out of the rock or a coral by a correction (about a tang's
## cruise): it eases out, as if swimming, instead of jumping
const FIX_SPEED := 0.12
## m: how far outside its margins (rock, coral, glass, surface, sand) that easing starts
const SOFT := 0.012
const MAX_PITCH := 0.35        # rad (20 deg): fish change depth at shallow angles

## away from the rock: from the field at the fish and a look-ahead point along its heading
static func avoid_rock(world: Node, pos: Vector3, heading: Vector3, speed: float, bl: float, close := false) -> Vector3:
	# close: the fish means to be near the rock (grazing, being cleaned): only keep it off
	var clear := (0.2 * bl + 0.008) if close else (0.6 * bl + 0.025)
	var push := Vector3.ZERO
	var ahead := pos + heading * maxf(speed * 0.9, 1.2 * bl)
	var da: float = world.rock(ahead)
	if da < 2.0 * clear:
		var n: Vector3 = world.rock_normal(ahead)
		# steer round it, not just back: keep the part of the heading along the surface
		var slide := (heading - n * heading.dot(n)).normalized()
		push += (n * 1.6 + slide) * clampf((2.0 * clear - da) / (2.0 * clear), 0.0, 1.0) * 2.0
	var dp: float = world.rock(pos)
	if dp < clear:
		push += world.rock_normal(pos) * 3.0 * clampf((clear - dp) / clear, 0.0, 1.0)
	return push

## the whole body inside (the clipping audit, fish/audit.gd): the snout and the tail kept inside the
## glass, under the surface and above the sand (at once), and eased off the rock and corals;
## returns the corrected centre. `r`: the body's half-width (m).
## belly: how far the body reaches below its centre (fish.gd measures it from the mesh): the sand is
## kept below that, not just below a thin rod (the mandarin and the firefish sank 2 cm into it)
static func keep_body(world: Node, p: Vector3, h: Vector3, bl: float, delta: float, rock_too := true, half := -1.0, belly := -1.0, top := -1.0) -> Vector3:
	# (rock_too false: the caller knows the rock is far, more than a body length from the centre)
	var r := (0.07 * bl + 0.002) if half < 0.0 else half
	# off the rock and corals first: eased from SOFT outside the margin, never faster than FIX_SPEED, so
	# it rarely gets there; inside, it is put back on the surface at once (with the field's phantom rock
	# gone that is a few mm at most: phantom rock threw fish up to 25 cm in a frame, user 2026-12-17) ...
	var fix := Vector3.ZERO
	var deep := false
	if rock_too:
		for e: float in [0.45, -0.4]:
			var q: Vector3 = p + h * (e * bl)
			var d: float = world.rock(q)
			if d < r + 0.003 + SOFT:
				fix += world.rock_normal(q) * (r + 0.003 + SOFT - d) * minf(1.0, 10.0 * delta)
				if d < FIX_SPEED * delta: deep = true      # (only then can the backstop be needed)
		# a deep-bodied fish (tangs): its back and belly too, not just the line through its middle
		# (a blue tang's back went 17 mm into the arch's underside, audit 2026-12-15)
		if top > 0.0 and belly > 0.0:
			var side := h.cross(Vector3.UP)
			var up := side.cross(h).normalized() if side.length() > 0.1 else Vector3.UP
			for e: float in [0.3, 0.0, -0.25]:
				for v: float in [top * 0.85, -belly * 0.85]:
					var q: Vector3 = p + h * (e * bl) + up * v
					var d: float = world.rock(q)
					if d < 0.003 + SOFT:
						fix += world.rock_normal(q) * (0.003 + SOFT - d) * minf(1.0, 10.0 * delta)
						if d < FIX_SPEED * delta: deep = true
		p += fix.limit_length(FIX_SPEED * delta)
		# the backstop: a point still inside goes out to the surface at once, one point at a time,
		# measured again after each (adding up all the points' depths overshot in crevices); only when
		# a point was within one eased step of the surface, as nothing else can have gone in
		for e: float in ([0.45, -0.4] if deep else []):
			var q: Vector3 = p + h * (e * bl)
			var d: float = world.rock(q)
			if d < 0.0: p += world.rock_normal(q) * -d
		if deep and top > 0.0 and belly > 0.0:
			var side2 := h.cross(Vector3.UP)
			var up2 := side2.cross(h).normalized() if side2.length() > 0.1 else Vector3.UP
			for e: float in [0.3, 0.0, -0.25]:
				for v: float in [top * 0.85, -belly * 0.85]:
					var q: Vector3 = p + h * (e * bl) + up2 * v
					var d: float = world.rock(q)
					if d < 0.0: p += world.rock_normal(q) * -d
	# ... then the glass, the surface and the sand, last, so nothing pushes it back through them
	# the glass and the surface: eased from SOFT before the margin r (a snap there, as a fish turned by
	# the glass, was a skip); the margin itself is still kept at once, as the backstop
	var lx: float = world.W * 0.5 - r
	var lz: float = world.D * 0.5 - r
	var gfix := Vector3.ZERO
	var sx := lx - SOFT
	var sz := lz - SOFT
	var sy: float = world.H - r - SOFT
	for e: float in [0.45, -0.4]:
		var q: Vector3 = p + h * (e * bl)
		if q.x > sx: gfix.x = minf(gfix.x, sx - q.x)
		elif q.x < -sx: gfix.x = maxf(gfix.x, -sx - q.x)
		if q.z > sz: gfix.z = minf(gfix.z, sz - q.z)
		elif q.z < -sz: gfix.z = maxf(gfix.z, -sz - q.z)
		if q.y > sy: gfix.y = minf(gfix.y, sy - q.y)
	p += (gfix * minf(1.0, 10.0 * delta)).limit_length(FIX_SPEED * delta)
	for e: float in [0.45, -0.4]:                 # the backstop: the margin itself, at once, as before
		var q: Vector3 = p + h * (e * bl)
		if q.x > lx: p.x -= q.x - lx
		elif q.x < -lx: p.x += -lx - q.x
		if q.z > lz: p.z -= q.z - lz
		elif q.z < -lz: p.z += -lz - q.z
		if q.y > world.H - r: p.y -= q.y - (world.H - r)
	# the sand: eased up the same way from SOFT above it; the old limit stays as the backstop
	var up_by := 0.0
	for e: float in [0.45, -0.4]:
		var q: Vector3 = p + h * (e * bl)
		var fl: float = world.sand_y(q.x, q.z) + (belly + 0.002 if belly >= 0.0 else r)
		up_by = maxf(up_by, fl + SOFT * 0.5 - q.y)
	if up_by > 0.0: p.y += minf(up_by * minf(1.0, 10.0 * delta), FIX_SPEED * delta)
	for e: float in [0.45, -0.4]:
		var q: Vector3 = p + h * (e * bl)
		var fl: float = world.sand_y(q.x, q.z) + (belly + 0.002 if belly >= 0.0 else r)
		if q.y < fl: p.y += fl - q.y
	return p

## bodies never cross: the nearest of three points along each (snout, middle, tail) kept at least
## two half-widths apart; returns how far to move `p` (half the overlap; the other moves the rest)
static func body_gap(p: Vector3, h: Vector3, bl: float, q: Vector3, hq: Vector3, blq: float) -> Vector3:
	var need := 0.075 * (bl + blq) + 0.003
	if p.distance_to(q) > 0.5 * (bl + blq) + need: return Vector3.ZERO
	var best := 9.0
	var away := Vector3.ZERO
	for a: float in [0.45, 0.0, -0.4]:
		for b: float in [0.45, 0.0, -0.4]:
			var d: Vector3 = (p + h * (a * bl)) - (q + hq * (b * blq))
			if d.length() < best: best = d.length(); away = d
	if best >= need: return Vector3.ZERO
	if best < 1e-4: away = (p - q) if p.distance_to(q) > 1e-4 else Vector3.UP
	return away.normalized() * (need - best) * 0.5

## away from the glass, the sand and the surface
static func walls(world: Node, pos: Vector3, margin: float, floor_margin := -1.0) -> Vector3:
	var fm := margin if floor_margin < 0.0 else floor_margin
	var p := Vector3.ZERO
	var hx: float = world.W * 0.5 - margin
	var hz: float = world.D * 0.5 - margin
	if pos.x > hx: p.x -= (pos.x - hx) / margin
	if pos.x < -hx: p.x += (-hx - pos.x) / margin
	if pos.z > hz: p.z -= (pos.z - hz) / margin
	if pos.z < -hz: p.z += (-hz - pos.z) / margin
	if pos.y < fm: p.y += (fm - pos.y) / fm
	if pos.y > world.H - margin: p.y -= (pos.y - (world.H - margin)) / margin
	return p * 2.0

## back into the species' height band
static func band(y: float, ymin: float, ymax: float) -> Vector3:
	if y < ymin: return Vector3(0, minf(1.0, (ymin - y) * 8.0), 0)
	if y > ymax: return Vector3(0, -minf(1.0, (y - ymax) * 8.0), 0)
	return Vector3.ZERO

## keep personal space from the other fish
static func separation(me: Node3D, others: Array[Node3D], pos: Vector3, bl: float) -> Vector3:
	var p := Vector3.ZERO
	for o in others:
		if o == me: continue
		var d := pos - o.position
		var r := 1.2 * (bl + float(o.get("bl")))
		var l := d.length()
		if l < r and l > 1e-4:
			p += d / l * (r - l) / r
	return p * 1.5

## turn `heading` toward `dir` by at most `max_angle` rad, keeping it fairly level
static func turn(heading: Vector3, dir: Vector3, max_angle: float) -> Vector3:
	if dir.length_squared() < 1e-6:
		return heading
	dir = level(dir.normalized())
	var a := heading.angle_to(dir)
	if a < 1e-4:
		return dir
	if a > PI - 0.01:                      # straight behind: pick a side
		dir = (dir + heading.cross(Vector3.UP) * 0.1).normalized()
	return level(heading.slerp(dir, minf(1.0, max_angle / a)).normalized())

## turn with angular inertia: the turn speed (omega, rad/s) ramps toward what is wanted over
## about `ramp` s, so turns start and stop smoothly (an instant start reads as a twitch).
## Returns [new heading, new omega].
static func turn_smooth(heading: Vector3, dir: Vector3, omega: float, max_rate: float, delta: float, ramp := 0.15) -> Array:
	if dir.length_squared() < 1e-6:
		dir = heading
	dir = level(dir.normalized())
	var a := heading.angle_to(dir)
	# the turn speed that would get there without overshooting, within the species' limit
	var want := minf(max_rate, a * 3.0)
	omega = lerpf(omega, want, 1.0 - exp(-delta / ramp))
	var step := minf(a, omega * delta)
	if a < 1e-5:
		return [dir, omega]
	if a > PI - 0.01:
		dir = (dir + heading.cross(Vector3.UP) * 0.1).normalized()
	return [level(heading.slerp(dir, step / a).normalized()), omega]

static func level(v: Vector3) -> Vector3:
	var h := Vector2(v.x, v.z).length()
	var pitch := clampf(atan2(v.y, h), -MAX_PITCH, MAX_PITCH)
	var flat := Vector3(v.x, 0, v.z)
	flat = flat.normalized() if flat.length_squared() > 1e-8 else Vector3(0, 0, 1)
	return (flat * cos(pitch) + Vector3.UP * sin(pitch)).normalized()

## the heading's yaw about +Y (rad); it grows as the fish turns to its left (models face +Z,
## so their left is +X)
static func yaw(v: Vector3) -> float:
	return atan2(v.x, v.z)
