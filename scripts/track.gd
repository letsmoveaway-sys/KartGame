class_name TrackData
extends RefCounted
## Track in a simple standard format: closed centreline + width + elevation.
## JSON: {"name": str, "width_m": float, "widths": [float, ...] (optional, one per centreline point), "centreline": [[x, y, elevation], ...]}
## x, y in metres (y down in the 2D prototype). Elevation is metres relative to the start point; all zeros = flat.
## Surface zones (kerbs, grass, tarmac variants) will be added as an extra array later.

var track_name := ""
var width := 8.0                # nominal (widest) width, m. The scenery built around the start/finish straight uses it
var half_widths := PackedFloat32Array()   # optional JSON key "widths": full width at each centreline point, stored as half widths. Empty = width everywhere
var points := PackedVector2Array()
var elevation := PackedFloat32Array()
var seg_len := PackedFloat32Array()
var cum := PackedFloat32Array()
var length := 0.0
var wall_type := "tyres"        # "tyres" (soft stack, gives a little) or "concrete" (hard). Optional JSON key "wall".
var outer_surface := "gravel"   # what lies between the kerb and the wall: "gravel" or "grass". Optional JSON key "outer_surface".


## Optional side file with the elevation profile (JSON key "elevation_file"); DriveSession applies it.
var elevation_file := ""
## Optional default kart profile id for this venue (JSON key "kart_profile", see KartProfiles); "" = Club 100 Junior.
var kart_profile := ""
## "indoor" builds a warehouse shell (IndoorVenue); anything else is an outdoor circuit.
var environment := "outdoor"
## Barrier distance beyond the tarmac edge, m (JSON "wall_offset"; outdoor circuits keep the global 6 m, indoor ones use about 1 m).
var wall_offset := 6.0
## Venue look (JSON "look"): {"dry": 0..1 straw-coloured grass, "tyres": "full"|"sparse"|"none", "trees": "belts"|"none", "lamps": true|false}.
var look := {}


func load_json(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Cannot open track: %s" % path)
		return false
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		push_error("Bad track JSON: %s" % path)
		return false
	track_name = d.get("name", "")
	width = float(d.get("width_m", 8.0))
	wall_type = str(d.get("wall", "tyres"))
	elevation_file = str(d.get("elevation_file", ""))
	kart_profile = str(d.get("kart_profile", ""))
	environment = str(d.get("environment", "outdoor"))
	wall_offset = float(d.get("wall_offset", 6.0))
	look = d.get("look", {}) if typeof(d.get("look", {})) == TYPE_DICTIONARY else {}
	outer_surface = str(d.get("outer_surface", "gravel"))
	_raise_p = PackedFloat32Array()   # surface table is rebuilt lazily for the new centreline
	_raise_n = PackedFloat32Array()
	points.clear()
	elevation.clear()
	for p in d["centreline"]:
		points.append(Vector2(p[0], p[1]))
		elevation.append(p[2] if p.size() > 2 else 0.0)
	_measure()
	half_widths = PackedFloat32Array()
	var wl = d.get("widths", null)
	if typeof(wl) == TYPE_ARRAY and wl.size() == points.size():
		for w in wl:
			half_widths.append(float(w) * 0.5)
	return points.size() >= 3


func _measure() -> void:
	var n := points.size()
	seg_len.resize(n)
	cum.resize(n)
	length = 0.0
	for i in n:
		cum[i] = length
		seg_len[i] = points[i].distance_to(points[(i + 1) % n])
		length += seg_len[i]


## Nearest point on the closed centreline. Returns {s, lateral, seg, tangent} (seg = segment index, tangent = unit direction of travel there).
## s = distance along the lap (m); lateral = signed distance from the centreline (m).
func query(p: Vector2) -> Dictionary:
	var n := points.size()
	var best_d2 := INF
	var best_s := 0.0
	var best_side := 1.0
	var best_i := 0
	for i in n:
		var a := points[i]
		var ab := points[(i + 1) % n] - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := p - (a + ab * t)
		var d2 := d.length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best_s = cum[i] + t * seg_len[i]
			best_side = signf(ab.cross(d))
			best_i = i
	var tab := points[(best_i + 1) % n] - points[best_i]
	return {"s": best_s, "lateral": best_side * sqrt(best_d2), "seg": best_i,
		"tangent": tab.normalized() if tab.length_squared() > 0.000001 else Vector2.RIGHT}


## Half the tarmac width (m) at distance s along the lap: the track widens and narrows between the centreline points.
func half_at_s(s: float) -> float:
	var n := half_widths.size()
	if n == 0 or length <= 0.0:
		return width * 0.5
	s = fposmod(s, length)
	var i := clampi(cum.bsearch(s) - 1, 0, n - 1)
	var t := clampf((s - cum[i]) / maxf(seg_len[i], 0.0001), 0.0, 1.0)
	return lerpf(half_widths[i], half_widths[(i + 1) % n], t)


## Same for a query() result you already have.
func half_from_query(q: Dictionary) -> float:
	return half_at_s(q["s"])


## Point on the centreline at distance s along the lap (wraps).
func point_at(s: float) -> Vector2:
	var n := points.size()
	s = fposmod(s, length)
	for i in n:
		if s < cum[i] + seg_len[i]:
			return points[i].lerp(points[(i + 1) % n], (s - cum[i]) / seg_len[i])
	return points[0]


func start_pose() -> Dictionary:
	return {"position": points[0], "heading": (points[1] - points[0]).angle()}


# ---------------------------------------------------------------- elevation (B7)
## Beyond the tyre wall the ground eases back to y = 0 over this distance, so scenery far from the track stays level.
const GROUND_FALLOFF := 70.0

## True when the track is not flat.
func has_elevation() -> bool:
	for e in elevation:
		if absf(e) > 0.0001:
			return true
	return false


## Replaces the elevation from a side file ({"elevation_rel_smooth": [...]}, one value per centreline point).
## Returns false and leaves the track unchanged when the file is missing or does not match this track.
func apply_elevation_file(path: String, key := "elevation_rel_smooth") -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY or not d.has(key) or d[key].size() != points.size():
		push_warning("Elevation file %s does not match this track" % path)
		return false
	for i in points.size():
		elevation[i] = float(d[key][i])
	return true


## Centreline height at distance s along the lap (m, relative to the start), linear between points.
func height_at_s(s: float) -> float:
	var n := points.size()
	if n == 0:
		return 0.0
	s = fposmod(s, length)
	for i in n:
		if s < cum[i] + seg_len[i]:
			return lerpf(elevation[i], elevation[(i + 1) % n], (s - cum[i]) / maxf(seg_len[i], 0.0001))
	return elevation[0]


## Gradient along the direction of travel at s (rise over run, + = uphill). Central difference over 4 m.
func slope_at_s(s: float) -> float:
	return (height_at_s(s + 2.0) - height_at_s(s - 2.0)) / 4.0


## Unit tangent of the centreline at s, in the direction of travel.
func tangent_at_s(s: float) -> Vector2:
	var d := point_at(s + 0.5) - point_at(s - 0.5)
	return d.normalized() if d.length_squared() > 0.000001 else Vector2.RIGHT


## Ground height at a world point: the nearest centreline height, easing to 0 beyond the tyre walls.
## `wall_offset` is the wall distance outside the track edge (DriveSession.WALL_OFFSET).
func height_at(p: Vector2, wall_offset := 2.5) -> float:
	var q := query(p)
	return height_from_query(q, wall_offset)


## Same as height_at for a query() result you already have.
func height_from_query(q: Dictionary, wall_offset := 2.5) -> float:
	var h := height_at_s(q["s"])
	if h == 0.0:
		return 0.0
	var beyond := absf(q["lateral"]) - (half_at_s(q["s"]) + wall_offset)
	return h * clampf(1.0 - beyond / GROUND_FALLOFF, 0.0, 1.0)


# ---------------------------------------------------------------- surfaces (C10 kerbs, C11 surfaces)
## What the kart's wheels are on. These rules MIRROR how scripts/track_look.gd draws the kerbs and run-off (same
## constants, same curvature rule for where the raised apex kerbs go), so what you see is what you hit.
## tools/contact_test.gd checks that the two files still agree.
const SURF_TARMAC := 0
const SURF_KERB_FLAT := 1       # low concrete strip (straights, corner outsides)
const SURF_KERB_RAISED := 2     # raised red/white apex kerb with rumble ribs
const SURF_RUNOFF := 3          # painted run-off on corner outsides
const SURF_GRAVEL := 4
const SURF_GRASS := 5
# Raised kerb: a steep ramp up to 6.5 cm (was 3.8 cm: "silverstone has giant curbs and hitting them don't feel like anything").
const KERB_PROFILE := [Vector2(0.0, 0.0), Vector2(0.15, 0.055), Vector2(0.60, 0.065), Vector2(0.90, 0.0)]
const KERB_WIDTH := 0.9
const KERB_FLAT_SCALE := 0.3
const APEX_CURVATURE := 0.03
const RUNOFF_WIDTH := 1.4
const SURFACE_STEP := 1.0
const RAISED_THRESHOLD := 0.35   # raise factor above which the kerb is the raised red/white one (as drawn)

var _raise_p := PackedFloat32Array()   # 0..1 raised-kerb factor along the lap, + side (positive `lateral` in query())
var _raise_n := PackedFloat32Array()   # same for the - side
var _surf_ds := 1.0


func _ensure_surface_table() -> void:
	if _raise_p.is_empty() and points.size() >= 3 and length > 0.0:
		_build_surface_table()


static func _blur(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var n := a.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var w := float(2 * r + 1)
	for i in n:
		var sum := 0.0
		for k in range(-r, r + 1):
			sum += a[posmod(i + k, n)]
		out[i] = sum / w
	return out


static func _shoulder(a: PackedFloat32Array) -> PackedFloat32Array:
	var b := _blur(a, 5)
	for i in b.size():
		b[i] = clampf(b[i] * 2.2, 0.0, 1.0)
	return b


## Same resampling, smoothed signed curvature and shoulder as TrackLook.build_surfaces. Curvature > APEX_CURVATURE
## puts a raised kerb on the + side (the inside of that corner); < -APEX_CURVATURE on the - side.
func _build_surface_table() -> void:
	var np := points.size()
	var n := maxi(int(round(length / SURFACE_STEP)), 8)
	_surf_ds = length / float(n)
	var ps := PackedVector2Array()
	ps.resize(n)
	var seg := 0
	for i in n:
		var s := _surf_ds * float(i)
		while seg < np - 1 and cum[seg] + seg_len[seg] < s:
			seg += 1
		var f := clampf((s - cum[seg]) / maxf(seg_len[seg], 0.0001), 0.0, 1.0)
		ps[i] = points[seg].lerp(points[(seg + 1) % np], f)
	var ts := PackedVector2Array()
	ts.resize(n)
	for i in n:
		ts[i] = (ps[(i + 1) % n] - ps[(i - 1 + n) % n]).normalized()
	var ks := PackedFloat32Array()
	ks.resize(n)
	for i in n:
		var h0 := ts[(i - 2 + n) % n].angle()
		var h1 := ts[(i + 2) % n].angle()
		ks[i] = angle_difference(h0, h1) / (4.0 * _surf_ds)
	ks = _blur(ks, 4)
	var raw_p := PackedFloat32Array()
	var raw_n := PackedFloat32Array()
	raw_p.resize(n)
	raw_n.resize(n)
	for i in n:
		raw_p[i] = 1.0 if ks[i] > APEX_CURVATURE else 0.0
		raw_n[i] = 1.0 if ks[i] < -APEX_CURVATURE else 0.0
	_raise_p = _shoulder(raw_p)
	_raise_n = _shoulder(raw_n)


## Raised-kerb factor (0 = low flat strip, 1 = full raised apex kerb) on `side` (+1 or -1) at distance s along the lap.
func kerb_raise(side: float, s: float) -> float:
	_ensure_surface_table()
	var arr := _raise_p if side > 0.0 else _raise_n
	var n := arr.size()
	if n == 0:
		return 0.0
	var u := fposmod(s, length) / _surf_ds
	var i0 := int(floor(u))
	return lerpf(arr[i0 % n], arr[(i0 + 1) % n], u - floor(u))


## Kerb height (m) at distance d (m) beyond the tarmac edge on `side` at s. Same shape the 3D view draws.
func kerb_height(side: float, s: float, d: float) -> float:
	if d <= 0.0 or d >= KERB_WIDTH:
		return 0.0
	var hs := lerpf(KERB_FLAT_SCALE, 1.0, kerb_raise(side, s))
	for i in range(KERB_PROFILE.size() - 1):
		var a: Vector2 = KERB_PROFILE[i]
		var b: Vector2 = KERB_PROFILE[i + 1]
		if d <= b.x:
			return lerpf(a.y, b.y, (d - a.x) / maxf(b.x - a.x, 0.0001)) * hs
	return 0.0


## Surface under a point at distance s along the lap and signed offset `lateral` from the centreline (see query()).
## `wall_offset` is the tyre wall distance beyond the tarmac edge (DriveSession.WALL_OFFSET).
func surface_at(s: float, lateral: float, wall_offset := 2.5) -> int:
	var side := 1.0 if lateral >= 0.0 else -1.0
	var d := absf(lateral) - half_at_s(s)
	if d <= 0.0:
		return SURF_TARMAC
	if d < KERB_WIDTH:
		return SURF_KERB_RAISED if kerb_raise(side, s) > RAISED_THRESHOLD else SURF_KERB_FLAT
	var runoff_w := minf(RUNOFF_WIDTH, wall_offset - KERB_WIDTH - 0.1) * kerb_raise(-side, s)   # painted run-off is on the outside of corners
	if d < KERB_WIDTH + runoff_w:
		return SURF_RUNOFF
	return SURF_GRASS if outer_surface == "grass" else SURF_GRAVEL
