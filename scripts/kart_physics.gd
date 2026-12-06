class_name KartPhysics
extends RefCounted
## Rigid-chassis kart, bicycle model. No nodes, no rendering, no input reading:
## set the inputs, call step(dt). Run at a fixed timestep (project uses 120 Hz).
##
## Conventions (Godot 2D, y down): heading = angle of forward vector,
## right = forward rotated +90 degrees. Positive steer / yaw turns the kart right.
##
## Values marked SOURCED come from published Rotax / Birel / CIK-FIA figures; ESTIMATE means no source found; TUNED means
## set by feel or against the Club100 onboard video. UNCONFIRMED_VALUES lists the ones that still need the real Club100 figure.
## Research notes: claude/physics-values.md.

## Overall tyre grip multiplier. The Club100 onboard speed trace against the track's corner curvature (smoothed over 12 m)
## implies 1.7 g at the 95th percentile and up to 2.1 g peak, so the first 1.5 g plan was too low. TUNED.
const GRIP_SCALE := 1.5

const UNCONFIRMED_VALUES := {
	"wheelbase": "1.07 m and 1.41 m rear track are the Birel N-35 XR ST rental chassis figures; Club100 runs the N35X, which was assumed to match.",
	"mass": "130 kg = Club100 Junior Super-Lightweight (60 kg driver incl. kit, Oli's class) + about 70 kg kart. Kart weight is the CIK minimum, not measured. Lightweight would be 140 kg.",
	"overall_ratio": "6.5 is 12/78 sprockets from a Rotax manual example. Club100 does not publish gearing (Rotax finals Junior MAX run 13/73-75, ratio 5.6-5.8). Ask the club or read it off the kart.",
	"rev_limit": "14800 rpm from a sim site; the Rotax datasheets give no limiter figure.",
	"clutch_rpm": "7000 rpm full lock-up is a guess. Only the 4000 rpm engagement is published.",
	"torque_curve": "Only the 19 Nm / 17 kW peak at 8500 rpm is published; the shape is a guess.",
	"rear_weight_share": "0.55 is typical, not measured.",
}

# --- Chassis (placeholders) ---
var mass := 130.0               # kart + driver, kg: Oli is Club100 Junior Super-Lightweight (60 kg driver incl. kit, ballast on the kart) + about 70 kg kart (kart weight is the CIK minimum, not measured)
var wheelbase := 1.07           # m, Birel ART N-35 XR ST rental chassis table (Club100 uses the N35X; its own table was not found) (SOURCED, near)
var rear_weight_share := 0.55   # fraction of weight on rear axle
var yaw_gyration := 0.5         # radius of gyration, m (inertia = m * k^2)
var steer_max := 0.38           # rad at the wheels
var steer_rate := 3.0           # rad/s keyboard steering speed
var steer_assist := true        # keyboard assist: limit lock so front tyres stay near peak grip
var steer_margin := 1.0         # multiple of tyre peak slip angle allowed on top of the kinematic lock
var steer_rate_speed_k := 12.0  # slows steering rate with speed (0 = constant); stops spins on quick left-right changes
var analog_input := false       # set by DriveSession when a pad or wheel is in use: smooth input needs less rate limiting
var analog_steer_k_scale := 0.5 # steer_rate_speed_k is multiplied by this for analogue input (keyboard weave test unchanged)
# Flick steering (Dan's son, 2026-12-05: "steering speed is way too slow when going fast, I want to flick it in"). The
# speed-sensitive slowdown above cut the rate to 0.1-0.5 rad/s at 90 km/h, so reaching the assist's lock took 0.4-1.5 s.
# The lock itself is already limited by steer_assist at speed, so this floor is expressed in time to reach that lock: a
# stick or wheel gets there in 0.10 s, the keys in 0.18 s, at any speed. Only applies with the steering assist on.
var steer_flick_time_analog := 0.10
var steer_flick_time_keys := 0.18
# The flick time grows with speed: time * (1 + k * max(0, vx - 8) / 10). Without this, a full-lock left-right weave at 60-95 km/h
# spun the kart (peak rear slip 35-85 deg); with k = 2 it stays under 7 deg. Low-speed flick is nearly unchanged.
var steer_flick_speed_k := 2.0

# --- Drivetrain: Junior Max, direct drive, centrifugal clutch (placeholders) ---
var wheel_radius := 0.14        # m
var overall_ratio := 6.5        # engine rev per wheel rev; 12/78 sprockets (Rotax manual example, Club100 gearing unknown)
var clutch_engage_rpm := 4000.0 # centrifugal clutch starts to grab here (Rotax regs: 4000 rpm maximum) (SOURCED)
var clutch_rpm := 7000.0        # full lock-up: below this wheel rpm the clutch slips and the engine revs ahead of the wheels (ESTIMATE)
var rev_limit := 14800.0        # Rotax Junior MAX max rpm per kart-sim.com; forums put Max Evo limiters at 14,200-14,800. Never reached on Silverstone GP (about 11,500 flat out)
var drivetrain_eff := 0.95
var engine_derate := 0.87        # Club100 describes its Junior engine as "free revving 20hp"; the Rotax datasheet curve below is 23 hp (17 kW). 20/23 = 0.87 (SOURCED, loosely)
var power_scale := 0.55         # multiplies engine torque. 1.0 = Rotax datasheet. Product power_scale x engine_derate = 0.48, refit 2026-12-05 against the acceleration envelope of the onboard speed trace (best acceleration per speed band, 0.5 within about 0.3 m/s2 from 14 to 24 m/s, 25 m/s top speed); the rest is lost in the guessed torque shape, drivetrain and chassis drag
# (rpm, Nm) torque curve. Rotax datasheet, 125 Junior MAX Evo: 17 kW and 19 Nm at 8,500 rpm (those
# points are real). The rest of the curve shape is a GUESS: the datasheet graph has not been read yet.
var torque_curve: Array[Vector2] = [
	Vector2(4000, 9.0), Vector2(5500, 12.0), Vector2(7000, 17.0), Vector2(8500, 19.0),
	Vector2(10000, 15.3), Vector2(12000, 10.3), Vector2(14000, 6.1), Vector2(14800, 3.0),
]
# Braking: rear axle only, as on direct-drive karts (CIK-FIA Art. 4.12.1, Birel RY30 DD) (SOURCED). The pedal force is
# set high enough that rear tyre grip is what limits braking, and the video shows hard braking zones losing about 40 km/h per
# second (about 1 g), so the rear tyre grip is what has to be right. front_brake_share is kept as a knob (0 = real kart); the
# old 0.40 was a workaround for low tyre grip.
var brake_force_max := 1350.0   # N at full pedal, all on the rear axle; tyre grip is what actually limits it
var front_brake_share := 0.0    # fraction of the brake force on the front axle (real Club100 kart: 0)

# --- Weight transfer (longitudinal) ---
var weight_transfer := true
var cg_height := 0.18           # m, kart + driver (placeholder; 0.25 made lift-off spin, 0.12 felt dead)
var wt_tau := 0.06              # s, weight transfer is not instant (chassis pitch); also stops 120 Hz chatter
# Lateral transfer: cornering shifts load from the inner to the outer tyre of each axle. The tyre model is one tyre per
# axle, so this enters as a grip loss: a tyre's grip does not grow in proportion to its load (load sensitivity), so the
# loaded outer wheel gains less than the unloaded inner wheel loses. ASSUMPTIONS (placeholders): track width, the
# sensitivity, and that a rigid kart splits the transfer between axles in proportion to axle load. Set to false to compare.
var lateral_transfer := true
var track_width := 1.41         # m, rear track, Birel ART N-35 XR ST table (front track 1.208) (SOURCED, near)
var load_sensitivity := 0.25    # fractional grip loss per (load shift / wheel load)^2; 0 = no effect
# Solid rear axle (Club100 karts have no differential): both rear wheels turn at the same speed, so in a corner the inner
# wheel is dragged round faster than it wants to go and fights the turn (the kart pushes on). Weight shifts to the outer
# wheel as lateral g builds; at about onset g the inner wheel starts to come off the ground, and once it is up it no longer
# scrubs, so the kart frees up and turns in better, at the price of a little rear grip. ALL FOUR NUMBERS ARE ESTIMATES: a
# real kart lifts the inner rear in most quick corners, but no source gives the g, so check against onboard video.
var solid_axle := true
var axle_scrub := 0.15          # peak yaw-resisting torque from the inner rear wheel, as a fraction of its load times half the track
var lift_onset_g := 1.0         # lateral g where the inner rear wheel starts to lift (ESTIMATE)
var lift_full_g := 1.3          # lateral g where it is fully off the ground (ESTIMATE)
var lift_grip_loss := 0.03      # rear grip lost when the inner wheel is fully up (the outer tyre carries it all)
var brake_assist := true        # keyboard assist: brake force backs off as the rear tyres use grip for cornering

# --- Resistance ---
# Tucking: karters duck their head and shoulders on the straights. A kart has a tiny frontal area (mostly the driver and
# the front wheels), so the gain is small: ESTIMATE 6 % of the drag area. It only works with the driver settled: braking or
# a lot of steering lifts the head again.
const TUCK_DRAG_GAIN := 0.06
const TUCK_BRAKE_LIMIT := 0.3
const TUCK_STEER_LIMIT := 0.35
var tuck_input := 0.0           # 0..1 wanted (button held, or the AI on a straight)
var tuck := 0.0                 # 0..1 smoothed, what the driver model shows (the pose hook reads this)
# Slipstream: the kart in front pushes the air aside, so behind it the drag is lower. Set each tick by AIField from the
# gap (ESTIMATE: up to 22 % less drag when nose to tail, gone beyond about 9 m or more than 1.3 m off line).
var draft := 0.0                # fraction of the air drag removed by the tow, 0..~0.22
var cda := 0.50                 # drag area, m^2 (ESTIMATE; 0.45 -> 0.50 with the power refit so flat out is about 95 km/h, video 93)
var air_density := 1.2
var rolling_resistance := 0.015

var preset_name := "balanced"
var idle_rpm := 3000.0          # revs with the throttle shut (the sound and rpm display follow this); set by the kart profile
var profile_id := "club100_junior"   # set by KartProfiles.apply
var grip_mult := 1.0            # tyre grip multiplier from the kart profile (hire tyres and indoor floors grip less)
var engine_kind := "two_stroke" # "two_stroke", "four_stroke" or "electric": picks the engine sound
var front_tyre := TyreModel.new()
var rear_tyre := TyreModel.new()


func _init() -> void:
	apply_preset("balanced")


## Handling presets: the same kart, different balance of drivability and rotation.
## forgiving: understeery, easy to hold at pace, dull on lift-off.
## balanced: in between (default).
## lively: most rotation on lift-off and braking; hardest to hold at pace with a keyboard.
## Front tyres are narrower than the rear (about 4.5 in vs 7.1 in), so they get less stiffness and grip.
func apply_preset(preset: String) -> void:
	# Rear-only braking at about 1 g needs rear grip near 1.8 (a rear-only brake can only use the rear axle's load); the
	# front tyres keep the same grip ratio to the rear as before (about 0.83-0.92). TUNED, no published KE1 figure.
	rear_tyre.mu = 1.8 * GRIP_SCALE * grip_mult
	match preset:
		"forgiving":
			cg_height = 0.09
			front_tyre.B = 9.0
			front_tyre.mu = 1.5 * GRIP_SCALE * grip_mult
			steer_rate_speed_k = 6.0
		"balanced":
			cg_height = 0.13
			front_tyre.B = 10.5
			front_tyre.mu = 1.57 * GRIP_SCALE * grip_mult
			steer_rate_speed_k = 8.0
		"lively":
			cg_height = 0.12
			front_tyre.B = 11.0
			front_tyre.mu = 1.6 * GRIP_SCALE * grip_mult
			steer_rate_speed_k = 12.0
		_:
			return
	preset_name = preset


# --- State ---
var position := Vector2.ZERO
var heading := 0.0
var velocity := Vector2.ZERO   # world frame, m/s
var yaw_rate := 0.0
var steer := 0.0

# --- Inputs ---
var steer_input := 0.0   # -1 left .. +1 right
var throttle := 0.0      # 0..1
var brake := 0.0         # 0..1
var ground_grad := Vector2.ZERO   # world-frame gradient of the ground height (rise over run, points uphill); set by DriveSession, zero = flat

# --- Surface and kerb effects (set each tick by DriveSession; defaults = clean tarmac, nothing happening) ---
var mu_front_scale := 1.0   # grip multiplier of the front tyres from the surface under them and tyre dirt
var mu_rear_scale := 1.0
var unload_front := 0.0     # fraction of the front axle's load lost to a kerb hop, 0..1
var unload_rear := 0.0
var surf_drag0 := 0.0       # surface drag as a fraction of weight (gravel, grass dig in)...
var surf_drag1 := 0.0       # ...plus this much per m/s of speed

# --- Outputs for HUD / telemetry ---
var rpm := 0.0
var slip_front := 0.0
var slip_rear := 0.0
var speed := 0.0
var wheelspin := 0.0     # 0..1 how far the drive force asked of the rear tyres exceeds their grip (sound only, does not change the physics)
var wheel_lock := 0.0    # 0..1 same for the brake: the rear wheels locking up
var rear_util := 0.0     # smoothed fraction of rear grip used for cornering, 0..1
var ax_body := 0.0       # smoothed longitudinal acceleration, m/s^2 (drives weight transfer)
var ay_body := 0.0       # smoothed lateral acceleration, m/s^2, positive to the right (drives lateral transfer)
var lat_shift_front := 0.0   # N moved from inner to outer front tyre (telemetry, always >= 0)
var lat_shift_rear := 0.0
var inner_lift := 0.0        # 0 = both rear wheels down .. 1 = inner rear wheel fully lifted (solid axle), smoothed
var inner_lift_side := 0.0   # +1 right rear wheel is the lifted one (turning right), -1 left


func reset(pos: Vector2, new_heading: float) -> void:
	position = pos
	heading = new_heading
	velocity = Vector2.ZERO
	yaw_rate = 0.0
	ay_body = 0.0
	inner_lift = 0.0
	front_tyre.reset_state()
	rear_tyre.reset_state()
	steer = 0.0


func torque_at(r: float) -> float:
	var c := torque_curve
	if r <= c[0].x:
		return c[0].y
	for i in range(1, c.size()):
		if r <= c[i].x:
			var t := (r - c[i - 1].x) / (c[i].x - c[i - 1].x)
			return lerpf(c[i - 1].y, c[i].y, t)
	return 0.0


func _drive_force(vx: float) -> float:
	var wheel_rpm := absf(vx) / wheel_radius * overall_ratio * 60.0 / TAU
	if throttle <= 0.02:
		rpm = maxf(wheel_rpm, idle_rpm)
		return 0.0
	# Centrifugal clutch: while the wheels are slower than lock-up the engine revs ahead of them, to a speed set by the
	# throttle (full throttle revs it to clutch_rpm, a feather stays near the grab point), and the clutch only carries
	# torque once the engine is above the engagement speed, ramping up over the next 600 rpm.
	var slip_rpm := lerpf(clutch_engage_rpm, clutch_rpm, clampf(throttle, 0.0, 1.0))
	rpm = maxf(wheel_rpm, slip_rpm)
	if rpm > rev_limit:
		return 0.0
	var grab := 1.0
	if wheel_rpm < clutch_rpm:
		grab = smoothstep(clutch_engage_rpm, clutch_engage_rpm + 600.0, rpm)
	return throttle * power_scale * engine_derate * torque_at(rpm) * grab * overall_ratio * drivetrain_eff / wheel_radius


func step(dt: float, surface_mu: float = 1.0) -> void:
	var g := 9.81
	var a := wheelbase * rear_weight_share       # CG to front axle
	var b := wheelbase - a                        # CG to rear axle
	var inertia := mass * yaw_gyration * yaw_gyration

	var fwd := Vector2.from_angle(heading)
	var right := fwd.rotated(PI * 0.5)
	var vx := velocity.dot(fwd)
	var vy := velocity.dot(right)
	speed = velocity.length()

	# Steering: move toward target at a limited rate.
	var steer_limit := steer_max
	if steer_assist:
		# Lock needed for peak lateral g at this speed, plus the tyre's peak slip angle.
		var vv := maxf(absf(vx), 1.0)
		steer_limit = minf(steer_max, wheelbase * front_tyre.mu * surface_mu * mu_front_scale * g / (vv * vv) + steer_margin * front_tyre.peak_slip())
	var rate_k := steer_rate_speed_k * (analog_steer_k_scale if analog_input else 1.0)
	var rate := steer_rate / (1.0 + rate_k * maxf(0.0, absf(vx) - 8.0) / 10.0)
	if steer_assist:
		var flick_time := (steer_flick_time_analog if analog_input else steer_flick_time_keys) * (1.0 + steer_flick_speed_k * maxf(0.0, absf(vx) - 8.0) / 10.0)
		rate = maxf(rate, steer_limit / flick_time)
	steer = move_toward(steer, steer_input * steer_limit, rate * dt)

	# Slip angles. v_ref floor avoids the singularity at standstill.
	var v_ref := maxf(absf(vx), 1.5)
	slip_front = atan2(vy + a * yaw_rate, v_ref) - steer
	slip_rear = atan2(vy - b * yaw_rate, v_ref)

	var fz_front := mass * g * b / wheelbase
	var fz_rear := mass * g * a / wheelbase
	if weight_transfer:
		var shift := mass * ax_body * cg_height / wheelbase   # accelerating moves load to the rear
		fz_front = maxf(fz_front - shift, 0.1 * fz_front)
		fz_rear = maxf(fz_rear + shift, 0.1 * fz_rear)

	# Lateral transfer: load moved to the outer tyre of each axle by cornering. Axle grip factor = 1 - k (d/f0)^2, where
	# f0 is the static per-wheel load and d the shift (a lifted inner wheel caps d at f0). Total axle load is unchanged.
	var grip_front := 1.0
	var grip_rear := 1.0
	lat_shift_front = 0.0
	lat_shift_rear = 0.0
	if lateral_transfer:
		var total_shift := mass * absf(ay_body) * cg_height / track_width
		var f0f := maxf(fz_front * 0.5, 1.0)
		var f0r := maxf(fz_rear * 0.5, 1.0)
		lat_shift_front = minf(total_shift * fz_front / maxf(fz_front + fz_rear, 1.0), f0f)
		lat_shift_rear = minf(total_shift * fz_rear / maxf(fz_front + fz_rear, 1.0), f0r)
		grip_front = 1.0 - load_sensitivity * pow(lat_shift_front / f0f, 2.0)
		grip_rear = 1.0 - load_sensitivity * pow(lat_shift_rear / f0r, 2.0)

	# Solid axle: the inner rear wheel lifts at high lateral g. Smoothed so it does not flicker at the threshold.
	var lift_target := 0.0
	if solid_axle:
		lift_target = smoothstep(lift_onset_g * g, lift_full_g * g, absf(ay_body))
		inner_lift += (lift_target - inner_lift) * (1.0 - exp(-dt / 0.05))
		grip_rear *= 1.0 - lift_grip_loss * inner_lift
		if absf(ay_body) > 0.5:
			inner_lift_side = signf(ay_body)   # lateral accel to the right loads the left wheel, so the right one lifts
	else:
		inner_lift = 0.0

	# A wheel lifted by a kerb carries no load, so grip on that axle drops while it is in the air.
	fz_front *= 1.0 - clampf(unload_front, 0.0, 0.97)
	fz_rear *= 1.0 - clampf(unload_rear, 0.0, 0.97)

	# Rear axle takes the drive and most of the brake; the front axle takes front_brake_share of it. brake_assist backs
	# the whole brake off as the rear tyres use grip for cornering (the front is also protected by lateral_priority).
	var brake_scale := (1.0 - rear_util) if brake_assist else 1.0
	var brake_force := brake * brake_force_max * brake_scale * signf(vx) * (1.0 if absf(vx) > 0.1 else 0.0)
	var fx_request := _drive_force(vx) - brake_force * (1.0 - front_brake_share)
	grip_front *= front_tyre.grip_factor()
	grip_rear *= rear_tyre.grip_factor()
	var f_front := front_tyre.forces(slip_front, fz_front, -brake_force * front_brake_share, surface_mu * mu_front_scale * grip_front)
	var f_rear := rear_tyre.forces(slip_rear, fz_rear, fx_request, surface_mu * mu_rear_scale * grip_rear)
	front_tyre.update_state(dt, f_front, slip_front, speed)
	rear_tyre.update_state(dt, f_rear, slip_rear, speed)

	# Sound feedback: how much of the requested longitudinal force the rear tyres could not deliver.
	var fmax_rear := maxf(rear_tyre.mu * surface_mu * mu_rear_scale * fz_rear, 1.0)
	var unmet := clampf((absf(fx_request) - absf(f_rear.x)) / (0.25 * fmax_rear), 0.0, 1.0) * clampf(absf(vx) / 1.5, 0.0, 1.0)
	var spin_t := unmet if fx_request > 0.0 and throttle > 0.3 else 0.0
	var lock_t := unmet if fx_request < 0.0 and brake > 0.3 else 0.0
	wheelspin += (spin_t - wheelspin) * (1.0 - exp(-dt / 0.06))
	wheel_lock += (lock_t - wheel_lock) * (1.0 - exp(-dt / 0.06))

	var util_now := clampf(absf(f_rear.y) / maxf(rear_tyre.mu * surface_mu * mu_rear_scale * fz_rear, 1.0), 0.0, 1.0)
	rear_util += (util_now - rear_util) * (1.0 - exp(-dt / (2.0 * wt_tau)))

	# Front tyre force is in wheel axes; rotate by steer angle into body axes (fwd, right).
	var wf := Vector2(cos(steer), sin(steer))
	var wr := Vector2(-sin(steer), cos(steer))
	var f_front_body := wf * f_front.x + wr * f_front.y
	var f_body := f_front_body + f_rear   # rear wheels are unsteered

	var tuck_target := tuck_input if (brake < TUCK_BRAKE_LIMIT and absf(steer_input) < TUCK_STEER_LIMIT) else 0.0
	tuck += (tuck_target - tuck) * (1.0 - exp(-dt / 0.12))
	var drag := -velocity * velocity.length() * 0.5 * air_density * cda * (1.0 - draft) * (1.0 - TUCK_DRAG_GAIN * tuck)
	var roll := Vector2.ZERO
	if speed > 0.05:
		roll = -velocity / speed * rolling_resistance * mass * g

	var surf_drag := Vector2.ZERO
	if speed > 0.05 and (surf_drag0 > 0.0 or surf_drag1 > 0.0):
		surf_drag = -velocity / speed * mass * g * (surf_drag0 + surf_drag1 * speed)   # gravel and grass dig in
	var f_world := fwd * f_body.x + right * f_body.y + drag + roll + surf_drag
	var torque := a * f_front_body.y - b * f_rear.y
	if solid_axle and absf(yaw_rate) > 0.01:
		# The inner wheel is forced to turn faster than it rolls: a drag that grows with the speed difference across the axle
		# (yaw rate x track) and with the load it carries, and 60% gone once the wheel is up (the outer tyre still fights the axle).
		var f0 := fz_rear * 0.5
		var inner_load := maxf(f0 - lat_shift_rear, 0.0) * (1.0 - 0.6 * inner_lift)
		var slip_ratio := clampf(absf(yaw_rate) * track_width * 0.5 / maxf(absf(vx), 2.0) / 0.05, 0.0, 1.0)
		torque -= signf(yaw_rate) * axle_scrub * inner_load * track_width * 0.5 * slip_ratio * rear_tyre.mu * (1.0 - clampf(unload_rear, 0.0, 1.0))
	ax_body += (f_world.dot(fwd) / mass - ax_body) * (1.0 - exp(-dt / wt_tau))
	ay_body += (f_world.dot(right) / mass - ay_body) * (1.0 - exp(-dt / wt_tau))

	# Semi-implicit Euler.
	# Gravity along the slope (small-angle: downhill force = m g * gradient). Added here, after ax_body, so it does
	# not drive weight transfer: the whole kart accelerates together, no load moves between the axles.
	velocity += (f_world - ground_grad * mass * g) / mass * dt
	# Standstill hold: static friction keeps a kart that is stopped with no throttle from creeping, unless the slope is
	# steeper than rolling resistance and the brake is off (then it rolls, so a kart left on a hill rolls away).
	var held := ground_grad.length() <= rolling_resistance or brake > 0.3
	if speed < 0.05 and throttle < 0.02 and held:
		velocity = Vector2.ZERO
	position += velocity * dt
	yaw_rate += torque / inertia * dt
	heading += yaw_rate * dt
