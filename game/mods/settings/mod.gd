extends Node
## Adds a "Mods" tab to the game's own settings window.
##
## The tab is filled by the other mods: every mod node under the loader that has
##   func build_settings(ui: Node, box: VBoxContainer) -> void
## gets a heading (settings_title() if it has one) and its own section; `ui` is this node, offering the widget helpers below so
## every mod's settings look alike. Values are stored with cfg.gd (user://mod_settings.cfg).
## When a mod hot-reloads while the window is open, the tab is rebuilt so no control is left
## wired to a freed mod.

const WINDOW_SCRIPT := "res://ui/settings_window_ui/settings_window_ui.gd"
const TAB_BUTTON_SCENE := "res://ui/settings_window_ui/nodes/settings_tab_button.tscn"
const SCROLL_SCRIPT := "res://ui/common/scrollable_scroll_container.gd"
const FEEDBACK_SCRIPT := "res://ui/common/button_feedback.gd"
const HEADING := "res://resources/theme/heading_1_label_settings.tres"
const TABS := "PanelContainer/MarginContainer/VBoxContainer/TabContainer"
const TAB_BUTTONS := "PanelContainer/MarginContainer/VBoxContainer/TabsButtonsPanel/MarginContainer/HFlowContainer"
const TAB_NAME := "ModsTab"
const BUTTON_NAME := "ModsTabButton"

var loader: Node
var _window: Control
var _rebuild_queued := false


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	loader.child_entered_tree.connect(_on_mods_changed)
	loader.child_exiting_tree.connect(_on_mods_changed)
	for node in get_tree().root.find_children("*", "Control", true, false):
		if _is_window(node):
			_attach(node)


func mod_unload() -> void:
	if loader.child_entered_tree.is_connected(_on_mods_changed):
		loader.child_entered_tree.disconnect(_on_mods_changed)
		loader.child_exiting_tree.disconnect(_on_mods_changed)
	_detach()


func _is_window(node: Node) -> bool:
	var s: Script = node.get_script()
	return s != null and s.resource_path == WINDOW_SCRIPT


func _on_node_added(node: Node) -> void:
	if _is_window(node):
		node.ready.connect(_attach.bind(node), CONNECT_ONE_SHOT)


func _on_mods_changed(node: Node) -> void:
	if node != self and is_instance_valid(_window) and not _rebuild_queued:
		_rebuild_queued = true
		_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	if is_instance_valid(_window):
		var tabs: TabContainer = _window.get_node(TABS)
		var was_open := tabs.current_tab == _tab_index(tabs)
		var window := _window
		_detach()
		_attach(window)
		if was_open:
			tabs.current_tab = _tab_index(tabs)


func _attach(window: Control) -> void:
	var tabs: TabContainer = window.get_node_or_null(TABS)
	var buttons: Control = window.get_node_or_null(TAB_BUTTONS)
	if tabs == null or buttons == null or tabs.has_node(TAB_NAME):
		return
	_window = window

	# Page, built like the game's own tabs: ScrollContainer > MarginContainer > VBox.
	var page := ScrollContainer.new()
	var scroll_script := load(SCROLL_SCRIPT)
	if scroll_script:
		page.set_script(scroll_script)    # before it has children or enters the tree (@onready)
	page.name = TAB_NAME
	page.custom_minimum_size = Vector2(0, 240)
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 4)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 32)
	margin.add_child(box)
	page.add_child(margin)
	tabs.add_child(page)

	for mod in loader.get_children():
		if mod.has_method("build_settings"):
			var section := VBoxContainer.new()
			section.add_theme_constant_override("separation", 12)
			var title := Label.new()
			title.text = mod.settings_title() if mod.has_method("settings_title") else String(mod.name).capitalize()
			title.label_settings = load(HEADING)
			section.add_child(title)
			var rows := VBoxContainer.new()
			rows.add_theme_constant_override("separation", 4)
			section.add_child(rows)
			box.add_child(section)
			mod.build_settings(self, rows)
	if box.get_child_count() == 0:
		box.add_child(label("No mod has settings."))

	# Tab button, the game's own scene, placed before Credits (which the game keeps last).
	var button: Button = load(TAB_BUTTON_SCENE).instantiate()
	button.name = BUTTON_NAME
	button.text = "Mods"
	button.index = _tab_index(tabs)
	button.tab_container = tabs
	buttons.add_child(button)
	buttons.move_child(button, maxi(buttons.get_child_count() - 2, 0))


func _detach() -> void:
	if not is_instance_valid(_window):
		_window = null
		return
	var tabs: TabContainer = _window.get_node_or_null(TABS)
	if tabs and tabs.has_node(TAB_NAME):
		if tabs.current_tab == _tab_index(tabs):
			tabs.current_tab = 0
		var page := tabs.get_node(TAB_NAME)
		tabs.remove_child(page)
		page.queue_free()
	var button := _window.get_node_or_null(TAB_BUTTONS + "/" + BUTTON_NAME)
	if button:
		button.get_parent().remove_child(button)
		button.queue_free()
	_window = null


func _tab_index(tabs: TabContainer) -> int:
	var page := tabs.get_node_or_null(TAB_NAME)
	return page.get_index() if page else -1


# ---- widget helpers for build_settings -------------------------------------------------

func label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func check(text: String, value: bool, on_change: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	c.button_pressed = value
	c.toggled.connect(on_change)
	_feedback(c)
	return c


## Dropdown. choices: Array of [label, value]; on_change gets the value.
func option(text: String, choices: Array, value: Variant, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_child(label(text))
	var o := OptionButton.new()
	for i in choices.size():
		o.add_item(str(choices[i][0]), i)
		if choices[i][1] == value:
			o.select(i)
	o.item_selected.connect(func(i: int) -> void: on_change.call(choices[i][1]))
	_feedback(o)
	row.add_child(o)
	return row


func spin(text: String, value: float, lo: float, hi: float, step: float, on_change: Callable, suffix := "") -> Control:
	var row := HBoxContainer.new()
	row.add_child(label(text))
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.suffix = suffix
	s.custom_minimum_size.x = 110
	s.value_changed.connect(on_change)
	row.add_child(s)
	return row


func _feedback(button: BaseButton) -> void:
	var script := load(FEEDBACK_SCRIPT)
	if script:
		var fb := Node.new()
		fb.set_script(script)
		fb.set("hover_audio", "")
		button.add_child(fb)
