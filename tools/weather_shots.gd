extends SceneTree
## Screenshots of the weather looks (run_weather_shots.bat or xvfb-run ... --rendering-driver opengl3 -s res://tools/weather_shots.gd). Writes shots/wx_*.png.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var scene := 0
var t := 0
# [name, weather mode, sky, tyres, camera mode, seconds before shot, kart on autopilot, ai count]
const SCENES := [
	["wet_rain_nose", 2, 0, 0, 3, 3.0, true, 3],
	["wet_rain_chase", 2, 0, 0, 0, 3.0, true, 3],
	["wet_rain_driver", 2, 0, 0, 2, 3.0, true, 3],
]


func _initialize() -> void:
	GameSettings.no_save = true
	GameSettings.values["ai_count"] = 5
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots/wx_" + n + ".png")
	print("shot ", n, " fps ", Engine.get_frames_per_second())


func _process(_d: float) -> bool:
	frames += 1
	if frames == 30:
		node.menu.close()
	if frames < 40:
		return false
	if scene >= SCENES.size():
		quit()
		return false
	var sc: Array = SCENES[scene]
	if t == 0:
		node.menu_set_weather(sc[1], sc[2], sc[3])
		node.menu_set_field(sc[7], 1, 1) if sc[7] > 0 else node.menu_set_field(0, 1, 1)
		node.cam_mode = sc[4]
		node.chase_ready = false
		node.session.release_grid()
		node.session.set_ai(sc[6])
	t += 1
	if sc[7] == 0 and sc[0] == "wet_low_puddle" and t == 100:
		# park at a puddle, low camera
		var w = node.session.weather
		var p: Vector4 = w.puddles[2]
		var pt: Vector2 = node.session.track.point_at(p.x - 6.0)
		var tg: Vector2 = (node.session.track.point_at(p.x - 5.0) - pt).normalized()
		var nr := tg.rotated(PI * 0.5)
		node.session.set_ai(false)
		node.session.kart.reset(pt + nr * p.y, tg.angle())
	if t >= int(float(sc[5]) * 60.0):
		_snap(sc[0])
		scene += 1
		t = 0
	return false
