extends RefCounted
## K1: AI driver that follows a racing line (scripts/racing_line.gd) at its speed plan. Pad-like continuous inputs.
## Load with preload("res://scripts/ai_driver.gd"). Mirrors k1/driver.py in Claude's workspace (tuning bench).
##
## Steering: geometric curvature feed-forward (atan(wheelbase * k)), plus the front slip angle the tyre needs for
## that cornering load, plus heading error, a Stanley cross-track term and a little yaw-rate feedback. The result is
## sent as a fraction of the steering lock the kart allows at this speed (KartPhysics steer assist), like a pad.
## Speed: follows the plan with feed-forward, and looks ahead for any point it must slow down for.
## K2 (AI driver with racecraft) builds on this: it will move the target line sideways and change `pace`.

const RacingLine := preload("res://scripts/racing_line.gd")

var line: RacingLine
var kart: KartPhysics
var idx := -1                # nearest line vertex last tick
var e := 0.0                 # signed distance from the line (+ = right), m
var line_s := 0.0            # distance along the line, m
var target_speed := 0.0

# Racecraft hooks (AI opponents, see ai_kart.gd). The defaults leave the K1 behaviour exactly as it was.
var lat_offset := 0.0        # m the target line is moved to the right of the racing line (negative = left)
var speed_scale := 1.0       # fraction of the planned speed this driver carries (skill, mistakes)
var speed_cap := 1000.0      # m/s ceiling, set when stuck behind a slower kart
var tuck := 0.0              # 1 = duck the head (on a straight, flat out)
var straight := false        # the line ahead is straight (about 40 m)

# Gains (tuned in the mirror on Kart Silverstone GP, balanced preset)
var k_e := 0.9               # cross-track (Stanley): atan(k_e * e / v)
var k_psi := 1.0             # course error
var k_r := 0.06              # yaw-rate feedback, s
var preview_t := 0.12        # s of look-ahead for the curvature feed-forward (steering lag)
var speed_preview_t := 0.10
var k_v := 2.0               # speed error -> acceleration, 1/s
var scan_pts := 20           # brake look-ahead, line points (2 m each)
var brake_trigger := 0.85    # look-ahead braking starts when the needed decel passes this fraction of the plan's
var brake_gain := 1.1
var brake_ref_g := 0.95       # straight-line braking the pedal gives at full press (C15: about 0.95-1.0 g)

# outputs
var steer := 0.0
var throttle := 0.0
var brake := 0.0


func _init(p_line: RacingLine, p_kart: KartPhysics) -> void:
	line = p_line
	kart = p_kart


func reset() -> void:
	idx = -1


## Computes steer, throttle and brake for this tick (does not step the kart).
func update(_dt: float) -> void:
	var q := line.nearest(kart.position, idx)
	idx = int(q["near"])
	var i := int(q["i"])
	var t := float(q["t"])
	e = float(q["e"])
	var e_t := e - lat_offset   # distance from the line this driver is aiming for
	line_s = line.s_at(i, t)
	var vel := kart.velocity
	var spd := vel.length()
	var v := maxf(spd, 1.0)
	var fwd := Vector2.from_angle(kart.heading)
	var vx := vel.dot(fwd)
	var kap := float(line.sample(line.k, i, t, v * preview_t)[0])
	var course := vel.angle() if spd > 1.0 else kart.heading
	var psi := angle_difference(course, line.hd[i])
	var delta := atan(kart.wheelbase * kap) + k_psi * psi + atan2(-k_e * e_t, v)
	# Front slip the tyre needs for this cornering load (inverse of the Pacejka-style curve in TyreModel).
	var need := clampf(v * v * kap / (kart.front_tyre.mu * kart.weather_grip * 9.81), -0.999, 0.999)
	if need != 0.0:
		delta += tan(asin(need) / kart.front_tyre.C) / kart.front_tyre.B
	delta += k_r * (v * kap - kart.yaw_rate)
	var lim := _steer_limit(vx)
	steer = clampf(delta / lim, -1.0, 1.0)

	# Speed
	var r0: Array = line.sample(line.v, i, t, v * speed_preview_t)
	var sc := speed_scale * (1.0 - 0.02 * minf(absf(lat_offset), 2.5))   # a line away from the best one is a little slower
	var vt := minf(float(r0[0]) * sc, speed_cap)
	var j0 := int(r0[1])
	var v_next := minf(float(line.sample(line.v, i, t, v * speed_preview_t + 2.0)[0]) * sc, speed_cap)
	target_speed = vt
	var a_cmd := (v_next * v_next - vt * vt) / 4.0 + k_v * (vt - spd)
	var a_br := brake_ref_g * 9.81
	var need_dec := 0.0
	var jj := j0
	var n := line.pts.size()
	for _q in scan_pts:
		jj = (jj + 1) % n
		var d := fposmod(line.s[jj] - line_s, line.length)
		if d > 1.0:
			need_dec = maxf(need_dec, (spd * spd - minf(line.v[jj] * sc, speed_cap) * minf(line.v[jj] * sc, speed_cap)) / (2.0 * d))
	if need_dec > brake_trigger * a_br:
		a_cmd = minf(a_cmd, -need_dec * brake_gain)
	var amax := line.accel_at(spd)
	var k_far := absf(float(line.sample(line.k, i, t, v * 0.8 + 14.0)[0]))
	straight = absf(kap) < 0.006 and k_far < 0.008
	if a_cmd >= 0.0:
		throttle = 1.0 if a_cmd >= amax else clampf(a_cmd / maxf(amax, 0.2), 0.0, 1.0)
		brake = 0.0
	else:
		throttle = 0.0
		brake = clampf(-a_cmd / a_br, 0.0, 1.0)
	tuck = 1.0 if (straight and throttle > 0.8 and spd > 12.0 and absf(steer) < 0.3) else 0.0


## Same lock the kart's steer assist allows (KartPhysics.step), so steer is a fraction of what the kart will do.
func _steer_limit(vx: float) -> float:
	if not kart.steer_assist:
		return kart.steer_max
	var vv := maxf(absf(vx), 1.0)
	return minf(kart.steer_max, kart.wheelbase * kart.front_tyre.mu * kart.mu_front_scale * kart.weather_grip * 9.81 / (vv * vv) \
		+ kart.steer_margin * kart.front_tyre.peak_slip())
