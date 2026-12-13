extends Node
## Base mod for Clicky Islands: a hot-reloadable starting point.
##
## The loader (mods/loader.gd) adds this node under /root/ClickyModLoader and reloads it whenever a
## file in this folder changes. Save the file while the game runs (or ./deploy.sh to the Deck) and
## the new version takes over.
##
## Pattern for real mods:
##   - hook live nodes from _ready (sweep the tree: they may already exist) and from node_added,
##   - put every change back in mod_unload(), so deleting the folder restores vanilla,
##   - load your own helper scripts with loader.fresh(path) so they reload too.
## The game's autoloads are globals here: Game, GameState, SaveManager, SignalBus, Buffs,
## SkillsStore, ArtifactStore, AchievementsStore, StatsHistory, KeybindsManager, ...

const TITLE_TAG := " (Modded)"

var loader: Node
var mod_dir: String  # res://mods/base


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	_tag_title(true)
	var main := get_tree().current_scene
	_say("up; scene %s, game %s" % [main.name if main else "<none>", Game.game_version])


func mod_unload() -> void:
	_tag_title(false)
	_say("unloaded (hot reload or folder removed)")


func _on_node_added(_node: Node) -> void:
	pass


## Marks the window title so it's obvious the loader is running (handy on the Deck).
func _tag_title(on: bool) -> void:
	var title := get_window().title.trim_suffix(TITLE_TAG)
	get_window().title = title + TITLE_TAG if on else title


func _say(text: String) -> void:
	if loader:
		loader.say("base: " + text)
