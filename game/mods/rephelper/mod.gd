extends Node
## Rep helper: a "Rep" tab in the island's side panel (beside upgrades / achievements / tasks /
## popups) ranking the ways to gain reputation on the current island right now.
##
## Options it weighs (all from the game's own data):
##   - the next island stage: costs gold, gives the stage's reputation_gain (the big one)
##   - tasks in progress: ship N of an item, gives tasks_manager.current_task_reputation
##   - every unlocked building with a ReputationStructureConfig: its build cost now (including the
##     game's rising build multiplier) and rep, plus 5 rep per resident for houses
## All rep is shown after your reputation % buffs (Game.parse_reputation).
## Each option gets a wait time from your real income over the last few minutes (every positive
## stock change: production, sales, ...), and the list is ordered by rep per minute of waiting,
## so "ready now" options with big rep come first.
## Not listed: fog (1 rep per tile cleared), achievements, blessings and the slop machine.

const SIDE_SCRIPT := "res://ui/side_tab_container/side_tab_container.gd"
const SIDE_BUTTON_SCENE := "res://ui/side_tab_container/nodes/side_tab_button.tscn"
const PANEL_STYLE := "res://resources/theme/modal_style_box.tres"
const PAGE_NAME := "RepHelperTab"
const BUTTON_NAME := "RepHelperButton"
const WINDOW_MS := 180000    # income is averaged over the last 3 real minutes
const BUCKET_MS := 5000
const REFRESH_MS := 2000
const UNIT_REP := 5.0        # peasants, cats, golems, pals and worms all give 5 when they arrive
const MAX_BUILDINGS := 8

var loader: Node
var _side: Control
var _text: RichTextLabel
var _stock_manager: Node
var _buckets: Array = []     # [start_ms, {type: amount}]
var _since := 0
var _next_refresh := 0


func settings_title() -> String:
	return "Rep helper"


func build_settings(ui: Node, box: VBoxContainer) -> void:
	box.add_child(ui.label("Open the Rep tab (laurel icon) in the island's side panel. It ranks the next stage-up, tasks and rep buildings by rep per minute of waiting, using your income over the last 3 minutes."))


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "Control", true, false):
		if _is_side(node):
			_attach(node)
	_say("up")
	_log_top.call_deferred()


func mod_unload() -> void:
	_detach()
	_unhook_stock()
	_say("unloaded")


func _is_side(node: Node) -> bool:
	var s: Script = node.get_script()
	return s != null and s.resource_path == SIDE_SCRIPT


func _on_node_added(node: Node) -> void:
	if _is_side(node):
		node.ready.connect(_attach.bind(node), CONNECT_ONE_SHOT)


func _process(_delta: float) -> void:
	_hook_stock()
	var now := Time.get_ticks_msec()
	if now >= _next_refresh and is_instance_valid(_text) and _text.is_visible_in_tree():
		_next_refresh = now + REFRESH_MS
		_refresh()


## One summary line in mods.log ~20 s after loading, so the ranking can be checked without the UI.
func _log_top() -> void:
	await get_tree().create_timer(20.0, true, false, true).timeout
	if not is_inside_tree() or not GameState.level_active or GameState.stock_manager == null:
		return
	var rates := _rates()
	var parts := PackedStringArray()
	for o in _ranked(rates).slice(0, 4):
		parts.append("%s +%d rep (%s)" % [o.name, roundi(o.rep), "now" if o.wait <= 0 else ("never" if o.wait == INF else _duration(o.wait))])
	_say("top: " + "; ".join(parts) + "; gold %s/min" % _num(rates.get(Enums.StockItemType.Gold, 0.0)))


# ---- income tracking --------------------------------------------------------------------

func _hook_stock() -> void:
	var sm: Node = GameState.stock_manager if GameState.level_active else null
	if sm == _stock_manager:
		return
	_unhook_stock()
	_stock_manager = sm
	_buckets.clear()
	_since = Time.get_ticks_msec()
	if sm:
		sm.single_stock_added.connect(_on_stock_added)


func _unhook_stock() -> void:
	if is_instance_valid(_stock_manager) and _stock_manager.single_stock_added.is_connected(_on_stock_added):
		_stock_manager.single_stock_added.disconnect(_on_stock_added)
	_stock_manager = null


func _on_stock_added(type: Enums.StockItemType, amount: float) -> void:
	var now := Time.get_ticks_msec()
	if _buckets.is_empty() or now - _buckets[-1][0] >= BUCKET_MS:
		_buckets.append([now, {}])
		while _buckets.size() > 1 and now - _buckets[0][0] > WINDOW_MS:
			_buckets.pop_front()
	var b: Dictionary = _buckets[-1][1]
	b[type] = b.get(type, 0.0) + amount


## Units per real minute of each stock type.
func _rates() -> Dictionary:
	var now := Time.get_ticks_msec()
	var span := float(clampi(now - maxi(_since, now - WINDOW_MS), 1000, WINDOW_MS)) / 60000.0
	var out := {}
	for bucket in _buckets:
		if now - bucket[0] > WINDOW_MS:
			continue
		for type in bucket[1]:
			out[type] = out.get(type, 0.0) + bucket[1][type]
	for type in out:
		out[type] /= span
	return out


# ---- options ------------------------------------------------------------------------------

## Each option: {name, rep, cost: {type: amount}, note}
func _options() -> Array:
	var out: Array = []
	var stage: IslandProgressStageResource = GameState.current_stage
	if stage and stage.next_stage and not (GameUtils.is_demo() and stage.last_in_demo):
		var cost := {}
		for c: CostResource in stage.next_stage.get_costs():
			cost[c.stock_item_type] = cost.get(c.stock_item_type, 0.0) + c.get_cost(0)
		out.append({"name": "Upgrade island to %s" % tr(stage.next_stage.stage_name),
			"rep": Game.parse_reputation(stage.next_stage.reputation_gain), "cost": cost, "note": "island stage"})

	var tm: TasksManager = GameState.tasks_manager
	if tm:
		var task_rep := Game.parse_reputation(tm.current_task_reputation) if tm.finished_tasks.size() < tm.reputation_reward.size() else 0.0
		for task_id: String in tm.current_tasks:
			var task: TaskResource = tm.resource_provider.get_resource(task_id)
			var remaining: float = tm.tasks_goal.get(task_id, 0.0) - tm.tasks_progress.get(task_id, 0.0)
			if task and remaining > 0:
				out.append({"name": "Task: ship %s %s" % [_num(remaining), _item_name(task.stock_item)],
					"rep": task_rep, "cost": {task.stock_item: remaining}, "note": "delivered by ship"})

	var sm: StructuresManager = GameState.structures_manager
	if sm:
		var mult := Game.get_build_multiplier()
		for id: String in sm.unlocked.keys():
			if not sm.unlocked[id]:
				continue
			var res: StructureResource = GameResources.get_structure_resource(id)
			if res == null:
				continue
			var rep_config := res.get_config(ReputationStructureConfig) as ReputationStructureConfig
			if rep_config == null or rep_config.reputation_amount <= 0:
				continue
			if res.special and sm.special_structures.has(res.structure_id):
				continue    # one per island, already built
			var rep := Game.parse_reputation(rep_config.reputation_amount)
			var note := "building"
			var spawn := res.get_config(UnitSpawnStructureConfig) as UnitSpawnStructureConfig
			if spawn and spawn.units_size > 0:
				rep += Game.parse_reputation(UNIT_REP) * spawn.units_size
				note = "house, incl. %d resident%s" % [spawn.units_size, "s" if spawn.units_size > 1 else ""]
			var cost := {}
			var stock_config := res.get_config(BuildStockRequirementStructureConfig) as BuildStockRequirementStructureConfig
			if stock_config:
				for c: CostResource in stock_config.required_cost:
					cost[c.stock_item_type] = cost.get(c.stock_item_type, 0.0) + c.get_cost() * (mult if res.multiple_cost else 1.0)
			out.append({"name": "Build %s" % tr(res.name), "rep": rep, "cost": cost, "note": note, "building": true})
	return out


## Options with wait (minutes) and score, best first: rep per minute of waiting.
func _ranked(rates: Dictionary) -> Array:
	var options := _options()
	for o in options:
		o.wait = _wait_minutes(o.cost, rates)
		o.score = o.rep / (o.wait + 1.0) if o.wait < INF else 0.0
	options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.score != b.score:
			return a.score > b.score
		return a.rep > b.rep)
	return options


## Minutes until every cost is in stock at the current income (0 = now, INF = no income).
func _wait_minutes(cost: Dictionary, rates: Dictionary) -> float:
	var worst := 0.0
	for type in cost:
		var missing: float = cost[type] - GameState.stock_manager.get_stock(type)
		if missing <= 0:
			continue
		var rate: float = rates.get(type, 0.0)
		worst = maxf(worst, missing / rate if rate > 0 else INF)
	return worst


# ---- UI -------------------------------------------------------------------------------------

func _attach(side: Control) -> void:
	var tabs: TabContainer = side.get_node_or_null("%TabContainer")
	var buttons: Control = side.get_node_or_null("%ButtonsContainer")
	if tabs == null or buttons == null or tabs.has_node(PAGE_NAME):
		return
	_side = side

	var page := PanelContainer.new()
	page.name = PAGE_NAME
	page.custom_minimum_size = Vector2(326, 0)
	var style := load(PANEL_STYLE)
	if style:
		page.add_theme_stylebox_override("panel", style)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 420)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side_name in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side_name, 8)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.text = "Measuring income..."
	margin.add_child(_text)
	scroll.add_child(margin)
	page.add_child(scroll)
	tabs.add_child(page)

	var button: Button = load(SIDE_BUTTON_SCENE).instantiate()
	button.name = BUTTON_NAME
	button.index = page.get_index()
	button.tab_container = tabs
	button.icon = Game.reputation_texture
	button.tooltip_text = "Reputation helper"
	buttons.add_child(button)
	_next_refresh = 0


func _detach() -> void:
	if is_instance_valid(_side):
		var tabs: TabContainer = _side.get_node_or_null("%TabContainer")
		if tabs and tabs.has_node(PAGE_NAME):
			var page := tabs.get_node(PAGE_NAME)
			if tabs.current_tab == page.get_index():
				tabs.current_tab = -1
			tabs.remove_child(page)
			page.queue_free()
		var button := _side.get_node_or_null("%ButtonsContainer/" + BUTTON_NAME)
		if button:
			button.get_parent().remove_child(button)
			button.queue_free()
	_side = null
	_text = null


func _refresh() -> void:
	if not GameState.level_active or GameState.stock_manager == null:
		_text.text = "Not on an island."
		return
	var rates := _rates()
	var measured := Time.get_ticks_msec() - _since
	var options := _ranked(rates)

	var lines := PackedStringArray()
	lines.append("[b]Best ways to gain rep here[/b]")
	if measured < 30000:
		lines.append("[color=#a0a0a0]Still measuring your income (%d s) - wait times will settle.[/color]" % (measured / 1000))
	var gold_rate: float = rates.get(Enums.StockItemType.Gold, 0.0)
	lines.append("[color=#a0a0a0]Gold income ~%s/min[/color]" % _num(gold_rate))
	lines.append("")
	var shown_buildings := 0
	var rank := 0
	for o in options:
		if o.get("building", false):
			if shown_buildings >= MAX_BUILDINGS:
				continue
			shown_buildings += 1
		rank += 1
		var when := "[color=#7ee07e]ready now[/color]" if o.wait <= 0 else ("[color=#e07e7e]no income of what it needs[/color]" if o.wait == INF else "in ~%s" % _duration(o.wait))
		lines.append("%d. [b]%s[/b]  [color=#ffd75e]+%s rep[/color]" % [rank, o.name, _num(o.rep)])
		lines.append("    %s  -  %s" % [when, o.note])
		var costs := PackedStringArray()
		for type in o.cost:
			var have: float = GameState.stock_manager.get_stock(type)
			var need: float = o.cost[type]
			var color := "#7ee07e" if have >= need else "#e0b07e"
			costs.append("[color=%s]%s/%s %s[/color]" % [color, _num(minf(have, need)), _num(need), _item_name(type)])
		if not costs.is_empty():
			lines.append("    " + ", ".join(costs))
	if rank == 0:
		lines.append("Nothing left to unlock rep from on this island.")
	lines.append("")
	lines.append("[color=#a0a0a0]Also: every fog tile cleared gives 1 rep (towers clear fog). Each building raises the cost of the next one, so prefer high-rep ones.[/color]")
	_text.text = "\n".join(lines)


func _item_name(type: Enums.StockItemType) -> String:
	var item: StockItemResource = GameResources.get_stock_item(type)
	return tr(item.name) if item else str(type)


func _num(n: float) -> String:
	return GameUtils.parse_numbers(n) if absf(n) >= 1000 else str(roundi(n))


func _duration(minutes: float) -> String:
	if minutes < 1:
		return "%d s" % maxi(1, roundi(minutes * 60))
	if minutes < 120:
		return "%d min" % roundi(minutes)
	if minutes < 60 * 48:
		return "%.1f h" % (minutes / 60)
	return "%d days" % roundi(minutes / 1440)


func _say(text: String) -> void:
	if loader:
		loader.say("rephelper: " + text)
