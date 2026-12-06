# Loaded with preload() (no class_name).
extends Control
## The everyday player HUD for the photoreal look: speed and rev bar at the bottom centre, lap times at the top left,
## and a short "how to drive" hint for the first seconds of a session. The developer text block (Settings > Telemetry)
## replaces none of this; it is just off by default now. The arcade look has its own readouts, so this hides there.

var game = null            # main3d
var hint_left := 12.0      # seconds the controls hint stays up; any pedal or steering input fades it sooner
var _warm := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


static func fmt_time(t: float) -> String:
	if t < 0.0:
		return "--:--.---"
	var m := int(t / 60.0)
	return "%d:%06.3f" % [m, t - m * 60.0]


func _process(delta: float) -> void:
	if game == null:
		return
	var s = game.session
	if hint_left > 0.0 and (s.in_throttle > 0.05 or absf(s.in_steer) > 0.05):
		_warm += delta
		if _warm > 3.0:
			hint_left = minf(hint_left, 1.0)
	hint_left = maxf(0.0, hint_left - delta * (1.0 if _warm > 0.0 else 0.0))
	queue_redraw()


func _panel(r: Rect2, a := 0.5) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, a)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(1)
	sb.border_color = Color(1, 1, 1, 0.14)
	draw_style_box(sb, r)


func _draw() -> void:
	if game == null or game.style == 1 or (game.menu != null and game.menu.visible):
		return
	var s = game.session
	var font := ThemeDB.fallback_font
	var vs := get_viewport_rect().size
	var white := Color(0.96, 0.97, 1.0)
	var muted := Color(0.66, 0.70, 0.78)
	var red := Color(0.95, 0.12, 0.14)
	# Speed and revs
	var cx := vs.x * 0.5
	var by := vs.y - 24.0
	_panel(Rect2(cx - 120.0, by - 78.0, 240.0, 74.0))
	var kmh := "%d" % roundi(s.kart.speed * 3.6)
	draw_string(font, Vector2(cx - 120.0, by - 24.0), kmh, HORIZONTAL_ALIGNMENT_CENTER, 240.0, 46, white)
	draw_string(font, Vector2(cx + 12.0 + 26.0 * kmh.length() * 0.5, by - 28.0), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	var rpm_frac := clampf(s.kart.rpm / (s.kart.rev_limit - 800.0), 0.0, 1.0)
	draw_rect(Rect2(cx - 100.0, by - 14.0, 200.0, 5.0), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(cx - 100.0, by - 14.0, 200.0 * rpm_frac, 5.0), red if rpm_frac > 0.85 else white)
	# Lap times
	_panel(Rect2(16.0, 14.0, 250.0, 104.0))
	var lap_txt := ("LAP %d/%d" % [mini(s.race_lap_count + 1, s.race_laps), s.race_laps]) if s.race_laps > 0 else ("LAP %d" % (s.laps + 1))
	draw_string(font, Vector2(30.0, 40.0), lap_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, muted)
	draw_string(font, Vector2(30.0, 74.0), fmt_time(s.lap_time), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, white)
	draw_string(font, Vector2(30.0, 98.0), "LAST " + fmt_time(s.last_lap), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	draw_string(font, Vector2(30.0, 114.0), "BEST " + fmt_time(s.best_lap), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.78, 0.55, 1.0) if s.best_lap > 0.0 else muted)
	# Weather: track state, tyre, and how much grip the tyre has right now
	var wx = s.weather
	if wx.wetness > 0.02 or s.player_compound == 1:
		var g := roundi(100.0 * wx.grip(s.player_compound, s.water_here))
		var wtxt: String = wx.describe() + "   " + ("WET TYRES" if s.player_compound == 1 else "SLICKS") + "   GRIP %d%%" % g
		var wcol := Color(0.55, 0.78, 1.0) if g >= 70 else Color(1.0, 0.62, 0.25)
		draw_string(font, Vector2(30.0, 136.0), wtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, wcol)
	# Status flags
	var flags: Array = []
	if s.ai_enabled:
		flags.append("AI DRIVING")
	if s.marble_under > 0.1:
		flags.append("MARBLES")
	if s.kart.draft > 0.04:
		flags.append("TOW")
	if flags.size() > 0:
		draw_string(font, Vector2(cx - 120.0, by - 88.0), "   ".join(flags), HORIZONTAL_ALIGNMENT_CENTER, 240.0, 14, Color(1.0, 0.82, 0.2))
	# First-seconds hint
	if hint_left > 0.0 and not s.ai_enabled:
		var a := clampf(hint_left, 0.0, 1.0)
		var w := 560.0
		var r := Rect2(cx - w * 0.5, vs.y * 0.30, w, 86.0)
		_panel(r, 0.62 * a)
		draw_string(font, Vector2(r.position.x, r.position.y + 32.0), "W throttle    S brake    A / D steer", HORIZONTAL_ALIGNMENT_CENTER, w, 22, Color(1, 1, 1, a))
		draw_string(font, Vector2(r.position.x, r.position.y + 62.0), "Shift tuck    C camera    R reset    Esc menu", HORIZONTAL_ALIGNMENT_CENTER, w, 18, Color(0.8, 0.84, 0.9, a))
