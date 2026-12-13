extends RefCounted
## Shared mod settings, one file for all mods: user://mod_settings.cfg, a section per mod.
## user:// = %APPDATA%\Karrot Games\Clicky Islands on Windows (the game's own save folder),
## so it survives mod updates, which replace the whole mods/ folder.
##
## Use from any mod:  var Cfg = loader.fresh("res://mods/settings/cfg.gd")
##                    Cfg.get_value("autosell", "enabled", true)

const PATH := "user://mod_settings.cfg"


static func get_value(section: String, key: String, default: Variant) -> Variant:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	return cfg.get_value(section, key, default)


static func set_value(section: String, key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value(section, key, value)
	cfg.save(PATH)
