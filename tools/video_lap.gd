extends SceneTree
## Records the AI driving a lap in the 3D view. Run through Godot's movie writer (see tools/make_video.sh):
##   KG_TRACK=3 KG_CAM=2 godot --path . --rendering-driver opengl3 --write-movie /tmp/lap.avi --fixed-fps 30 --quit-after 450 -s res://tools/video_lap.gd
## KG_CAM: 0 chase, 1 behind head, 2 driver view, 3 nose. The AI starts from the start line at racing speed.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var ready_ := false


func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20 or ready_:
		return false
	ready_ = true
	node.menu.close()
	var ti := int(OS.get_environment("KG_TRACK")) if OS.get_environment("KG_TRACK") != "" else 0
	if ti != node.session.track_index:
		node.menu_select_track(ti)
	node.menu_set_field(0, 1, 2)
	node.cam_mode = int(OS.get_environment("KG_CAM")) if OS.get_environment("KG_CAM") != "" else 0
	var s: DriveSession = node.session
	s.reset()
	s.set_ai(true)
	var p := s.track.point_at(2.0)
	var h := (s.track.point_at(3.0) - p).angle()
	s.kart.reset(p, h)
	s.kart.velocity = Vector2.from_angle(h) * 12.0
	node.chase_ready = false
	return false
