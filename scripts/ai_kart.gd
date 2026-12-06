# Loaded with preload() (no class_name).
extends RefCounted
## One AI opponent: a real KartPhysics kart (same tyres, engine and weight transfer as the player's) driven by the
## K1 AIDriver along the racing line, plus racecraft: its own preferred line, how fast it is, the odd mistake, and
## looking for a kart in front so it can go round it or wait behind it.
## The shared per-track data (where the line sits across the track, heights) is the `tab` made by AIField.

const AIDriver := preload("res://scripts/ai_driver.gd")
const WALL_LIMIT := 5.2          # m beyond the tarmac edge where the AI is stopped (tyre wall is at 6.0)

var id := ""
var display_name := ""
var colour := Color.BLUE
var colour_idx := 0
var kart := KartPhysics.new()
var driver
var tab: Dictionary              # shared line table, see AIField.build_table
var line                         # RacingLine

# Character
var skill := 0.95                # fraction of the planned speed it carries on a good lap
var line_pref := 0.0             # m it likes to sit to the right of the best line (negative = left)
var aggression := 0.5            # 0 waits behind, 1 dives up the inside
var consistency := 0.9           # 1 never makes a mistake
var reaction := 0.15             # s after the lights go out

# State
var held := true
var launch_clock := 0.0
var progress := 0.0              # metres since the start line (negative on the grid)
var track_s := 0.0               # distance along the centreline, m
var lateral := 0.0               # metres right of the centreline
var half := 3.5
var line_lat := 0.0              # where the best line is across the track here, m right of the centreline
var ground_y := 0.0
var slope := 0.0
var pass_dir := 0.0              # -1 left, +1 right, 0 none
var pass_clock := 0.0
var mistake_clock := 0.0
var mistake_dir := 0.0
var defend_clock := 0.0         # s left of a defensive move across the track
var defend_cool := 0.0          # s before it may defend again (no weaving)
var defend_dir := 0.0
var form := 0.0                 # slow wander of pace, about +-1.2% (a driver has good and bad laps)
var form_phase := 0.0
var catchup := 1.0              # speed factor from the gap to the player (keeps the race close, about +-2%)
var player_gap := 0.0           # m of track the player is ahead of this kart (negative = behind), set by AIField
var stuck_clock := 0.0
var offset_now := 0.0
var laps_done := -1             # whole laps since the start line (-1 = still on the grid, behind it)
var lap_start := 0.0             # race clock at the start of the current lap
var best_lap := -1.0
var finish_time := -1.0          # race clock when it took the chequered flag
var near_gap := INF              # gap to the kart in front, m (for the HUD and tests)
var _tick := 0
var _prev_s := 0.0
var rng := RandomNumberGenerator.new()
const Weather := preload("res://scripts/weather.gd")
var weather = null              # session.weather (shared); water on the track changes this kart's grip
var compound := 0               # tyre fitted: 0 slick, 1 wet


## Fits a tyre compound (0 slick, 1 wet).
func set_compound(c: int) -> void:
	compound = c
	kart.front_tyre.set_compound(c)
	kart.rear_tyre.set_compound(c)


func setup(p_line, p_tab: Dictionary, preset: String, arcade: bool, profile := "club100_junior") -> void:
	line = p_line
	tab = p_tab
	kart.preset_name = preset
	KartProfiles.apply(kart, profile)   # engine, weight and tyres of the venue kart (also applies the preset)
	var Style = load("res://scripts/style.gd")
	Style.apply_handling(kart, arcade)
	kart.analog_input = true
	kart.power_scale *= 1.0 + (skill - 0.95) * 0.12   # a quicker driver also has a little more in the engine
	driver = AIDriver.new(line, kart)


## Puts the kart at a spot on the track facing along it, standing still.
func place(pos: Vector2, heading: float, s0: float, prog0: float) -> void:
	kart.reset(pos, heading)
	driver.reset()
	held = true
	launch_clock = 0.0
	progress = prog0
	track_s = fposmod(s0, tab["length"])
	_prev_s = track_s
	pass_dir = 0.0
	pass_clock = 0.0
	mistake_clock = 0.0
	stuck_clock = 0.0
	offset_now = line_pref
	near_gap = INF
	laps_done = -1
	lap_start = 0.0
	best_lap = -1.0
	finish_time = -1.0
	driver.lat_offset = line_pref
	driver.speed_scale = skill
	_locate(true)


func release() -> void:
	held = false
	launch_clock = reaction


## Where the kart is relative to the shared table: sets track_s, lateral, half, ground_y and slope.
func _locate(first := false) -> void:
	var q: Dictionary = line.nearest(kart.position, -1 if first else driver.idx)
	var i := int(q["i"])
	var t := float(q["t"])
	driver.idx = int(q["near"])
	var n: int = tab["n"]
	var j := (i + 1) % n
	var ts: PackedFloat32Array = tab["ts"]
	var len_: float = tab["length"]
	var a := ts[i]
	var b := ts[j]
	if b < a - len_ * 0.5:
		b += len_
	track_s = fposmod(lerpf(a, b, t), len_)
	var la: PackedFloat32Array = tab["lat"]
	line_lat = lerpf(la[i], la[j], t)
	lateral = line_lat + float(q["e"])
	var ha: PackedFloat32Array = tab["half"]
	half = lerpf(ha[i], ha[j], t)
	var ya: PackedFloat32Array = tab["y"]
	ground_y = lerpf(ya[i], ya[j], t)
	var sa: PackedFloat32Array = tab["slope"]
	slope = lerpf(sa[i], sa[j], t)
	var d := track_s - _prev_s
	if d > len_ * 0.5:
		d -= len_
	elif d < -len_ * 0.5:
		d += len_
	if not first:
		progress += d
	_prev_s = track_s


## One physics tick. `others` is the list of {id, pos, s, lat, speed} of every kart on the track including this one (AIField.snapshot).
func step(dt: float, others: Array) -> void:
	if held:
		return
	if launch_clock > 0.0:
		launch_clock -= dt
		kart.analog_input = true
		kart.mu_front_scale = 1.0
		kart.mu_rear_scale = 1.0
		_locate()
		return
	_tick += 1
	# The driver and the look-around run at 60 Hz: plenty for a pad-like input, and it halves their cost.
	if _tick % 2 == 0:
		_racecraft(dt * 2.0, others)
		driver.update(dt * 2.0)
	kart.steer_input = driver.steer
	kart.throttle = driver.throttle
	kart.tuck_input = driver.tuck
	kart.brake = driver.brake
	_locate()
	# Surface: tarmac, or grass and gravel beyond the edge.
	var off := absf(lateral) - half
	if off > 0.0:
		var f := clampf(off / 1.0, 0.0, 1.0)
		kart.mu_front_scale = lerpf(1.0, 0.55, f)
		kart.mu_rear_scale = lerpf(1.0, 0.55, f)
		kart.surf_drag0 = 0.05 * f
		kart.surf_drag1 = 0.004 * f
	else:
		kart.mu_front_scale = 1.0
		kart.mu_rear_scale = 1.0
		kart.surf_drag0 = 0.0
		kart.surf_drag1 = 0.0
	kart.ground_grad = Vector2.from_angle(line.hd[driver.idx]) * slope
	if weather != null and weather.wetness > 0.001:
		var wl: float = weather.total_w(track_s, lateral, half) if off <= 0.0 else weather.wetness
		kart.weather_grip = Weather.grip(compound, wl)
		kart.front_tyre.water = wl
		kart.rear_tyre.water = wl
	else:
		kart.weather_grip = Weather.grip(compound, 0.0)
		kart.front_tyre.water = 0.0
		kart.rear_tyre.water = 0.0
	kart.step(dt, 1.0)
	_wall()
	# Spun round or stuck in the grass: put it back on the line once nobody is near.
	if kart.speed < 1.5 or off > 3.0:
		stuck_clock += dt
	else:
		stuck_clock = maxf(0.0, stuck_clock - dt)
	if stuck_clock > 3.5:
		var clear := true
		var p: Vector2 = line.pts[driver.idx]
		for o in others:
			if o["id"] != id and (o["pos"] as Vector2).distance_to(p) < 3.5:
				clear = false
		if clear:
			rescue()


## Back on the racing line at the current spot, rolling gently.
func rescue() -> void:
	var i: int = driver.idx
	var p: Vector2 = line.pts[i]
	var h: float = line.hd[i]
	var keep := progress
	kart.reset(p, h)
	kart.velocity = Vector2.from_angle(h) * 6.0
	driver.reset()
	stuck_clock = 0.0
	_prev_s = track_s
	progress = keep
	_locate(true)


## The tyre wall stops it: slides back along the wall and loses most of its speed.
func _wall() -> void:
	var lim := half + WALL_LIMIT
	if absf(lateral) <= lim:
		return
	var i: int = driver.idx
	var nrm := Vector2.from_angle(line.hd[i]).rotated(PI * 0.5)   # points to the right of the track
	var side := signf(lateral)
	var n := -nrm * side                                          # back towards the track
	kart.position += n * (absf(lateral) - lim)
	var vn := kart.velocity.dot(n)
	if vn < 0.0:
		kart.velocity -= n * vn * 1.12
		kart.velocity *= 0.8
		kart.yaw_rate *= 0.5


## Decides the line, the speed cap and the odd mistake from the karts around.
func _racecraft(dt: float, others: Array) -> void:
	var len_: float = tab["length"]
	var blocker = null
	var bds := INF
	var left_busy := false
	var right_busy := false
	for o in others:
		if o["id"] == id:
			continue
		var ds := fposmod(float(o["s"]) - track_s + len_ * 0.5, len_) - len_ * 0.5
		var dl := float(o["lat"]) - lateral
		if ds > 0.0 and ds < 14.0 and absf(dl) < 1.5 and ds < bds:
			bds = ds
			blocker = o
		if absf(ds) < 2.6 and absf(dl) < 2.0:
			if dl < 0.0:
				left_busy = true
			else:
				right_busy = true
	near_gap = bds
	var room := maxf(half - 1.0, 0.8)
	var want := line_pref
	var cap := 1000.0
	# Slipstream: on a straight, sit in the tow and pull out late (about 3-4 m back) so the tow carries it past. In a
	# braking zone or corner it goes for the gap straight away.
	var in_tow: bool = blocker != null and driver.straight and kart.speed > 14.0 and pass_dir == 0.0 \
		and bds > 3.0 + 1.2 * aggression and absf(float(blocker["lat"]) - lateral) < 1.0
	if in_tow:
		pass_clock = 0.0
		want = line_pref
		if bds < 5.0:
			cap = float(blocker["speed"]) + 3.0   # close the last metres, no rear-ending
	elif blocker != null and bds < 9.0 + 4.0 * aggression:
		if pass_dir == 0.0:
			var go_right := (float(blocker["lat"]) < lateral) if absf(float(blocker["lat"]) - lateral) > 0.15 else (lateral < 0.0)
			if go_right and right_busy and not left_busy:
				go_right = false
			elif not go_right and left_busy and not right_busy:
				go_right = true
			pass_dir = 1.0 if go_right else -1.0
		pass_clock = 2.0
		var amt := 1.3 + 0.6 * aggression
		want = line_pref + pass_dir * amt
		# Sitting right behind a kart it cannot get round yet: follow it.
		if bds < 5.0 and absf(float(blocker["lat"]) - (lateral)) < 1.25 and aggression < 0.97:
			cap = float(blocker["speed"]) + maxf(0.0, bds - 2.4) * (0.8 + aggression)
	else:
		pass_clock -= dt
		if pass_clock <= 0.0:
			pass_dir = 0.0
		else:
			want = line_pref + pass_dir * 1.0
	# Defending: a quick kart right behind on a straight gets its line covered once (a move towards its side, then back),
	# never weaving. Only drivers with some fight in them do it, and only when nobody is being passed.
	defend_cool = maxf(0.0, defend_cool - dt)
	if defend_clock > 0.0:
		defend_clock -= dt
		if not driver.straight:
			defend_clock = 0.0
		else:
			want = line_pref + defend_dir * 1.0
			if defend_clock <= 0.0:
				defend_cool = 6.0
	elif defend_cool <= 0.0 and aggression > 0.45 and blocker == null and pass_dir == 0.0 and driver.straight and kart.speed > 12.0:
		var chaser = null
		var cds := INF
		for o in others:
			if o["id"] == id:
				continue
			var bs := fposmod(track_s - float(o["s"]) + len_ * 0.5, len_) - len_ * 0.5   # metres the other kart is behind us
			if bs > 1.0 and bs < 8.0 and absf(float(o["lat"]) - lateral) < 2.2 and float(o["speed"]) > kart.speed - 0.3 and bs < cds:
				cds = bs
				chaser = o
		if chaser != null and not left_busy and not right_busy:
			defend_dir = 1.0 if float(chaser["lat"]) > lateral else -1.0
			defend_clock = 1.4
	# Do not squeeze into a kart alongside.
	if left_busy and not right_busy:
		want = maxf(want, line_pref + 0.5)
	elif right_busy and not left_busy:
		want = minf(want, line_pref - 0.5)
	# Mistakes: a lift and a wide moment, rarer for a consistent driver.
	if mistake_clock > 0.0:
		mistake_clock -= dt
		want += mistake_dir
	elif rng.randf() < (1.0 - consistency) * 0.04 * dt:
		mistake_clock = rng.randf_range(1.0, 2.2)
		mistake_dir = rng.randf_range(0.8, 1.6) * (1.0 if rng.randf() < 0.5 else -1.0)
	# Stay on the tarmac: the kart centre may be at most `room` from the middle of the track.
	want = clampf(want, -room - line_lat, room - line_lat)
	offset_now = move_toward(offset_now, want, 1.3 * dt)
	driver.lat_offset = offset_now
	form_phase += dt * 0.11
	form = 0.012 * (sin(form_phase * 1.0 + float(id.hash() % 97)) * 0.7 + sin(form_phase * 2.3 + float(id.hash() % 31)) * 0.3)
	var want_catch := 1.0
	if laps_done >= 0 and absf(player_gap) < 600.0:
		want_catch = 1.0 + clampf((player_gap - 40.0) / 400.0, 0.0, 1.0) * 0.02 - clampf((-player_gap - 40.0) / 400.0, 0.0, 1.0) * 0.02   # player far ahead: a little quicker; far behind: a little slower
	catchup = move_toward(catchup, want_catch, 0.02 * dt)
	driver.speed_scale = skill * (1.0 + form) * catchup * (0.94 if mistake_clock > 0.0 else 1.0)
	driver.speed_cap = cap
