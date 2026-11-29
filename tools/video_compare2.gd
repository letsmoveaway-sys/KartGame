extends SceneTree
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
	print("track %s, %.0f m, width %.1f" % [track.track_name, track.length, track.width])
	_accel_test()
	_build_line(track.width * 0.5 - 0.8)
	print("racing line: %.0f m (centre %.0f m)" % [_line_len(), track.length])
	for preset in ["forgiving", "balanced"]:
		for mm in [1.0, 1.25, 1.5]:
			_drive(preset, 2, mm, "LINE-FOLLOW real speed, tyre grip x%.2f" % mm)
	for preset in ["forgiving", "balanced"]:
		for al in [8.0, 10.0, 12.0]:
			_free(preset, al)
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


func _accel_test() -> void:
	var k := KartPhysics.new()
	k.reset(Vector2.ZERO, 0.0)
	k.throttle = 1.0
	var t := 0.0
	var next_print := 2.0
	var prev_v := 0.0
	var prev_t := 0.0
	var txt := "accel (full throttle, straight):"
	while t < 30.0:
		k.step(DT, 1.0)
		t += DT
		if t >= next_print:
			var v := k.velocity.length()
			txt += "  t=%2.0fs %.0f km/h (a %.2f)" % [t, v * 3.6, (v - prev_v) / (t - prev_t)]
			prev_v = v
			prev_t = t
			next_print += 4.0
	print(txt)
	print("   top speed after 30 s: %.0f km/h   (video: speed still rising at 93 km/h, real accel 1.4 m/s2 at 15-20 m/s, 1.1 at 20-25)" % (k.velocity.length() * 3.6))


func _curv_plan(a_lat: float, a_brake: float) -> PackedFloat32Array:
	var n := track.points.size()
	var P := track.points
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


## kind: 0 = follow real video speed, 1 = curvature plan
func _drive(preset: String, kind: int, a_lat: float, label: String) -> void:
	var sess := DriveSession.new()
	sess.track = track
	sess.kart.apply_preset(preset)
	if kind == 2:
		sess.kart.front_tyre.mu *= a_lat
		sess.kart.rear_tyre.mu *= a_lat
	sess.reset()
	var idx := 0
	var maxlat := 0.0
	var k := sess.kart
	var plan := _curv_plan(a_lat, 6.0) if kind == 1 else PackedFloat32Array()
	var t := 0.0
	var lap_t := -1.0
	var off := 0.0
	var spins := 0
	var spun := false
	var vmin := 999.0
	var vmax := 0.0
	var err_sum := 0.0
	var err_n := 0
	var worst_short := 0.0
	var worst_s := 0.0
	var bins := {}
	var prev_s := 0.0
	var started := false
	while t < 200.0 and lap_t < 0.0:
		var q := track.query(k.position)
		var s: float = q["s"]
		var spd := k.velocity.length()
		var tg := track.point_at(s + 5.0 + 0.5 * spd)
		if kind == 2:
			var nl := line.size()
			var best := INF
			for dj in range(-12, 13):
				var jj := (idx + dj + nl) % nl
				var dd := k.position.distance_squared_to(line[jj])
				if dd < best:
					best = dd
					idx = jj
			tg = line[(idx + 2 + int(0.12 * spd)) % nl]
		var er := _angdiff(k.heading, (tg - k.position).angle())
		var steer := 1.0 if er > 0.04 else (-1.0 if er < -0.04 else 0.0)
		var vt := _real_at(s + 4.0) if kind != 1 else _plan_at(plan, s + 4.0)
		maxlat = maxf(maxlat, absf(q["lateral"]))
		var th := 0.3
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
		if started:
			vmin = minf(vmin, spd)
			vmax = maxf(vmax, spd)
			if kind != 1:
				var e := _real_at(s) - spd
				err_sum += absf(e)
				err_n += 1
				if e > worst_short:
					worst_short = e
					worst_s = s
		var b := int(s / 100.0)
		if not bins.has(b):
			bins[b] = [0.0, 0.0, 0]
		bins[b][0] += spd
		bins[b][1] += (_real_at(s))
		bins[b][2] += 1
		if started and prev_s > track.length * 0.75 and s < track.length * 0.25:
			lap_t = t
		prev_s = s
	var txt := "%s %s: " % [label, preset]
	if lap_t > 0.0:
		txt += "lap %.1f s (video %.1f)" % [lap_t, real_lap]
	else:
		txt += "NO LAP in 200 s"
	txt += ", speed %.0f-%.0f km/h (video 29-93), off-track %.1f s, wall hits %d, spins %d, max dist from centre %.1f m (wall at %.1f)" % [vmin * 3.6, vmax * 3.6, off, sess.wall_hits, spins, maxlat, track.width * 0.5 + DriveSession.WALL_OFFSET]
	if kind != 1 and err_n > 0:
		txt += ", mean |speed error| %.1f km/h, worst shortfall %.1f km/h at %.0f m" % [err_sum / err_n * 3.6, worst_short * 3.6, worst_s]
	print(txt)
	if kind != 1:
		var row := "   per 100 m avg km/h (sim/video):"
		for b in range(0, 14):
			if bins.has(b):
				row += " %d:%.0f/%.0f" % [b * 100, bins[b][0] / bins[b][2] * 3.6, bins[b][1] / bins[b][2] * 3.6]
		print(row)


func _follow(preset: String) -> void:
	_drive(preset, 0, 0.0, "FOLLOW real speed")


func _free(preset: String, a_lat: float) -> void:
	_drive(preset, 1, a_lat, "FREE a_lat=%.0f" % a_lat)
