class_name KartPhysics
extends RefCounted
## Rigid-chassis kart, bicycle model. No nodes, no rendering, no input reading:
## set the inputs, call step(dt). Run at a fixed timestep (project uses 120 Hz).
##
## Conventions (Godot 2D, y down): heading = angle of forward vector,
## right = forward rotated +90 degrees. Positive steer / yaw turns the kart right.
##
## ALL NUMBERS BELOW ARE PLACEHOLDERS until checked against Club100 rules,
## BirelART and Rotax Junior Max data (see build-plan.md "Open decisions").

# --- Chassis (placeholders) ---
var mass := 145.0               # kart + junior driver, kg
var wheelbase := 1.04           # m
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
var clutch_rpm := 7000.0        # engine revs freely to here while the clutch slips (placeholder)
var rev_limit := 14000.0
var drivetrain_eff := 0.95
var power_scale := 0.43         # multiplies engine torque. 1.0 = Rotax datasheet; 0.43 matches the Club100 onboard video (about 1.1-1.6 m/s2 at 40-50 mph, 93 km/h flat out)
# (rpm, Nm) torque curve. Rotax datasheet, 125 Junior MAX Evo: 17 kW and 19 Nm at 8,500 rpm (those
# points are real). The rest of the curve shape is a GUESS: the datasheet graph has not been read yet.
var torque_curve: Array[Vector2] = [
	Vector2(5500, 12.0), Vector2(7000, 17.0), Vector2(8500, 19.0),
	Vector2(10000, 15.3), Vector2(12000, 10.3), Vector2(14000, 6.1), Vector2(14800, 3.0),
]
# Braking is calibrated to the Club100 onboard video (hard braking zones lose about 40 km/h per second, roughly
# 1 g), NOT to Club100 hardware: the real kart brakes on the rear axle only, but with the placeholder tyre grip below a
# rear-only brake tops out near 0.6 g. So part of the force goes to the front axle. Total pedal force and the front
# share are the two knobs. 0 share = rear only (the old behaviour; set brake_force_max back to 900).
var brake_force_max := 1450.0   # N at full pedal, split between the axles; tyre grip is what actually limits it
var front_brake_share := 0.40   # fraction of the brake force on the front axle

# --- Weight transfer (longitudinal) ---
var weight_transfer := true
var cg_height := 0.18           # m, kart + driver (placeholder; 0.25 made lift-off spin, 0.12 felt dead)
var wt_tau := 0.06              # s, weight transfer is not instant (chassis pitch); also stops 120 Hz chatter
# Lateral transfer: cornering shifts load from the inner to the outer tyre of each axle. The tyre model is one tyre per
# axle, so this enters as a grip loss: a tyre's grip does not grow in proportion to its load (load sensitivity), so the
# loaded outer wheel gains less than the unloaded inner wheel loses. ASSUMPTIONS (placeholders): track width, the
# sensitivity, and that a rigid kart splits the transfer between axles in proportion to axle load. Set to false to compare.
var lateral_transfer := true
var track_width := 1.20         # m, rear track of a Club100 kart is about 1.2-1.4 (placeholder)
var load_sensitivity := 0.25    # fractional grip loss per (load shift / wheel load)^2; 0 = no effect
var brake_assist := true        # keyboard assist: brake force backs off as the rear tyres use grip for cornering

# --- Resistance ---
var cda := 0.45                 # drag area, m^2 (placeholder)
var air_density := 1.2
var rolling_resistance := 0.015

var preset_name := "balanced"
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
	match preset:
		"forgiving":
			cg_height = 0.09
			front_tyre.B = 9.0
			front_tyre.mu = 1.0
			steer_rate_speed_k = 6.0
		"balanced":
			cg_height = 0.13
			front_tyre.B = 10.5
			front_tyre.mu = 1.05
			steer_rate_speed_k = 8.0
		"lively":
			cg_height = 0.18
			front_tyre.B = 12.0
			front_tyre.mu = 1.1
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
var rear_util := 0.0     # smoothed fraction of rear grip used for cornering, 0..1
var ax_body := 0.0       # smoothed longitudinal acceleration, m/s^2 (drives weight transfer)
var ay_body := 0.0       # smoothed lateral acceleration, m/s^2, positive to the right (drives lateral transfer)
var lat_shift_front := 0.0   # N moved from inner to outer front tyre (telemetry, always >= 0)
var lat_shift_rear := 0.0


func reset(pos: Vector2, new_heading: float) -> void:
	position = pos
	heading = new_heading
	velocity = Vector2.ZERO
	yaw_rate = 0.0
	ay_body = 0.0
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
	rpm = maxf(wheel_rpm, clutch_rpm if throttle > 0.02 else 3000.0)
	if rpm > rev_limit:
		return 0.0
	return throttle * power_scale * torque_at(rpm) * overall_ratio * drivetrain_eff / wheel_radius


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

	# A wheel lifted by a kerb carries no load, so grip on that axle drops while it is in the air.
	fz_front *= 1.0 - clampf(unload_front, 0.0, 0.97)
	fz_rear *= 1.0 - clampf(unload_rear, 0.0, 0.97)

	# Rear axle takes the drive and most of the brake; the front axle takes front_brake_share of it. brake_assist backs
	# the whole brake off as the rear tyres use grip for cornering (the front is also protected by lateral_priority).
	var brake_scale := (1.0 - rear_util) if brake_assist else 1.0
	var brake_force := brake * brake_force_max * brake_scale * signf(vx) * (1.0 if absf(vx) > 0.1 else 0.0)
	var fx_request := _drive_force(vx) - brake_force * (1.0 - front_brake_share)
	var f_front := front_tyre.forces(slip_front, fz_front, -brake_force * front_brake_share, surface_mu * mu_front_scale * grip_front)
	var f_rear := rear_tyre.forces(slip_rear, fz_rear, fx_request, surface_mu * mu_rear_scale * grip_rear)

	var util_now := clampf(absf(f_rear.y) / maxf(rear_tyre.mu * surface_mu * mu_rear_scale * fz_rear, 1.0), 0.0, 1.0)
	rear_util += (util_now - rear_util) * (1.0 - exp(-dt / (2.0 * wt_tau)))

	# Front tyre force is in wheel axes; rotate by steer angle into body axes (fwd, right).
	var wf := Vector2(cos(steer), sin(steer))
	var wr := Vector2(-sin(steer), cos(steer))
	var f_front_body := wf * f_front.x + wr * f_front.y
	var f_body := f_front_body + f_rear   # rear wheels are unsteered

	var drag := -velocity * velocity.length() * 0.5 * air_density * cda
	var roll := Vector2.ZERO
	if speed > 0.05:
		roll = -velocity / speed * rolling_resistance * mass * g

	var surf_drag := Vector2.ZERO
	if speed > 0.05 and (surf_drag0 > 0.0 or surf_drag1 > 0.0):
		surf_drag = -velocity / speed * mass * g * (surf_drag0 + surf_drag1 * speed)   # gravel and grass dig in
	var f_world := fwd * f_body.x + right * f_body.y + drag + roll + surf_drag
	var torque := a * f_front_body.y - b * f_rear.y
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
