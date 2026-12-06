# Loaded with preload() (no class_name).
extends CanvasLayer
## Main menu (shown once on launch) and pause menu (Esc or P), one set of screens for both.
## Screens: main list, Setup (track, handling, look, camera, quality, assists), Controls, Settings.
## The colours follow the Look setting, so the menu suits both the photoreal and the arcade game.
## It only calls a few methods on main3d (menu_* at the bottom of main3d.gd) and never touches the physics itself.

const Settings := preload("res://scripts/game_settings.gd")
const TrackMap := preload("res://scripts/track_map.gd")
const SeasonScreens := preload("res://scripts/season_screens.gd")

const HANDLING_INFO := {
	"forgiving": "Understeery and easy to hold at pace. Dull on lift-off. The best way to learn a track.",
	"balanced": "In between. Rotates a little on lift-off and braking. The default.",
	"lively": "Most rotation on lift-off and braking. The hardest to hold at pace, and the most like a real kart on the limit.",
}
const LOOK_INFO := [
	"Photoreal: overcast Silverstone, matched to onboard video. Realistic handling.",
	"Arcade: bright, bold and cartoony (Karting Superstars style) with a little extra grip.",
]
const CAM_INFO := ["Chase: behind and above the kart", "Behind head: just over the driver's shoulder", "Driver view: from the helmet", "Nose: low, from the front of the kart"]
const KEYS := [
	["Throttle", "W / Up", "A button / right trigger"],
	["Brake", "S / Down", "B button / left trigger"],
	["Steer", "A D / Left Right", "Left or right stick"],
	["Reset to the line", "R", "Y"],
	["Change camera", "C", "X"],
	["Tuck (duck your head on the straights)", "Left Shift (hold)", "D-pad down (hold)"],
	["Handling preset", "F1", "Left bumper"],
	["Next track", "F3", "Right bumper"],
	["Assists on / off", "F5", "Start"],
	["Photoreal / arcade look", "F6", ""],
	["Quality: full, balanced, light", "F7", ""],
	["AI drives the kart", "F8", ""],
	["Mute sound", "M", ""],
	["2D view", "F4", "Back"],
	["Pause menu", "Esc or P", "Guide / Xbox button"],
]

var game = null          # main3d
var mode := "main"       # "main" or "pause"
var screen := "root"
var tracks: Array = []   # [{name, length, track: TrackData}]
var panel_holder: Control
var dim: ColorRect
var title_box: VBoxContainer
var content: VBoxContainer
var side: PanelContainer
var side_map: Control
var side_title: Label
var side_text: Label
var theme_ref := Theme.new()
var pal := {}
var orbit := 0.0
var _first_focus: Control = null
var _screens_built := false
var scroll: ScrollContainer


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not InputMap.has_action("pause"):
		InputMap.add_action("pause")
		for k in [KEY_ESCAPE, KEY_P]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event("pause", ev)
		var jb := InputEventJoypadButton.new()
		jb.button_index = JOY_BUTTON_GUIDE
		InputMap.action_add_event("pause", jb)
	for i in game.session.TRACK_PATHS.size():
		var t := TrackData.new()
		if t.load_json(game.session.TRACK_PATHS[i]):
			tracks.append({"name": t.track_name.get_slice(" (", 0), "length": t.length, "track": t, "index": i})
	visible = false


func is_open() -> bool:
	return visible


## Opens the menu. mode "main" = launch menu (orbiting camera, Race button), "pause" = in-race menu.
func open(new_mode: String) -> void:
	mode = new_mode
	screen = "root"
	visible = true
	game.get_tree().paused = true
	game.menu_apply_hud()
	_rebuild()


func close() -> void:
	visible = false
	game.get_tree().paused = false
	game.menu_apply_hud()
	game.menu_closed()


func _input(event: InputEvent) -> void:
	if game.replay != null and game.replay.active:
		return
	if event.is_action_pressed("pause") and not event.is_echo():
		get_viewport().set_input_as_handled()
		if not visible:
			open("pause")
		elif screen != "root":
			_goto("root")
		elif mode == "pause":
			close()
		return
	if visible and event.is_action_pressed("ui_cancel") and screen != "root":
		get_viewport().set_input_as_handled()
		_goto("root")


func _process(delta: float) -> void:
	if visible and mode == "main" and game != null:
		orbit += delta * 0.12
		var c: Vector3 = game.kart_node.global_position
		game.cam.fov = 48.0
		game.cam.global_position = c + Vector3(cos(orbit) * 4.2, 1.5, sin(orbit) * 4.2)
		game.cam.look_at(c + Vector3(0, 0.35, 0))


# ------------------------------------------------------------------ theme

func _palette() -> Dictionary:
	if game.style == 1:
		return {"dim": Color(0.12, 0.05, 0.26, 0.55), "panel": Color(0.24, 0.13, 0.48, 0.95), "panel2": Color(0.30, 0.18, 0.58, 1.0),
				"accent": Color(1.0, 0.82, 0.12), "accent_text": Color(0.16, 0.07, 0.30), "text": Color(1, 1, 1), "muted": Color(0.80, 0.74, 0.96),
				"radius": 14, "bar": 0, "border": 3, "outline": Color(0.08, 0.03, 0.18)}
	return {"dim": Color(0.02, 0.03, 0.05, 0.62), "panel": Color(0.06, 0.07, 0.09, 0.90), "panel2": Color(0.11, 0.12, 0.15, 0.95),
			"accent": Color(0.90, 0.07, 0.10), "accent_text": Color(1, 1, 1), "text": Color(0.95, 0.96, 0.98), "muted": Color(0.62, 0.66, 0.72),
			"radius": 2, "bar": 5, "border": 0, "outline": Color(0, 0, 0)}


func _box(col: Color, bar := false, border := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(pal["radius"]))
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	if bar and int(pal["bar"]) > 0:
		sb.border_width_left = int(pal["bar"])
		sb.border_color = pal["accent"]
	if border and int(pal["border"]) > 0:
		sb.set_border_width_all(int(pal["border"]))
		sb.border_color = pal["accent"]
	return sb


func _style_button(b: Button) -> void:
	var accent: Color = pal["accent"]
	b.add_theme_stylebox_override("normal", _box(Color(pal["panel"].r, pal["panel"].g, pal["panel"].b, 0.78)))
	b.add_theme_stylebox_override("hover", _box(pal["panel2"], true))
	b.add_theme_stylebox_override("focus", _box(pal["panel2"], true, true))
	b.add_theme_stylebox_override("pressed", _box(accent))
	b.add_theme_stylebox_override("disabled", _box(Color(pal["panel"].r, pal["panel"].g, pal["panel"].b, 0.4)))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(c, pal["text"])
	b.add_theme_color_override("font_pressed_color", pal["accent_text"])
	b.add_theme_color_override("font_disabled_color", pal["muted"])
	b.add_theme_font_size_override("font_size", 22)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT


func _label(text: String, size: int, col: Color, bold_outline := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if bold_outline:
		l.add_theme_color_override("font_outline_color", pal["outline"])
		l.add_theme_constant_override("outline_size", 10 if game.style == 1 else 4)
	return l


# ------------------------------------------------------------------ layout

func _rebuild() -> void:
	pal = _palette()
	for c in get_children():
		c.queue_free()
	_first_focus = null
	dim = ColorRect.new()
	dim.color = pal["dim"]
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	# Left: title and the screen's list. Right: info card.
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + s, 40)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 48)
	margin.add_child(row)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(520, 0)
	left.add_theme_constant_override("separation", 6)
	row.add_child(left)
	var big := _label("KART GAME", 56, pal["text"], true)
	left.add_child(big)
	var in_season: bool = screen in ["season", "standings", "calendar", "season_new"]
	var sub := _label(("Season  -  Club 100 North 2027" if in_season else "%s  -  Club 100 Junior" % _track_name()), 22, pal["accent"] if game.style == 0 else pal["accent"], true)
	left.add_child(sub)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 14)
	left.add_child(sp)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	# The list scrolls (and follows the focused row), so long screens such as Setup and Controls never run off a 720p window.
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	scroll.add_child(content)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(right)
	side = PanelContainer.new()
	side.add_theme_stylebox_override("panel", _box(Color(pal["panel"].r, pal["panel"].g, pal["panel"].b, 0.88), false, true))
	side.custom_minimum_size = Vector2(0, 0)
	side.visible = false
	right.add_child(side)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	side.add_child(sv)
	side_title = _label("", 26, pal["text"])
	sv.add_child(side_title)
	var tm := TrackMap.new()
	tm.custom_minimum_size = Vector2(420, 280)
	tm.show_kart = false
	tm.arcade = game.style == 1
	sv.add_child(tm)
	side_map = tm
	side_text = _label("", 18, pal["muted"])
	side_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_text.custom_minimum_size = Vector2(420, 0)
	sv.add_child(side_text)
	var hint := _label("Up / Down to move   Enter to choose   Left / Right to change   Esc to go back", 15, pal["muted"])
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position = Vector2(40, get_viewport().get_visible_rect().size.y - 30.0)
	add_child(hint)
	_show_screen()


func _track_name() -> String:
	return str(game.session.track.track_name).get_slice(" (", 0)


func _goto(s: String) -> void:
	screen = s
	_rebuild()


func _show_screen() -> void:
	for c in content.get_children():
		c.queue_free()
	_first_focus = null
	match screen:
		"root": _screen_root()
		"setup": _screen_setup()
		"controls": _screen_controls()
		"settings": _screen_settings()
		"season", "standings", "calendar", "season_new": SeasonScreens.build(self, screen)
	if _first_focus != null:
		_first_focus.grab_focus.call_deferred()
	if scroll != null and screen == "controls":
		_scroll_to_top.call_deferred()   # the key list reads from the top, not from the Back button


func _btn(text: String, cb: Callable, focus_first := false) -> Button:
	var b := Button.new()
	b.text = text
	_style_button(b)
	b.pressed.connect(cb)
	content.add_child(b)
	if focus_first or _first_focus == null:
		_first_focus = b
	return b


func _heading(text: String) -> void:
	var l := _label(text, 26, pal["text"], true)
	content.add_child(l)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 6)
	content.add_child(sp)


func _spacer(h := 10) -> void:
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, h)
	content.add_child(sp)


# ------------------------------------------------------------------ screens

func _screen_root() -> void:
	if mode == "main":
		_btn("RACE", _on_race, true)
		_btn("SEASON", _goto.bind("season"))
		_btn("SETUP", _goto.bind("setup"))
		_btn("CONTROLS", _goto.bind("controls"))
		_btn("SETTINGS", _goto.bind("settings"))
		_spacer()
		_btn("QUIT", _on_quit)
	else:
		_btn("RESUME", close, true)
		_btn("RESTART LAP", _on_restart)
		_btn("WATCH REPLAY", _on_replay)
		_btn("SETUP", _goto.bind("setup"))
		_btn("CONTROLS", _goto.bind("controls"))
		_btn("SETTINGS", _goto.bind("settings"))
		_spacer()
		_btn("MAIN MENU", _on_main_menu)
		_btn("QUIT GAME", _on_quit)


func _screen_setup() -> void:
	_heading("SETUP")
	var names: Array = []
	for t in tracks:
		names.append(t["name"])
	_selector("Track", names, game.session.track_index, "track")
	var cfg: Dictionary = game.session.field_cfg
	_selector("Race", ["Free practice", "3 laps", "5 laps", "8 laps", "10 laps"], game.session.RACE_LAP_CHOICES.find(game.session.race_laps), "race_laps")
	_selector("Opponents", ["None", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"], int(cfg["count"]), "ai_count")
	_selector("AI pace", ["Rookie", "Club", "Fast", "Pro"], int(cfg["level"]), "ai_level")
	_selector("Start", ["Front", "Middle", "Back"], int(cfg["start"]), "ai_start")
	_selector("Penalties", ["Off", "Lenient", "Club 100 strict"], game.session.penalty_mode, "penalties")
	_selector("Weather", ["Dry", "Damp", "Wet (raining)", "Drying (starts wet)"], game.session.weather_mode, "weather")
	_selector("Sky", ["Auto", "Sunny", "Overcast", "Rain"], game.session.sky_choice, "sky")
	_selector("Tyres", ["Auto", "Dry (slicks)", "Wet (rain tyres)"], game.session.tyre_choice, "tyres")
	_selector("Handling", ["Forgiving", "Balanced", "Lively"], game.session.PRESETS.find(game.kart.preset_name), "handling")
	_selector("Kart", _kart_names(), _kart_index(), "kart")
	_selector("Look", ["Photoreal", "Arcade"], game.style, "look")
	_selector("Camera", ["Chase", "Behind head", "Driver view", "Nose"], game.cam_mode, "camera")
	_selector("Quality", ["Full", "Balanced", "Light"], game.quality, "quality")
	_selector("Assists", ["Off", "On"], 1 if game.session.assists_on() else 0, "assists")
	_spacer()
	_btn("BACK", _goto.bind("root"))
	_update_side("track")


## Kart selector: "Venue kart" (the track's own) then every KartProfiles profile.
func _kart_names() -> Array:
	var tp: String = game.session.track.kart_profile if game.session.track != null else ""
	var n: Array = ["Venue kart: " + KartProfiles.short_name(tp if KartProfiles.PROFILES.has(tp) else KartProfiles.DEFAULT_ID)]
	for id in KartProfiles.ids():
		n.append(KartProfiles.short_name(id))
	return n


func _kart_index() -> int:
	if game.session.kart_choice == "auto":
		return 0
	return 1 + KartProfiles.ids().find(game.session.kart_choice)


## Applies a changed selector row. i is the new option index.
func _apply(key: String, i: int) -> void:
	if key.begins_with("season_"):
		SeasonScreens.apply(self, key, i)
		return
	match key:
		"track":
			game.menu_select_track(tracks[i]["index"])
			Settings.values["track"] = tracks[i]["index"]
		"race_laps":
			Settings.values["race_laps"] = i
			game.menu_set_race(i)
		"ai_count", "ai_level", "ai_start":
			var c: Dictionary = game.session.field_cfg
			var nv := {"count": int(c["count"]), "level": int(c["level"]), "start": int(c["start"])}
			nv[{"ai_count": "count", "ai_level": "level", "ai_start": "start"}[key]] = i
			Settings.values["ai_count"] = nv["count"]
			Settings.values["ai_level"] = nv["level"]
			Settings.values["ai_start"] = nv["start"]
			game.menu_set_field(nv["count"], nv["level"], nv["start"])
		"penalties":
			Settings.values["penalties"] = i
			game.menu_set_penalties(i)
		"weather", "sky", "tyres":
			var ws: Dictionary = {"weather": game.session.weather_mode, "sky": game.session.sky_choice, "tyres": game.session.tyre_choice}
			ws[key] = i
			Settings.values["weather"] = ws["weather"]
			Settings.values["sky"] = ws["sky"]
			Settings.values["tyres"] = ws["tyres"]
			game.menu_set_weather(ws["weather"], ws["sky"], ws["tyres"])
		"handling":
			game.menu_set_preset(game.session.PRESETS[i])
			Settings.values["preset"] = game.session.PRESETS[i]
		"kart":
			var choice: String = "auto" if i == 0 else KartProfiles.ids()[i - 1]
			game.menu_set_kart(choice)
			Settings.values["kart"] = choice
		"look":
			game._set_style(i)
			Settings.values["style"] = i
		"camera":
			game.menu_set_camera(i)
			Settings.values["camera"] = i
		"quality":
			game.quality = i
			game._apply_quality()
			Settings.values["quality"] = i
		"assists":
			if (i == 1) != game.session.assists_on():
				game.session.toggle_assists()
		"volume":
			Settings.values["volume"] = i
			Settings.apply_system(game.get_tree())
		"vol_engine", "vol_tyres", "vol_wind":
			Settings.values[key] = i
			game.menu_apply_mix()
		"sound":
			Settings.values["muted"] = i == 1
			game.menu_set_mute(i == 1)
			Settings.apply_system(game.get_tree())
		"display":
			Settings.values["fullscreen"] = i == 1
			Settings.apply_system(game.get_tree())
		"vsync":
			Settings.values["vsync"] = i == 1
			Settings.apply_system(game.get_tree())
		"scale":
			Settings.values["render_scale"] = i
			Settings.apply_system(game.get_tree())
		"map":
			Settings.values["map"] = i == 1
			game.menu_apply_hud()
		"telemetry":
			Settings.values["telemetry"] = i == 1
			game.menu_apply_hud()
	_changed()
	if key == "look":
		_rebuild.call_deferred()   # the look changes the menu's own colours
	else:
		_update_side(key)


func _screen_controls() -> void:
	_heading("CONTROLS")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 5)
	content.add_child(grid)
	for h in ["", "Keyboard", "Gamepad"]:
		grid.add_child(_label(h, 16, pal["accent"]))
	for r in KEYS:
		grid.add_child(_label(r[0], 19, pal["text"]))
		grid.add_child(_label(r[1], 19, pal["muted"]))
		grid.add_child(_label(r[2], 19, pal["muted"]))
	_spacer(14)
	_btn("BACK", _goto.bind("root"))
	var dev := "Last input used: %s" % game.session.input_device
	side.visible = true
	side_title.text = "INPUT"
	side_map.visible = false
	side_text.text = "%s\n\nA steering wheel or gamepad is picked up automatically. Plug it in and move it once.\n\nSteering, throttle and brake can be remapped later; for now the layout above is fixed." % dev


func _screen_settings() -> void:
	_heading("SETTINGS")
	_selector("Volume", ["0%", "10%", "20%", "30%", "40%", "50%", "60%", "70%", "80%", "90%", "100%"], int(Settings.values["volume"]), "volume")
	_selector("  Engine", ["0","1","2","3","4","5","6","7","8","9","10"], int(Settings.values["vol_engine"]), "vol_engine")
	_selector("  Tyres and surfaces", ["0","1","2","3","4","5","6","7","8","9","10"], int(Settings.values["vol_tyres"]), "vol_tyres")
	_selector("  Wind and drivetrain", ["0","1","2","3","4","5","6","7","8","9","10"], int(Settings.values["vol_wind"]), "vol_wind")
	_selector("Sound", ["On", "Muted"], 1 if Settings.values["muted"] else 0, "sound")
	_selector("Display", ["Windowed", "Fullscreen"], 1 if Settings.values["fullscreen"] else 0, "display")
	_selector("VSync", ["Off", "On"], 1 if Settings.values["vsync"] else 0, "vsync")
	_selector("Render scale", ["100%", "85%", "70%"], int(Settings.values["render_scale"]), "scale")
	_selector("Track map", ["Hidden", "Shown"], 1 if Settings.values["map"] else 0, "map")
	_selector("Telemetry text", ["Hidden", "Shown"], 1 if Settings.values["telemetry"] else 0, "telemetry")
	_spacer()
	_btn("BACK", _goto.bind("root"))
	side.visible = true
	side_title.text = "SETTINGS"
	side_map.visible = false
	side_text.text = "Settings are saved and kept next time.\n\nVolume is the master level; Engine, Tyres and Wind balance the mix underneath it (10 is as designed).\n\nRender scale draws the 3D picture at a lower resolution for a slower computer; the menus and map stay sharp.\n\nTelemetry text is the speed, rpm and lap block at the top left."


# ------------------------------------------------------------------ selector rows

## A row you change with Left / Right (or by clicking the arrows). options: Array of strings.
func _selector(label: String, options: Array, index: int, key: String) -> void:
	var row := PanelContainer.new()
	row.focus_mode = Control.FOCUS_ALL
	var normal := _box(Color(pal["panel"].r, pal["panel"].g, pal["panel"].b, 0.78))
	var focused := _box(pal["panel2"], true, true)
	row.add_theme_stylebox_override("panel", normal)
	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(hb)
	var name_l := _label(label.to_upper(), 22, pal["muted"])
	name_l.custom_minimum_size = Vector2(190, 0)
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(name_l)
	var left := Button.new()
	left.text = "<"
	var val := _label("", 24, pal["text"])
	val.custom_minimum_size = Vector2(190, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var right := Button.new()
	right.text = ">"
	for b in [left, right]:
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 26)
		b.add_theme_color_override("font_color", pal["accent"])
		b.add_theme_color_override("font_hover_color", pal["text"])
	hb.add_child(left)
	hb.add_child(val)
	hb.add_child(right)
	var state := {"i": index}
	var set_i := func(delta: int):
		state["i"] = posmod(int(state["i"]) + delta, options.size())
		val.text = str(options[state["i"]])
		_apply(key, state["i"])
	val.text = str(options[clampi(index, 0, options.size() - 1)])
	left.pressed.connect(func(): set_i.call(-1))
	right.pressed.connect(func(): set_i.call(1))
	row.gui_input.connect(func(e: InputEvent):
		if e.is_action_pressed("ui_left"):
			set_i.call(-1)
			row.accept_event()
		elif e.is_action_pressed("ui_right") or e.is_action_pressed("ui_accept"):
			set_i.call(1)
			row.accept_event())
	row.focus_entered.connect(func():
		row.add_theme_stylebox_override("panel", focused)
		name_l.add_theme_color_override("font_color", pal["text"])
		_update_side(key))
	row.focus_exited.connect(func():
		row.add_theme_stylebox_override("panel", normal)
		name_l.add_theme_color_override("font_color", pal["muted"]))
	content.add_child(row)
	if _first_focus == null:
		_first_focus = row


## Fills the right-hand card for whichever setup row has focus.
func _update_side(key: String) -> void:
	if side == null or screen == "controls":
		return
	if key.begins_with("season_"):
		SeasonScreens.hint(self, key)
		return
	side.visible = true
	side_map.visible = false
	match key:
		"track":
			side_map.visible = true
			var tr: TrackData = game.session.track
			side_map.set_track(tr)
			side_title.text = _track_name().to_upper()
			side_text.text = "Lap length %.0f m   Width %.0f m\n%s\n\nMore Club 100 circuits are on the way." % [tr.length, tr.width, "Hilly: real elevation" if tr.has_elevation() else "Flat"]
		"race_laps":
			side_title.text = "RACE: " + ("FREE PRACTICE" if game.session.race_laps == 0 else "%d LAPS" % game.session.race_laps)
			side_text.text = "Free practice never ends. A race ends with the chequered flag when you finish the last lap, and then the results screen shows the order, gaps and best laps.\n\nChanging this restarts the race."
		"ai_count":
			var n: int = int(game.session.field_cfg["count"])
			side_title.text = "OPPONENTS: " + ("NONE" if n == 0 else str(n))
			side_text.text = "Computer-driven karts on a Club 100 style grid. They have their own lines and pace, make the odd mistake, and bump and rub against you. Everyone waits for the lights.\n\nNone = a free practice lap with the track to yourself."
		"ai_level":
			side_title.text = "AI PACE: " + ["ROOKIE", "CLUB", "FAST", "PRO"][int(game.session.field_cfg["level"])]
			side_text.text = ["Slowest of the field is a long way back. Good for learning to overtake.", "A mixed grid of club racers. A fair race for a decent lap.", "The front of the field is close to the fastest lap the AI can drive.", "Everyone is at the limit of the AI driver. Expect to work for every place."][int(game.session.field_cfg["level"])] + "\n\nEach kart still varies a little from lap to lap."
		"ai_start":
			side_title.text = "START: " + ["FRONT", "MIDDLE", "BACK"][int(game.session.field_cfg["start"])]
			side_text.text = "Where you line up. The grid has two columns, staggered, like the painted slots on the main straight."
		"weather":
			side_title.text = "WEATHER"
			side_text.text = "Dry: the normal track.\nDamp: a thin film of water, about a fifth less grip on slicks; the racing line dries as cars run.\nWet: raining, standing puddles off the line, slicks lose about 60% of their grip and aquaplane in puddles; wet tyres keep about 60%.\nDrying: starts wet, the rain stops and the track dries over about nine minutes, the racing line first. The AI changes tyres when it is dry enough.\n\nAll grip numbers are estimates, no kart wet-grip data is published. Changing this restarts the race."
		"sky":
			side_title.text = "SKY"
			side_text.text = "Auto follows the weather: overcast (like the onboard footage) when dry, rain clouds when it is raining. Sunny and Overcast can be picked for any track condition, so a drying track can be sunny.\n\nRain on the lens shows in the driver and nose views, not the chase view."
		"tyres":
			side_title.text = "TYRES"
			side_text.text = "Auto fits the tyre that suits the conditions at the start (wets from about a third wet). Dry slicks are fast and sharp on a dry track but dangerous in the wet. Wet tyres are softer and grooved: about 20% less grip than slicks on a dry track, and they overheat and wear fast there. There is no pit stop yet, so pick for the whole race.\n\nThe Club 100 wet tyre is not confirmed: this is a generic wet kart tyre."
		"penalties":
			side_title.text = "PENALTIES: " + ["OFF", "LENIENT", "CLUB 100 STRICT"][game.session.penalty_mode]
			side_text.text = ["No flags and no penalties. Drive however you like.", "Warnings are generous (4 track-limit warnings, contact only counts when it runs someone off or stops them) and penalties are smaller. Good for learning.", "Based on the Club 100 rules. Track limits: 2 warnings (black and white flag), then 2 places each time. Contact: warnings, then 4 places for running someone wide or gaining a place by contact, 6 for stopping them, 10 s for a second offence. Blocking (changing direction more than once on a straight) and jump starts cost seconds. AI karts are judged the same way."][game.session.penalty_mode] + "\n\nOnly applies in races, not free practice. Changing this restarts the race."
		"handling":
			side_title.text = "HANDLING: " + game.kart.preset_name.to_upper()
			side_text.text = HANDLING_INFO[game.kart.preset_name]
		"kart":
			var kid: String = game.session.kart.profile_id
			side_title.text = "KART: " + KartProfiles.short_name(kid).to_upper()
			side_text.text = str(KartProfiles.PROFILES[kid].get("info", "")) + "\n\nVenue kart picks the kart this circuit really uses. Changing this restarts the race."
		"look":
			side_title.text = "LOOK: " + ["PHOTOREAL", "ARCADE"][game.style]
			side_text.text = LOOK_INFO[game.style]
		"camera":
			side_title.text = "CAMERA"
			side_text.text = CAM_INFO[game.cam_mode]
		"quality":
			side_title.text = "QUALITY"
			side_text.text = "Balanced turns off ambient occlusion (the soft shading in tight spots), which costs a lot on laptop graphics. Light also drops tree shadows, glow and shadow detail."
		"assists":
			side_title.text = "ASSISTS"
			side_text.text = "Steering help for keyboard and gamepad. Also on F5 in the race."
		_:
			side_title.text = key.to_upper()
			side_text.text = ""


func _changed() -> void:
	Settings.save_file()


# ------------------------------------------------------------------ actions

func _on_race() -> void:
	game.season_flow.deactivate(game.session)
	game.menu_start_race()
	close()


func _on_restart() -> void:
	game.menu_restart()
	close()


func _on_main_menu() -> void:
	game.menu_restart()
	open("main")


func _on_quit() -> void:
	game.get_tree().quit()


func _scroll_to_top() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if scroll != null and is_instance_valid(scroll):
		scroll.scroll_vertical = 0


func _on_replay() -> void:
	if game.replay == null or not game.replay.can_replay():
		return
	close()
	game.replay.begin("pause")
