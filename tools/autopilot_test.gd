extends SceneTree
## Autopilot lap test on the real GDScript physics (mirror of tools/autopilot_check.py).
## A digital (keyboard-style) driver laps the test circuit for each handling preset
## at several pace targets and reports lap times, off-track time and spins.
## Run via run_auto.bat -> test_results.txt

const DT := 1.0 / 120.0

var track := TrackData.new()


func _initialize() -> void:
	for path in ["res://data/tracks/kart_silverstone_gp.json", "res://data/tracks/test_circuit.json"]:
		track = TrackData.new()
		if not track.load_json(path):
			print("FAILED to load track %s" % path)
			quit(1)
			return
		print("== track %s: %d points, %.0f m, width %.1f m" % [track.track_name, track.points.size(), track.length, track.width])
		for preset in ["forgiving", "balanced"]:
			print("-- preset %s" % preset)
			for al in [4.0, 5.0, 6.0, 7.0]:
				_run(preset, al, minf(5.0, al))
	print("== done ==")
	quit()


func _angdiff(a: float, b: float) -> float:
	return fposmod(b - a + PI, TAU) - PI


func _speed_plan(a_lat: float, a_brake: float) -> PackedFloat32Array:
	var n := track.points.size()
	var P := track.points
	var kap: Array[float] = []
	for i in n:
		var a := P[(i - 1 + n) % n]
		var b := P[i]
		var c := P[(i + 1) % n]
		var h1 := (b - a).angle()
		var h2 := (c - b).angle()
		kap.append(absf(_angdiff(h1, h2)) / ((track.seg_len[(i - 1 + n) % n] + track.seg_len[i]) * 0.5))
	var kmax: Array[float] = []
	for i in n:
		var m := 0.0
		for j in range(-3, 4):
			m = maxf(m, kap[(i + j + n) % n])
		kmax.append(m)
	var v := PackedFloat32Array()
	for i in n:
		v.append(minf(35.0, sqrt(a_lat / maxf(kmax[i], 1e-6))))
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
			var t := (s - track.cum[i]) / track.seg_len[i]
			return lerpf(plan[i], plan[(i + 1) % n], t)
	return plan[0]


func _run(preset: String, a_lat: float, a_brake: float) -> void:
	var k := KartPhysics.new()
	k.apply_preset(preset)
	var plan := _speed_plan(a_lat, a_brake)
	var start := track.points[0]
	k.reset(start, (track.points[1] - start).angle())
	var t := 0.0
	var lap0 := 0.0
	var laps: Array[float] = []
	var prev_s := 0.0
	var off := 0.0
	var maxslip := 0.0
	var spins := 0
	var spun := false
	var top := 0.0
	var lost := false
	var half := track.width * 0.5
	while t < 240.0 and laps.size() < 5:
		var q := track.query(k.position)
		var s: float = q["s"]
		var lat: float = q["lateral"]
		var spd := k.velocity.length()
		var tg := track.point_at(s + 5.0 + 0.5 * spd)
		var err := _angdiff(k.heading, (tg - k.position).angle())
		k.steer_input = 1.0 if err > 0.04 else (-1.0 if err < -0.04 else 0.0)
		var vt := _plan_at(plan, s + 4.0)
		if spd < vt:
			k.throttle = 1.0
			k.brake = 0.0
		elif spd > vt + 1.5:
			k.throttle = 0.0
			k.brake = 1.0
		else:
			k.throttle = 0.3
			k.brake = 0.0
		var on_grass := absf(lat) > half
		k.step(DT, 0.5 if on_grass else 1.0)
		t += DT
		if on_grass:
			off += DT
		top = maxf(top, spd * 3.6)
		var sl := absf(rad_to_deg(k.slip_rear))
		maxslip = maxf(maxslip, sl)
		if sl > 30.0 and not spun:
			spins += 1
			spun = true
		elif sl < 15.0:
			spun = false
		if prev_s > track.length * 0.75 and s < track.length * 0.25:
			laps.append(t - lap0)
			lap0 = t
		prev_s = s
		if absf(lat) > 20.0:
			lost = true
			break
	var avg := 0.0
	if laps.size() > 0:
		var tot := 0.0
		for l in laps:
			tot += l
		avg = track.length * laps.size() / maxf(tot, 1e-6) * 3.6
	var lt := []
	for l in laps:
		lt.append(snappedf(l, 0.1))
	print("pace %.0f: laps %d%s times %s avg %3.0f km/h top %3.0f off-track %4.1f%% spins %d max rear slip %5.1f deg" % [
		a_lat, laps.size(), " LOST" if lost else "", str(lt), avg, top, 100.0 * off / maxf(t, 1e-6), spins, maxslip])
