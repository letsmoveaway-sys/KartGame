# Loaded with preload() (no class_name).
extends Control
## Chequered flag banner, then the race results: positions, race time, gap to the winner and best laps, with Restart and
## Main menu buttons. Opponents that are still racing show "racing" and fill in live as they finish.
## main3d calls show_flag(position) when the player finishes and refresh() ~10 times a second while this is visible.

signal restart_pressed
signal menu_pressed
signal continue_pressed   # season mode: store this session and go back to the season screen
signal replay_pressed
signal replay_at(seconds)   # a penalty row's WATCH button: seconds into the recording

const FLAG_TIME := 2.8
var game
var state := "hidden"            # hidden, flag, panel
var clock := 0.0
var flag_pos := 1
var rows: Array = []
var arcade := false
var panel: PanelContainer
var table: GridContainer
var pen_box: VBoxContainer
var _pen_n := -1
var title: Label
var btn_restart: Button
var btn_menu: Button
var btn_continue: Button
var season_info: Dictionary = {}   # season mode: {title, points {id: pts}, by_best, scores}; empty = a plain race
var btn_replay: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	panel = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	title = Label.new()
	title.add_theme_font_size_override("font_size", 34)
	vb.add_child(title)
	table = GridContainer.new()
	table.columns = 7
	table.add_theme_constant_override("h_separation", 22)
	table.add_theme_constant_override("v_separation", 3)
	vb.add_child(table)
	pen_box = VBoxContainer.new()
	pen_box.add_theme_constant_override("separation", 2)
	vb.add_child(pen_box)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_restart = Button.new()
	btn_restart.text = "RESTART RACE"
	btn_menu = Button.new()
	btn_menu.text = "MAIN MENU"
	btn_replay = Button.new()
	btn_replay.text = "WATCH REPLAY"
	btn_continue = Button.new()
	btn_continue.text = "CONTINUE"
	btn_continue.visible = false
	for b in [btn_continue, btn_restart, btn_replay, btn_menu]:
		b.custom_minimum_size = Vector2(190, 46)
		b.add_theme_font_size_override("font_size", 20)
		hb.add_child(b)
	vb.add_child(hb)
	btn_restart.pressed.connect(func(): restart_pressed.emit())
	btn_menu.pressed.connect(func(): menu_pressed.emit())
	btn_continue.pressed.connect(func(): continue_pressed.emit())
	btn_replay.pressed.connect(func(): replay_pressed.emit())
	panel.visible = false
	add_child(panel)


func hide_all() -> void:
	_pen_n = -1
	state = "hidden"
	visible = false
	panel.visible = false


func show_flag(pos: int, p_arcade: bool) -> void:
	state = "flag"
	clock = 0.0
	flag_pos = pos
	arcade = p_arcade
	visible = true
	panel.visible = false
	queue_redraw()


func _process(delta: float) -> void:
	if state == "flag":
		clock += delta
		if clock >= FLAG_TIME:
			state = "panel"
			_style_panel()
			panel.visible = true
			_season_buttons()
			(btn_continue if btn_continue.visible else btn_restart).grab_focus()
		queue_redraw()


func _style_panel() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.20, 0.11, 0.42, 0.92) if arcade else Color(0.03, 0.04, 0.06, 0.88)
	sb.set_corner_radius_all(18 if arcade else 6)
	sb.set_border_width_all(3 if arcade else 1)
	sb.border_color = Color(1.0, 0.82, 0.12, 0.95) if arcade else Color(1, 1, 1, 0.25)
	sb.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", sb)
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.12) if arcade else Color.WHITE)


static func fmt_time(t: float) -> String:
	if t < 0.0:
		return "--"
	var m := int(t / 60.0)
	return "%d:%06.3f" % [m, t - m * 60.0]


## Fills the table. rows come from DriveSession.results().
func refresh(p_rows: Array, p_arcade: bool) -> void:
	if state != "panel":
		return
	arcade = p_arcade
	rows = p_rows
	for c in table.get_children():
		c.queue_free()
		table.remove_child(c)
	var me := 0
	var best := INF
	for r in rows:
		if r["best"] > 0.0:
			best = minf(best, r["best"])
		if r["player"]:
			me = r["pos"]
	var fs := 20 if rows.size() <= 8 else 17   # big grids shrink the rows so the panel fits a 720p window
	title.add_theme_font_size_override("font_size", 34 if rows.size() <= 8 and season_info.is_empty() else 26)
	var in_season := not season_info.is_empty()
	var by_best: bool = in_season and bool(season_info.get("by_best", false))
	var scores: bool = in_season and bool(season_info.get("scores", false))
	title.text = ("%s   -   P%d of %d" % [season_info["title"], me, rows.size()]) if in_season else ("RACE RESULT   -   P%d of %d" % [me, rows.size()])
	_season_buttons()
	table.columns = 8 if scores else 7
	var heads := ["", "", "DRIVER", "BEST LAP" if by_best else "TIME", "GAP", "" if by_best else "BEST LAP", "PENALTY"]
	if scores:
		heads.append("POINTS")
	for h in heads:
		table.add_child(_cell(h, Color(1, 1, 1, 0.55), 15))
	for r in rows:
		var col := Color(1.0, 0.9, 0.3) if r["player"] else Color.WHITE
		table.add_child(_cell(str(r["pos"]), col, fs))
		var dot := ColorRect.new()
		dot.color = r["colour"]
		dot.custom_minimum_size = Vector2(16, 16)
		var cc := CenterContainer.new()
		cc.add_child(dot)
		table.add_child(cc)
		table.add_child(_cell(str(r["name"]), col, fs))
		var fin: float = r["finish"]
		var is_best: bool = r["best"] > 0.0 and absf(r["best"] - best) < 0.0005
		if by_best:
			table.add_child(_cell(fmt_time(r["best"]), Color(0.85, 0.5, 1.0) if is_best else col, fs))
			var bg: float = r["gap"]
			table.add_child(_cell(("+%.3f" % bg) if bg > 0.0 else "", col, fs))
			table.add_child(_cell("", col, fs))
		else:
			table.add_child(_cell(fmt_time(fin) if fin >= 0.0 else "racing", col if fin >= 0.0 else Color(1, 1, 1, 0.5), fs))
			var gap := ""
			if fin >= 0.0:
				gap = "" if r["pos"] == 1 else ("+%.3f" % float(r["gap"]) if float(r["gap"]) > 0.0 else "(places)")   # "(places)": quicker than the winner but dropped places
			table.add_child(_cell(gap, col, fs))
			table.add_child(_cell(fmt_time(r["best"]), Color(0.85, 0.5, 1.0) if is_best else col, fs))
		table.add_child(_cell(_pen_text(r), Color(1.0, 0.55, 0.45), 16))
		if scores:
			table.add_child(_cell(str(season_info["points"].get(str(r.get("id", "")), 0)), col, fs))
	_refresh_penalties()


## Season mode shows CONTINUE instead of restart and main menu.
func _season_buttons() -> void:
	var in_season := not season_info.is_empty()
	btn_continue.visible = in_season
	btn_restart.visible = not in_season
	btn_menu.visible = not in_season


func _pen_text(r: Dictionary) -> String:
	var parts: Array = []
	if float(r.get("pen_secs", 0.0)) > 0.0:
		parts.append("+%.0f s" % float(r["pen_secs"]))
	if int(r.get("pen_pos", 0)) > 0:
		parts.append("-%d pl" % int(r["pen_pos"]))
	return " ".join(parts)


## Everything race control handed out, with a WATCH button that opens the replay a few seconds before it happened.
func _refresh_penalties() -> void:
	var ctl0 = game.session.control if game != null else null
	var n_inc: int = ctl0.incidents.size() if ctl0 != null else 0
	if n_inc == _pen_n and pen_box.get_child_count() > 0 or (n_inc == 0 and _pen_n == 0):
		return   # unchanged: rebuilding ten times a second would eat the clicks on the WATCH buttons
	_pen_n = n_inc
	for c in pen_box.get_children():
		pen_box.remove_child(c)
		c.queue_free()
	var ctl = game.session.control if game != null else null
	if ctl == null or ctl.incidents.is_empty():
		return
	var head := _cell("RACE CONTROL", Color(1, 1, 1, 0.55), 15)
	pen_box.add_child(head)
	var shown := 0
	for inc in ctl.incidents:
		if shown >= (7 if rows.size() <= 8 else 3):
			pen_box.add_child(_cell("... and %d more" % (ctl.incidents.size() - shown), Color(1, 1, 1, 0.5), 14))
			break
		shown += 1
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		var col := Color(1.0, 0.9, 0.3) if inc["player"] else Color(1, 1, 1, 0.85)
		hb.add_child(_cell("L%d" % int(inc["lap"]), Color(1, 1, 1, 0.5), 14))
		hb.add_child(_cell("%s: %s  (%s)" % [inc["name"], inc["text"], inc["effect"]], col, 15))
		if float(inc["rec_t"]) >= 0.0 and game.replay != null and game.replay.can_replay():
			var b := Button.new()
			b.text = "WATCH"
			b.pressed.connect(func(): replay_at.emit(float(inc["rec_t"])))
			hb.add_child(b)
		pen_box.add_child(hb)


func _cell(text: String, col: Color, size_: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_)
	l.add_theme_color_override("font_color", col)
	return l


func _draw() -> void:
	if state != "flag":
		return
	# Chequered bands waving across the top and bottom, and the finishing position in the middle.
	var sq := 44.0
	var t := clock
	var fade := clampf((FLAG_TIME - clock) / 0.5, 0.0, 1.0)
	for band in 2:
		var y0 := 0.0 if band == 0 else size.y - sq * 2.0
		var cols := int(size.x / sq) + 2
		for r in 2:
			for c in cols:
				var wave := sin(c * 0.35 + t * 6.0 + band) * 6.0
				if (c + r + band) % 2 == 0:
					draw_rect(Rect2(c * sq - fmod(t * 120.0, sq * 2.0) + sq, y0 + r * sq + wave, sq, sq), Color(1, 1, 1, 0.92 * fade))
				else:
					draw_rect(Rect2(c * sq - fmod(t * 120.0, sq * 2.0) + sq, y0 + r * sq + wave, sq, sq), Color(0.05, 0.05, 0.06, 0.92 * fade))
	var font := ThemeDB.fallback_font
	var txt := "CHEQUERED FLAG"
	draw_string(font, Vector2(0, size.y * 0.42), txt, HORIZONTAL_ALIGNMENT_CENTER, size.x, 64, Color(1, 1, 1, fade))
	draw_string(font, Vector2(0, size.y * 0.42 + 80.0), "P%d" % flag_pos, HORIZONTAL_ALIGNMENT_CENTER, size.x, 96, Color(1.0, 0.82, 0.12, fade))
