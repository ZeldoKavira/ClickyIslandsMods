extends Node
## Mod loader for Clicky Islands, with hot reload.
##
## Registered as an autoload through override.cfg beside the game exe. Every
## <game dir>/mods/<name>/mod.gd is loaded and added as a child node. Nothing in the
## game's .pck is modified, so removing override.cfg (or the mods folder) undoes it all.
## Works the same on Windows and under Proton on the Steam Deck.
##
## Hot reload: the mods folder is polled every POLL seconds. When any file in a mod's
## folder changes (and has stayed unchanged for one more poll, so half-written saves
## and half-copied deploys are skipped), the new mod.gd is compiled first; only if that
## works is the old node unloaded and replaced. New folders are loaded, deleted folders
## are unloaded.
##
## Each mod.gd version is compiled as its own pathless script, so a save that doesn't
## compile never touches the running one, and the old node unloads with its own code.
## (A cached script would be recompiled in place: Godot's CACHE_MODE_IGNORE returns the
## same GDScript object, which is how a broken save could break a running mod.)
##
## Mod contract:
##   var loader: Node            - optional, set before the node enters the tree
##   var mod_dir: String         - optional, set to "res://mods/<name>"
##   func mod_unload() -> void   - optional, called before removal: undo your changes
## A mod must cope with loading mid-game: anything it hooks may already exist.
## Use absolute res:// paths in mod.gd (it has no path of its own). Load helper scripts
## with loader.fresh(path) so they reload too - those ARE recompiled in place.
## Settings the player changes belong in user:// - mods/ is replaced on every update.

const LOG_NAME := "mods.log"
const POLL := 0.5

var mods_dir := ""
var version := "dev"
var _log: FileAccess
var _mods := {}       # name -> {"node": Node, "sig": String}
var _pending := {}    # name -> signature seen on the previous poll
var _failed := {}     # name -> signature that failed to compile (not loaded before), don't retry it
var _t := 0.0


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mods_dir = OS.get_executable_path().get_base_dir().path_join("mods")
	_log = FileAccess.open(mods_dir.path_join(LOG_NAME), FileAccess.WRITE)
	var vf := mods_dir.path_join("VERSION")
	if FileAccess.file_exists(vf):
		version = FileAccess.get_file_as_string(vf).strip_edges()
	say("loader %s up, Godot %s, %s, mods dir %s" % [version, Engine.get_version_info().string, OS.get_name(), mods_dir])
	for mod_name in _mod_names():
		_load_mod(mod_name, _signature(mod_name))


func _process(delta: float) -> void:
	_t += delta
	if _t < POLL:
		return
	_t = 0.0
	var names := _mod_names()
	for mod_name: String in _mods.keys():
		if not mod_name in names:
			_unload_mod(mod_name)
			say("removed %s" % mod_name)
	for mod_name in names:
		var sig := _signature(mod_name)
		if (_mods.has(mod_name) and _mods[mod_name].sig == sig) or _failed.get(mod_name, "") == sig:
			_pending.erase(mod_name)
			continue
		if _pending.get(mod_name, "") != sig:
			_pending[mod_name] = sig    # wait one more poll for the write to settle
			continue
		_pending.erase(mod_name)
		_load_mod(mod_name, sig)


## Loads a script bypassing Godot's cache, so edits on disk are picked up.
## Note: Godot recompiles the cached script in place, so live objects running it change too.
func fresh(path: String) -> Script:
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Script


## Compiles a fresh, separate copy of the script at path; null if it doesn't compile.
func _compile(path: String) -> GDScript:
	var source := FileAccess.get_file_as_string(path)
	if source.is_empty():
		return null
	var script := GDScript.new()
	script.source_code = source
	if script.reload() != OK or not script.can_instantiate():
		return null
	return script


func say(text: String) -> void:
	var line := "[mods %s] %s" % [Time.get_time_string_from_system(), text]
	print(line)
	if _log:
		_log.store_line(line)
		_log.flush()


func _load_mod(mod_name: String, sig: String) -> void:
	var path := "res://mods/%s/mod.gd" % mod_name
	var was_loaded := _mods.has(mod_name)
	var script := _compile(path)
	if script == null:
		say("FAILED to compile %s%s" % [path, ", keeping the running version" if was_loaded else ""])
		if was_loaded:
			_mods[mod_name].sig = sig   # don't retry until the files change again
		else:
			_failed[mod_name] = sig
		return
	_failed.erase(mod_name)
	var node: Node = script.new()
	if was_loaded:
		_unload_mod(mod_name)
	node.name = mod_name
	if "loader" in node:
		node.loader = self
	if "mod_dir" in node:
		node.mod_dir = path.get_base_dir()
	add_child(node)
	_mods[mod_name] = {"node": node, "sig": sig}
	say("%s %s" % ["reloaded" if was_loaded else "loaded", mod_name])


func _unload_mod(mod_name: String) -> void:
	var node: Node = _mods[mod_name].node
	_mods.erase(mod_name)
	if not is_instance_valid(node):
		return
	if node.has_method("mod_unload"):
		node.mod_unload()
	remove_child(node)
	node.free()


func _mod_names() -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(mods_dir)
	if dir == null:
		return out
	for d in dir.get_directories():
		if FileAccess.file_exists(mods_dir.path_join(d).path_join("mod.gd")):
			out.append(d)
	out.sort()
	return out


## Names, modified times and hashes of every file in the mod's folder, recursively.
## (Hashes catch two saves within the same second; mod folders are small.)
func _signature(mod_name: String) -> String:
	var parts := PackedStringArray()
	_sign_dir(mods_dir.path_join(mod_name), parts)
	parts.sort()
	return "|".join(parts)


func _sign_dir(path: String, parts: PackedStringArray) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".log") or f.ends_with(".tmp"):
			continue
		var p := path.path_join(f)
		parts.append("%s:%d:%s" % [p, FileAccess.get_modified_time(p), FileAccess.get_md5(p)])
	for d in dir.get_directories():
		_sign_dir(path.path_join(d), parts)
