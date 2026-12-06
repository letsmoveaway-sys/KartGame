extends SceneTree
## Every real imported track (not the test circuit): loads, loop length and elevation look sane, a 3D scene is not
## needed here, and the AI drives 3 clean laps on the balanced preset. Prints the lap time so the gap to the real
## circuit is on record. Run: run_tracks.bat -> tracks_results.txt (or godot --headless -s res://tools/tracks_test.gd).
## Real published lengths (m) in REAL_LENGTH where a source gives one (Rowrah and Glan y Gors: none found yet); more than 15% off fails.

const DT := 1.0 / 120.0
const REAL_LENGTH := {
	"kart_silverstone_gp": 1377.0,
	"kart_warden_law": 1100.0,   # KartDirectory map 1094 m; the 1200 m published figure is nominal
	"kart_whilton_mill": 1049.0,   # onboard lap time x speed says 1020-1050 m; the published 1190-1200 m is nominal
	"kart_pfi": 1382.0,
	"kart_rissington": 970.0,
	"kart_daytona_tamworth": 975.0,   # KartDirectory map 975 m, published 1000
	"kart_rowrah": 1012.0,       # KartDirectory map 1008 m, published 1030
	"kart_glan_y_gors": 995.0,   # KartDirectory map 999 m, the 1100 m published figure is nominal
	"kart_three_sisters_junior": 685.0,
	"kart_three_sisters_club": 1069.0,
}
var fails := 0


func _check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	for i in DriveSession.TRACK_PATHS.size():
		var path: String = DriveSession.TRACK_PATHS[i]
		var slug := path.get_file().get_basename()
		if slug == "test_circuit":
			continue
		print("-- %s" % slug)
		var s := DriveSession.new()
		_check("%s loads" % slug, s.load_track(i))
		var n := s.track.points.size()
		var len_m: float = s.track.length
		var real: float = REAL_LENGTH.get(slug, 0.0)
		print("INFO  %d points, loop %.0f m, track width %.1f m, wall '%s', elevation %s" % [n, len_m, s.track.width, s.track.wall_type,
			("from " + s.track.elevation_file) if s.has_elev else "flat"])
		if real > 0.0:
			_check("%s loop within 15%% of the real %.0f m" % [slug, real], absf(len_m / real - 1.0) < 0.15, "%.0f m, %.1f%% off" % [len_m, (len_m / real - 1.0) * 100.0])
		if s.has_elev:
			var mn := INF
			var mx := -INF
			var maxg := 0.0
			for k in n:
				mn = minf(mn, s.track.elevation[k])
				mx = maxf(mx, s.track.elevation[k])
				maxg = maxf(maxg, absf(s.track.elevation[(k + 1) % n] - s.track.elevation[k]) / s.track.seg_len[k])
			print("INFO  elevation range %.2f m, steepest %.1f%%" % [mx - mn, maxg * 100.0])
			_check("%s elevation: range under 25 m, steepest under 10%%" % slug, mx - mn < 25.0 and maxg < 0.10)
		s.kart.apply_preset("balanced")
		s.raw_override = {"key_steer": 0.0}
		_check("%s AI can drive" % slug, s.set_ai(true))
		var times := []
		var t := 0.0
		var off_t := 0.0
		while t < 200.0 * 3.0 and times.size() < 3:
			var before := s.laps
			s.step_input(DT)
			t += DT
			for sf in s.wheel_surface:
				if int(sf) != TrackData.SURF_TARMAC and int(sf) != TrackData.SURF_KERB_FLAT and int(sf) != TrackData.SURF_KERB_RAISED:
					off_t += DT
					break
			if s.laps > before and s.last_lap > 0.0:
				times.append(s.last_lap)
		_check("%s AI completes 3 laps" % slug, times.size() >= 3, "laps: %s" % str(times))
		if times.size() >= 3:
			print("INFO  AI flying lap %.1f s (plan %.1f s), time with a wheel off the tarmac %.1f s of %.0f s" % [times[2], s.ai_line.plan_time, off_t, t])
			_check("%s AI laps are consistent (2 s)" % slug, absf(times[2] - times[1]) < 2.0)
			_check("%s AI mostly stays on the tarmac" % slug, off_t < 0.1 * t)
	print("== %s ==" % ("ALL PASS" if fails == 0 else "%d FAILED" % fails))
	quit(fails)
