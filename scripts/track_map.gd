# Loaded with preload() (no class_name).
extends Control
## HUD track map. Draws the circuit outline and a marker for every kart on it.
##
## The player's kart is read from the game each frame. Other things (AI karts, the GPS ghost) are added by calling
## set_marker(id, position, heading, colour, label) every frame from wherever they live, and remove_marker(id) when
## they go. Positions are track coordinates (the same Vector2 as kart.position / track.points), so nothing needs
## converting. Nothing in the game uses extra markers yet; the tool tests/menu_test.gd draws a few to prove it works.
##
## Used with game = main3d it follows the live track and kart. Used with game = null (the track preview in the menu)
## call set_track() yourself.

var game = null                  # main3d, or null for a static preview
var track: TrackData = null
var markers := {}                # id -> {pos: Vector2, heading: float, colour: Color, label: String}
var arcade := false              # bolder, rounder look
var show_kart := true            # draw the player's own marker (game mode)
var _pts := PackedVector2Array() # outline in map pixels
var _lo := Vector2.ZERO
var _sc := 1.0
var _off := Vector2.ZERO
var _built_size := Vector2.ZERO
var _sf_a := Vector2.ZERO
var _sf_b := Vector2.ZERO
var _pad := 14.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(func(): _rebuild())


func set_track(t: TrackData) -> void:
	track = t
	_rebuild()


func set_marker(id: String, pos: Vector2, heading: float, colour: Color, label := "") -> void:
	markers[id] = {"pos": pos, "heading": heading, "colour": colour, "label": label}


func remove_marker(id: String) -> void:
	markers.erase(id)


func _process(_d: float) -> void:
	if not is_visible_in_tree():
		return
	if game != null:
		if game.track != track:
			set_track(game.track)
		arcade = game.style == 1
	queue_redraw()


## Track coordinates to map pixels.
func to_map(p: Vector2) -> Vector2:
	return (p - _lo) * _sc + _off


func _rebuild() -> void:
	_pts = PackedVector2Array()
	if track == null or track.points.size() < 3 or size.x < 10.0:
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in track.points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var ext := hi - lo
	var avail := size - Vector2(_pad, _pad) * 2.0
	_sc = minf(avail.x / maxf(ext.x, 1.0), avail.y / maxf(ext.y, 1.0))
	_lo = lo
	_off = (size - ext * _sc) * 0.5
	var step := maxi(1, track.points.size() / 400)
	for i in range(0, track.points.size(), step):
		_pts.append(to_map(track.points[i]))
	_pts.append(_pts[0])
	var sp: Dictionary = track.start_pose()
	var h: float = sp["heading"]
	var perp := Vector2(-sin(h), cos(h))
	var c := to_map(sp["position"])
	_sf_a = c + perp * 7.0
	_sf_b = c - perp * 7.0
	_built_size = size


func _draw() -> void:
	if _pts.size() < 3:
		return
	var r := 16.0 if arcade else 4.0
	var bg := Color(0.20, 0.11, 0.42, 0.78) if arcade else Color(0.03, 0.04, 0.06, 0.62)
	var edge := Color(1.0, 0.82, 0.12, 0.95) if arcade else Color(1, 1, 1, 0.16)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(r))
	sb.set_border_width_all(3 if arcade else 1)
	sb.border_color = edge
	draw_style_box(sb, Rect2(Vector2.ZERO, size))
	# Road: dark casing, then the light centre line.
	var casing := Color(0.08, 0.04, 0.18, 0.95) if arcade else Color(0, 0, 0, 0.75)
	var road := Color(1, 1, 1, 0.97) if arcade else Color(0.86, 0.88, 0.92, 0.95)
	var w := 10.0 if arcade else 7.0
	draw_polyline(_pts, casing, w + 3.0, true)
	draw_polyline(_pts, road, w - 2.0, true)
	# Start/finish line.
	draw_line(_sf_a, _sf_b, Color(0.08, 0.04, 0.18) if arcade else Color.BLACK, 5.0)
	draw_line(_sf_a, _sf_b, Color(1.0, 0.82, 0.12) if arcade else Color.WHITE, 2.5)
	# Other markers first, the player on top.
	for id in markers:
		var m: Dictionary = markers[id]
		_draw_kart(to_map(m["pos"]), m["heading"], m["colour"], 5.0, str(m["label"]))
	if game != null and show_kart:
		var k: KartPhysics = game.kart
		_draw_kart(to_map(k.position), k.heading, Color(1.0, 0.18, 0.12), 6.5, "")


func _draw_kart(p: Vector2, heading: float, col: Color, rad: float, label: String) -> void:
	var d := Vector2(cos(heading), sin(heading))
	var n := Vector2(-d.y, d.x)
	var ring := Color(0.08, 0.04, 0.18) if arcade else Color.BLACK
	draw_circle(p, rad + 2.5, ring)
	draw_circle(p, rad + 1.0, Color.WHITE)
	draw_circle(p, rad - 0.5, col)
	var tri := PackedVector2Array([p + d * (rad + 6.0), p + n * (rad * 0.8) + d * (rad * 0.6), p - n * (rad * 0.8) + d * (rad * 0.6)])
	draw_colored_polygon(tri, Color.WHITE)
	if label != "":
		draw_string(ThemeDB.fallback_font, p + Vector2(rad + 5.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
