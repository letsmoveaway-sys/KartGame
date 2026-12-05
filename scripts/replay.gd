# Loaded with preload() (no class_name).
extends Control
## Replay with a TV director. While you drive, record() stores the state of every kart (yours and the AI's) 60 times a
## second, up to 5 minutes. begin() then stops the physics and plays the recording back by writing those states into the
## same karts the game already draws, so the models, driver animation, wheels and engine sounds all just work. The camera
## cuts between TV-style shots (trackside pan, low front, tracking shot, onboard, chase, helicopter) following one driver.
## Keys in replay: Space pause, Left/Right skip 5 s, Up/Down speed, 1-6 lock a camera, 0 auto director, Tab next driver, Esc exit.

const STRIDE := 22               # floats stored per kart per frame
const REC_HZ := 60.0
const MAX_FRAMES := 18000        # 5 minutes
const TRIM := 1200               # frames dropped from the start when the buffer is full
const SPEEDS := [0.25, 0.5, 1.0, 2.0, 4.0]
const SHOT_NAMES := ["TV pan", "Chase", "Onboard", "Helicopter", "Low front", "Tracking"]
const SHOT_LEN := [6.0, 5.0, 5.0, 6.5, 4.0, 4.5]
const LAST_SECONDS := 30.0       # from the pause menu the replay starts this far from the end

var game                          # main3d
var rec := PackedFloat32Array()
var n_karts := 0
var frames := 0
var active := false
var came_from := "pause"
var t := 0.0                      # seconds into the recording
var speed_i := 2
var paused := false
var focus := 0                    # kart index (0 = you)
var shot := 0
var shot_t := 0.0
var locked := -1                  # manual camera, -1 = director
var rng := RandomNumberGenerator.new()
var saved := PackedFloat32Array()
var _tick := 0
var cam_pos := Vector3.ZERO
var cam_aim := Vector3.ZERO
var cam_fov := 60.0
var shot_pos := Vector3.ZERO      # fixed camera position for the static shots
var shot_side := 1.0
var shot_started := false
var _muted_tyres := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func seconds() -> float:
	return float(frames) / REC_HZ


func can_replay() -> bool:
	return frames > int(REC_HZ * 4.0) and not active


func clear() -> void:
	rec = PackedFloat32Array()
	frames = 0
	n_karts = 0
	_tick = 0


# ------------------------------------------------------------------ recording

func _karts() -> Array:
	var out: Array = [game.session.kart]
	if game.session.field != null:
		for a in game.session.field.karts:
			out.append(a.kart)
	return out


func _write(buf: PackedFloat32Array, ki: int) -> void:
	var s = game.session
	var k: KartPhysics = _karts()[ki]
	var gy := 0.0
	var hop := 0.0
	var hrl := 0.0
	if ki == 0:
		gy = s.ground_y
		hop = s.hop_lift
		hrl = s.hop_roll
	else:
		gy = s.field.karts[ki - 1].ground_y
	buf.append_array(PackedFloat32Array([k.position.x, k.position.y, k.velocity.x, k.velocity.y, k.heading, k.steer, k.yaw_rate,
		k.rpm, k.throttle, k.brake, k.ax_body, k.tuck, k.speed, k.inner_lift, k.inner_lift_side, k.ground_grad.x, k.ground_grad.y,
		gy, hop, hrl, k.slip_front, k.slip_rear]))


## Called every physics tick of normal play (120 Hz); stores every second tick.
func record() -> void:
	_tick += 1
	if _tick % 2 != 0:
		return
	var ks := _karts()
	if n_karts != ks.size():
		clear()
		n_karts = ks.size()
	for i in n_karts:
		_write(rec, i)
	frames += 1
	if frames > MAX_FRAMES:
		rec = rec.slice(TRIM * n_karts * STRIDE)
		frames -= TRIM


func _apply(ki: int, a: PackedFloat32Array, oa: int, b: PackedFloat32Array, ob: int, f: float) -> void:
	var s = game.session
	var k: KartPhysics = _karts()[ki]
	k.position = Vector2(lerpf(a[oa], b[ob], f), lerpf(a[oa + 1], b[ob + 1], f))
	k.velocity = Vector2(lerpf(a[oa + 2], b[ob + 2], f), lerpf(a[oa + 3], b[ob + 3], f))
	k.heading = lerp_angle(a[oa + 4], b[ob + 4], f)
	k.steer = lerpf(a[oa + 5], b[ob + 5], f)
	k.yaw_rate = lerpf(a[oa + 6], b[ob + 6], f)
	k.rpm = lerpf(a[oa + 7], b[ob + 7], f)
	k.throttle = lerpf(a[oa + 8], b[ob + 8], f)
	k.brake = lerpf(a[oa + 9], b[ob + 9], f)
	k.ax_body = lerpf(a[oa + 10], b[ob + 10], f)
	k.tuck = lerpf(a[oa + 11], b[ob + 11], f)
	k.speed = lerpf(a[oa + 12], b[ob + 12], f)
	k.inner_lift = lerpf(a[oa + 13], b[ob + 13], f)
	k.inner_lift_side = a[oa + 14]
	k.ground_grad = Vector2(lerpf(a[oa + 15], b[ob + 15], f), lerpf(a[oa + 16], b[ob + 16], f))
	var gy := lerpf(a[oa + 17], b[ob + 17], f)
	if ki == 0:
		s.ground_y = gy
		s.hop_lift = lerpf(a[oa + 18], b[ob + 18], f)
		s.hop_roll = lerpf(a[oa + 19], b[ob + 19], f)
	else:
		s.field.karts[ki - 1].ground_y = gy
	k.slip_front = lerpf(a[oa + 20], b[ob + 20], f)
	k.slip_rear = lerpf(a[oa + 21], b[ob + 21], f)


func _apply_time(tt: float) -> void:
	var fi := clampf(tt * REC_HZ, 0.0, float(frames - 1))
	var i0 := int(floor(fi))
	var i1 := mini(i0 + 1, frames - 1)
	var f := fi - float(i0)
	for ki in n_karts:
		_apply(ki, rec, (i0 * n_karts + ki) * STRIDE, rec, (i1 * n_karts + ki) * STRIDE, f)


# ------------------------------------------------------------------ playback

func begin(from: String, start_at := -1.0) -> bool:
	if active or frames < 10 or n_karts != _karts().size():
		return false
	came_from = from
	saved = PackedFloat32Array()
	for i in n_karts:
		_write(saved, i)
	active = true
	visible = true
	paused = false
	speed_i = 2
	locked = -1
	focus = 0
	t = maxf(0.0, seconds() - LAST_SECONDS) if from == "pause" else 0.0
	if start_at >= 0.0:
		t = minf(start_at, seconds())
	rng.seed = 20261205
	shot = 0
	shot_t = 0.0
	shot_started = false
	if game.tyre_sound != null:
		_muted_tyres = true
		game.tyre_sound.player.stream_paused = true
	for n in game.hidden_in_pov:
		n.visible = true
	game.cam.near = 0.05
	game.menu_apply_hud()
	_apply_time(t)
	return true


func end() -> void:
	if not active:
		return
	active = false
	visible = false
	if saved.size() == n_karts * STRIDE:
		for i in n_karts:
			_apply(i, saved, i * STRIDE, saved, i * STRIDE, 0.0)
	if _muted_tyres and game.tyre_sound != null:
		game.tyre_sound.player.stream_paused = game.tyre_sound.muted
	_muted_tyres = false
	game.cam.h_offset = 0.0
	game.cam.v_offset = 0.0
	game.chase_ready = false
	game.menu_apply_hud()
	game._pose_kart(0.0)
	game._update_camera(0.0, true)
	if came_from == "pause":
		game.menu.open("pause")


## Moves the replay clock and writes the karts' states. Called every rendered frame while active.
func update(delta: float) -> void:
	if not active:
		return
	if not paused:
		t += delta * float(SPEEDS[speed_i])
		if t >= seconds() - 1.0 / REC_HZ:
			t = maxf(0.0, seconds() - 1.0 / REC_HZ)
			paused = true
	_apply_time(t)
	_camera(delta)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not active:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	var handled := true
	match k.physical_keycode:
		KEY_ESCAPE, KEY_P, KEY_BACKSPACE:
			if not k.echo:
				end()
		KEY_SPACE:
			if not k.echo:
				if t >= seconds() - 0.1 and paused:
					t = 0.0
				paused = not paused
		KEY_LEFT:
			t = maxf(0.0, t - 5.0)
		KEY_RIGHT:
			t = minf(seconds(), t + 5.0)
		KEY_UP:
			if not k.echo:
				speed_i = mini(speed_i + 1, SPEEDS.size() - 1)
		KEY_DOWN:
			if not k.echo:
				speed_i = maxi(speed_i - 1, 0)
		KEY_TAB:
			if not k.echo:
				focus = (focus + 1) % n_karts
				shot_started = false
		KEY_0, KEY_C:
			if not k.echo:
				locked = -1
				_next_shot()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			if not k.echo:
				locked = int(k.physical_keycode - KEY_1)
				shot = locked
				shot_t = 0.0
				shot_started = false
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ the director

func _focus_pose() -> Dictionary:
	var k: KartPhysics = _karts()[focus]
	var gy: float = game.session.ground_y if focus == 0 else game.session.field.karts[focus - 1].ground_y
	var h := k.heading
	return {"pos": Vector3(k.position.x, gy, k.position.y), "fwd": Vector3(cos(h), 0.0, sin(h)), "right": Vector3(-sin(h), 0.0, cos(h)),
		"speed": k.speed, "h": h}


func _next_shot() -> void:
	var weights := [3.0, 1.6, 1.6, 1.4, 2.2, 2.2]
	var total := 0.0
	for i in weights.size():
		if i != shot:
			total += weights[i]
	var r := rng.randf() * total
	for i in weights.size():
		if i == shot:
			continue
		r -= weights[i]
		if r <= 0.0:
			shot = i
			break
	shot_t = 0.0
	shot_started = false
	shot_side = 1.0 if rng.randf() < 0.5 else -1.0


func _start_shot(p: Dictionary) -> void:
	var pos: Vector3 = p["pos"]
	var fwd: Vector3 = p["fwd"]
	var right: Vector3 = p["right"]
	var spd: float = p["speed"]
	match shot:
		0:   # TV pan: fixed beside the track ahead of the kart, zooming and turning to follow it
			shot_pos = pos + fwd * clampf(spd * 2.4, 14.0, 42.0) + right * shot_side * (6.5 + rng.randf() * 2.0) + Vector3.UP * 1.5
		4:   # low front: fixed just ahead of the kart and close to the ground
			shot_pos = pos + fwd * clampf(spd * 0.7, 10.0, 18.0) + right * shot_side * 2.0 + Vector3.UP * 0.3
	if shot == 0 or shot == 4:
		cam_pos = shot_pos
		cam_aim = pos + Vector3.UP * 0.4
	shot_started = true


func _camera(delta: float) -> void:
	var p := _focus_pose()
	var pos: Vector3 = p["pos"]
	var fwd: Vector3 = p["fwd"]
	var right: Vector3 = p["right"]
	var spd: float = p["speed"]
	if locked < 0:
		shot_t += delta * (0.0 if paused else float(SPEEDS[speed_i]))
		var passed := false
		if shot_started and (shot == 0 or shot == 4):
			passed = (pos - shot_pos).dot(fwd) > (22.0 if shot == 0 else 1.5)
		if shot_t > float(SHOT_LEN[shot]) or passed:
			_next_shot()
	elif shot_started and (shot == 0 or shot == 4) and (pos - shot_pos).dot(fwd) > (22.0 if shot == 0 else 1.5):
		shot_started = false
		shot_t = 0.0
	if not shot_started:
		_start_shot(p)
	var goal_pos := cam_pos
	var goal_aim := pos + Vector3.UP * 0.35
	var goal_fov := 62.0
	var pos_rate := 8.0
	var aim_rate := 10.0
	match shot:
		0:
			goal_pos = shot_pos
			var dist := maxf(shot_pos.distance_to(pos), 4.0)
			goal_fov = clampf(rad_to_deg(2.0 * atan(2.4 / dist)), 12.0, 50.0)
			pos_rate = 100.0
			aim_rate = 9.0
		1:
			goal_pos = pos - fwd * 3.0 + Vector3.UP * 0.75
			goal_aim = pos + fwd * 4.0 + Vector3.UP * 0.3
			goal_fov = 64.0 + clampf(spd / 28.0, 0.0, 1.0) * 10.0
			pos_rate = 6.0
			aim_rate = 7.0
		2:
			goal_pos = pos + fwd * 0.45 + Vector3.UP * 0.64
			goal_aim = goal_pos + fwd * 6.0 - Vector3.UP * 1.5
			goal_fov = 80.0
			pos_rate = 100.0
			aim_rate = 100.0
		3:
			var ang := shot_t * 0.2 + 0.8
			goal_pos = pos + (-fwd * cos(ang) + right * sin(ang)) * 22.0 + Vector3.UP * 26.0
			goal_aim = pos + fwd * 5.0
			goal_fov = 48.0
			pos_rate = 3.0
			aim_rate = 6.0
		4:
			goal_pos = shot_pos
			goal_aim = pos + Vector3.UP * 0.25
			goal_fov = clampf(rad_to_deg(2.0 * atan(1.6 / maxf(shot_pos.distance_to(pos), 2.0))), 30.0, 75.0)
			pos_rate = 100.0
			aim_rate = 14.0
		5:
			goal_pos = pos + right * shot_side * 2.5 + fwd * (1.2 * sin(shot_t * 0.7)) + Vector3.UP * 0.7
			goal_aim = pos + fwd * 0.5 + Vector3.UP * 0.35
			goal_fov = 60.0
			pos_rate = 9.0
			aim_rate = 12.0
	cam_pos = cam_pos.lerp(goal_pos, 1.0 - exp(-pos_rate * delta))
	cam_aim = cam_aim.lerp(goal_aim, 1.0 - exp(-aim_rate * delta))
	cam_fov = lerpf(cam_fov, goal_fov, 1.0 - exp(-6.0 * delta))
	var cam: Camera3D = game.cam
	cam.position = cam_pos
	if cam_pos.distance_to(cam_aim) > 0.05:
		cam.look_at(cam_aim, Vector3.UP)
	cam.fov = cam_fov
	cam.h_offset = 0.0
	cam.v_offset = 0.0
	if game.speed_vignette != null:
		var sm := game.speed_vignette.material as ShaderMaterial
		sm.set_shader_parameter("amount", 0.28)
		sm.set_shader_parameter("grain", 0.06)


# ------------------------------------------------------------------ overlay

func _focus_name() -> String:
	if focus == 0:
		return "YOU"
	return str(game.session.field.karts[focus - 1].display_name)


func _draw() -> void:
	if not active:
		return
	var vs := get_viewport_rect().size
	var font := ThemeDB.fallback_font
	var bar := vs.y * 0.085
	draw_rect(Rect2(0, 0, vs.x, bar), Color(0, 0, 0))
	draw_rect(Rect2(0, vs.y - bar, vs.x, bar), Color(0, 0, 0))
	# REPLAY tag
	draw_circle(Vector2(34, bar * 0.5), 7.0, Color(0.95, 0.12, 0.12) if int(Time.get_ticks_msec() / 500) % 2 == 0 else Color(0.5, 0.05, 0.05))
	draw_string(font, Vector2(52, bar * 0.5 + 8.0), "REPLAY", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 1, 1))
	var cam_name: String = SHOT_NAMES[shot] + ("  (locked)" if locked >= 0 else "  (auto)")
	draw_string(font, Vector2(vs.x - 400, bar * 0.5 + 7.0), "CAMERA  " + cam_name, HORIZONTAL_ALIGNMENT_RIGHT, 380, 18, Color(0.85, 0.88, 0.95))
	# Lower third: who we are watching
	var k: KartPhysics = _karts()[focus]
	var kmh := "%d km/h" % roundi(k.speed * 3.6)
	var lt := Rect2(40, vs.y - bar - 86, 330, 62)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.72)
	sb.border_width_left = 5
	sb.border_color = Color(0.9, 0.07, 0.1)
	draw_style_box(sb, lt)
	draw_string(font, Vector2(lt.position.x + 18, lt.position.y + 30), _focus_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 1, 1))
	draw_string(font, Vector2(lt.position.x + 18, lt.position.y + 52), kmh, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.75, 0.8, 0.9))
	# Timeline and keys in the bottom bar
	var total := maxf(seconds(), 0.01)
	var x0 := 40.0
	var w := vs.x - 80.0
	var y := vs.y - bar * 0.62
	draw_rect(Rect2(x0, y, w, 5), Color(1, 1, 1, 0.18))
	draw_rect(Rect2(x0, y, w * clampf(t / total, 0.0, 1.0), 5), Color(0.95, 0.12, 0.14))
	draw_circle(Vector2(x0 + w * clampf(t / total, 0.0, 1.0), y + 2.5), 7.0, Color(1, 1, 1))
	var state := "PAUSED   " if paused else ("%sx   " % str(SPEEDS[speed_i]))
	draw_string(font, Vector2(x0, vs.y - bar * 0.18), "%s%s / %s     Space pause   Left / Right skip 5 s   Up / Down speed   1-6 camera, 0 auto   Tab driver   Esc exit" % [state, _mmss(t), _mmss(total)], HORIZONTAL_ALIGNMENT_LEFT, w, 15, Color(0.8, 0.84, 0.92))


static func _mmss(s: float) -> String:
	var m := int(s / 60.0)
	return "%d:%02d" % [m, int(s) - m * 60]


func lock_shot(i: int) -> void:
	locked = i
	shot = i
	shot_t = 0.0
	shot_started = false
