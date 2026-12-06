extends RefCounted
## K1: racing line + speed plan for one track. Load with preload("res://scripts/racing_line.gd") (no class_name,
## see roadmap working notes).
##
## The LINE (geometry) comes from data/lines/<track>.line.json, written by tools/racing_line.py (exact minimum-
## curvature solve). If that file is missing or was made for a different centreline/width, an approximate line is
## solved here instead (projected SOR, coarse to fine; about 0.5 s a lap slower).
## The SPEED PLAN is built at load from the live kart physics (power curve, grip, brakes), so physics tuning (C14)
## flows through without regenerating anything. Call build_plan() again after changing the kart.
##
## Conventions match TrackData: 2D, y down, + curvature = turning right, + lateral = right of the direction of travel.

const DS := 2.0                 # m between line points
const DEFAULT_MARGIN := 1.0     # m from the tarmac edge to the kart centre (wheels at 0.55 m: 0.45 m spare)
const OFFSET_REG := 0.01         # small pull towards the centreline in the fallback solve; same as MU in tools/racing_line.py
# Speed plan limits as fractions of g, for the balanced preset (front mu 1.05). Measured in the Python mirror:
# the kart corners at 1.03 g flat out (front-limited) and brakes at about 1.0 g in a straight line, but braking while
# turning is weaker (brake assist and lateral priority give the corner the grip first), so the plan brakes at 0.85 g
# and trades braking for cornering linearly. These gave the fastest CLEAN laps (no kerbs, no slides).
const LAT_G := 1.0
const BRAKE_G := 0.85
const CURV_WINDOW := 1          # plan each point for the tightest curvature within +-this many points (steering lag)
const MU_REF := 1.05            # front tyre mu the limits above were tuned at
const VMAX := 40.0

var ok := false
var source := ""                # "file" or "solved" (fallback)
var pts := PackedVector2Array()
var k := PackedFloat32Array()   # signed curvature, 1/m
var s := PackedFloat32Array()   # distance along the line at each point
var seg := PackedFloat32Array() # distance to the next point
var hd := PackedFloat32Array()  # heading of the segment to the next point
var v := PackedFloat32Array()   # planned speed, m/s
var length := 0.0
var plan_time := 0.0            # lap time the plan predicts, s
var lat_g := LAT_G
var brake_g := BRAKE_G
var accel_tab := PackedFloat32Array()   # full-throttle acceleration (m/s2) at 0, 1, 2 ... m/s


## track: the loaded TrackData. track_path: its res:// JSON path (used to find data/lines/<name>.line.json).
func setup(track: TrackData, track_path: String, margin := DEFAULT_MARGIN) -> bool:
	ok = false
	var name := track_path.get_file().get_basename()
	var lp := track_path.get_base_dir().get_base_dir().path_join("lines").path_join(name + ".line.json")
	if _load_file(lp, track):
		source = "file"
	else:
		_solve(track, margin)
		source = "solved"
	_measure()
	ok = pts.size() > 8
	return ok


static func _signature(track: TrackData) -> float:
	var sg := 0.0
	for i in track.points.size():
		var p := track.points[i]
		sg += float(p.x) * (1.0 + float(i % 7) * 0.01) + float(p.y) * (1.0 + float(i % 5) * 0.013)
	for i in track.half_widths.size():
		sg += float(track.half_widths[i]) * 2.0 * (1.0 + float(i % 11) * 0.01)
	return sg + track.width * 1000.0


func _load_file(path: String, track: TrackData) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY or not d.has("points") or not d.has("curvature"):
		return false
	if absf(float(d.get("signature", 0.0)) - _signature(track)) > 0.05:
		push_warning("Racing line %s was made for a different track layout or width: solving a new one" % path)
		return false
	pts.clear()
	k.clear()
	for p in d["points"]:
		pts.append(Vector2(float(p[0]), float(p[1])))
	for c in d["curvature"]:
		k.append(float(c))
	return pts.size() == k.size()


## Fallback solver: minimum summed squared second difference of the path, offsets bounded to the track, by projected
## SOR from coarse (8 m) to fine (2 m) spacing. Curvature from the resulting points by a smoothed three-point rule.
func _solve(track: TrackData, margin: float) -> void:
	var a := PackedFloat32Array()
	var prev_n := 0
	var cpts := PackedVector2Array()
	var nrm := PackedVector2Array()
	for level in [[8.0, 1500], [4.0, 400], [2.0, 300]]:
		cpts = _resample(track.points, float(level[0]))
		var n := cpts.size()
		if a.is_empty():
			a.resize(n)
			a.fill(0.0)
		else:
			var b := PackedFloat32Array()
			b.resize(n)
			for i in n:
				var u := float(i) / float(n) * float(prev_n)
				var i0 := int(floor(u))
				b[i] = lerpf(a[i0 % prev_n], a[(i0 + 1) % prev_n], u - floor(u))
			a = b
		prev_n = n
		var hl := PackedFloat32Array()   # allowed offset at each point: the local half width minus the margin
		hl.resize(n)
		for i in n:
			hl[i] = maxf(track.half_at_s(float(i) * track.length / float(n)) - margin, 0.0)
		nrm = _normals(cpts)
		var g := PackedFloat32Array()
		g.resize(n)
		var d2 := PackedVector2Array()
		d2.resize(n)
		for i in n:
			d2[i] = cpts[(i + 1) % n] - cpts[i] * 2.0 + cpts[(i - 1 + n) % n]
		for i in n:
			var dd := d2[(i - 1 + n) % n] - d2[i] * 2.0 + d2[(i + 1) % n]
			g[i] = -dd.dot(nrm[i])
		var m2 := PackedFloat32Array()   # n_i . n_(i+d) for d = -2, -1, +1, +2
		var m1 := PackedFloat32Array()
		var p1 := PackedFloat32Array()
		var p2 := PackedFloat32Array()
		m2.resize(n)
		m1.resize(n)
		p1.resize(n)
		p2.resize(n)
		for i in n:
			m2[i] = nrm[i].dot(nrm[(i - 2 + n) % n])
			m1[i] = nrm[i].dot(nrm[(i - 1 + n) % n])
			p1[i] = nrm[i].dot(nrm[(i + 1) % n])
			p2[i] = nrm[i].dot(nrm[(i + 2) % n])
		var omega := 1.8
		for _sw in int(level[1]):
			for i in n:
				# Hessian row of the second-difference energy: stencil 1, -4, 6, -4, 1 weighted by n_i . n_j
				var sum := g[i] - m2[i] * a[(i - 2 + n) % n] + 4.0 * m1[i] * a[(i - 1 + n) % n] \
					+ 4.0 * p1[i] * a[(i + 1) % n] - p2[i] * a[(i + 2) % n]
				a[i] = clampf((1.0 - omega) * a[i] + omega * sum / (6.0 + OFFSET_REG), -hl[i], hl[i])
	var n2 := cpts.size()
	pts.resize(n2)
	for i in n2:
		pts[i] = cpts[i] + nrm[i] * a[i]
	# curvature: three-point turning angle per metre, lightly smoothed
	var raw := PackedFloat32Array()
	raw.resize(n2)
	for i in n2:
		var p0 := pts[(i - 1 + n2) % n2]
		var p1 := pts[i]
		var p2 := pts[(i + 1) % n2]
		raw[i] = angle_difference((p1 - p0).angle(), (p2 - p1).angle()) / maxf(0.5 * (p0.distance_to(p1) + p1.distance_to(p2)), 0.01)
	k.resize(n2)
	for i in n2:
		k[i] = 0.25 * raw[(i - 1 + n2) % n2] + 0.5 * raw[i] + 0.25 * raw[(i + 1) % n2]


static func _resample(src: PackedVector2Array, ds: float) -> PackedVector2Array:
	var np := src.size()
	var cum := PackedFloat32Array()
	cum.resize(np + 1)
	cum[0] = 0.0
	for i in np:
		cum[i + 1] = cum[i] + src[i].distance_to(src[(i + 1) % np])
	var n := maxi(int(round(cum[np] / ds)), 8)
	var out := PackedVector2Array()
	out.resize(n)
	var j := 0
	for i in n:
		var sv := cum[np] * float(i) / float(n)
		while j < np - 1 and cum[j + 1] < sv:
			j += 1
		var f := (sv - cum[j]) / maxf(cum[j + 1] - cum[j], 0.0001)
		out[i] = src[j].lerp(src[(j + 1) % np], f)
	return out


static func _normals(p: PackedVector2Array) -> PackedVector2Array:
	var n := p.size()
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		out[i] = (p[(i + 1) % n] - p[(i - 1 + n) % n]).normalized().rotated(PI * 0.5)
	return out


func _measure() -> void:
	var n := pts.size()
	s.resize(n)
	seg.resize(n)
	hd.resize(n)
	length = 0.0
	for i in n:
		s[i] = length
		var d := pts[(i + 1) % n] - pts[i]
		seg[i] = d.length()
		hd[i] = d.angle()
		length += seg[i]


# ---------------------------------------------------------------- speed plan

## Builds v[] for this kart. pace scales the cornering and braking limits (1.0 = the tuned limit; K5 uses less).
func build_plan(kart: KartPhysics, pace := 1.0, wx_grip := 1.0) -> void:
	_accel_table(kart)
	var mu_ratio := kart.front_tyre.mu * wx_grip / MU_REF   # wx_grip: weather grip on the racing line for the tyre fitted
	lat_g = LAT_G * mu_ratio * pace
	brake_g = BRAKE_G * mu_ratio * clampf(kart.brake_force_max / 1450.0, 0.3, 1.5) * pace
	# The pedal force caps braking whatever the grip: the plan must not promise more than the kart can brake (plus drag).
	brake_g = minf(brake_g, (kart.brake_force_max / (kart.mass * 9.81) + 0.06) * pace)
	var a_lat := lat_g * 9.81
	var a_br := brake_g * 9.81
	var n := pts.size()
	var ak := PackedFloat32Array()
	ak.resize(n)
	for i in n:
		var m := 0.0
		for j in range(-CURV_WINDOW, CURV_WINDOW + 1):
			m = maxf(m, absf(k[(i + j + n) % n]))
		ak[i] = m
	v.resize(n)
	for i in n:
		v[i] = minf(VMAX, sqrt(a_lat / maxf(ak[i], 1e-6)))
	for _pass in 3:
		for jj in 2 * n:
			var i := jj % n
			var i1 := (i + 1) % n
			var lat := minf(1.0, v[i] * v[i] * ak[i] / a_lat)
			var avail := accel_at(v[i]) * sqrt(maxf(0.0, 1.0 - lat * lat))
			v[i1] = minf(v[i1], sqrt(v[i] * v[i] + 2.0 * avail * seg[i]))
		for jj in range(2 * n, 0, -1):
			var i := jj % n
			var i0 := (i - 1 + n) % n
			var lat := minf(1.0, v[i] * v[i] * ak[i] / a_lat)
			var avail := a_br * maxf(0.05, 1.0 - lat)
			v[i0] = minf(v[i0], sqrt(v[i] * v[i] + 2.0 * avail * seg[i0]))
	plan_time = 0.0
	for i in n:
		plan_time += seg[i] / maxf(v[i], 0.1)


## Full-throttle acceleration of a copy of this kart (same tunables, fresh state) at 0, 1, 2 ... 30 m/s.
func _accel_table(kart: KartPhysics) -> void:
	var c := KartPhysics.new()
	for p in kart.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var val = kart.get(p["name"])
			if val is Object:
				continue
			c.set(p["name"], val)
	for pair in [[kart.front_tyre, c.front_tyre], [kart.rear_tyre, c.rear_tyre]]:
		for p in pair[0].get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				pair[1].set(p["name"], pair[0].get(p["name"]))
	c.ground_grad = Vector2.ZERO
	c.mu_front_scale = 1.0
	c.mu_rear_scale = 1.0
	c.weather_grip = 1.0
	c.unload_front = 0.0
	c.unload_rear = 0.0
	c.surf_drag0 = 0.0
	c.surf_drag1 = 0.0
	accel_tab.resize(31)
	for vi in 31:
		c.reset(Vector2.ZERO, 0.0)
		c.velocity = Vector2(maxf(float(vi), 0.01), 0.0)
		c.ax_body = 0.0
		c.rear_util = 0.0
		c.steer_input = 0.0
		c.brake = 0.0
		c.throttle = 1.0
		for _t in 30:
			c.step(1.0 / 120.0, 1.0)
		accel_tab[vi] = maxf(c.ax_body, 0.0)


func accel_at(speed: float) -> float:
	var x := clampf(speed, 0.0, 29.999)
	var i := int(x)
	return lerpf(accel_tab[i], accel_tab[i + 1], x - float(i))


# ---------------------------------------------------------------- queries (used by the AI and, later, ghosts)

## Nearest point on the line to p. hint = last index (-1 = search everywhere). Returns
## {i: segment start, t: 0..1 along it, e: signed offset (+ = right of the line), d: distance to nearest vertex}.
func nearest(p: Vector2, hint := -1, window := 15) -> Dictionary:
	var n := pts.size()
	var best := INF
	var bi := 0
	if hint < 0:
		for i in n:
			var dd := p.distance_squared_to(pts[i])
			if dd < best:
				best = dd
				bi = i
	else:
		for j in range(hint - window, hint + window + 1):
			var i := (j + n) % n
			var dd := p.distance_squared_to(pts[i])
			if dd < best:
				best = dd
				bi = i
		if best > 36.0:
			return nearest(p, -1)   # lost (reset, spin, teleport): search everywhere
	var si := bi
	var a := pts[si]
	var ab := pts[(si + 1) % n] - a
	var t := (p - a).dot(ab) / ab.length_squared()
	if t < 0.0:
		si = (bi - 1 + n) % n
		a = pts[si]
		ab = pts[bi] - a
		t = (p - a).dot(ab) / ab.length_squared()
	t = clampf(t, 0.0, 1.0)
	var off := p - (a + ab * t)
	return {"i": si, "t": t, "e": signf(ab.cross(off)) * off.length(), "near": bi, "d": sqrt(best)}


## Value of arr at `ahead` metres past point i + t along the line. Returns [value, index].
func sample(arr: PackedFloat32Array, i: int, t: float, ahead: float) -> Array:
	var n := pts.size()
	var sv := fposmod(s[i] + t * seg[i] + ahead, length)
	# walk forward from i (ahead is small, so this is a few steps)
	var j := i
	var guard := 0
	while guard < n and not (sv >= s[j] and (sv < s[j] + seg[j] or (j == n - 1))):
		j = (j + 1) % n
		guard += 1
	var f := clampf((sv - s[j]) / maxf(seg[j], 0.0001), 0.0, 1.0)
	return [lerpf(arr[j], arr[(j + 1) % n], f), j]


## Distance along the line at point i + t.
func s_at(i: int, t: float) -> float:
	return s[i] + t * seg[i]
