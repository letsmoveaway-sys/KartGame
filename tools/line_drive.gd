extends SceneTree
## (line_drive) Keyboard-style driver on a racing line vs the Club100 video.
## Compares the game physics with the Club100 onboard video.
## 1) Full-throttle straight-line acceleration vs the measured 1.1-1.6 m/s2.
## 2) A "follow" lap: the autopilot steers and uses throttle/brake to hold the REAL video speed at
##    each point of the lap (staying on the track), logging where the sim cannot keep up.
## 3) A free lap: curvature-based speed plan at several lateral-g levels, for lap time and speed range.
## Run via run_video.bat -> video_results.txt

const DT := 1.0 / 120.0
var track := TrackData.new()
var real: PackedFloat32Array
var real_step := 4.0
var real_lap := 72.1
var line: PackedVector2Array


func _initialize() -> void:
	track.load_json("res://data/tracks/kart_silverstone_gp.json")
	var f := FileAccess.open("res://data/reference/club100_speed.json", FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	real = PackedFloat32Array(d["speed_ms"])
	real_step = float(d["spacing_m"])
	real_lap = float(d["lap_time_s"])
	_build_line(track.width * 0.5 - 0.9)
	print("racing line %.0f m, centre %.0f m, video lap %.1f s" % [_line_len(), track.length, real_lap])
	var best := 1e9
	for preset in ["forgiving", "balanced"]:
		for al in [8.0, 10.0, 12.0, 14.0, 16.0]:
			for gain in [2.0, 4.0]:
				var r := _lap(preset, al, gain, false)
				if r < best:
					best = r
	print("best clean lap %.1f s" % best)
	print("== done ==")
	quit()


func _build_line(maxoff: float) -> void:
	var n := track.points.size()
	var P := track.points
	var nr: Array[Vector2] = []
	for i in n:
		nr.append((P[(i + 1) % n] - P[(i - 1 + n) % n]).normalized().rotated(PI * 0.5))
	var off: Array[float] = []
	off.resize(n)
	off.fill(0.0)
	for _it in 3000:
		for i in n:
			var p := P[i] + nr[i] * off[i]
			var a := P[(i - 1 + n) % n] + nr[(i - 1 + n) % n] * off[(i - 1 + n) % n]
			var b := P[(i + 1) % n] + nr[(i + 1) % n] * off[(i + 1) % n]
			var delta := ((a + b) * 0.5 - p).dot(nr[i])
			off[i] = clampf(off[i] + 0.5 * delta, -maxoff, maxoff)
	line = PackedVector2Array()
	for i in n:
		line.append(P[i] + nr[i] * off[i])


func _line_len() -> float:
	var l := 0.0
	for i in line.size():
		l += line[i].distance_to(line[(i + 1) % line.size()])
	return l


func _angdiff(a: float, b: float) -> float:
	return fposmod(b - a + PI, TAU) - PI


func _real_at(s: float) -> float:
	var x := fposmod(s, track.length) / real_step
	var i := int(x)
	var j := (i + 1) % real.size()
	return lerpf(real[i % real.size()], real[j], x - i)


func _curv_plan_line(a_lat: float, a_brake: float) -> PackedFloat32Array:
	var n := line.size()
	var P := line
	var kap: Array[float] = []
	for i in n:
		var a := P[(i - 1 + n) % n]
		var b := P[i]
		var c := P[(i + 1) % n]
		kap.append(absf(_angdiff((b - a).angle(), (c - b).angle())) / ((track.seg_len[(i - 1 + n) % n] + track.seg_len[i]) * 0.5))
	var v := PackedFloat32Array()
	for i in n:
		var m := 0.0
		for j in range(-3, 4):
			m = maxf(m, kap[(i + j + n) % n])
		v.append(minf(35.0, sqrt(a_lat / maxf(m, 1e-6))))
	for _pass in 2:
		for ii in range(n - 1, -2, -1):
			var j := (ii + n) % n
			var nxt := v[(j + 1) % n]
			v[j] = minf(v[j], sqrt(nxt * nxt + 2.0 * a_brake * track.seg_len[j]))
	return v


func _plan_at(plan: PackedFloat32Array, s: float) -> float:
	var n := track.points.size()
	s = fposmod(s, track.length)
	for i in n:
		if s < track.cum[i] + track.seg_len[i]:
			return lerpf(plan[i], plan[(i + 1) % n], (s - track.cum[i]) / track.seg_len[i])
	return plan[0]




func _lap(preset: String, a_lat: float, gain: float, verbose: bool) -> float:
	var sess := DriveSession.new()
	sess.track = track
	sess.kart.apply_preset(preset)
	sess.reset()
	var k := sess.kart
	var n := line.size()
	var plan := _curv_plan_line(a_lat, 6.0)
	var idx := 0
	var t := 0.0
	var lap_t := -1.0
	var off := 0.0
	var spins := 0
	var spun := false
	var vmax := 0.0
	var vmin := 999.0
	var acc := 0.0
	var prev_s := 0.0
	var started := false
	var bins := {}
	while t < 160.0 and lap_t < 0.0:
		var q := track.query(k.position)
		var s: float = q["s"]
		var spd := k.velocity.length()
		var best := INF
		for dj in range(-12, 13):
			var jj := (idx + dj + n) % n
			var dd := k.position.distance_squared_to(line[jj])
			if dd < best:
				best = dd
				idx = jj
		var tg := line[(idx + 2 + int(0.10 * spd)) % n]
		var er := _angdiff(k.heading, (tg - k.position).angle())
		# keyboard steering: tap left/right with a duty cycle proportional to the error
		var want := clampf(er * gain, -1.0, 1.0)
		acc += want
		var steer := 0.0
		if acc > 0.5:
			steer = 1.0
			acc -= 1.0
		elif acc < -0.5:
			steer = -1.0
			acc += 1.0
		var vt := plan[(idx + 3) % n]
		var th := 0.4
		var br := 0.0
		if spd < vt:
			th = 1.0
		elif spd > vt + 1.0:
			th = 0.0
			br = 1.0
		sess.step(DT, steer, th, br)
		t += DT
		if absf(q["lateral"]) > track.width * 0.5:
			off += DT
		var sl := absf(rad_to_deg(k.slip_rear))
		if sl > 30.0 and not spun:
			spins += 1
			spun = true
		elif sl < 15.0:
			spun = false
		if s > 30.0:
			started = true
			vmax = maxf(vmax, spd)
			vmin = minf(vmin, spd)
		var b := int(s / 100.0)
		if not bins.has(b):
			bins[b] = [0.0, 0.0, 0]
		bins[b][0] += spd
		bins[b][1] += _real_at(s)
		bins[b][2] += 1
		if started and prev_s > track.length * 0.75 and s < track.length * 0.25:
			lap_t = t
		prev_s = s
	var clean := lap_t > 0.0 and off < 1.0 and spins == 0
	print("%s a_lat %.0f gain %.0f: %s, speed %.0f-%.0f km/h, off-track %.1f s, wall hits %d, spins %d%s" % [
		preset, a_lat, gain, ("lap %.1f s" % lap_t) if lap_t > 0.0 else "NO LAP", vmin * 3.6, vmax * 3.6, off, sess.wall_hits, spins, "  CLEAN" if clean else ""])
	if lap_t > 0.0 and (clean or verbose):
		var row := "   per 100 m avg km/h (sim/video):"
		for b in range(0, 14):
			if bins.has(b):
				row += " %d:%.0f/%.0f" % [b * 100, bins[b][0] / bins[b][2] * 3.6, bins[b][1] / bins[b][2] * 3.6]
		print(row)
	return lap_t if clean else 1e9
