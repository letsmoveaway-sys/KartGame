# Loaded with preload() (no class_name: new global classes need an editor import to register).
extends RefCounted
## Player settings that the menu changes, saved to user://settings.cfg so they survive a restart.
## Everything here is a plain value; main3d.gd applies them (see _apply_saved_settings).

const PATH := "user://settings.cfg"
const RENDER_SCALES := [1.0, 0.85, 0.7]

# True once the main menu has been shown in this run. Switching to the 2D view (F4) and back reloads the 3D scene,
# and that must not bring the main menu back.
static var launched := false
static var no_save := false   # tests set this so they never overwrite a real settings file

static var values := {
	"track": 0,          # index into DriveSession.TRACK_PATHS
	"preset": "balanced",
	"kart": "auto",      # "auto" = the venue's own kart, or a KartProfiles id
	"style": 0,          # 0 photoreal, 1 arcade
	"quality": 1,        # 0 full, 1 balanced (no ambient occlusion), 2 light; balanced is the default because full is slow on laptop graphics
	"camera": 0,         # index into main3d CAM_NAMES
	"volume": 8,         # 0..10 steps of master volume
	"vol_engine": 10,    # 0..10 mix sliders: engine, tyres and surfaces, wind and drivetrain (10 = as designed)
	"vol_tyres": 10,
	"vol_wind": 10,
	"muted": false,
	"fullscreen": false,
	"vsync": true,
	"render_scale": 0,   # index into RENDER_SCALES
	"telemetry": false,  # the developer text block at the top left (off by default: the player HUD shows speed and lap times)
	"race_laps": 1,      # index into DriveSession.RACE_LAP_CHOICES: 0 free practice, 1 = 3 laps, 2 = 5, 3 = 8, 4 = 10
	"ai_count": 5,       # AI opponents on the grid, 0..11
	"ai_level": 1,       # 0 Rookie, 1 Club, 2 Fast, 3 Pro
	"ai_start": 2,       # where you start: 0 front, 1 middle, 2 back
	"penalties": 1,      # 0 off, 1 lenient, 2 Club 100 strict (RaceControl.MODE_*)
	"weather": 0,        # 0 dry, 1 damp, 2 wet, 3 drying (Weather.MODE_NAMES)
	"sky": 0,            # 0 auto (follows the weather), 1 sunny, 2 overcast, 3 rain (Weather.SKY_NAMES)
	"tyres": 0,          # 0 auto, 1 dry slicks, 2 wet tyres
	"map": true,         # the track map in the HUD
}


static func load_file() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	for k in values:
		if cf.has_section_key("settings", k):
			var v = cf.get_value("settings", k)
			if typeof(v) == typeof(values[k]):
				values[k] = v
	# One-off: the developer text block used to be on by default; settings saved before the player HUD existed keep it on, so reset it once.
	if not cf.has_section_key("settings", "hud_v2"):
		values["telemetry"] = false
	# One-off: quality 1 used to mean "light"; light is now 2 and 1 is the new Balanced tier.
	if not cf.has_section_key("settings", "q_v3") and int(values["quality"]) == 1:
		values["quality"] = 2


static func save_file() -> void:
	if no_save:
		return
	var cf := ConfigFile.new()
	for k in values:
		cf.set_value("settings", k, values[k])
	cf.set_value("settings", "hud_v2", true)
	cf.set_value("settings", "q_v3", true)
	cf.save(PATH)


## Applies the settings that belong to the engine and window rather than to the game (volume, window, render scale).
static func apply_system(tree: SceneTree) -> void:
	var vol := float(values["volume"]) / 10.0
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(vol, 0.0001)))
	AudioServer.set_bus_mute(0, bool(values["muted"]) or vol <= 0.0)
	if DisplayServer.get_name() == "headless":
		return
	var win := tree.root
	win.mode = Window.MODE_FULLSCREEN if bool(values["fullscreen"]) else Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(values["vsync"]) else DisplayServer.VSYNC_DISABLED)
	var sc: float = RENDER_SCALES[clampi(int(values["render_scale"]), 0, RENDER_SCALES.size() - 1)]
	tree.root.scaling_3d_scale = sc
	tree.root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
