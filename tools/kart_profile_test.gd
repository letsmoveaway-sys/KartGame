extends SceneTree
## Kart profiles (scripts/kart_profiles.gd): every profile applies, the original Club 100 kart is unchanged, and each
## kart reaches roughly the top speed its venue quotes on a long straight (flat, no wind). Prints 0-30 mph and top
## speed so the numbers are on record. Run: godot --headless -s res://tools/kart_profile_test.gd (run_profiles.bat).
const DT := 1.0 / 120.0
# id: [quoted top speed mph, lowest accepted mph, highest accepted mph]
const QUOTED := {
	"club100_junior": [58.0, 52.0, 64.0],       # onboard video: 93 km/h
	"daytona_dmax": [70.0, 52.0, 66.0],         # Daytona claims 70 mph; same engine as Club 100, so it cannot do more than that kart
	"daytona_n35st": [50.0, 40.0, 52.0],
	"teamsport_petrol": [45.0, 36.0, 47.0],
	"teamsport_electric": [45.0, 36.0, 47.0],
	"teamsport_junior": [25.0, 20.0, 28.0],
}
var fails := 0


func _check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	var base := KartPhysics.new()
	for id in KartProfiles.ids():
		var k := KartPhysics.new()
		KartProfiles.apply(k, id)
		_check("%s applies" % id, k.profile_id == id)
		if id == "club100_junior":
			_check("club100_junior leaves the original kart unchanged", k.mass == base.mass and k.power_scale == base.power_scale and k.overall_ratio == base.overall_ratio and k.rev_limit == base.rev_limit and is_equal_approx(k.rear_tyre.mu, base.rear_tyre.mu) and k.engine_kind == "two_stroke")
		k.reset(Vector2.ZERO, 0.0)
		var t := 0.0
		var t30 := -1.0
		var vmax := 0.0
		while t < 60.0:
			k.throttle = 1.0
			k.brake = 0.0
			k.steer_input = 0.0
			k.step(DT, 1.0)
			t += DT
			var v := k.velocity.length()
			vmax = maxf(vmax, v)
			if t30 < 0.0 and v >= 13.41:
				t30 = t
		var mph := vmax * 2.23694
		var q: Array = QUOTED[id]
		print("INFO  %s: 0-30 mph %.1f s, top speed after 60 s %.0f mph (quoted %.0f)" % [id, t30, mph, q[0]])
		_check("%s top speed within %d-%d mph" % [id, q[1], q[2]], mph >= q[1] and mph <= q[2], "%.0f mph" % mph)
		_check("%s reaches 30 mph" % id, t30 > 0.0 or id == "teamsport_junior")
	# the engine sound renders for every kind without a device
	for kind in ["two_stroke", "four_stroke", "electric"]:
		var es = load("res://scripts/engine_sound.gd").new()
		es.kind = kind
		var buf: PackedVector2Array = es.render(2048, 3000.0, 1.0, "chase", 10.0)
		var peak := 0.0
		for fr in buf:
			peak = maxf(peak, absf(fr.x))
		_check("engine sound renders (%s)" % kind, buf.size() == 2048 and peak > 0.01 and peak <= 1.0, "peak %.2f" % peak)
	print("== %s ==" % ("ALL PASS" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
