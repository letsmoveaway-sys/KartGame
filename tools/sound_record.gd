extends SceneTree
## Records what the game sounds like, without an audio device: drives a kart through a scripted run (standing start, full
## throttle, lift, slalom, hard braking, grass) and mixes the engine, tyre and wind synths exactly as the game does, once per
## kart profile. Writes sound_clips/<profile>.wav (22.05 kHz mono, git-ignored) for listening and for tools/audio_features.py.
## Run: run_sound_record.bat   (or: godot --headless --path . -s res://tools/sound_record.gd)

const EngineSound := preload("res://scripts/engine_sound.gd")
const TyreSound := preload("res://scripts/tyre_sound.gd")
const AmbientSound := preload("res://scripts/ambient_sound.gd")
const DT := 1.0 / 60.0
const RATE := 22050.0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://sound_clips"))
	for id in KartProfiles.ids():
		var m := record(id)
		_write("res://sound_clips/%s.wav" % id, m)
		print("wrote sound_clips/%s.wav  (%.1f s)" % [id, m.size() / RATE])
	quit()


## Returns the mixed mono samples for one kart profile.
static func record(profile: String) -> PackedFloat32Array:
	var k := KartPhysics.new()
	k.apply_preset("balanced")
	KartProfiles.apply(k, profile)
	k.reset(Vector2.ZERO, 0.0)
	var eng = EngineSound.new()
	var tyr = TyreSound.new()
	var amb = AmbientSound.new()
	eng._rng.seed = 1
	var out := PackedFloat32Array()
	var t := 0.0
	var mu := 1.0
	var surf := 0
	while t < 40.0:
		# Script: 0-14 s full throttle (standing start), 14-16 lift, 16-22 slalom on throttle, 22-26 brake hard,
		# 26-30 throttle, 30-34 on the grass, 34-40 coast to a stop.
		k.throttle = 1.0 if (t < 14.0 or (t >= 16.0 and t < 22.0) or (t >= 26.0 and t < 34.0)) else 0.0
		k.brake = 1.0 if (t >= 22.0 and t < 26.0) else (0.4 if t >= 36.0 else 0.0)
		k.steer_input = sin(t * 2.2) if (t >= 16.0 and t < 22.0) else 0.0
		mu = 0.45 if (t >= 30.0 and t < 34.0) else 1.0
		surf = 5 if (t >= 30.0 and t < 34.0) else 0
		k.brake_assist = t < 24.0
		var steps := 2
		for i in steps:
			k.step(DT / steps, mu)
		var n := int(RATE * DT)
		var p := {"speed": absf(k.speed), "slip": rad_to_deg(maxf(absf(k.slip_front), absf(k.slip_rear))), "surface": surf,
			"rumble": 0.3 if surf == 5 else 0.0, "scrape": 0.0, "impact": 0.0, "hard": false, "kerb_hit": 0.0,
			"spin": k.wheelspin, "lock": k.wheel_lock}
		eng.kind = k.engine_kind
		var e: PackedVector2Array = eng.render(n, EngineSound.rpm_target(k), k.throttle, "onboard", k.speed)
		var ty: PackedVector2Array = tyr.render(n, p, "onboard")
		var am: PackedVector2Array = amb.render(n, amb.params_from(k), "onboard")
		for i in n:
			out.append(clampf(e[i].x + ty[i].x * 0.5 + am[i].x * 0.5, -1.0, 1.0))
		t += DT
	return out


func _write(path: String, m: PackedFloat32Array) -> void:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(m.size() * 2)
	for i in m.size():
		bytes.encode_s16(i * 2, int(clampf(m[i], -1.0, 1.0) * 32767.0))
	w.data = bytes
	w.save_to_wav(path)
