extends Node
## Scarecrow autopilot: while a Scarecrow stands on the island, buys crow tokens with amber and
## spins the crow wheel in the background, without opening its window.
##
## A spin is the game's own: each of the 3 reels is a strip from SlopRewardsProvider
## .get_random_rewards() (shuffled per segment, as a reel is built), stopped at a random spot,
## showing 3 neighbouring cells; the 5 lines of SlopMachineSpinComponent._parse_results pay
## (3 rows, 2 diagonals). Costs one token (ScarecrowManager.use_token). Wins are granted the way
## each reward resolver does, minus its pop-up:
##   fish +1 fish | reputation +1000 rep (x your rep %) | golem: a free golem worker |
##   fossil +1 fossil | chest: the game's TreasureChestGenerator loot roll |
##   blessing: a real choice, so the game's blessing picker opens and spinning waits for it.
## Out of tokens: buys 5 (ScarecrowManager.buy_tokens; amber, 10K growing x1.5 per buy) when you
## can afford it. Pauses while you have the Scarecrow window open, so it never fights you.
## Emits the same SignalBus spin / reward signals as the machine (Spin to Win achievement counts).
## Settings: the Mods tab, or [scarecrow] in user://mod_settings.cfg.

const SCARECROW := "scarecrow_structure"
const COMBINATIONS := [[1, 1, 1], [0, 0, 0], [2, 2, 2], [0, 1, 2], [2, 1, 0]]

var loader: Node
var Cfg: GDScript
var _settings := ConfigFile.new()
var _next_spin := 0
var _busy := false     # a blessing picker is open
var _spins := 0
var _wins := 0


func settings_title() -> String:
	return "Scarecrow autopilot"


func build_settings(ui: Node, box: VBoxContainer) -> void:
	box.add_child(ui.check("Spin the crow wheel in the background while a Scarecrow is placed", _cfg("enabled", true), _setter("enabled")))
	box.add_child(ui.check("Buy crow tokens with amber when out of tokens", _cfg("buy", true), _setter("buy")))
	box.add_child(ui.spin("Seconds between spins", _cfg("every", 2.0), 0.5, 60, 0.5, _setter("every")))
	box.add_child(ui.label("Wins are added straight away (fish, reputation, golem worker, fossil, chest loot). A blessing win opens the normal picker so you choose. Pauses while the Scarecrow window is open."))


func _ready() -> void:
	Cfg = loader.fresh("res://mods/settings/cfg.gd")
	_settings.load(Cfg.PATH)
	_say("up; %s" % ("on" if _cfg("enabled", true) else "off"))


func mod_unload() -> void:
	_say("unloaded after %d spins, %d wins" % [_spins, _wins])


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_spin or _busy:
		return
	_next_spin = now + int(float(_cfg("every", 2.0)) * 1000.0)
	if not _cfg("enabled", true) or not GameState.level_active or GameState.is_in_scarecrow_mode:
		return
	var sm := GameState.structures_manager
	var crow := GameState.scarecrow_manager
	if sm == null or crow == null or GameState.stock_manager == null or not sm.has_structure_on_map(SCARECROW):
		return
	if crow.slop_tokens <= 0 and _cfg("buy", true):
		var before := crow.slop_tokens
		var cost := crow.current_cost.duplicate()
		crow.buy_tokens(5)
		if crow.slop_tokens > before:
			_say("bought 5 tokens for %s" % ", ".join(cost.keys().map(func(t: Variant) -> String: return "%d %s" % [ceili(cost[t]), _item_name(t)])))
	if crow.slop_tokens <= 0:
		return
	_spin(crow)


func _spin(crow: ScarecrowManager) -> void:
	crow.use_token()
	_spins += 1
	SignalBus.slop_spin_start.emit()
	var provider := SlopRewardsProvider.new()
	var reels: Array = []
	for i in 3:
		var strip: Array[String] = provider.get_random_rewards()
		var stop := randi() % strip.size()
		reels.append([strip[stop], strip[(stop + 1) % strip.size()], strip[(stop + 2) % strip.size()]])
	var won: Array[String] = []
	for c in COMBINATIONS:
		if reels[0][c[0]] == reels[1][c[1]] and reels[1][c[1]] == reels[2][c[2]]:
			won.append(reels[0][c[0]])
	if won.is_empty():
		SignalBus.slop_spin_finish.emit(false)
		return
	_wins += 1
	SignalBus.slop_spin_finish.emit(true)
	SignalBus.slop_reward_resolver_start.emit()
	for reward in won:
		await _grant(reward)
	SignalBus.slop_reward_resolver_finish.emit()


func _grant(reward: String) -> void:
	var pos := _scarecrow_position()
	match reward:
		"fish_slop_reward":
			GameState.stock_manager.add_to_stock(Enums.StockItemType.Fish, 1)
			_announce("Scarecrow: +1 fish", pos)
		"reputation_slop_reward":
			var amount := Game.parse_reputation(500 if GameUtils.is_demo() else 1000)
			SkillsStore.reputation_add(amount)
			Game.display_reputation_gain_text(amount, pos)
			_say("won %d reputation" % roundi(amount))
		"golem_slop_reward":
			GameState.units_manager.spawn_unit_in_free_house(1.0, "golem", true)
			_announce("Scarecrow: a golem joins!", pos)
		"fossil_slop_reward":
			ArtifactStore.add_fossil()
			_announce("Scarecrow: +1 fossil", pos)
		"chest_slop_reward":
			var gen := TreasureChestGenerator.new()
			var loot: Dictionary = gen._generate_loot(1)
			gen._apply_loot(loot)
			_announce("Scarecrow: treasure chest!", pos)
			_say("chest: %s" % ", ".join(loot.keys().map(func(t: Variant) -> String: return "%d %s" % [roundi(loot[t]), _item_name(t)])))
		"blessing_slop_reward":
			_say("won a blessing: opening the picker")
			_busy = true
			var picker := Game.open_blessing_selector()
			if picker:
				await picker.closed
			_busy = false
		_:
			_say("unknown reward %s, skipped" % reward)


func _announce(text: String, pos: Vector2) -> void:
	Game.display_floating_text(text, pos + Vector2(0, -10), Color(1.0, 0.85, 0.3), "fade_up")
	_say(text.trim_prefix("Scarecrow: "))


func _scarecrow_position() -> Vector2:
	var sm := GameState.structures_manager
	for s: Structure in sm.structures:
		if is_instance_valid(s) and s.structure_resource and s.structure_resource.structure_id == SCARECROW:
			return s.global_position
	return Vector2.ZERO


func _item_name(type: Variant) -> String:
	var item: StockItemResource = GameResources.get_stock_item(type)
	return tr(item.name) if item else str(type)


func _setter(key: String) -> Callable:
	return func(value: Variant) -> void:
		Cfg.set_value("scarecrow", key, value)
		_settings.set_value("scarecrow", key, value)
		_say("%s = %s" % [key, value])


func _cfg(key: String, default: Variant) -> Variant:
	return _settings.get_value("scarecrow", key, default)


func _say(text: String) -> void:
	if loader:
		loader.say("scarecrow: " + text)
