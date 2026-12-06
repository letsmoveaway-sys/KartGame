class_name TyreModel
extends RefCounted
## Replaceable tyre module. Swap this class (or subclass it) to add load
## sensitivity. The kart calls forces() each tick, then update_state() to heat and wear the tyre; grip_factor() is the
## grip multiplier from temperature and wear that the kart folds into the surface grip. Marbles are on the track side
## (DriveSession), not here. All grip, heat and wear numbers are ESTIMATES: no Dunlop KE1 data has been found.

var mu := 1.8     # peak friction coefficient (TUNED: the kart sets it per preset; no published Dunlop KE1 figure)
var B := 14.0     # stiffness factor; peak slip is about 8-9 degrees
var C := 1.4      # shape factor; gives about 20% drop-off past the peak
# Stability assist (like ABS + traction control): cornering force is kept first, and
# brake/throttle only use the grip that is left. Turn off for a raw kart that spins
# when you brake or power on mid-corner (needs a pedal-modulating input to be drivable).
var lateral_priority := true


## Slip angle (rad) at which lateral force peaks.
func peak_slip() -> float:
	return tan(PI / (2.0 * C)) / B


## slip_angle: radians. fz: vertical load, N.
## fx_request: longitudinal force the drivetrain/brakes ask for, N.
## Returns the force on the car in wheel axes: x = along wheel, y = to the wheel's right.
func forces(slip_angle: float, fz: float, fx_request: float, surface_mu: float = 1.0) -> Vector2:
	var fmax := mu * surface_mu * fz
	if fmax <= 0.0:
		return Vector2.ZERO
	if lateral_priority:
		var fy_free := -fmax * sin(C * atan(B * slip_angle))
		var fx_cap := sqrt(maxf(0.0, fmax * fmax - fy_free * fy_free))
		return Vector2(clampf(fx_request, -fx_cap, fx_cap), fy_free)
	var fx := clampf(fx_request, -fmax, fmax)
	# Friction circle: longitudinal use reduces lateral capacity.
	var lat_cap := sqrt(maxf(0.0, 1.0 - pow(fx / fmax, 2.0))) * fmax
	var fy := -lat_cap * sin(C * atan(B * slip_angle))
	return Vector2(fx, fy)


# --- Temperature and wear (one instance = one axle, both tyres together) ---
var thermal := true
var ambient := 15.0            # deg C, a cool UK day
var start_temp := 50.0         # deg C when the session starts (after a warm-up lap)
var temp := 50.0               # deg C, tyre surface
var opt_temp := 55.0           # best grip (ESTIMATE; real KE1 window not published)
var cold_loss := 0.12          # grip lost at 30 K below the best temperature, growing with the square of the gap
var hot_loss := 0.10           # grip lost at 25 K above it
var heat_capacity := 5000.0    # J/K for the pair of tyres (about 1.5 kg of rubber each)
var cool_base := 4.0           # W/K lost to the air standing still...
var cool_speed := 0.35         # ...plus this much per m/s of speed
var wear := 0.0                # 0 new .. 1 worn out
var wear_energy := 6.0e6       # J of sliding work that wears the tyre out; the AI laps of Silverstone GP use about 36 kJ per axle per lap
var compound := 0              # 0 dry slick, 1 wet (rain) tyre
var water := 0.0               # water under the tyre 0..1.3, set by the session each tick (cools the tyre; wets overheat when it is low)
var wear_loss := 0.15          # grip lost at wear = 1; 20 laps is wear 0.12, so about 2% (a real kart loses about 1-2% over a race)


func reset_state() -> void:
	temp = start_temp
	wear = 0.0


## Fits a slick (0) or wet-weather tyre (1). The wet compound is softer: it works at a lower temperature and overheats and wears
## fast on a dry track (ESTIMATES; the real Club 100 wet tyre was not identified).
func set_compound(c: int) -> void:
	compound = c
	if c == 1:
		opt_temp = 42.0
		start_temp = 38.0
		hot_loss = 0.22
	else:
		opt_temp = 55.0
		start_temp = 50.0
		hot_loss = 0.10
	reset_state()


## Multiplier on grip from temperature and wear, 1.0 = best.
func grip_factor() -> float:
	if not thermal:
		return 1.0
	var t_loss := 0.0
	if temp < opt_temp:
		t_loss = minf(cold_loss * pow((opt_temp - temp) / 30.0, 2.0), 0.3)
	else:
		t_loss = minf(hot_loss * pow((temp - opt_temp) / 25.0, 2.0), 0.4)
	return (1.0 - t_loss) * (1.0 - wear_loss * wear)


## Heat and wear from one tick. force: what forces() returned (wheel axes); slip_angle: radians; speed: m/s.
func update_state(dt: float, force: Vector2, slip_angle: float, speed: float) -> void:
	if not thermal:
		return
	# Sliding power: sideways force times sideways slip speed, plus a little for braking and driving slip.
	var p := absf(force.y) * speed * absf(sin(slip_angle)) + 0.05 * absf(force.x) * speed
	var dryness := clampf(1.0 - water, 0.0, 1.0)
	if compound == 1:
		p *= 1.0 + 2.0 * dryness            # a wet tyre on a dry track heats up fast...
	var cool := (cool_base + cool_speed * speed) * (1.0 + 3.0 * clampf(water, 0.0, 1.0))   # ...and water carries heat away
	temp += (p - cool * (temp - ambient)) / heat_capacity * dt
	var wear_p := p * (1.0 + 3.0 * dryness) if compound == 1 else p   # ...and wears away
	wear = minf(1.0, wear + wear_p * dt / wear_energy)
