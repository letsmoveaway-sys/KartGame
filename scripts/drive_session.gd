class_name DriveSession
extends RefCounted
## Game state shared by the 2D and 3D views: kart, track, lap timing, 0-60 timer, handling preset.
## No nodes and no rendering. Views call step() once per physics tick and read the fields.

# ---- Input tuning (C1: gamepad / wheel). Keyboard keeps working alongside; whichever is pushed harder wins. ----
# Axis choice. Xbox/PS pads: steer on the left stick X. Many wheels report steering on another axis, and pedals
# on others: change these numbers (JOY_AXIS_* values, 0..) to match, then restart.
const STEER_AXIS := JOY_AXIS_LEFT_X          # primary steering axis
const STEER_AXIS_ALT := JOY_AXIS_RIGHT_X     # second steering axis (right stick). Set to -1 to ignore it
const THROTTLE_AXIS := JOY_AXIS_TRIGGER_RIGHT
const BRAKE_AXIS := JOY_AXIS_TRIGGER_LEFT
const STEER_INVERT := false                  # true if the wheel turns the kart the wrong way
const PEDAL_SIGNED := false                  # true if pedals rest at -1 and press to +1 (some wheels) instead of 0..1
const STEER_DEADZONE := 0.08                 # stick/wheel centre dead zone (fraction of travel)
const PEDAL_DEADZONE := 0.04
# Speed-sensitive steering curve: out = sign * |in|^expo * gain. Low speed is near linear for easy parking-lot
# control; at speed a higher exponent gives fine control around centre, where a stick wobble would otherwise spin the kart.
const STEER_EXPO_LOW := 1.2
const STEER_EXPO_HIGH := 1.4                 # was 1.8: a flick at speed needs the mid-stick to count
const STEER_GAIN_HIGH := 1.0                 # full stick at STEER_CURVE_SPEED asks for this fraction of the lock (was 0.9)
const STEER_CURVE_SPEED := 28.0              # m/s (about 100 km/h) at which the "high" values apply
const PEDAL_EXPO := 1.0                      # above 1 = softer start to throttle and brake
const PAD_ACTIVE_THRESHOLD := 0.02           # shaped pad value above this counts as "using the pad" on the HUD

const TRACK_PATHS := [
	"res://data/tracks/kart_silverstone_gp.json",
	"res://data/tracks/test_circuit.json",
	"res://data/tracks/kart_warden_law.json",
	"res://data/tracks/kart_whilton_mill.json",
	"res://data/tracks/kart_pfi.json",
	"res://data/tracks/kart_rowrah.json",
	"res://data/tracks/kart_glan_y_gors.json",
	"res://data/tracks/kart_three_sisters_junior.json",
	"res://data/tracks/kart_three_sisters_club.json",
	"res://data/tracks/kart_daytona_tamworth.json",
	"res://data/tracks/kart_rissington.json",
]
const PRESETS := ["forgiving", "balanced", "lively"]
# ---- AI driving (K1). F8 hands the kart to the AI, which follows the racing line at its speed plan. ----
const RacingLine := preload("res://scripts/racing_line.gd")
const AIDriver := preload("res://scripts/ai_driver.gd")
# ---- Elevation (B7) ----
const ELEVATION_PHYSICS := true   # gravity along the track slope (does nothing while the track is flat)
# Silverstone GP uses an ESTIMATED profile: the Environment Agency LiDAR (flown 2019, before the circuit was built)
# with the old events-stage mound taken out, as the planning documents for WNS/2022/1517/MAF describe, and the real
# dip under the old Bridge corner kept. About 3.8 m between highest and lowest point. Not an as-built survey (see the
# "trust" note in the file). The raw LiDAR version is kart_silverstone_gp.lidar2022.json. Set false for a flat track.
const LIDAR_ELEVATION := true
const LIDAR_PATH := "res://data/tracks/kart_silverstone_gp.planning2022.json"
const WALL_OFFSET := 6.0        # tyre wall distance beyond the track edge, m (3D view draws walls here)
const WALL_RESTITUTION := 0.15  # tyre walls are soft: little bounce
const WALL_FRICTION := 0.35     # tangential impulse as a fraction of the normal impulse
const KART_HALF_WIDTH := 0.6
const KART_HALF_LENGTH := 0.75  # from the CG (approximate)

# ---- Walls (C9) ----
# Two barrier types (track JSON key "wall", default "tyres"). A tyre stack is SOFT: the kart sinks into it against a
# spring and damper, so a hit stops the kart over a few tenths of a metre, with almost no bounce and plenty of rubber
# friction. Concrete is HARD: a rigid impulse with a livelier bounce and less friction. Contact points are the four
# body corners plus the middle of each side pod, so a nose hit, a side scrape and a corner clip all behave differently.
const WALL_TYPES := {
	"tyres": {"soft": true, "friction": 0.15, "restitution": 0.05},
	"concrete": {"soft": false, "friction": 0.25, "restitution": 0.25},
}
const TYRE_WALL_K := 1200.0     # spring, 1/s^2 (per unit mass): how hard the stack pushes back per metre of dent
const TYRE_WALL_C := 48.0       # damper, 1/s: how fast it soaks up approach speed (about 70% of critical)
const TYRE_WALL_GIVE := 0.45    # deepest dent (m) before the stack bottoms out and stops the kart hard
const WALL_POINT_SHARE := 0.6   # each touching contact point carries this share of the stack's stiffness
const SIMUL_TOL := 0.05        # points within this depth (m) of the leading point hit at the same instant
const WALL_YAW_INERTIA := 1.6   # yaw inertia is this much bigger in wall hits (driver, bumper and nose flex soak up spin)
const SHAKE_FULL_SPEED := 16.0  # approach speed (m/s, about 58 km/h) that gives a full-strength camera shake
const SHAKE_DECAY := 4.0        # 1/s
const HIT_COOLDOWN := 0.25      # s before another hit counts as a new impact (the kart bounces and re-touches)

# ---- Surfaces (C11) ----
# One row per TrackData.SURF_*: tarmac, low kerb, raised kerb, painted run-off, gravel, grass.
const SURFACE_NAMES := ["tarmac", "kerb", "raised kerb", "run-off", "gravel", "grass"]
# Kerbs and run-off were too soft (Dan's son, 2026-12-05): run-off is now a rippled strip that shakes the kart and slows it
# (about 0.2 g at 20 m/s, gravel is about 0.3 g); raised kerbs bite harder.
const SURFACE_MU := [1.0, 0.95, 0.88, 0.80, 0.55, 0.60]          # grip multiplier
const SURFACE_DRAG0 := [0.0, 0.010, 0.050, 0.060, 0.12, 0.05]    # drag as a fraction of the kart's weight
const SURFACE_DRAG1 := [0.0, 0.0, 0.002, 0.006, 0.010, 0.006]    # extra drag per m/s of speed
const SURFACE_RUMBLE := [0.0, 0.50, 1.0, 0.60, 0.70, 0.30]       # how much the surface shakes the kart and sounds
# Dirt on the tyres: picked up per metre driven on loose surfaces, worn off per metre on hard ones, costs grip.
const DIRT_PICKUP := [0.0, 0.0, 0.0, 0.0, 0.08, 0.04]
const DIRT_CLEAN_PER_M := 0.001     # 1000 m (about three quarters of a Silverstone GP lap) to clean fully
const DIRT_GRIP_LOSS := 0.25        # grip lost at full dirt
# Marbles: bits of worn rubber thrown off the racing line, collecting on the outer part of the tarmac. Density rises from 0
# at MARBLE_EDGE0 of the half width to 1 at MARBLE_EDGE1; off-line grip falls by MARBLE_GRIP_LOSS x density x marble_buildup
# (0 = freshly swept track, 1 = end of a long session), and the tyres pick some up, which then costs grip like dirt does.
# ALL ESTIMATES: no measurements, tuned to be noticeable but not nasty; Dan to try.
const MARBLE_EDGE0 := 0.55
const MARBLE_EDGE1 := 0.95
const MARBLE_GRIP_LOSS := 0.30
const MARBLE_PICKUP := 0.012        # tyre dirt per metre driven through full marbles
const MARBLE_DIRT_CAP := 0.4        # marbles alone never dirty the tyres beyond this

# ---- Kerb hop (C10) ----
# Each wheel is checked against the kerb height under it. A wheel climbing the kerb ramp is thrown up by a fraction
# of the ramp's vertical speed (ground rise per second), then flies ballistically. A wheel off the ground carries no
# load, so the axle loses grip while it is up; lifting both wheels of one side puts the kart on two wheels.
const WHEEL_Y := 0.55               # wheel contact patch lateral offset from the centreline, m
const KERB_HOP_GAIN := 0.40         # corner's upward speed as a fraction of the ground's rise speed under the wheel (was 0.30)
const KERB_HOP_VMAX := 1.6          # cap on the upward speed one strike can give, m/s (hop of about 0.13 m)
const KERB_UNLOAD_LIFT := 0.015     # a wheel lifted this far (m) is carrying no load at all (was 0.03)
const KERB_YAW_KICK := 0.25         # rad/s of yaw per m/s of upward wheel speed (the climbing side is slowed) (was 0.10)
const KERB_SLOW_PER_M := 0.5        # fraction of the kart's speed scrubbed per metre of kerb a wheel climbs (a 6.5 cm kerb: 3% a wheel)
const KERB_UPSET_HEIGHT := 0.06     # kerb height under a wheel (m) that counts as a full upset
const KERB_UPSET_GRIP := 0.18       # both axles lose this much grip at a full upset (it also lingers for a moment)...
const KERB_UPSET_TAU := 0.30        # ...fading over about this many seconds
const KERB_SHAKE := 0.35            # camera shake given by a full-strength strike (0..1, same scale as wall hits)
# Run-off ripples: small bumps along the strip, felt as little hops and rumble (no kerb thump).
const RUNOFF_BUMP_H := 0.012        # m
const RUNOFF_BUMP_PITCH := 0.32     # m between bumps
const RUNOFF_HOP_GAIN := 0.25
const TIP_LIFT := 0.07              # both wheels of one side lifted this far (m) = on two wheels
const TWO_WHEEL_UNLOAD := 0.5       # extra grip lost on both axles while on two wheels
const HOP_BOUNCE := 0.15            # landing restitution

var kart := KartPhysics.new()
var track := TrackData.new()
var track_index := 0
var arena := false          # open tarmac with no track, for feel and power testing (2D view only for now)

var lap_time := 0.0
var last_lap := -1.0
var best_lap := -1.0
var laps := 0
var prev_s := 0.0
var on_grass := false
var wall_hits := 0
var last_impact := 0.0      # speed into the wall at the last hit, m/s
var impact_flash := 0.0     # seconds left to show the hit on the HUD
var track_s := 0.0          # distance along the centreline, m
var track_lateral := 0.0    # signed offset from the centreline, m
var ground_y := 0.0         # centreline height under the kart, m (relative to the start; 0 on a flat track)
var track_slope := 0.0      # gradient along the direction of travel at the kart's s (+ = uphill)
var has_elev := false       # the current track is not flat

var surface_id := 0         # worst-grip surface under any wheel (TrackData.SURF_*)
var rumble := 0.0           # 0..1 kerb/gravel/grass shake, scaled by speed
var tyre_dirt := 0.0        # 0..1
var marble_buildup := 0.5   # 0 = clean track .. 1 = fully marbled (set by the session type; changes grip off the racing line)
var marble_under := 0.0     # marble density under the worst wheel this tick, 0..1 (HUD, sound)
var _marble_pick := 0.0     # tyre dirt picked up per metre from marbles under the wheels this tick
var wheel_surface := [0, 0, 0, 0]   # front-left, front-right, rear-left, rear-right
var wheel_lift := [0.0, 0.0, 0.0, 0.0]      # m each wheel is off the ground (kerb hop)
var wheel_lift_v := [0.0, 0.0, 0.0, 0.0]
var hop_lift := 0.0         # mean wheel lift, m (for the 3D view)
var hop_roll := 0.0         # rad, + = right side up (for the 3D view)
var two_wheel := 0          # -1 left side up, +1 right side up, 0 all four down
var kerb_hit_serial := 0    # counts kerb strikes (the sound listens)
var kerb_hit_strength := 0.0   # upward wheel speed of the last strike, m/s
var kerb_upset := 0.0          # 0..1, grip lost to the last kerb strike, fades over KERB_UPSET_TAU
var _wheel_h := [0.0, 0.0, 0.0, 0.0]        # kerb height under each wheel last tick

# Wall contact (C9). Feedback values for the 3D view and the sound.
var wall_contact := false   # any contact point is in the wall this tick
var wall_scrape := 0.0      # speed along the wall while in contact, m/s (scrape sound)
var wall_deflection := 0.0  # deepest dent into the wall this tick, m (a tyre stack gives; concrete stays 0)
var impact_serial := 0      # counts impacts (the sound listens)
var last_impact_hard := false   # the last impact was into a hard (concrete) wall
var shake := 0.0            # 0..1 camera shake, decays after an impact
var jolt_dir := Vector2.ZERO   # kart-local direction the last hit pushed from (x forward, y right), for a camera jolt
var _hit_cooldown := 0.0

var accel_armed := true
var accel_clock := -1.0     # seconds since launch from standstill, -1 = not running
var t60 := -1.0
var t100 := -1.0

# Input state (read by the HUD). Raw = before dead zone / curve, applied = what the kart gets.
var input_device := "keyboard"   # "keyboard" or "pad: <name>", whichever was used last
var raw_steer := 0.0
var raw_throttle := 0.0
var raw_brake := 0.0
var in_steer := 0.0
var in_throttle := 0.0
var in_brake := 0.0
var raw_override := {}           # tests: when not empty, used instead of polling Input (see compute_input)
var _pad_device := -1

var ai_enabled := false          # F8: the AI drives this kart (K1)
var ai_line = null               # RacingLine for the current track (built on first use)
var ai = null                    # AIDriver
var ai_pace := 1.0               # scales the AI's cornering and braking limits (1.0 = the tuned limit)

# ---- Weather (Setup > Weather / Sky / Tyres); the state itself is scripts/weather.gd ----
const Weather := preload("res://scripts/weather.gd")
var weather = Weather.new()
var weather_mode := 0         # Weather.MODE_NAMES index
var sky_choice := 0           # Weather.SKY_NAMES index (0 = follows the weather)
var tyre_choice := 0          # Weather.TYRE_NAMES index (0 = auto: the tyre that suits the conditions at the start)
var player_compound := 0      # 0 slick, 1 wet
var water_here := 0.0         # water under the player's kart this tick (HUD, spray, sound)
var puddle_here := 0.0        # puddle depth under the kart 0..1

# ---- AI opponents (K2). field is the AIField (null = no opponents); the player starts in a grid slot and everyone is
# held there until the lights go out (main3d calls release_grid()). ----
const AIField := preload("res://scripts/ai_field.gd")
var field = null
var field_cfg := {"count": 0, "level": 1, "start": 2}   # opponents 0..11, difficulty 0..3, start Front/Middle/Back
var grid_hold := false           # true on the grid before the lights go out
# Season mode (scripts/season_flow.gd) sets these; plain races leave them alone.
var field_seed := 0              # nonzero = the same drivers and pace every time the field is built
var grid_order: Array = []       # ids of the grid, pole first ("player", "ai0"...); empty = the default order
var settle_all := false          # season sessions: a position penalty can drop a kart behind karts still on their last lap
var rank_by_best := false        # practice and qualifying: results are ordered by best lap, not finish time
const RaceControl := preload("res://scripts/race_control.gd")
var control = null               # RaceControl: penalties, flags (rebuilt by reset())
var penalty_mode := 1            # 0 off, 1 lenient, 2 Club 100 strict (RaceControl.MODE_*)
var lights_remaining := -1.0     # seconds until the start lights go out, -1 = no start sequence (main3d sets it)
var replay_seconds := Callable() # returns the replay recording's length now, so incidents can link to it (main3d sets it)
var grid_clock := 0.0
# ---- Race length and finish. race_laps 0 = free practice (no finish). The race clock starts at the lights. ----
const RACE_LAP_CHOICES := [0, 3, 5, 8, 10]
var race_laps := 0
var race_clock := 0.0
var race_lap_count := 0          # laps this race (the first crossing from the grid does not count)
var race_best := -1.0            # best lap of this race
var player_finish := -1.0        # race clock when the player took the chequered flag, -1 = not yet
var grid_start := false          # the player is still behind the line on the grid
var arcade_handling := false     # the arcade style's handling is on (the opponents copy it)


func load_track(index: int) -> bool:
	var t := TrackData.new()
	if not t.load_json(TRACK_PATHS[index]):
		return false
	if LIDAR_ELEVATION:
		# the track JSON names its own elevation file ("elevation_file"); Silverstone GP falls back to LIDAR_PATH
		var ef: String = t.elevation_file if t.elevation_file != "" else (LIDAR_PATH if index == 0 else "")
		if ef != "":
			t.apply_elevation_file(ef)
	track = t
	track_index = index
	apply_kart_profile()
	has_elev = t.has_elevation()
	ai_line = null
	ai = null
	laps = 0
	last_lap = -1.0
	best_lap = -1.0
	_make_field()
	reset()
	return true


## Kart profile (KartProfiles): "auto" = the venue's own kart (track JSON "kart_profile"), otherwise a profile id.
var kart_choice := "auto"


func resolved_kart_profile() -> String:
	if kart_choice != "auto" and KartProfiles.PROFILES.has(kart_choice):
		return kart_choice
	var tp: String = track.kart_profile if track != null else ""
	return tp if KartProfiles.PROFILES.has(tp) else KartProfiles.DEFAULT_ID


func apply_kart_profile() -> void:
	KartProfiles.apply(kart, resolved_kart_profile())
	if arcade_handling:
		load("res://scripts/style.gd").apply_handling(kart, true)


## Menu override: "auto" or a profile id. Rebuilds the opponents and the AI speed plan for the new kart.
func set_kart_choice(choice: String) -> void:
	kart_choice = choice
	apply_kart_profile()
	if ai_enabled:
		set_ai(true)
	_make_field()
	reset()


func next_track() -> bool:
	return load_track((track_index + 1) % TRACK_PATHS.size())


## Builds (or removes) the opponents from field_cfg for the current track. Call reset() after.
func _make_field() -> void:
	field = null
	grid_hold = false
	if int(field_cfg["count"]) <= 0 or arena or track == null:
		return
	var f = AIField.new()
	if f.setup(self, int(field_cfg["count"]), int(field_cfg["level"]), int(field_cfg["start"]), field_seed):
		field = f
		if not grid_order.is_empty():
			f.apply_grid(grid_order)


## Changes the opponents (count 0..11, level 0..3 Rookie..Pro, start 0..2 Front/Middle/Back) and puts everyone on the grid.
func set_field(count: int, level: int, start: int) -> void:
	field_cfg = {"count": count, "level": level, "start": start}
	_make_field()
	reset()


func release_grid() -> void:
	grid_hold = false
	if field != null:
		field.release()


## Sets up the weather for a (re)start and fits the player's and the field's tyres.
func reset_weather() -> void:
	if track == null or track.points.is_empty():
		return
	weather.setup(0 if track.environment == "indoor" else weather_mode, sky_choice, track.length, track.half_at_s(0.0))
	player_compound = [weather.best_compound(), 0, 1][clampi(tyre_choice, 0, 2)]
	kart.front_tyre.set_compound(player_compound)
	kart.rear_tyre.set_compound(player_compound)
	kart.front_tyre.ambient = [15.0, 12.0, 9.0, 12.0][weather.mode]
	kart.rear_tyre.ambient = kart.front_tyre.ambient
	kart.weather_grip = 1.0
	water_here = 0.0
	puddle_here = 0.0
	if field != null:
		field.apply_weather(weather)


func reset() -> void:
	reset_weather()
	var sp := track.start_pose()
	if arena:
		kart.reset(Vector2.ZERO, 0.0)
	elif field != null:
		field.place_all()
		var g: Dictionary = field.player_start()
		kart.reset(g["pos"], g["heading"])
		grid_hold = true
		grid_clock = 0.0
		grid_start = true
	else:
		kart.reset(sp["position"], sp["heading"])
		grid_hold = false
		grid_start = false
	accel_armed = true
	accel_clock = -1.0
	t60 = -1.0
	t100 = -1.0
	lap_time = 0.0
	race_clock = 0.0
	race_lap_count = 0
	race_best = -1.0
	player_finish = -1.0
	prev_s = 0.0 if field == null or arena else fposmod(field.player_start()["s"], track.length)
	wall_hits = 0
	impact_flash = 0.0
	reset_surface_state()
	wall_contact = false
	shake = 0.0
	_hit_cooldown = 0.0
	control = RaceControl.new()
	control.setup(self, penalty_mode)
	lights_remaining = -1.0
	if ai != null:
		ai.reset()
	if ai_enabled and not arena:
		set_ai(true)   # in case the track or handling changed


func cycle_preset() -> void:
	kart.apply_preset(PRESETS[(PRESETS.find(kart.preset_name) + 1) % PRESETS.size()])
	if ai_enabled and ai_line != null:
		ai_line.build_plan(kart, ai_pace)   # new grip, new speeds


## Hands the kart to the AI (K1) or back to the player. Builds the racing line for this track on first use and the
## speed plan from the kart as it is now. Returns false if there is no line (arena, or a track too small).
func set_ai(on: bool) -> bool:
	if not on or arena:
		ai_enabled = false
		return not on
	if ai_line == null:
		var l = RacingLine.new()
		if not l.setup(track, TRACK_PATHS[track_index]):
			ai_enabled = false
			return false
		ai_line = l
	ai_line.build_plan(kart, ai_pace)
	if ai == null:
		ai = AIDriver.new(ai_line, kart)
	ai.line = ai_line
	ai.kart = kart
	ai.reset()
	ai_enabled = true
	return true


func toggle_arena() -> void:
	arena = not arena
	reset()


func toggle_assists() -> void:
	var on := not kart.steer_assist
	kart.steer_assist = on
	kart.brake_assist = on
	kart.front_tyre.lateral_priority = on
	kart.rear_tyre.lateral_priority = on


func assists_on() -> bool:
	return kart.steer_assist and kart.brake_assist and kart.front_tyre.lateral_priority and kart.rear_tyre.lateral_priority


## Dead zone with the remaining travel rescaled to 0..1, then a power curve. Sign is kept.
static func shape_axis(raw: float, deadzone: float, expo: float) -> float:
	var a := absf(raw)
	if a <= deadzone:
		return 0.0
	a = minf((a - deadzone) / (1.0 - deadzone), 1.0)
	return signf(raw) * pow(a, expo)


## Steering curve for an analogue stick or wheel at `speed` m/s (see the STEER_* constants).
static func shape_steer(raw: float, speed: float) -> float:
	var f := clampf(speed / STEER_CURVE_SPEED, 0.0, 1.0)
	var v := shape_axis(raw, STEER_DEADZONE, lerpf(STEER_EXPO_LOW, STEER_EXPO_HIGH, f))
	return clampf(v * lerpf(1.0, STEER_GAIN_HIGH, f), -1.0, 1.0)


static func shape_pedal(raw: float) -> float:
	if PEDAL_SIGNED:
		raw = (raw + 1.0) * 0.5
	return shape_axis(clampf(raw, 0.0, 1.0), PEDAL_DEADZONE, PEDAL_EXPO)


## Polls the keyboard and the most recently used pad. Keys are digital (-1/0/1, 0/1), and the pad's A and B buttons
## are folded into the throttle and brake actions, so they land in the key_* values.
## Returns the dictionary compute_input() takes.
func read_raw() -> Dictionary:
	var raw := {
		"key_steer": Input.get_axis("steer_left", "steer_right"),
		"key_throttle": Input.get_action_strength("throttle"),
		"key_brake": Input.get_action_strength("brake"),
		"pad_steer": 0.0, "pad_steer_alt": 0.0, "pad_throttle": 0.0, "pad_brake": 0.0, "pad_name": "",
	}
	# Pick the pad that is being used: the one with the most input right now, else the last one.
	var best := -1.0
	for d in Input.get_connected_joypads():
		var act := 0.0
		for ax in [STEER_AXIS, STEER_AXIS_ALT, THROTTLE_AXIS, BRAKE_AXIS]:
			if ax >= 0:
				act += absf(Input.get_joy_axis(d, ax))
		if act > best:
			best = act
			if act > 0.15 or _pad_device < 0 or not Input.get_connected_joypads().has(_pad_device):
				_pad_device = d
	if _pad_device >= 0 and Input.get_connected_joypads().has(_pad_device):
		raw["pad_steer"] = Input.get_joy_axis(_pad_device, STEER_AXIS)
		if STEER_AXIS_ALT >= 0:
			raw["pad_steer_alt"] = Input.get_joy_axis(_pad_device, STEER_AXIS_ALT)
		raw["pad_throttle"] = Input.get_joy_axis(_pad_device, THROTTLE_AXIS)
		raw["pad_brake"] = Input.get_joy_axis(_pad_device, BRAKE_AXIS)
		raw["pad_name"] = Input.get_joy_name(_pad_device)
	else:
		_pad_device = -1
	return raw


## Pure function of the raw values and the speed, so it can be tested without a pad. Returns the applied inputs
## {steer, throttle, brake, device}. Keyboard and pad are combined: the larger push wins per control.
func compute_input(raw: Dictionary, speed: float) -> Dictionary:
	var ps: float = raw.get("pad_steer", 0.0)
	var pa: float = raw.get("pad_steer_alt", 0.0)
	var pad_raw_steer := ps if absf(ps) >= absf(pa) else pa
	if STEER_INVERT:
		pad_raw_steer = -pad_raw_steer
	var pad_steer := shape_steer(pad_raw_steer, speed)
	var pad_throttle := shape_pedal(raw.get("pad_throttle", 0.0))
	var pad_brake := shape_pedal(raw.get("pad_brake", 0.0))
	var key_steer: float = raw.get("key_steer", 0.0)
	var key_throttle: float = raw.get("key_throttle", 0.0)
	var key_brake: float = raw.get("key_brake", 0.0)
	var steer := pad_steer if absf(pad_steer) > absf(key_steer) else key_steer
	var throttle := maxf(pad_throttle, key_throttle)
	var brake := maxf(pad_brake, key_brake)
	var pad_used := absf(pad_steer) > PAD_ACTIVE_THRESHOLD or pad_throttle > PAD_ACTIVE_THRESHOLD or pad_brake > PAD_ACTIVE_THRESHOLD
	var key_used := absf(key_steer) > 0.0 or key_throttle > 0.0 or key_brake > 0.0
	if pad_used:
		var nm: String = raw.get("pad_name", "")
		input_device = "pad: %s" % (nm if nm != "" else "unnamed")
	elif key_used:
		input_device = "keyboard"
	raw_steer = pad_raw_steer if absf(pad_steer) > absf(key_steer) else key_steer
	raw_throttle = maxf(raw.get("pad_throttle", 0.0), key_throttle)
	raw_brake = maxf(raw.get("pad_brake", 0.0), key_brake)
	in_steer = steer
	in_throttle = throttle
	in_brake = brake
	return {"steer": steer, "throttle": throttle, "brake": brake, "device": input_device}


## Views call this once per physics tick instead of step(): reads keyboard and pad, shapes the input, steps.
func step_input(delta: float) -> void:
	if not grid_hold:
		race_clock += delta
		weather.advance(delta)
	if field != null and not arena:
		if grid_hold:
			grid_clock += delta
			if grid_clock > 10.0:
				release_grid()   # nobody is running the start lights (tests, or a scene without them)
			var q := track.query(kart.position)
			track_s = q["s"]
			track_lateral = q["lateral"]
		else:
			_step_player_input(delta)
		field.step(delta)
	else:
		_step_player_input(delta)
	if control != null:
		control.step(delta)


func _step_player_input(delta: float) -> void:
	var raw := raw_override
	if raw.is_empty():
		raw = read_raw()
		if Input.is_action_just_pressed("assists"):
			toggle_assists()
		if InputMap.has_action("ai_drive") and Input.is_action_just_pressed("ai_drive"):
			set_ai(not ai_enabled)
	if ai_enabled and ai != null and not arena:
		kart.analog_input = true   # the AI's inputs are smooth, like a pad
		ai.update(delta)
		kart.tuck_input = ai.tuck
		step(delta, ai.steer, ai.throttle, ai.brake)
		return
	kart.tuck_input = float(raw.get("tuck", 1.0 if (InputMap.has_action("tuck") and Input.is_action_pressed("tuck")) else 0.0))   # hold to duck your head
	var r := compute_input(raw, kart.speed)
	kart.analog_input = input_device.begins_with("pad")   # a stick or wheel is smooth: less steering rate limiting at speed
	step(delta, r["steer"], r["throttle"], r["brake"])


func step(delta: float, steer: float, throttle: float, brake: float) -> void:
	kart.steer_input = steer
	kart.throttle = throttle
	kart.brake = brake
	var q := track.query(kart.position)
	track_s = q["s"]
	track_lateral = q["lateral"]
	on_grass = (not arena) and absf(track_lateral) > track.half_at_s(track_s)   # off the tarmac (kerb, run-off, gravel)
	if has_elev and not arena:
		ground_y = track.height_at_s(track_s)
		track_slope = track.slope_at_s(track_s)
		kart.ground_grad = track.tangent_at_s(track_s) * track_slope if ELEVATION_PHYSICS else Vector2.ZERO
	else:
		ground_y = 0.0
		track_slope = 0.0
		kart.ground_grad = Vector2.ZERO
	if arena:
		reset_surface_state()
	else:
		_update_wheels(delta, q)
	kart.step(delta, 1.0)   # surface grip and drag now come from the wheel check above
	_update_accel_timer(delta)
	if arena:
		return
	shake *= exp(-SHAKE_DECAY * delta)
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	_collide_walls(delta)
	impact_flash = maxf(0.0, impact_flash - delta)
	# Lap timing: forward crossing of the start line (s wraps from near L to near 0).
	lap_time += delta
	if prev_s > track.length * 0.75 and track_s < track.length * 0.25 and grid_start:
		grid_start = false   # crossing the line for the first time from the grid is not a lap
		lap_time = 0.0
	elif prev_s > track.length * 0.75 and track_s < track.length * 0.25:
		last_lap = lap_time
		if best_lap < 0.0 or lap_time < best_lap:
			best_lap = lap_time
		laps += 1
		race_lap_count += 1
		if race_best < 0.0 or last_lap < race_best:
			race_best = last_lap
		if race_laps > 0 and race_lap_count >= race_laps and player_finish < 0.0:
			player_finish = race_clock
		lap_time = 0.0
	prev_s = track_s


## Puts every surface, kerb-hop and dirt output back to "clean tarmac, nothing happening" (also used in the arena).
func reset_surface_state() -> void:
	surface_id = 0
	rumble = 0.0
	wheel_surface = [0, 0, 0, 0]
	wheel_lift = [0.0, 0.0, 0.0, 0.0]
	wheel_lift_v = [0.0, 0.0, 0.0, 0.0]
	_wheel_h = [0.0, 0.0, 0.0, 0.0]
	hop_lift = 0.0
	hop_roll = 0.0
	two_wheel = 0
	kerb_upset = 0.0
	kart.mu_front_scale = 1.0
	kart.mu_rear_scale = 1.0
	kart.unload_front = 0.0
	kart.unload_rear = 0.0
	kart.surf_drag0 = 0.0
	kart.surf_drag1 = 0.0


## Marble density 0..1 at distance s along the lap, `lateral` m from the centreline: none near the middle (the racing line is
## kept clean by the traffic), building towards the edges of the tarmac.
func marble_density(s: float, lateral: float) -> float:
	var half := maxf(track.half_at_s(s), 0.1)
	return smoothstep(MARBLE_EDGE0, MARBLE_EDGE1, absf(lateral) / half)


## Wheel-by-wheel check of the surface and the kerb under the kart (C10, C11). `q` is track.query(kart.position).
## Sets the grip scales, drag and axle unloading on the kart, and the rumble, hop and dirt outputs.
func _update_wheels(delta: float, q: Dictionary) -> void:
	var tng: Vector2 = q["tangent"]
	var nr := tng.rotated(PI * 0.5)       # the + side of query()'s lateral
	var fwd := Vector2.from_angle(kart.heading)
	var right := fwd.rotated(PI * 0.5)
	var a := kart.wheelbase * kart.rear_weight_share            # centre of gravity to the front axle
	var xs := [a, a, a - kart.wheelbase, a - kart.wheelbase]
	var ys := [-WHEEL_Y, WHEEL_Y, -WHEEL_Y, WHEEL_Y]
	var kick := 0.0
	var worst := 0
	var worst_mu := 99.0
	var mu_sum_f := 0.0
	var mu_sum_r := 0.0
	var d0 := 0.0
	var d1 := 0.0
	var rum := 0.0
	var strike_slow := 0.0
	var upset := 0.0
	var shake_in := 0.0
	var surfs := []
	var marble_max := 0.0
	var marble_sum := 0.0
	var puddle_max := 0.0
	var water_sum := 0.0
	for w in 4:
		var off: Vector2 = fwd * float(xs[w]) + right * float(ys[w])
		var lat := track_lateral + off.dot(nr)
		var sw := track_s + off.dot(tng)
		var surf := track.surface_at(sw, lat, track.wall_offset)
		wheel_surface[w] = surf
		surfs.append(surf)
		var mu_w: float = SURFACE_MU[surf]
		var wl := 0.0
		if surf == TrackData.SURF_TARMAC:
			var md := marble_density(sw, lat)
			mu_w *= 1.0 - MARBLE_GRIP_LOSS * md * marble_buildup * (1.0 - weather.wetness)   # rain washes the marbles away
			marble_max = maxf(marble_max, md)
			marble_sum += md * 0.25
		if mu_w < worst_mu:
			worst_mu = mu_w
			worst = surf
		if weather.wetness > 0.001:
			# Water: tarmac by the tyre fitted and the water under this wheel (the racing line clears first, puddles lie off it);
			# painted kerbs and run-off and grass go slick, gravel hardly changes.
			if surf == TrackData.SURF_TARMAC:
				wl = weather.total_w(sw, lat, track.half_at_s(sw))
				mu_w *= Weather.grip(player_compound, wl)
				puddle_max = maxf(puddle_max, weather.puddle_at(sw, lat, track.half_at_s(sw)))
			elif surf == TrackData.SURF_GRAVEL:
				mu_w *= 1.0 - 0.08 * weather.wetness
			elif surf == TrackData.SURF_GRASS:
				mu_w *= 1.0 - 0.30 * weather.wetness
			else:
				mu_w *= 1.0 - 0.35 * weather.wetness
				wl = weather.wetness
		water_sum += wl
		if w < 2:
			mu_sum_f += mu_w
		else:
			mu_sum_r += mu_w
		d0 += float(SURFACE_DRAG0[surf])
		d1 += float(SURFACE_DRAG1[surf])
		rum = maxf(rum, float(SURFACE_RUMBLE[surf]))
		# Kerb height under this wheel, and how fast the ground is rising under it.
		var is_kerb := surf == TrackData.SURF_KERB_FLAT or surf == TrackData.SURF_KERB_RAISED
		var h := 0.0
		if is_kerb:
			h = track.kerb_height(1.0 if lat >= 0.0 else -1.0, sw, absf(lat) - track.half_at_s(sw))
		elif surf == TrackData.SURF_RUNOFF:
			h = RUNOFF_BUMP_H * absf(fposmod(sw, RUNOFF_BUMP_PITCH) / RUNOFF_BUMP_PITCH * 2.0 - 1.0)   # rippled strip
		var dh := h - float(_wheel_h[w])
		_wheel_h[w] = h
		if is_kerb:
			upset = maxf(upset, clampf(h / KERB_UPSET_HEIGHT, 0.0, 1.0))
		var lift: float = wheel_lift[w]
		var lv: float = wheel_lift_v[w]
		if dh > 0.0 and delta > 0.0:
			if is_kerb:
				var vz := minf(KERB_HOP_GAIN * dh / delta, KERB_HOP_VMAX)
				if vz > lv:
					lv = vz
					if vz > 0.2:
						var strength := vz / KERB_HOP_VMAX
						kick += signf(float(ys[w])) * vz
						kerb_hit_serial += 1
						kerb_hit_strength = vz
						shake_in = maxf(shake_in, strength)
				strike_slow += KERB_SLOW_PER_M * dh   # per metre climbed, so a slow shallow entry costs the same as a fast one
			else:
				lv = maxf(lv, minf(RUNOFF_HOP_GAIN * dh / delta, 0.6))
		lv -= 9.81 * delta
		lift += lv * delta
		if lift <= 0.0:
			lift = 0.0
			lv = -lv * HOP_BOUNCE if lv < -0.3 else 0.0
		wheel_lift[w] = lift
		wheel_lift_v[w] = lv
	# A kerb strike scrubs speed, shakes the camera and leaves both axles unsettled for a moment.
	if strike_slow > 0.0:
		kart.velocity *= 1.0 - minf(strike_slow, 0.08)
	kerb_upset = maxf(kerb_upset * exp(-delta / KERB_UPSET_TAU), upset)
	shake = maxf(shake, KERB_SHAKE * shake_in)
	marble_under = marble_max * marble_buildup * (1.0 - weather.wetness)
	_marble_pick = marble_sum * marble_buildup * MARBLE_PICKUP * (1.0 - weather.wetness)
	water_here = water_sum * 0.25
	puddle_here = puddle_max
	kart.front_tyre.water = water_here
	kart.rear_tyre.water = water_here
	d0 += puddle_max * 0.12   # standing water drags at the tyres
	var upset_scale := 1.0 - KERB_UPSET_GRIP * kerb_upset
	kart.mu_front_scale = mu_sum_f * 0.5 * (1.0 - DIRT_GRIP_LOSS * tyre_dirt) * upset_scale
	kart.mu_rear_scale = mu_sum_r * 0.5 * (1.0 - DIRT_GRIP_LOSS * tyre_dirt) * upset_scale
	kart.surf_drag0 = d0 * 0.25
	kart.surf_drag1 = d1 * 0.25
	if kick != 0.0:
		kart.yaw_rate += KERB_YAW_KICK * kick
	# Lifted wheels carry no load, so each axle loses grip in proportion to how far its wheels are up.
	var u := []
	for w in 4:
		u.append(clampf(float(wheel_lift[w]) / KERB_UNLOAD_LIFT, 0.0, 1.0))
	var left_up := minf(float(wheel_lift[0]), float(wheel_lift[2]))
	var right_up := minf(float(wheel_lift[1]), float(wheel_lift[3]))
	two_wheel = 0
	if left_up > TIP_LIFT:
		two_wheel = -1
	elif right_up > TIP_LIFT:
		two_wheel = 1
	var extra := TWO_WHEEL_UNLOAD if two_wheel != 0 else 0.0
	kart.unload_front = minf(0.5 * (float(u[0]) + float(u[1])) + extra, 0.95)
	kart.unload_rear = minf(0.5 * (float(u[2]) + float(u[3])) + extra, 0.95)
	hop_lift = 0.25 * (float(wheel_lift[0]) + float(wheel_lift[1]) + float(wheel_lift[2]) + float(wheel_lift[3]))
	hop_roll = (0.5 * (float(wheel_lift[1]) + float(wheel_lift[3])) - 0.5 * (float(wheel_lift[0]) + float(wheel_lift[2]))) / (2.0 * WHEEL_Y)
	surface_id = worst
	rumble = rum * clampf(kart.speed / 12.0, 0.0, 1.0)
	update_dirt(kart.speed * delta, surfs)


## Tyre dirt (C11): picked up on loose surfaces, worn off a little per metre on hard ones. `surfs` = the four wheels'
## TrackData.SURF_* values; `dist` = metres driven this tick. Public so tests can drive it directly.
func update_dirt(dist: float, surfs: Array) -> void:
	var pick := 0.0
	var hard := true
	for sf in surfs:
		pick += float(DIRT_PICKUP[sf]) * 0.25
		if int(sf) >= TrackData.SURF_GRAVEL:
			hard = false
	var marble_gain := _marble_pick * dist
	if pick > 0.0:
		tyre_dirt = minf(1.0, tyre_dirt + pick * dist + marble_gain)
	elif marble_gain > 0.0 and tyre_dirt < MARBLE_DIRT_CAP:
		tyre_dirt = minf(MARBLE_DIRT_CAP, tyre_dirt + marble_gain)
	elif hard:
		tyre_dirt = maxf(0.0, tyre_dirt - DIRT_CLEAN_PER_M * dist)


## Tyre-wall and barrier collision (C9). Tests the kart's contact points (four body corners and the middle of each
## side) against the wall line on both sides of the track. A tyre stack (soft) takes the hit against a spring and
## damper with rubber friction; concrete (hard) takes a rigid impulse. Where the kart touches decides what happens: a
## front-corner hit pushes on the nose and spins the kart, a side scrape slides along the wall and slows it.
## Feedback for the 3D view and the sound: wall_contact, wall_scrape, wall_deflection, impact_serial, last_impact,
## last_impact_hard, shake, jolt_dir.
func _collide_walls(delta: float) -> void:
	var q0 := track.query(kart.position)
	var limit := track.half_at_s(q0["s"]) + track.wall_offset
	var was_touching := wall_contact
	wall_contact = false
	wall_scrape = 0.0
	wall_deflection = 0.0
	if absf(q0["lateral"]) < limit - 1.3:
		return   # nowhere near a wall: skip the corner tests
	var cfg: Dictionary = WALL_TYPES.get(track.wall_type, WALL_TYPES["tyres"])
	var soft: bool = cfg["soft"]
	var inertia := kart.mass * kart.yaw_gyration * kart.yaw_gyration * WALL_YAW_INERTIA
	var fwd := Vector2.from_angle(kart.heading)
	var right := fwd.rotated(PI * 0.5)
	var pts := [Vector2(-KART_HALF_LENGTH, -KART_HALF_WIDTH), Vector2(-KART_HALF_LENGTH, KART_HALF_WIDTH),
		Vector2(KART_HALF_LENGTH, -KART_HALF_WIDTH), Vector2(KART_HALF_LENGTH, KART_HALF_WIDTH),
		Vector2(0.0, -KART_HALF_WIDTH), Vector2(0.0, KART_HALF_WIDTH)]
	var approach := 0.0
	var approach_dir := Vector2.ZERO
	for _pass in (1 if soft else 3):
		# Gather the points in (or about to be in) the wall. Speculative contact: a point that will be inside by the next
		# tick counts now; and points just behind the leading one count as hitting at the same instant, so a flat nose
		# hit engages both front corners together instead of spinning the kart on whichever got there first.
		var cands := []
		var pmax := -1.0
		for pt in pts:
			var r: Vector2 = fwd * pt.x + right * pt.y                 # CG -> contact point, world
			var cp := kart.position + r
			var q := track.query(cp)
			var off := cp - track.point_at(q["s"])
			var dist := off.length()
			if dist < 0.001:
				continue
			var n := -off / dist                                       # wall normal, pointing back at the track
			var pen := dist - (track.half_at_s(q["s"]) + track.wall_offset)
			var vn := (kart.velocity + Vector2(-kart.yaw_rate * r.y, kart.yaw_rate * r.x)).dot(n)
			var pred := pen + maxf(-vn, 0.0) * delta
			cands.append([r, n, pen, pred])
			pmax = maxf(pmax, pred)
		if pmax <= 0.0:
			continue   # nothing in, or about to be in, the wall
		for c in cands:
			var r: Vector2 = c[0]
			var n: Vector2 = c[1]
			var pen_real := float(c[2])
			if pen_real <= 0.0 and float(c[3]) < pmax - SIMUL_TOL:
				continue   # well behind the leading point and not touching yet
			var pen := maxf(pen_real, 0.0)
			if pen_real < 0.0 and soft:
				pen = maxf(pen_real + (pmax - float(c[3])), 0.0)       # as deep as the leading point (soft path only)
			var vp := kart.velocity + Vector2(-kart.yaw_rate * r.y, kart.yaw_rate * r.x)
			var vn := vp.dot(n)
			wall_contact = true
			if -vn > approach:
				approach = -vn
				approach_dir = n
			if not soft:
				kart.position += n * maxf(pen_real, 0.0)
				_rigid_hit(r, n, float(cfg["restitution"]), float(cfg["friction"]))
				continue
			if pen > TYRE_WALL_GIVE:
				# Bottomed out: the stack stops the kart hard for the rest of the dent.
				kart.position += n * (pen - TYRE_WALL_GIVE)
				_rigid_hit(r, n, 0.0, float(cfg["friction"]))
				pen = TYRE_WALL_GIVE
				vp = kart.velocity + Vector2(-kart.yaw_rate * r.y, kart.yaw_rate * r.x)
				vn = vp.dot(n)
			wall_deflection = maxf(wall_deflection, pen)
			var acc := maxf(TYRE_WALL_K * pen + TYRE_WALL_C * (-vn), 0.0) * WALL_POINT_SHARE   # m/s^2 on the whole kart
			kart.velocity += n * acc * delta
			kart.yaw_rate += (r.x * n.y - r.y * n.x) * kart.mass * acc / inertia * delta
			# Rubber friction along the wall, never more than needed to stop the sliding.
			var tdir := Vector2(-n.y, n.x)
			var vt := vp.dot(tdir)
			var fn := kart.mass * acc
			var mu_w := float(cfg["friction"])
			var ft := clampf(-vt * kart.mass * 0.25 / delta, -mu_w * fn, mu_w * fn)
			kart.velocity += tdir * ft / kart.mass * delta
			kart.yaw_rate += (r.x * tdir.y - r.y * tdir.x) * ft / inertia * delta
			wall_scrape = maxf(wall_scrape, absf(vt))
	if wall_contact and (not was_touching or approach > 2.5) and approach > 1.0 and _hit_cooldown <= 0.0:
		wall_hits += 1
		impact_serial += 1
		last_impact = approach
		last_impact_hard = not soft
		impact_flash = 1.5
		shake = maxf(shake, clampf(approach / SHAKE_FULL_SPEED, 0.0, 1.0))
		jolt_dir = Vector2(approach_dir.dot(fwd), approach_dir.dot(right))
		_hit_cooldown = HIT_COOLDOWN


## One rigid contact (concrete, or the last of a tyre stack): impulse at the contact point `r` (CG to point, world)
## with normal `n` pointing back at the track. Low bounce, some scrub friction. Returns the approach speed.
func _rigid_hit(r: Vector2, n: Vector2, restitution: float, friction: float) -> float:
	var inertia := kart.mass * kart.yaw_gyration * kart.yaw_gyration * WALL_YAW_INERTIA
	var vp := kart.velocity + Vector2(-kart.yaw_rate * r.y, kart.yaw_rate * r.x)
	var vn := vp.dot(n)
	if vn >= 0.0:
		return 0.0
	var rn := r.x * n.y - r.y * n.x
	var denom := 1.0 / kart.mass + rn * rn / inertia
	var j := -(1.0 + restitution) * vn / denom
	var tdir := Vector2(-n.y, n.x)
	var vt := vp.dot(tdir)
	var rt := r.x * tdir.y - r.y * tdir.x
	var jt := clampf(-vt / (1.0 / kart.mass + rt * rt / inertia), -friction * j, friction * j)
	var imp := n * j + tdir * jt
	kart.velocity += imp / kart.mass
	kart.yaw_rate += (r.x * imp.y - r.y * imp.x) / inertia
	return -vn


## 0-60 / 0-100 km/h timer: arms when stopped, starts on first throttle, records the times.
func _update_accel_timer(delta: float) -> void:
	if kart.speed < 0.3 and kart.throttle == 0.0:
		accel_armed = true
		accel_clock = -1.0
	elif accel_armed and accel_clock < 0.0 and kart.throttle > 0.0 and kart.speed < 0.5:
		accel_clock = 0.0
		t60 = -1.0
		t100 = -1.0
	if accel_clock >= 0.0:
		accel_clock += delta
		if t60 < 0.0 and kart.speed * 3.6 >= 60.0:
			t60 = accel_clock
		if t100 < 0.0 and kart.speed * 3.6 >= 100.0:
			t100 = accel_clock
		if kart.speed * 3.6 >= 100.0 or kart.brake > 0.0:
			accel_clock = -1.0
			accel_armed = false


func hud_text(keys_line: String) -> String:
	var fmt := func(t: float) -> String: return "--" if t < 0.0 else "%.3f" % t
	var surf_tag := ("   [%s]" % SURFACE_NAMES[surface_id].to_upper()) if (surface_id != 0 and not arena) else ""
	if ai_enabled:
		surf_tag += "   AI DRIVING (F8)"
	if kart.draft > 0.02:
		surf_tag += "   TOW %d%%" % roundi(kart.draft * 100.0)
	if kart.tuck > 0.5:
		surf_tag += "   TUCK"
	if tyre_dirt > 0.05:
		surf_tag += "   dirt %.0f%%" % (tyre_dirt * 100.0)
	if marble_under > 0.1:
		surf_tag += "   MARBLES"
	surf_tag += "   tyres F %.0f R %.0f C, wear %.0f%%" % [kart.front_tyre.temp, kart.rear_tyre.temp, kart.rear_tyre.wear * 100.0]
	return "%3.0f km/h   %5.0f rpm   slip F %4.1f  R %4.1f deg%s%s\nlap %s   %.3f   last %s   best %s\nhandling: %s   %s   %s\n0-60 %s   0-100 %s\ninput: %s   steer %+.2f (raw %+.2f)  thr %.2f  brk %.2f   assists %s\n%s" % [
		kart.speed * 3.6, kart.rpm, rad_to_deg(kart.slip_front), rad_to_deg(kart.slip_rear),
		surf_tag, ("   WALL %.0f km/h" % (last_impact * 3.6)) if impact_flash > 0.0 else "", ("%d/%d" % [mini(race_lap_count + 1, race_laps), race_laps]) if race_laps > 0 else str(laps + 1), lap_time, fmt.call(last_lap), fmt.call(best_lap),
		kart.preset_name, "ARENA" if arena else "track", track.track_name.get_slice(" (", 0),
		fmt.call(t60), fmt.call(t100),
		input_device, in_steer, raw_steer, in_throttle, in_brake, "ON" if assists_on() else "OFF", keys_line]


## Registers the input actions used by every view. Safe to call more than once.
## Keys, plus pad buttons: A throttle, B brake (digital alternatives to the analogue triggers), Y reset, X camera,
## LB handling preset, RB next track, D-pad up arena, Back 2D/3D view, Start assists on/off (F5).
## Analogue steering and pedals are not actions: they are read as raw axes in read_raw() so the dead zone and
## the speed-sensitive curve apply.
static func setup_input() -> void:
	var map := {
		"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"reset": [KEY_R], "preset": [KEY_F1], "arena": [KEY_F2], "next_track": [KEY_F3],
		"switch_view": [KEY_F4], "camera": [KEY_C], "assists": [KEY_F5], "ai_drive": [KEY_F8], "tuck": [KEY_SHIFT],
	}
	var buttons := {
		"throttle": JOY_BUTTON_A, "brake": JOY_BUTTON_B, "reset": JOY_BUTTON_Y, "camera": JOY_BUTTON_X,
		"preset": JOY_BUTTON_LEFT_SHOULDER, "next_track": JOY_BUTTON_RIGHT_SHOULDER, "arena": JOY_BUTTON_DPAD_UP,
		"switch_view": JOY_BUTTON_BACK, "assists": JOY_BUTTON_START, "tuck": JOY_BUTTON_DPAD_DOWN,
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	for action in buttons:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var have := false
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == buttons[action]:
				have = true
		if not have:
			var jb := InputEventJoypadButton.new()
			jb.button_index = buttons[action]
			InputMap.action_add_event(action, jb)


## Everyone ranked for the results screen: finished karts by finish time, then the ones still racing by distance.
## Each row: {pos, name, colour, player, finish (s, -1 = still racing), best (s, -1 = none), gap (s behind the winner, finished only), laps}.
func results() -> Array:
	var rows: Array = []
	var L := track.length
	var p_prog: float = (field.player_progress if field != null else float(race_lap_count) * L + track_s)
	rows.append({"name": "YOU", "colour": Color(1.0, 0.18, 0.12), "player": true, "finish": player_finish,
		"best": race_best, "progress": p_prog})
	if field != null:
		for a in field.karts:
			rows.append({"name": a.display_name, "colour": a.colour, "player": false, "finish": a.finish_time,
				"best": a.best_lap, "progress": a.progress})
	# Penalties: seconds go on the finish time, then position penalties push a finished kart down the order.
	for r in rows:
		var id := "player" if r["player"] else ""
		if not r["player"] and field != null:
			for a in field.karts:
				if a.display_name == r["name"]:
					id = a.id
		var pen: Dictionary = control.summary(id) if control != null else {"pos": 0, "secs": 0.0, "warnings": 0, "count": 0}
		r["id"] = id
		r["pen_pos"] = pen["pos"]
		r["pen_secs"] = pen["secs"]
		r["pen_count"] = pen["count"]
		r["raw_finish"] = r["finish"]
		if r["finish"] >= 0.0:
			r["finish"] = r["finish"] + float(pen["secs"])
	if rank_by_best:
		rows.sort_custom(func(x, y):
			var bx: float = x["best"]
			var by: float = y["best"]
			if bx > 0.0 and by > 0.0:
				return bx < by
			if bx > 0.0 or by > 0.0:
				return bx > 0.0
			return x["progress"] > y["progress"])
		var lead := -1.0
		for i in rows.size():
			rows[i]["pos"] = i + 1
			rows[i]["laps"] = clampi(int(floor(float(rows[i]["progress"]) / L)), 0, 999)
			if i == 0:
				lead = rows[i]["best"]
			rows[i]["gap"] = (rows[i]["best"] - lead) if (rows[i]["best"] > 0.0 and lead > 0.0) else -1.0
		return rows
	rows.sort_custom(func(x, y):
		var fx: float = x["finish"]
		var fy: float = y["finish"]
		if fx >= 0.0 and fy >= 0.0:
			return fx < fy
		if fx >= 0.0 or fy >= 0.0:
			return fx >= 0.0
		return x["progress"] > y["progress"])
	var n_fin := 0
	for r in rows:
		if r["finish"] >= 0.0:
			n_fin += 1
	# Position penalties (taken in order of the sorted finish): move down, never past the last finisher.
	if settle_all:
		n_fin = rows.size()
	for r in rows.duplicate():
		if r["finish"] >= 0.0 and int(r["pen_pos"]) > 0:
			var i := rows.find(r)
			var j := mini(i + int(r["pen_pos"]), n_fin - 1)
			if j > i:
				rows.remove_at(i)
				rows.insert(j, r)
	var win := -1.0
	for i in rows.size():
		rows[i]["pos"] = i + 1
		rows[i]["laps"] = clampi(int(floor(float(rows[i]["progress"]) / L)), 0, 999)
		if i == 0:
			win = rows[i]["finish"]
		rows[i]["gap"] = (rows[i]["finish"] - win) if (rows[i]["finish"] >= 0.0 and win >= 0.0) else -1.0
	return rows
