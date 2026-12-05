extends Node3D
## Engine sound of ANOTHER kart (AI opponents, later the ghost), heard in 3D: it gets quieter with distance, pans left and
## right with the kart's position and shifts pitch with Doppler as the kart passes. It reuses the same two-stroke
## synth as the player's engine (engine_sound.gd), heard from outside (the duller "chase" tone).
##
## Hook for the AI karts thread, one line per kart, once per rendered frame:
##     voice.update(kart_physics, world_pos, world_vel, listener_pos, listener_vel)
## where `world_pos` / `world_vel` are the kart's position (m) and velocity (m/s) in the 3D world and the listener is the
## camera. Create it with `var voice := KartVoice.new(); add_child(voice)` (const KartVoice := preload("res://scripts/kart_voice.gd")).
## Tests call render_for() directly: it needs no audio device.

const EngineSound := preload("res://scripts/engine_sound.gd")

const SPEED_OF_SOUND := 343.0
const DOPPLER_STRENGTH := 1.0       # 1 = physically correct; the pitch shift is clamped to +-15 %
const MAX_DISTANCE := 150.0         # silent beyond this
const UNIT_SIZE := 8.0              # distance in metres at which the kart is at its reference loudness

var volume := 0.5                   # level multiplier from the menu (0..1)
var muted := false
var player := AudioStreamPlayer3D.new()
var playback: AudioStreamGeneratorPlayback = null
var synth = EngineSound.new()       # used only for synthesis; never added to the tree


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = EngineSound.MIX_RATE
	gen.buffer_length = EngineSound.BUFFER_LENGTH
	player.stream = gen
	player.unit_size = UNIT_SIZE
	player.max_distance = MAX_DISTANCE
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.volume_db = -3.0
	add_child(player)
	player.play()
	playback = player.get_stream_playback() as AudioStreamGeneratorPlayback


## Doppler pitch factor for a source moving at `src_vel` heard by a listener moving at `lst_vel`.
static func doppler_factor(src_pos: Vector3, src_vel: Vector3, lst_pos: Vector3, lst_vel: Vector3) -> float:
	var d := src_pos - lst_pos
	if d.length() < 0.5:
		return 1.0
	var dir := d.normalized()
	var v_lst := lst_vel.dot(dir)      # listener moving towards the source raises pitch
	var v_src := src_vel.dot(dir)      # source moving away lowers pitch
	var f := (SPEED_OF_SOUND + v_lst * DOPPLER_STRENGTH) / maxf(SPEED_OF_SOUND + v_src * DOPPLER_STRENGTH, 1.0)
	return clampf(f, 0.85, 1.15)


## Call every rendered frame. `kart` is a KartPhysics (needs rpm, throttle, clutch_rpm, wheel_radius, overall_ratio, speed).
func update(kart, world_pos: Vector3, world_vel: Vector3, listener_pos: Vector3, listener_vel: Vector3) -> void:
	global_position = world_pos
	if playback == null or muted:
		return
	var n := mini(playback.get_frames_available(), EngineSound.MAX_FRAMES)
	if n <= 0:
		return
	var f := doppler_factor(world_pos, world_vel, listener_pos, listener_vel)
	playback.push_buffer(render_for(n, kart, f))


## Synthesises `frames` frames for this kart at a given Doppler factor (mono; the 3D player does panning and distance).
func render_for(frames: int, kart, doppler := 1.0) -> PackedVector2Array:
	synth.volume = volume
	synth.kind = kart.engine_kind
	return synth.render(frames, EngineSound.rpm_target(kart) * doppler, kart.throttle, "chase", kart.speed)
