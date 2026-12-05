class_name TyreModel
extends RefCounted
## Replaceable tyre module. Swap this class (or subclass it) to add load
## sensitivity, temperature, wear, marbles. The kart only calls forces().
## All grip numbers are PLACEHOLDERS: no Dunlop KE1 data has been found yet.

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
