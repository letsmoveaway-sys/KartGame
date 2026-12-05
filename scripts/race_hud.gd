# Loaded with preload() (no class_name).
extends Control
## Race standings in the corner of the screen: your position and lap in big type, the gap to the kart in front and
## behind, and the order of the whole field. main3d sets `rows` (AIField.standings()) about ten times a second.

var rows: Array = []
var arcade := false
var laps_total := 0              # 0 = free practice


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_rows(r: Array, p_arcade: bool) -> void:
	rows = r
	arcade = p_arcade
	offset_top = 130.0 if arcade else 14.0   # the arcade style has its own lap readout at the top right
	queue_redraw()


func _draw() -> void:
	if rows.is_empty():
		return
	var font := ThemeDB.fallback_font
	var n := rows.size()
	var w := size.x
	var row_h := 21.0
	var head_h := 74.0
	var h := head_h + row_h * n + 10.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.20, 0.11, 0.42, 0.78) if arcade else Color(0.03, 0.04, 0.06, 0.62)
	sb.set_corner_radius_all(14 if arcade else 4)
	sb.set_border_width_all(3 if arcade else 1)
	sb.border_color = Color(1.0, 0.82, 0.12, 0.95) if arcade else Color(1, 1, 1, 0.16)
	draw_style_box(sb, Rect2(0, 0, w, h))
	var me: Dictionary = {}
	var me_i := 0
	for i in n:
		if rows[i]["player"]:
			me = rows[i]
			me_i = i
	var accent := Color(1.0, 0.82, 0.12) if arcade else Color(1, 1, 1)
	draw_string(font, Vector2(12, 46), "P%d" % int(me["pos"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 44, accent)
	draw_string(font, Vector2(92, 46), "/ %d" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.7))
	draw_string(font, Vector2(w - 104, 30), ("LAP %d/%d" % [mini(int(me["lap"]), laps_total), laps_total]) if laps_total > 0 else ("LAP %d" % int(me["lap"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.9))
	var gap_txt := ""
	if me_i > 0:
		gap_txt = "-%.1fs %s" % [float(me["gap_ahead"]), rows[me_i - 1]["name"]]
	if me_i < n - 1:
		gap_txt += ("   " if gap_txt != "" else "") + "+%.1fs %s" % [float(rows[me_i + 1]["gap_ahead"]), rows[me_i + 1]["name"]]
	draw_string(font, Vector2(12, 66), gap_txt, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 13, Color(1, 1, 1, 0.8))
	var y := head_h
	draw_line(Vector2(10, y - 2), Vector2(w - 10, y - 2), Color(1, 1, 1, 0.2), 1.0)
	for i in n:
		var e: Dictionary = rows[i]
		var yy := y + row_h * i
		if e["player"]:
			draw_rect(Rect2(4, yy + 1, w - 8, row_h - 2), Color(1.0, 0.82, 0.12, 0.25) if arcade else Color(1, 1, 1, 0.14))
		draw_string(font, Vector2(10, yy + 16), str(int(e["pos"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.75))
		draw_circle(Vector2(40, yy + 11), 5.5, Color.WHITE)
		draw_circle(Vector2(40, yy + 11), 4.5, e["colour"])
		draw_string(font, Vector2(54, yy + 16), str(e["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
		if i > 0:
			var lead_gap := 0.0
			for j in range(1, i + 1):
				lead_gap += float(rows[j]["gap_ahead"])
			draw_string(font, Vector2(w - 70, yy + 16), "+%.1f" % lead_gap, HORIZONTAL_ALIGNMENT_RIGHT, 60, 13, Color(1, 1, 1, 0.7))
