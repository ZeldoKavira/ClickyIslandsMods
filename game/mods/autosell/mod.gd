extends Node
## Auto-sell: fills the ship and sends it whenever it is back in port.
##
## Uses the same SignalBus requests as the port window's buttons (request_add_to_cargo,
## request_send_cargo), so cargo value, shipping buffs, task delivery and achievements all
## work exactly as if you had clicked it yourself.
##
## Cargo, in order: items for current tasks (optional, they count towards the task), then the
## sellable goods you've ticked, most valuable first. A good that a building on this island
## consumes (e.g. amber with a Jeweler, barrels with a cider factory) keeps `ingredient_keep`
## (100) back so production isn't starved; read live from the buildings' recipes.
## It waits until it can fill at least min_fill % of the hold, keeps `keep` of every good, and
## never touches a ship you are loading yourself (port window open, or cargo already in it).
## Optionally (amber_scarecrow, on by default) amber stops being sold once the Scarecrow is
## unlocked on this island (it comes with the Village stage; built or not doesn't matter).
## Settings: the Mods tab in the game's settings, or [autosell] in user://mod_settings.cfg.

const CHECK_EVERY_MS := 1000
const SCARECROW := "scarecrow_structure"

var loader: Node
var Cfg: GDScript
var _settings := ConfigFile.new()    # cached copy of user://mod_settings.cfg
var _next_check := 0
var _amber_was := -1    # last logged _amber_held() state (-1 = not yet)


func settings_title() -> String:
	return "Auto-sell"


func _ready() -> void:
	Cfg = loader.fresh("res://mods/settings/cfg.gd")
	_settings.load(Cfg.PATH)
	_say("up; %s" % ("on" if _cfg("enabled", true) else "off"))


func mod_unload() -> void:
	_say("unloaded")


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()    # real time, so the speed mod doesn't change the cadence
	if now < _next_check:
		return
	_next_check = now + CHECK_EVERY_MS
	if _cfg("enabled", true):
		_try_ship()


func _try_ship() -> void:
	if not GameState.level_active or GameState.stock_manager == null:
		return
	var sm := get_tree().get_first_node_in_group("selling_manager") as SellingManager
	if sm == null or not sm.is_inside_tree() or sm.is_shipping or not sm.current_cargo.is_empty():
		return
	var port_panel := get_tree().get_first_node_in_group("shipping_panel_container")
	if port_panel and port_panel.get_child_count() > 0:
		return    # the player has the port window open

	var amber_now := int(_amber_held())
	if amber_now != _amber_was:
		_amber_was = amber_now
		_say("amber: %s" % ("kept, the Scarecrow is unlocked" if amber_now else "sold as usual"))
	var capacity := sm.get_max_cargo_capacity()
	var free := capacity
	var keep: float = _cfg("keep", 0)
	var ingredient_keep: float = _cfg("ingredient_keep", 100)
	var inputs := _island_inputs()
	var plan: Array = []    # [type, amount]

	if _cfg("tasks", false):
		var task_keep: float = _cfg("task_keep", 50)
		for need in _task_needs():
			var amount := minf(floorf(GameState.stock_manager.get_stock(need[0]) - task_keep), minf(need[1], free))
			if amount >= 1:
				plan.append([need[0], amount])
				free -= amount

	for item in _sellable_items():
		if free < 1:
			break
		if not _cfg("sell_%s" % item.id, true):
			continue
		if item.type == Enums.StockItemType.Amber and _amber_held():
			continue
		var held := maxf(keep, ingredient_keep) if inputs.has(item.type) else keep
		var amount := minf(floorf(GameState.stock_manager.get_stock(item.type) - held), free)
		if amount >= 1:
			plan.append([item.type, amount])
			free -= amount

	var loaded := capacity - free
	if plan.is_empty() or loaded < capacity * float(_cfg("min_fill", 50)) / 100.0:
		return
	for step in plan:
		SignalBus.request_add_to_cargo.emit(step[0], step[1])
	if sm.current_cargo.is_empty():
		return
	var value := sm.current_cargo_value
	SignalBus.request_send_cargo.emit()
	_say("sent %d items worth %d gold" % [roundi(sm.current_cargo_capacity), roundi(value)])


## True when amber should stay home: the Scarecrow is unlocked on this island and the option is on.
func _amber_held() -> bool:
	if not _cfg("amber_scarecrow", true):
		return false
	var sm := GameState.structures_manager
	return sm != null and sm.unlocked.get(SCARECROW, false)


## [type, amount still needed] for every task in progress.
func _task_needs() -> Array:
	var out: Array = []
	var tm := GameState.tasks_manager
	if tm == null:
		return out
	for task_id: String in tm.tasks_status.keys():
		if tm.tasks_status[task_id] != TasksManager.TaskStatus.InProgress:
			continue
		var remaining: float = tm.tasks_goal.get(task_id, 0.0) - tm.tasks_progress.get(task_id, 0.0)
		var task: TaskResource = tm.resource_provider.get_resource(task_id)
		if task and remaining >= 1:
			out.append([task.stock_item, ceilf(remaining)])
	return out


## Stock types consumed by the production recipes of buildings on this island.
func _island_inputs() -> Dictionary:
	var out := {}
	var sm := GameState.structures_manager
	if sm == null:
		return out
	for structure: Structure in sm.structures:
		if not is_instance_valid(structure):
			continue
		var config := structure.get_config(StockProduceStructureConfig) as StockProduceStructureConfig
		if config and config.cost:
			for type in config.cost:
				out[type] = true
	return out


## Sellable stock items, most valuable first.
func _sellable_items() -> Array[StockItemResource]:
	var items: Array[StockItemResource] = []
	for type in GameResources.stock_item_types.keys():
		var item: StockItemResource = GameResources.get_stock_item(type)
		if item and item.is_sellable():
			items.append(item)
	items.sort_custom(func(a: StockItemResource, b: StockItemResource) -> bool: return a.gold_value > b.gold_value)
	return items


func build_settings(ui: Node, box: VBoxContainer) -> void:
	box.add_child(ui.check("Automatically fill and send the ship", _cfg("enabled", true), _setter("enabled")))
	box.add_child(ui.option("Send when the hold is at least", [
		["any amount", 0], ["25% full", 25], ["50% full", 50], ["75% full", 75], ["100% full", 100]],
		int(_cfg("min_fill", 50)), _setter("min_fill")))
	box.add_child(ui.spin("Always keep in stock (each good)", _cfg("keep", 0), 0, 100000, 10, _setter("keep")))
	box.add_child(ui.spin("Keep of goods your buildings use", _cfg("ingredient_keep", 100), 0, 100000, 10, _setter("ingredient_keep")))
	box.add_child(ui.check("Deliver items for current tasks first", _cfg("tasks", false), _setter("tasks")))
	box.add_child(ui.spin("   keeping at least (for building and production)", _cfg("task_keep", 50), 0, 100000, 10, _setter("task_keep")))
	box.add_child(ui.check("Stop selling amber once the Scarecrow is unlocked on the island%s" % ("  (unlocked here: amber kept)" if _amber_held() else ""),
		_cfg("amber_scarecrow", true), _setter("amber_scarecrow")))
	box.add_child(ui.label("Goods to sell:"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	var inputs := _island_inputs()
	for item in _sellable_items():
		var text := "%s (%d g)%s" % [tr(item.name), item.get_gold_value(), "  - used here" if inputs.has(item.type) else ""]
		var c: CheckBox = ui.check(text, _cfg("sell_%s" % item.id, true), _setter("sell_%s" % item.id))
		c.icon = item.icon
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(c)
	box.add_child(grid)


func _setter(key: String) -> Callable:
	return func(value: Variant) -> void:
		Cfg.set_value("autosell", key, value)
		_settings.set_value("autosell", key, value)
		_say("%s = %s" % [key, value])


func _cfg(key: String, default: Variant) -> Variant:
	return _settings.get_value("autosell", key, default)


func _say(text: String) -> void:
	if loader:
		loader.say("autosell: " + text)
