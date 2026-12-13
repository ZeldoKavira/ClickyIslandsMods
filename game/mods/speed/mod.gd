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
## Setting: the Mods tab in the game's settings, or [speed] multiplier in user://mod_settings.cfg.

const DEFAULT := 2.0
const CHOICES := [["1x (off)", 1.0], ["1.5x", 1.5], ["2x", 2.0], ["3x", 3.0], ["4x", 4.0], ["5x", 5.0]]
const CAMERA_SPEED_META := &"clicky_mods_camera_speed"

var loader: Node
var Cfg: GDScript
var speed := DEFAULT


func settings_title() -> String:
	return "Game speed"


func _ready() -> void:
	Cfg = loader.fresh("res://mods/settings/cfg.gd")
	speed = clampf(float(Cfg.get_value("speed", "multiplier", DEFAULT)), 0.1, 10.0)
	get_tree().node_added.connect(_on_node_added)
	_apply()


func _process(_delta: float) -> void:
	if Engine.time_scale != speed:
		_apply()


func mod_unload() -> void:
	Engine.time_scale = 1.0
	for cam in get_tree().get_nodes_in_group("camera_controller"):
		if cam.has_meta(CAMERA_SPEED_META):
			cam.camera_speed = cam.get_meta(CAMERA_SPEED_META)
			cam.remove_meta(CAMERA_SPEED_META)
	_say("unloaded, speed back to 1x")


func build_settings(ui: Node, box: VBoxContainer) -> void:
	box.add_child(ui.option("Island speed", CHOICES, speed, func(value: float) -> void:
		speed = value
		Cfg.set_value("speed", "multiplier", value)
		_apply()))
	box.add_child(ui.label("Production, workers, shipping and timers all run faster. Camera panning stays normal."))


func _apply() -> void:
	Engine.time_scale = speed
	for cam in get_tree().get_nodes_in_group("camera_controller"):
		_fix_camera(cam)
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


func _say(text: String) -> void:
	if loader:
		loader.say("speed: " + text)
