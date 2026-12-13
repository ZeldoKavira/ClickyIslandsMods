extends Node
## Auto-assign: puts idle workers on open jobs, spread across what the island needs.
##
## Every couple of seconds, while there are free workers (no job, assignable, not stunned) and
## open jobs (a building or resource node that takes a worker and has none), it fills one job at a
## time with the game's own UnitsManager.assign_unit, choosing:
##   1. the product with the highest  need / (1 + workers already making it), where need is
##      1 + one per staffed building that consumes it + 0.5 if it is food (food brings new
##      workers) + 1 if a current task wants it + 0.5 if it is a building material; ties go to
##      the product with fewer workers, then to the nearest job;
##      so the 10th tree only gets a worker when everything else is at least as well covered,
##   2. a job whose inputs are there: in stock, or being made by someone (no worker standing at
##      a jeweler without amber),
##   3. the open job of that product nearest to the free worker.
## Only jobs you can see: anything under fog is skipped, like the game itself does (and a worker
## sent into fog by an older version is called back). Never moves a worker you placed. A building you empty yourself (right-click it) is left
## empty until you staff it again. Ruins, monster nests and markets are skipped unless enabled.
## Settings: the Mods tab, or [autoassign] in user://mod_settings.cfg.

const CHECK_EVERY_MS := 2000
const SKIP_META := &"clicky_mods_no_autoassign"
const EMPTIED_META := &"clicky_mods_emptied_frame"    # process frame a worker last left it
const SPECIAL := ["ruins_structure", "monster_nest_structure", "market_structure"]

var loader: Node
var Cfg: GDScript
var _settings := ConfigFile.new()
var _next_check := 0
var _next_status := 0
var _watched := {}    # Structure -> [toggle callable, unit-changed callable], to disconnect on unload


func settings_title() -> String:
	return "Auto-assign workers"


func build_settings(ui: Node, box: VBoxContainer) -> void:
	box.add_child(ui.check("Put idle workers on open jobs", _cfg("enabled", true), _setter("enabled")))
	box.add_child(ui.spin("Keep this many workers idle", _cfg("keep_idle", 0), 0, 1000, 1, _setter("keep_idle")))
	box.add_child(ui.check("Also explore ruins, fight monster nests and staff markets", _cfg("special", false), _setter("special")))
	box.add_child(ui.label("Workers are spread across products by need (inputs your buildings use, food, task items, building materials), never on a job without its inputs. Workers you place are never moved; a building you empty yourself stays empty."))


func _ready() -> void:
	Cfg = loader.fresh("res://mods/settings/cfg.gd")
	_settings.load(Cfg.PATH)
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "Node2D", true, false):
		if node is Structure:
			_watch(node)
	_say("up; %s" % ("on" if _cfg("enabled", true) else "off"))


func mod_unload() -> void:
	for s in _watched:
		if is_instance_valid(s):
			s.secondary_interacted.disconnect(_watched[s][0])
			s.unit_assigned.disconnect(_watched[s][1])
	_watched.clear()
	_say("unloaded")


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_check:
		return
	_next_check = now + CHECK_EVERY_MS
	for dead in _watched.keys().filter(func(k: Variant) -> bool: return not is_instance_valid(k)):
		_watched.erase(dead)
	if _cfg("enabled", true) and GameState.level_active:
		_fill_jobs()


# ---- player opt-out ---------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node is Structure:
		_watch(node)


func _watch(s: Structure) -> void:
	if _watched.has(s):
		return
	var toggled := _on_player_toggled.bind(s)
	var changed := _on_unit_changed.bind(s)
	# Deferred, so it runs after the game's own handler has toggled the worker.
	s.secondary_interacted.connect(toggled, CONNECT_DEFERRED)
	s.unit_assigned.connect(changed)
	_watched[s] = [toggled, changed]


func _on_unit_changed(unit: Unit, s: Structure) -> void:
	if unit == null:
		s.set_meta(EMPTIED_META, Engine.get_process_frames())


func _on_player_toggled(s: Structure) -> void:
	if not is_instance_valid(s):
		return
	# The click emptied it -> the player wants it empty. Otherwise (staffed it, or tried to with
	# nobody free) they want it worked.
	if s.current_unit == null and s.get_meta(EMPTIED_META, -1) == Engine.get_process_frames():
		s.set_meta(SKIP_META, true)
	else:
		s.remove_meta(SKIP_META)


# ---- assignment -----------------------------------------------------------------------------

func _fill_jobs() -> void:
	var um: UnitsManager = GameState.units_manager
	var sm: StructuresManager = GameState.structures_manager
	if um == null or sm == null or GameState.stock_manager == null:
		return
	var free: Array[Unit] = []
	for u: Unit in um.units:
		if is_instance_valid(u) and u.current_structure == null and u.unit_resource.player_can_assign and not u.is_stunned:
			free.append(u)
	var spare := free.size() - int(_cfg("keep_idle", 0))
	var status := Time.get_ticks_msec() >= _next_status

	var special: bool = _cfg("special", false)
	var open: Array[Structure] = []
	var workers := {}      # product -> staffed count
	var demand := {}       # product -> extra need from staffed consumers
	var producing := {}    # product -> true if someone is making it
	for s: Structure in sm.structures:
		if not is_instance_valid(s) or not s.is_inside_tree() or s.structure_resource == null:
			continue
		var assign := s.get_config(AssignableStructureConfig) as AssignableStructureConfig
		if assign == null or not assign.can_assign:
			continue
		var produce := s.get_config(StockProduceStructureConfig) as StockProduceStructureConfig
		var fogged := GameState.coords != null and GameState.coords.get_fog(s.get_coords()) != null
		if fogged:
			# You can't reach fogged jobs; a worker there came from 0.5.0 of this mod.
			if s.current_unit and s.current_unit.unit_resource.player_can_assign:
				_say("calling %s back from %s under fog" % [s.current_unit.name, tr(s.structure_resource.name)])
				um.deassign_unit(s)
			continue
		if s.current_unit:
			if produce:
				for t in produce.produce:
					workers[t] = workers.get(t, 0) + 1
					producing[t] = true
				for t in produce.cost:
					demand[t] = demand.get(t, 0.0) + 1.0
			continue
		if s.has_meta(SKIP_META):
			continue
		if s.structure_resource.connection_required and not s.is_road_connect:
			continue
		if not special and s.structure_resource.structure_id in SPECIAL:
			continue
		if produce == null and not special:
			continue
		open.append(s)
	if status:
		_next_status = Time.get_ticks_msec() + 60000
		var top := workers.keys()
		top.sort_custom(func(a: Variant, b: Variant) -> bool: return workers[a] > workers[b])
		_say("status: %d workers, %d free, %d open jobs; staffed: %s" % [um.units.size(), free.size(), open.size(),
			", ".join(top.slice(0, 8).map(func(t: Variant) -> String: return "%s %d" % [_item_name(t), workers[t]]))])
	if open.is_empty() or spare <= 0:
		return

	var tasks := {}
	if GameState.tasks_manager:
		for t in GameState.tasks_manager.stocks_in_current_tasks:
			tasks[t] = true

	var made := 0
	while spare > 0 and not open.is_empty():
		var best: Structure = null
		var best_score := -1.0
		var best_dist := INF
		var best_staff := 1 << 30
		var unit: Unit = free[0]
		for s in open:
			var score := _score(s, workers, demand, producing, tasks)
			if score < 0:
				continue
			var dist := unit.global_position.distance_squared_to(s.global_position)
			var staff := _staff(s, workers)
			var tie := absf(score - best_score) <= 0.0001
			if score > best_score + 0.0001 or (tie and (staff < best_staff or (staff == best_staff and dist < best_dist))):
				best = s
				best_score = score
				best_dist = dist
				best_staff = staff
		if best == null:
			break
		um.assign_unit(best, unit)
		made += 1
		free.erase(unit)
		open.erase(best)
		spare -= 1
		var produce := best.get_config(StockProduceStructureConfig) as StockProduceStructureConfig
		if produce:
			for t in produce.produce:
				workers[t] = workers.get(t, 0) + 1
				producing[t] = true
			for t in produce.cost:
				demand[t] = demand.get(t, 0.0) + 1.0
		_say("%s -> %s (score %.2f)" % [unit.unit_resource.resource_path.get_file().get_basename().trim_suffix("_unit_resource"), tr(best.structure_resource.name), best_score])
		if free.is_empty():
			break
	if made > 0:
		SignalBus.request_stock_average_refresh.emit()    # what a manual assign does: income display


## Workers already on what this job makes (the least-covered of its products).
func _staff(s: Structure, workers: Dictionary) -> int:
	var produce := s.get_config(StockProduceStructureConfig) as StockProduceStructureConfig
	if produce == null or produce.produce.is_empty():
		return 0
	var n := 1 << 30
	for t in produce.produce:
		n = mini(n, workers.get(t, 0))
	return n


## need / (1 + workers on it); -1 = don't (inputs missing).
func _score(s: Structure, workers: Dictionary, demand: Dictionary, producing: Dictionary, tasks: Dictionary) -> float:
	var produce := s.get_config(StockProduceStructureConfig) as StockProduceStructureConfig
	if produce == null:
		return 0.5    # special jobs (ruins, nests, markets) when enabled: after real production
	for t in produce.cost:
		if GameState.stock_manager.get_stock(t) < produce.cost[t] * 3 and not producing.has(t):
			return -1.0
	var best := 0.0
	for t in produce.produce:
		var need: float = 1.0 + demand.get(t, 0.0)
		var item: StockItemResource = GameResources.get_stock_item(t)
		if item:
			if item.is_food():
				need += 0.5
			if item.used_to_build:
				need += 0.5
		if tasks.has(t):
			need += 1.0
		best = maxf(best, need / (1.0 + workers.get(t, 0)))
	return best


func _item_name(type: Variant) -> String:
	var item: StockItemResource = GameResources.get_stock_item(type)
	return tr(item.name) if item else str(type)


func _setter(key: String) -> Callable:
	return func(value: Variant) -> void:
		Cfg.set_value("autoassign", key, value)
		_settings.set_value("autoassign", key, value)
		_say("%s = %s" % [key, value])


func _cfg(key: String, default: Variant) -> Variant:
	return _settings.get_value("autoassign", key, default)


func _say(text: String) -> void:
	if loader:
		loader.say("autoassign: " + text)
