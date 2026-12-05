class_name KartProfiles
extends RefCounted
## Kart profiles: the real kart (engine, weight, gearing, tyres, sound) used at each venue. A track JSON names its
## default with "kart_profile"; Setup > Kart can override it. "club100_junior" is the original game kart and changes
## nothing. Everything else is built from published figures where we found them and is marked ESTIMATE where not.
## Research notes: claude/kart-profiles.md.
##
## Fields set (all optional; unset ones keep the Club 100 value): mass, torque_curve ([rpm, Nm] pairs), power_scale,
## rev_limit, overall_ratio, clutch_engage_rpm, clutch_rpm, cda, grip_mult (multiplies tyre grip), brake_force_max,
## engine_kind ("two_stroke", "four_stroke", "electric": picks the sound).

const DEFAULT_ID := "club100_junior"

const PROFILES := {
	"club100_junior": {
		"name": "Club 100 Junior (Rotax Junior MAX 125)",
		"short": "Club 100 Junior",
		"info": "Rotax 125 two-stroke, 130 kg with driver (Super-Lightweight class), KE1 tyres. The original game kart.",
	},
	"daytona_dmax": {
		"name": "Daytona DMAX (Birel ART N35-ST, Rotax Junior 125)",
		"short": "Daytona DMAX",
		"info": "Rotax Junior 125cc, 23 hp, 140 kg, Dunlop KE-1 tyres (Daytona spec sheet). Same engine and tyre as Club 100 Junior, so it drives the same; heavier adult drivers are not modelled. Daytona claims 70 mph.",
		"mass": 140.0,
	},
	"daytona_n35st": {
		"name": "Daytona N35-ST (Birel, Honda GX270)",
		"short": "Daytona N35-ST",
		"info": "Honda GX270 four-stroke, 8.5 hp, 145 kg, Heidenau tyres (Daytona spec sheet). Daytona claims 50 mph. Torque curve is the Honda datasheet figure (19.1 Nm at 2,500 rpm, 6.3 kW at 3,600) with a guessed shape; gearing, clutch, drag and hire-tyre grip are ESTIMATES.",
		"engine_kind": "four_stroke",
		"mass": 145.0,
		"torque_curve": [[1200, 13.0], [1800, 17.0], [2500, 19.1], [3000, 18.0], [3600, 16.7], [3900, 12.5], [4200, 5.0]],
		"power_scale": 0.9, "rev_limit": 4000.0, "overall_ratio": 2.8,
		"clutch_engage_rpm": 1800.0, "clutch_rpm": 2800.0, "idle_rpm": 1500.0,
		"cda": 0.7, "grip_mult": 0.65, "brake_force_max": 1100.0,
	},
	"teamsport_petrol": {
		"name": "TeamSport petrol (Biz Evo3XP, Honda GX200)",
		"short": "TeamSport petrol",
		"info": "Honda GX200RH four-stroke with belt drive, up to 45 mph (TeamSport track page for Leeds). Weight, gearing, drag and grip are ESTIMATES; indoor floors are low grip.",
		"engine_kind": "four_stroke",
		"mass": 165.0,
		"torque_curve": [[1200, 8.5], [1800, 11.0], [2500, 12.4], [3000, 11.8], [3600, 10.9], [3900, 8.5], [4200, 3.5]],
		"power_scale": 0.9, "rev_limit": 4000.0, "overall_ratio": 3.2,
		"clutch_engage_rpm": 1800.0, "clutch_rpm": 2800.0, "idle_rpm": 1500.0,
		"cda": 0.7, "grip_mult": 0.55, "brake_force_max": 1000.0,
	},
	"teamsport_electric": {
		"name": "TeamSport electric (lithium battery kart)",
		"short": "TeamSport electric",
		"info": "Lithium battery electric kart, up to 45 mph, lighter than the petrol kart and quick off the line (TeamSport). Motor, mass, gearing and grip are ESTIMATES: no figures are published.",
		"engine_kind": "electric",
		"mass": 160.0,
		"torque_curve": [[0, 30.0], [3000, 30.0], [4000, 23.5], [5000, 18.8], [6000, 15.7], [6500, 12.0]],
		"power_scale": 0.65, "rev_limit": 5200.0, "overall_ratio": 3.8,
		"clutch_engage_rpm": -600.0, "clutch_rpm": 100.0, "idle_rpm": 0.0,
		"cda": 0.7, "grip_mult": 0.55, "brake_force_max": 1000.0,
	},
	"teamsport_junior": {
		"name": "TeamSport junior (Biz Evo Cadet, Honda GX160)",
		"short": "TeamSport junior",
		"info": "Honda GX160RH four-stroke, up to 25 mph (TeamSport). Weight (kart plus a child), gearing and grip are ESTIMATES.",
		"engine_kind": "four_stroke",
		"mass": 105.0,
		"torque_curve": [[1200, 7.0], [1800, 9.0], [2500, 10.3], [3000, 9.8], [3600, 9.0], [3900, 7.0], [4200, 3.0]],
		"power_scale": 0.9, "rev_limit": 4000.0, "overall_ratio": 5.2,
		"clutch_engage_rpm": 1800.0, "clutch_rpm": 2800.0, "idle_rpm": 1500.0,
		"cda": 0.55, "grip_mult": 0.55, "brake_force_max": 800.0,
	},
}

const KEYS := ["mass", "torque_curve", "power_scale", "rev_limit", "overall_ratio", "clutch_engage_rpm", "clutch_rpm",
	"cda", "grip_mult", "brake_force_max", "engine_kind", "idle_rpm"]


## Ids in menu order.
static func ids() -> Array:
	return PROFILES.keys()


static func short_name(id: String) -> String:
	return str(PROFILES.get(id, PROFILES[DEFAULT_ID]).get("short", id))


## Sets the kart's engine, weight, gearing and grip from the profile (unknown id = Club 100 Junior). Handling
## presets are re-applied afterwards so the tyre grip picks up grip_mult.
static func apply(k: KartPhysics, id: String) -> void:
	if not PROFILES.has(id):
		id = DEFAULT_ID
	var base := KartPhysics.new()
	for key in KEYS:
		k.set(key, base.get(key))
	var p: Dictionary = PROFILES[id]
	for key in KEYS:
		if not p.has(key):
			continue
		if key == "torque_curve":
			var c: Array[Vector2] = []
			for pt in p[key]:
				c.append(Vector2(pt[0], pt[1]))
			k.torque_curve = c
		else:
			k.set(key, p[key])
	k.profile_id = id
	k.apply_preset(k.preset_name)
