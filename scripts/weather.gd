# Loaded with preload() (no class_name).
extends RefCounted
## Weather and track water. One instance lives in DriveSession (session.weather); the player's kart, every AI kart, the tarmac
## shader and the weather effects all read it, so grip, looks and sound agree.
##
## Conditions (Setup > Weather): Dry, Damp (constant light film), Wet (raining, standing water, never dries), Drying
## (starts wet, rain stops, the track dries over DRYING_TIME and the racing line clears first).
## Water on the surface is `wetness` 0..1. Where the racing line has cleared, and where puddles lie, the LOCAL wetness
## differs: local_w() and puddle_at() give it for a point of the track (the tarmac shader repeats the same maths).
##
## Grip, relative to a dry slick (KE1) on dry tarmac = 1.0. ALL ESTIMATES from the qualitative karting literature
## (no published kart wet-grip measurements were found): slicks lose about 50 % of their grip in a full wet and aquaplane
## in standing water; wet tyres are a softer compound with grooves, about 84 % on a dry track and about 70 % in a full wet.
## Corner speed goes with the square root of grip; the AI lap-time test (tools/weather_test.gd) prints the resulting lap deltas.

const MODE_NAMES := ["Dry", "Damp", "Wet", "Drying"]
const SKY_NAMES := ["Auto", "Sunny", "Overcast", "Rain"]
const TYRE_NAMES := ["Auto", "Dry (slicks)", "Wet (rain tyres)"]
const SKY_SUNNY := 1
const SKY_OVERCAST := 2
const SKY_RAIN := 3

const DAMP_LEVEL := 0.25
const DRYING_START := 0.85
const DRYING_TIME := 540.0          # s for the water to be gone (rain stopped, traffic and wind)
const LINE_TIME := [0.0, 420.0, 1500.0, 240.0]   # s for the racing line to clear, per mode
const LINE_MAX := [0.0, 0.7, 0.35, 1.0]          # how clear the line gets, per mode (rain keeps topping it up)
const SLICK_LOSS := 0.50
const WET_BASE := 0.84
const WET_SLOPE := 0.14
const PUDDLE_COUNT := 10
const PUDDLE_GRIP := 0.5            # extra water (in wetness units) a full puddle adds

var mode := 0
var sky_setting := 0                # SKY_NAMES index
var wetness := 0.0                  # water on the track 0..1 (1.0 = raining, standing water)
var line_dry := 0.0                 # 0..1, how far the racing line has cleared
var clock := 0.0
var track_len := 1000.0
var puddles: Array = []             # Vector4(s, lateral, half length along, half width)


func setup(p_mode: int, p_sky: int, p_track_len: float, p_half: float) -> void:
	mode = clampi(p_mode, 0, MODE_NAMES.size() - 1)
	sky_setting = clampi(p_sky, 0, SKY_NAMES.size() - 1)
	track_len = maxf(p_track_len, 100.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(track_len * 7.0) + 11
	puddles.clear()
	var slot := track_len / float(PUDDLE_COUNT)
	for i in PUDDLE_COUNT:
		var s := (float(i) + rng.randf_range(0.15, 0.85)) * slot
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var lat := side * p_half * rng.randf_range(0.18, 0.80)
		puddles.append(Vector4(s, lat, rng.randf_range(5.0, 12.0), rng.randf_range(0.9, 1.7)))
	reset()


func reset() -> void:
	clock = 0.0
	line_dry = 0.0
	match mode:
		1:
			wetness = DAMP_LEVEL
		2:
			wetness = 1.0
		3:
			wetness = DRYING_START
		_:
			wetness = 0.0


func advance(dt: float) -> void:
	if mode == 0:
		return
	clock += dt
	line_dry = minf(float(LINE_MAX[mode]), line_dry + dt / float(LINE_TIME[mode]))
	if mode == 3:
		wetness = maxf(0.0, wetness - dt * DRYING_START / DRYING_TIME)


## The sky the player sees: Auto follows the weather (the onboard reference footage is overcast).
func sky() -> int:
	if sky_setting != 0:
		return sky_setting
	return SKY_RAIN if mode == 2 else SKY_OVERCAST


## 0..1: how hard it is raining (drives drops, spray, rain sound). Only the Wet mode rains; a Rain sky on a dry track is just a dark sky.
func rain() -> float:
	return 1.0 if mode == 2 else 0.0


func is_wet_enough_for_wets() -> bool:
	return wetness >= 0.3


## Standing-water amount 0..1: puddles exist while the track is properly wet.
func puddle_amount() -> float:
	return clampf((wetness - 0.25) / 0.5, 0.0, 1.0)


func _dry_band(lat: float, half: float) -> float:
	return 1.0 - smoothstep(0.2, 0.75, absf(lat) / maxf(half, 0.1))


## Water on the surface at a point (0..1): the racing line (middle of the tarmac) clears first.
func local_w(lat: float, half: float) -> float:
	return wetness * (1.0 - line_dry * _dry_band(lat, half))


## Puddle depth 0..1 at (s, lateral).
func puddle_at(s: float, lat: float, half: float) -> float:
	var amt := puddle_amount()
	if amt <= 0.0:
		return 0.0
	var best := 0.0
	for p in puddles:
		var ds: float = absf(s - p.x)
		ds = minf(ds, track_len - ds)
		var dl: float = lat - p.y
		var d := sqrt((ds * ds) / (p.z * p.z) + (dl * dl) / (p.w * p.w))
		best = maxf(best, 1.0 - smoothstep(0.5, 1.0, d))
	return best * amt * (1.0 - 0.8 * line_dry * _dry_band(lat, half))


## Water that grip sees: surface film plus puddles, 0..1.3.
func total_w(s: float, lat: float, half: float) -> float:
	if wetness <= 0.001:
		return 0.0
	return minf(1.3, local_w(lat, half) + PUDDLE_GRIP * puddle_at(s, lat, half))


## Grip multiplier for a tyre compound (0 slick, 1 wet) on water w.
static func grip(compound: int, w: float) -> float:
	if compound == 1:
		return maxf(0.2, WET_BASE - WET_SLOPE * w)
	return maxf(0.12, 1.0 - SLICK_LOSS * w - 0.8 * maxf(0.0, w - 1.0))   # past a full film (puddles) a slick aquaplanes


## The compound that suits the conditions at the start (the AI and "Auto" use this).
func best_compound() -> int:
	return 1 if wetness >= 0.3 else 0


func describe() -> String:
	if wetness <= 0.02:
		return "DRY"
	if mode == 2:
		return "WET  RAINING"
	if wetness < 0.3:
		return "DRYING" if mode == 3 else "DAMP"
	return ("WET  DRYING" if mode == 3 else "DAMP" if mode == 1 else "WET")
