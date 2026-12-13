extends Node
## Game speed: runs the islands at 2x (configurable).
##
## The whole island simulation runs on frame delta, Timers and tweens (production, units walking
## and working, shipping, artifacts), and the game never sets Engine.time_scale itself, so scaling
## that speeds all of it up evenly.
## Keyboard camera panning also moves by delta; it is slowed back down so the camera feels normal.
## Not affected: the run clock (LevelStats, real milliseconds) and with it the difficulty ramp,
## which still steps every 5 real minutes; and audio.
##
## Setting: user://mod_settings.cfg, [speed] multiplier=2.0 (re-read every 2 s, so it can be
## changed while playing). user:// = %APPDATA%\Karrot Games\Clicky Islands on Windows.

const SETTINGS := "user://mod_settings.cfg"
const DEFAULT := 2.0
const CAMERA_SPEED_META := &"clicky_mods_camera_speed"

var loader: Node
var speed := DEFAULT
var _settings_mtime := -1
var _t := 0.0


func _ready() -> void:
	_read_settings()
	get_tree().node_added.connect(_on_node_added)
	for cam in get_tree().get_nodes_in_group("camera_controller"):
		_fix_camera(cam)
	_apply()


func _process(delta: float) -> void:
	_t += delta / maxf(Engine.time_scale, 0.01)    # real seconds
	if _t >= 2.0:
		_t = 0.0
		if FileAccess.get_modified_time(SETTINGS) != _settings_mtime:
			_read_settings()
			for cam in get_tree().get_nodes_in_group("camera_controller"):
				_fix_camera(cam)
	if Engine.time_scale != speed:
		_apply()


func mod_unload() -> void:
	Engine.time_scale = 1.0
	for cam in get_tree().get_nodes_in_group("camera_controller"):
		if cam.has_meta(CAMERA_SPEED_META):
			cam.camera_speed = cam.get_meta(CAMERA_SPEED_META)
			cam.remove_meta(CAMERA_SPEED_META)
	_say("unloaded, speed back to 1x")


func _apply() -> void:
	Engine.time_scale = speed
	_say("game speed %sx" % speed)


func _on_node_added(node: Node) -> void:
	if node.is_in_group("camera_controller"):
		_fix_camera(node)


## Keeps WASD panning at its normal on-screen speed despite the faster clock.
func _fix_camera(cam: Node) -> void:
	if not "camera_speed" in cam:
		return
	if not cam.has_meta(CAMERA_SPEED_META):
		cam.set_meta(CAMERA_SPEED_META, cam.camera_speed)
	var want: float = cam.get_meta(CAMERA_SPEED_META) / speed
	if cam.camera_speed != want:
		cam.camera_speed = want
		_say("camera pan speed %s -> %s" % [cam.get_meta(CAMERA_SPEED_META), want])


func _read_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK or not cfg.has_section_key("speed", "multiplier"):
		cfg.set_value("speed", "multiplier", DEFAULT)
		cfg.save(SETTINGS)
	speed = clampf(float(cfg.get_value("speed", "multiplier", DEFAULT)), 0.1, 10.0)
	_settings_mtime = FileAccess.get_modified_time(SETTINGS)


func _say(text: String) -> void:
	if loader:
		loader.say("speed: " + text)
