# Loaded with preload() (no class_name).
extends Control
## Flags and penalties on screen: a big flag banner at the top centre when YOU are flagged (black and white = warning,
## black = penalty), a small status strip under the lap times, and a feed of what race control has handed out to anyone.
## Reads session.control (race_control.gd); main3d only adds this node and sets `session`.

var session
var arcade := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	if session == null or session.control == null or not session.control.enabled():
		return
	var c = session.control
	var size := get_viewport_rect().size   # this node sits on a CanvasLayer, so it has no size of its own
	var font := ThemeDB.fallback_font
	var status: String = c.player_status()
	if status != "":
		draw_string(font, Vector2(30.0, 142.0), status, HORIZONTAL_ALIGNMENT_LEFT, 300.0, 14, Color(1.0, 0.82, 0.2))
	var y := size.y - 150.0
	for f in c.feed:
		var a := clampf(float(f["left"]), 0.0, 1.0)
		var col := Color(1, 1, 1, 0.85 * a)
		if f["kind"] == "black":
			col = Color(1.0, 0.45, 0.4, a)
		elif f["kind"] == "bw":
			col = Color(1.0, 0.9, 0.55, a)
		draw_string(font, Vector2(30.0, y), str(f["text"]), HORIZONTAL_ALIGNMENT_LEFT, 560.0, 14, col)
		y -= 20.0
	if c.banner.is_empty():
		return
	var b: Dictionary = c.banner
	var a := clampf(float(b["left"]) / 0.6, 0.0, 1.0)
	var w := 150.0
	var h := 100.0
	var x := size.x * 0.5 - 330.0
	var top := 60.0
	var r := Rect2(x, top, w, h)
	var rim := Color(1, 1, 1, a)
	if b["kind"] == "black":
		draw_rect(r, Color(0.04, 0.04, 0.05, a))
		draw_rect(r, rim, false, 3.0)
	else:
		# Black and white flag: split along the diagonal.
		draw_rect(r, Color(0.96, 0.96, 0.96, a))
		draw_colored_polygon(PackedVector2Array([r.position + Vector2(0, h), r.position + Vector2(w, 0), r.position + Vector2(w, h)]), Color(0.04, 0.04, 0.05, a))
		draw_rect(r, rim, false, 3.0)
	var title := "BLACK FLAG" if b["kind"] == "black" else "BLACK AND WHITE FLAG"
	var tx := x + w + 18.0
	draw_string(font, Vector2(tx, top + 30.0), title, HORIZONTAL_ALIGNMENT_LEFT, 520.0, 28, Color(1, 1, 1, a))
	draw_string(font, Vector2(tx, top + 62.0), str(b["text"]), HORIZONTAL_ALIGNMENT_LEFT, 520.0, 18, Color(1, 1, 1, 0.92 * a))
	var eff: String = b["effect"]
	draw_string(font, Vector2(tx, top + 92.0), eff.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, 520.0, 22, (Color(1.0, 0.45, 0.4, a) if b["kind"] == "black" else Color(1.0, 0.82, 0.2, a)))
