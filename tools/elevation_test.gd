extends SceneTree
## B7 elevation test, on the real GDScript (TrackData, KartPhysics, DriveSession). No LiDAR needed: the hill is synthetic,
## so this checks the machinery. It also checks the elevation side file that Silverstone GP loads.
## Run via run_elev.bat -> elev_results.txt. The last line says ALL PASS or how many checks failed.
##
## Checks:
##  1. A flat track stays flat: no elevation, zero height and slope, a stopped kart does not creep.
##  2. A synthetic hill (12 m sine over the lap, steepest about 5.5%): height and slope are right, the lap closes, the
##     ground eases to 0 far from the track.
##  3. Physics on the hill: a kart left on the slope rolls DOWNHILL (backwards when it faces uphill), the brake holds it,
##     and under full throttle it covers more ground downhill than uphill.
##  4. The elevation side file: it is on for Silverstone GP only, with a sane range and steepest gradient.

const DT := 1.0 / 120.0
const SILVERSTONE := "res://data/tracks/kart_silverstone_gp.json"

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])
	if not ok:
		fails += 1


func _load() -> TrackData:
	var t := TrackData.new()
	if not t.load_json(SILVERSTONE):
		print("FAILED to load %s" % SILVERSTONE)
		quit(1)
	return t


## A session on `track` with the kart placed at distance s, facing along the lap (or against it).
func _session(track: TrackData, s: float, against: bool) -> DriveSession:
	var ds := DriveSession.new()
	ds.track = track
	ds.has_elev = track.has_elevation()
	var t := track.tangent_at_s(s)
	ds.kart.reset(track.point_at(s), t.angle() + (PI if against else 0.0))
	return ds


## Runs the session for `secs` with fixed inputs. Returns [signed distance along the kart's initial heading, speed].
func _run(ds: DriveSession, secs: float, throttle: float, brake: float) -> Array:
	var fwd := Vector2.from_angle(ds.kart.heading)
	var p0 := ds.kart.position
	for _i in int(secs / DT):
		ds.step(DT, 0.0, throttle, brake)
	return [(ds.kart.position - p0).dot(fwd), ds.kart.velocity.dot(fwd)]


func _initialize() -> void:
	var track := _load()
	var n := track.points.size()
	print("== track %s: %d points, %.0f m" % [track.track_name.get_slice(" (", 0), n, track.length])

	# ---- 1. flat ----
	print("-- 1. flat track")
	check("flat: has_elevation() is false", not track.has_elevation())
	check("flat: height_at_s and slope_at_s are 0", track.height_at_s(100.0) == 0.0 and track.slope_at_s(100.0) == 0.0)
	var ds := _session(track, 5.0, false)
	var r := _run(ds, 2.0, 0.0, 0.0)
	check("flat: a stopped kart does not creep", absf(r[0]) < 0.01, "moved %.4f m in 2 s" % r[0])
	check("flat: ground_y and track_slope stay 0", ds.ground_y == 0.0 and ds.track_slope == 0.0)

	# ---- 2. synthetic hill ----
	print("-- 2. synthetic hill (12 m sine over the lap)")
	var amp := 12.0
	for i in n:
		track.elevation[i] = amp * sin(TAU * track.cum[i] / track.length)
	var max_slope := amp * TAU / track.length
	check("hill: has_elevation() is true", track.has_elevation())
	check("hill: height at a quarter lap is the crest", absf(track.height_at_s(track.length * 0.25) - amp) < 0.1,
		"%.3f m, want %.1f" % [track.height_at_s(track.length * 0.25), amp])
	check("hill: lap closes (height at s = L equals s = 0)", absf(track.height_at_s(track.length) - track.height_at_s(0.0)) < 0.001)
	var sl0 := track.slope_at_s(0.0)
	check("hill: slope at the start is the steepest uphill", absf(sl0 - max_slope) < 0.1 * max_slope,
		"%.4f, want %.4f" % [sl0, max_slope])
	check("hill: slope is negative on the way down", track.slope_at_s(track.length * 0.5) < -0.9 * max_slope)
	var h_on := track.height_at(track.points[5])
	check("hill: height_at on the centreline matches the elevation", absf(h_on - track.elevation[5]) < 0.02,
		"%.3f vs %.3f" % [h_on, track.elevation[5]])
	var side := track.tangent_at_s(track.cum[5]).rotated(PI * 0.5) * 3.0
	check("hill: height_at 3 m beside the centreline is the same height", absf(track.height_at(track.points[5] + side) - track.elevation[5]) < 0.1)
	check("hill: far from the track the ground is 0", track.height_at(Vector2(2000.0, 2000.0)) == 0.0)
	var ds2 := _session(track, 5.0, false)
	ds2.step(DT, 0.0, 0.0, 0.0)
	check("hill: DriveSession reports slope and ground height", ds2.track_slope > 0.9 * max_slope and absf(ds2.ground_y - track.height_at_s(ds2.track_s)) < 0.001,
		"slope %.4f ground_y %.3f" % [ds2.track_slope, ds2.ground_y])

	# ---- 3. physics on the hill ----
	print("-- 3. physics on the hill (steepest uphill, s = 5 m)")
	var up := _session(track, 5.0, false)          # facing uphill
	var ru := _run(up, 3.0, 0.0, 0.0)
	check("rolls backwards (downhill) when left facing uphill", ru[1] < -0.7 and ru[1] > -1.8,
		"speed along heading %.2f m/s, distance %.2f m after 3 s (expect about -1.2 m/s)" % [ru[1], ru[0]])
	var dn := _session(track, 5.0, true)           # facing downhill
	var rd := _run(dn, 3.0, 0.0, 0.0)
	check("rolls forwards (downhill) when left facing downhill", rd[1] > 0.7 and rd[1] < 1.8,
		"speed along heading %.2f m/s, distance %.2f m after 3 s" % [rd[1], rd[0]])
	var hold := _session(track, 5.0, false)
	var rh := _run(hold, 3.0, 0.0, 0.8)
	check("brake holds the kart on the slope", absf(rh[0]) < 0.05, "moved %.3f m" % rh[0])
	var up_t := _session(track, 5.0, false)
	var dn_t := _session(track, 5.0, true)
	var du: float = _run(up_t, 4.0, 1.0, 0.0)[0]
	var dd: float = _run(dn_t, 4.0, 1.0, 0.0)[0]
	check("full throttle: further downhill than uphill in 4 s", dd - du > 3.0,
		"uphill %.1f m, downhill %.1f m, difference %.1f m (expect about 8)" % [du, dd, dd - du])
	var kp := KartPhysics.new()
	kp.reset(Vector2.ZERO, 0.0)
	kp.ground_grad = Vector2(0.05, 0.0)
	var held_before := kp.position
	for _i in 120:
		kp.step(DT)
	check("KartPhysics alone: gradient pulls a free kart downhill", kp.position.x < held_before.x - 0.05, "x = %.3f m" % kp.position.x)

	# ---- 4. Elevation side file (on for Silverstone GP) ----
	print("-- 4. elevation side file (%s)" % DriveSession.LIDAR_PATH)
	check("LIDAR_ELEVATION is on", DriveSession.LIDAR_ELEVATION)
	var gs := DriveSession.new()
	check("load_track(0) gives Silverstone GP its elevation", gs.load_track(0) and gs.has_elev)
	check("load_track(1) leaves the test circuit flat", gs.load_track(1) and not gs.has_elev)
	var lt := _load()
	if lt.apply_elevation_file(DriveSession.LIDAR_PATH):
		var mn := INF
		var mx := -INF
		var maxg := 0.0
		for i in n:
			mn = minf(mn, lt.elevation[i])
			mx = maxf(mx, lt.elevation[i])
			maxg = maxf(maxg, absf(lt.elevation[(i + 1) % n] - lt.elevation[i]) / lt.seg_len[i])
		print("INFO  elevation relative to the start: min %.2f m, max %.2f m, range %.2f m, steepest gradient %.1f%%, closing step %.3f m" % [
			mn, mx, mx - mn, maxg * 100.0, lt.elevation[0] - lt.elevation[n - 1]])
		check("LiDAR: sane range and gradient (range under 8 m, steepest under 6%)", mx - mn < 8.0 and maxg < 0.06)
		var lds := _session(lt, 5.0, false)
		lds.step(DT, 0.0, 0.0, 0.0)
		print("INFO  at s = 5 m: slope %+.3f, ground_y %+.3f m" % [lds.track_slope, lds.ground_y])
	else:
		print("INFO  LiDAR file missing or does not match the track: skipped")

	print("== %s ==" % ("ALL PASS" if fails == 0 else "%d CHECK(S) FAILED" % fails))
	quit(fails)
