class_name CCShopPanel
extends Control
## The "Kabelbörse" shop overlay: 5 categories, all upgrades from balance.json,
## live affordability, and per-robot area assignment.

signal closed

const CATEGORIES: Array[String] = ["speed", "automation", "tools", "player", "comfort"]

var _built: bool = false
var _current_category: String = "speed"
var _title_label: Label
var _sub_label: Label
var _money_label: Label
var _close_btn: Button
var _tab_buttons: Dictionary = {}
var _category_title: Label
var _cards_box: VBoxContainer
var _scroll: ScrollContainer
var _robots_title: Label
var _robots_hint: Label
var _robots_box: VBoxContainer
var _robots_empty: Label
var _robots_scroll: ScrollContainer
var _hint_label: Label
var _tab_hint_label: Label
var _buy_buttons: Dictionary = {}
var _price_labels: Dictionary = {}
var _level_labels: Dictionary = {}
var _loc_nodes: Array = []
var _robots_dirty: bool = true
var _robot_sig: String = ""
var _robot_refresh_accum: float = 0.0
var _updating_robots: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not _built:
		_build()
		_built = true
	Events.money_changed.connect(_on_money_changed)
	Events.mbps_changed.connect(_on_mbps_changed)
	Events.upgrade_purchased.connect(_on_upgrade_purchased)
	Events.net_state_applied.connect(_on_external_refresh)
	Events.stats_changed.connect(_on_external_refresh)
	Events.robot_changed.connect(_on_robots_changed)
	Events.robot_assignment_changed.connect(_on_robot_assignment_changed)
	Events.settings_changed.connect(_on_settings_changed)


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.80)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var panel := PanelContainer.new()
	CCTheme.style_panel(panel, Color("#0C182CF7"), 22, 18, CCTheme.C_BORDER_STRONG, true)
	margin.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	# Header.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root.add_child(header)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 1)
	header.add_child(titles)
	_title_label = CCTheme.make_label("Kabelbörse", 30, CCTheme.C_INK, true)
	_title_label.set_meta("loc_key", "shop_title")
	titles.add_child(_title_label)
	_sub_label = CCTheme.make_label("", 14, CCTheme.C_MUTED)
	_sub_label.set_meta("loc_key", "shop_sub")
	titles.add_child(_sub_label)

	var money_pill := PanelContainer.new()
	money_pill.add_theme_stylebox_override("panel", CCTheme.box(Color("#1A2A17"), 12, Color(0.31, 0.94, 0.78, 0.45), 1, 14, 8))
	money_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_money_label = CCTheme.make_label("", 20, CCTheme.C_MINT, true)
	money_pill.add_child(_money_label)
	header.add_child(money_pill)

	_close_btn = CCTheme.make_button("Schließen", "ghost", true)
	_close_btn.set_meta("loc_key", "shop_close")
	_close_btn.custom_minimum_size = Vector2(130, 38)
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)
	var close_x := CCTheme.make_button("×", "ghost", true)
	close_x.custom_minimum_size = Vector2(40, 38)
	close_x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_x.pressed.connect(close)
	header.add_child(close_x)
	root.add_child(CCTheme.make_divider())

	# Body.
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	# Left tabs.
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 190
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	var tab_title := CCTheme.make_label("Sortiment", 13, CCTheme.C_DIM, true)
	tab_title.set_meta("loc_key", "shop_tab_hint")
	_tab_hint_label = tab_title
	left.add_child(tab_title)
	for cat in CATEGORIES:
		var tab := Button.new()
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tab.custom_minimum_size = Vector2(190, 44)
		tab.set_meta("category", cat)
		tab.pressed.connect(_on_tab_pressed.bind(cat))
		CCTheme.apply_button(tab, "tab")
		left.add_child(tab)
		_tab_buttons[cat] = tab
	var left_spacer := Control.new()
	left_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(left_spacer)
	_hint_label = CCTheme.make_label("", 12, CCTheme.C_DIM)
	_hint_label.set_meta("loc_key", "shop_hint")
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_hint_label)

	# Center card list.
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 6)
	body.add_child(center)
	_category_title = CCTheme.make_label("", 19, CCTheme.C_AMBER_HI, true)
	center.add_child(_category_title)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center.add_child(_scroll)
	_cards_box = VBoxContainer.new()
	_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_box.add_theme_constant_override("separation", 8)
	_scroll.add_child(_cards_box)

	# Right robot assignments.
	var right_panel := PanelContainer.new()
	CCTheme.style_panel(right_panel, Color(0.05, 0.095, 0.17, 0.85), 15, 12, CCTheme.C_BORDER, false)
	right_panel.custom_minimum_size.x = 316
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(right_panel)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 7)
	right_panel.add_child(right)
	_robots_title = CCTheme.make_label("Roboter-Aufträge", 18, CCTheme.C_BLUE, true)
	_robots_title.set_meta("loc_key", "shop_robots_title")
	right.add_child(_robots_title)
	_robots_hint = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	_robots_hint.set_meta("loc_key", "shop_robots_hint")
	_robots_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_robots_hint)
	right.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.16)))
	_robots_scroll = ScrollContainer.new()
	_robots_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_robots_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_robots_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(_robots_scroll)
	_robots_box = VBoxContainer.new()
	_robots_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_robots_box.add_theme_constant_override("separation", 8)
	_robots_scroll.add_child(_robots_box)
	_robots_empty = CCTheme.make_label("", 13, CCTheme.C_DIM)
	_robots_empty.set_meta("loc_key", "shop_robots_none")
	_robots_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_robots_box.add_child(_robots_empty)

	_collect_loc(self)


func _collect_loc(node: Node) -> void:
	if node.has_meta("loc_key"):
		_loc_nodes.append(node)
	for child in node.get_children():
		_collect_loc(child)


func _lang() -> String:
	return str(GameState.get_setting("language", "de"))


func _t(key: String, args: Dictionary = {}) -> String:
	return CCLoc.t(_lang(), key, args)


func _economy() -> Node:
	return get_tree().get_first_node_in_group("economy")


# ---------------------------------------------------------------------------
# Localization
# ---------------------------------------------------------------------------

func _apply_locale() -> void:
	var lang := _lang()
	for node_v in _loc_nodes:
		if not is_instance_valid(node_v):
			continue
		var node: Node = node_v
		var key := str(node.get_meta("loc_key"))
		if node is Label:
			(node as Label).text = _t(key)
		elif node is Button:
			(node as Button).text = _t(key)
	for cat in CATEGORIES:
		if _tab_buttons.has(cat):
			(_tab_buttons[cat] as Button).text = _t("shop_tab_" + cat)
	_refresh_money_label()
	_refresh_robots_hint()
	_update_category_title()


func _refresh_robots_hint() -> void:
	if _robots_hint == null:
		return
	var key := "shop_robots_hint"
	if Net.is_client():
		key = "shop_robots_client_hint"
	_robots_hint.text = _t(key)


func _refresh_money_label() -> void:
	if _money_label != null:
		_money_label.text = "%s · %s" % [_t("shop_money_label"), CCTheme.format_money(GameState.money, _lang())]


func _update_category_title() -> void:
	if _category_title == null:
		return
	var n := ConfigDB.get_upgrades_in_category(_current_category).size()
	_category_title.text = "%s  ·  %d" % [_t("shop_tab_" + _current_category), n]


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------

func open() -> void:
	if not _built:
		_build()
		_built = true
	visible = true
	_current_category = "speed"
	_apply_locale()
	_rebuild_tabs()
	_rebuild_cards()
	_robots_dirty = true
	_robot_sig = ""
	_rebuild_robots()
	_refresh_dynamic()
	_close_btn.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func apply_language() -> void:
	if not _built:
		return
	_apply_locale()
	_rebuild_tabs()
	if visible:
		_rebuild_cards()
		_robots_dirty = true
		_robot_sig = ""
		_rebuild_robots()
		_refresh_dynamic()


func _on_settings_changed() -> void:
	apply_language()


# ---------------------------------------------------------------------------
# Tabs & cards
# ---------------------------------------------------------------------------

func _on_tab_pressed(cat: String) -> void:
	if _current_category == cat:
		return
	_current_category = cat
	_rebuild_tabs()
	_rebuild_cards()
	_refresh_dynamic()
	_scroll.scroll_vertical = 0
	Events.sfx_requested.emit(GameTypes.SFX_CLICK, Vector3.ZERO)


func _rebuild_tabs() -> void:
	for cat in CATEGORIES:
		if _tab_buttons.has(cat):
			var btn: Button = _tab_buttons[cat]
			CCTheme.apply_button(btn, "tab_on" if cat == _current_category else "tab")
			btn.text = _t("shop_tab_" + cat)


func _rebuild_cards() -> void:
	for c in _cards_box.get_children():
		c.queue_free()
	_buy_buttons.clear()
	_price_labels.clear()
	_level_labels.clear()
	_update_category_title()
	var lang := _lang()
	for u_v in ConfigDB.get_upgrades_in_category(_current_category):
		var u: Dictionary = u_v
		_cards_box.add_child(_make_upgrade_card(u, lang))


func _make_upgrade_card(u: Dictionary, lang: String) -> PanelContainer:
	var cat := str(u.get("category", "speed"))
	var cat_col: Color = CCTheme.CATEGORY_COLORS.get(cat, CCTheme.C_AMBER)
	var uid := str(u.get("id", ""))
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", CCTheme.box(Color(0.07, 0.13, 0.23, 0.86), 14, Color(cat_col.r, cat_col.g, cat_col.b, 0.25), 1, 12, 10))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	# Glyph badge.
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(52, 52)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override("panel", CCTheme.box(Color(cat_col.r, cat_col.g, cat_col.b, 0.18), 14, Color(cat_col.r, cat_col.g, cat_col.b, 0.65), 1, 0, 0))
	var glyph := CCTheme.make_label(str(CCTheme.CATEGORY_GLYPHS.get(cat, "?")), 24, cat_col, true)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(glyph)
	row.add_child(badge)

	# Name + level + description.
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	info.add_child(top)
	var name_label := CCTheme.make_label(CCLoc.upgrade_name(u, lang), 19, CCTheme.C_INK, true)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(name_label)
	var lvl := CCTheme.make_label("", 13, CCTheme.C_AMBER_HI, true)
	lvl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(lvl)
	_level_labels[uid] = lvl
	var desc := CCTheme.make_label(CCLoc.upgrade_desc(u, lang), 14, CCTheme.C_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(desc)

	# Price + buy button.
	var buy_col := VBoxContainer.new()
	buy_col.custom_minimum_size.x = 154
	buy_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy_col.add_theme_constant_override("separation", 5)
	row.add_child(buy_col)
	var price := CCTheme.make_label("", 17, CCTheme.C_AMBER_HI, true)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	buy_col.add_child(price)
	_price_labels[uid] = price
	var btn := CCTheme.make_button("", "primary", true)
	btn.custom_minimum_size = Vector2(154, 38)
	btn.pressed.connect(_on_buy_pressed.bind(uid))
	buy_col.add_child(btn)
	_buy_buttons[uid] = btn
	return card


func _on_buy_pressed(upgrade_id: String) -> void:
	var ok := GameState.try_buy_upgrade(upgrade_id)
	if ok:
		Events.sfx_requested.emit(GameTypes.SFX_CLICK, Vector3.ZERO)


func _refresh_dynamic() -> void:
	if not _built:
		return
	var lang := _lang()
	_refresh_money_label()
	for uid_v in _buy_buttons.keys():
		var uid := str(uid_v)
		var u := ConfigDB.get_upgrade(uid)
		if u.is_empty():
			continue
		var level := GameState.get_upgrade_level(uid)
		var max_level := int(u.get("max_level", 1))
		var cost := GameState.get_upgrade_cost(uid)
		var btn: Button = _buy_buttons[uid]
		var price: Label = _price_labels[uid]
		var lvl: Label = _level_labels[uid]
		lvl.text = _t("shop_level", {"l": level, "m": max_level})
		if cost < 0.0:
			price.text = _t("shop_maxed")
			price.add_theme_color_override("font_color", CCTheme.C_MINT)
			btn.text = _t("shop_maxed")
			btn.disabled = true
			CCTheme.apply_button(btn, "ghost", true)
		else:
			price.text = CCTheme.format_money(cost, lang)
			var can := GameState.money + 0.0001 >= cost
			price.add_theme_color_override("font_color", CCTheme.C_AMBER_HI if can else CCTheme.C_CORAL)
			btn.text = _t("shop_buy")
			btn.disabled = not can
			btn.tooltip_text = "" if can else _t("shop_cannot_afford")
			CCTheme.apply_button(btn, "primary" if can else "ghost", true)


func _on_money_changed(_amount: float) -> void:
	if _built and visible:
		_refresh_dynamic()


func _on_mbps_changed(_mbps: float, _income: float) -> void:
	if _built and visible:
		_refresh_money_label()


func _on_upgrade_purchased(upgrade_id: String, _level: int) -> void:
	if not _built:
		return
	if visible:
		_refresh_dynamic()
		if str(ConfigDB.get_upgrade(upgrade_id).get("category", "")) == "automation":
			_robots_dirty = true
			_robot_refresh_accum = 0.0


func _on_external_refresh() -> void:
	if _built and visible:
		_refresh_dynamic()
		_robots_dirty = true


func _on_robots_changed(_kind: String, _count: int) -> void:
	_robots_dirty = true


func _on_robot_assignment_changed(_robot_id: String, _assignment: String) -> void:
	_robots_dirty = true


# ---------------------------------------------------------------------------
# Robots
# ---------------------------------------------------------------------------

func _get_robots() -> Array:
	var eco := _economy()
	if eco == null or not eco.has_method("get_robots"):
		return []
	var r: Variant = eco.call("get_robots")
	if typeof(r) == TYPE_ARRAY:
		return r as Array
	return []


func _assignment_parts(assignment: String) -> Array:
	if assignment.begins_with("ROW:"):
		return [1, assignment.substr(4)]
	if assignment.begins_with("RACK:"):
		return [2, assignment.substr(5)]
	return [0, ""]


func _build_robot_sig(robots: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for r_v in robots:
		if typeof(r_v) == TYPE_DICTIONARY:
			var r: Dictionary = r_v
			parts.append("%s|%s" % [str(r.get("id", "")), str(r.get("assignment", "ALL"))])
	return ";".join(parts)


func _rebuild_robots() -> void:
	if _robots_box == null:
		return
	_updating_robots = true
	var robots := _get_robots()
	_robot_sig = _build_robot_sig(robots)
	for c in _robots_box.get_children():
		if c != _robots_empty:
			c.queue_free()
	_robots_empty.visible = robots.is_empty()
	_robots_empty.text = _t("shop_robots_none")
	if not robots.is_empty():
		var lang := _lang()
		for r_v in robots:
			if typeof(r_v) != TYPE_DICTIONARY:
				continue
			_robots_box.add_child(_make_robot_entry(r_v as Dictionary, lang))
	_updating_robots = false


func _make_robot_entry(robot: Dictionary, lang: String) -> PanelContainer:
	var rid := str(robot.get("id", "robot"))
	var kind := str(robot.get("kind", rid.split("_")[0]))
	var number := 1
	var id_parts := rid.split("_")
	if id_parts.size() > 1 and id_parts[1].is_valid_int():
		number = int(id_parts[1])
	var kind_col: Color = CCTheme.C_BLUE
	match kind:
		"helper":
			kind_col = CCTheme.C_AMBER
		"cleaner":
			kind_col = CCTheme.C_MINT
		"maintenance":
			kind_col = CCTheme.C_VIOLET
		"cooler":
			kind_col = CCTheme.C_BLUE
	var assignment := str(robot.get("assignment", "ALL"))
	var parts := _assignment_parts(assignment)
	var scope: int = int(parts[0])
	var target_val: String = str(parts[1])

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", CCTheme.box(Color(0.08, 0.14, 0.25, 0.78), 11, Color(kind_col.r, kind_col.g, kind_col.b, 0.28), 1, 10, 8))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	card.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	box.add_child(head)
	var dot := ColorRect.new()
	dot.color = kind_col
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(dot)
	var name_l := CCTheme.make_label("%s %d" % [CCLoc.robot_kind_name(kind, lang), number], 15, CCTheme.C_INK, true)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	head.add_child(name_l)
	var state_l := CCTheme.make_label(CCLoc.robot_state_name(str(robot.get("state", "idle")), lang), 11, CCTheme.C_DIM)
	state_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(state_l)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 6)
	box.add_child(controls)

	var scope_opt := OptionButton.new()
	scope_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scope_opt.add_item(_t("assign_all"), 0)
	scope_opt.add_item(_t("shop_scope_row"), 1)
	scope_opt.add_item(_t("shop_scope_rack"), 2)
	scope_opt.select(clampi(scope, 0, 2))
	controls.add_child(scope_opt)

	var target_opt := OptionButton.new()
	target_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(target_opt)

	var fill_target := func(p_scope: int, preferred: String) -> void:
		target_opt.clear()
		if p_scope == 1:
			var rows := ConfigDB.get_row_ids()
			var sel := 0
			for i in range(rows.size()):
				var row := str(rows[i])
				target_opt.add_item(_t("assign_row", {"row": row}), i)
				if row == preferred:
					sel = i
			target_opt.select(sel)
		elif p_scope == 2:
			var sel2 := 0
			for i in range(ConfigDB.rack_defs.size()):
				var rack_id := str(ConfigDB.rack_defs[i].get("id", ""))
				target_opt.add_item(_t("assign_rack", {"rack": rack_id}), i)
				if rack_id == preferred:
					sel2 = i
			target_opt.select(sel2)
		target_opt.disabled = p_scope == 0

	fill_target.call(scope, target_val)

	var commit := func() -> void:
		if _updating_robots:
			return
		var sc := scope_opt.get_selected_id()
		var new_assignment := "ALL"
		if sc == 1:
			var row_idx := target_opt.get_selected_id()
			var rows := ConfigDB.get_row_ids()
			if row_idx >= 0 and row_idx < rows.size():
				new_assignment = "ROW:" + str(rows[row_idx])
		elif sc == 2:
			var r_idx := target_opt.get_selected_id()
			if r_idx >= 0 and r_idx < ConfigDB.rack_defs.size():
				new_assignment = "RACK:" + str(ConfigDB.rack_defs[r_idx].get("id", "AA"))
		var eco := _economy()
		if eco != null and eco.has_method("request_assign_robot"):
			eco.call("request_assign_robot", rid, new_assignment)
			Events.sfx_requested.emit(GameTypes.SFX_CLICK, Vector3.ZERO)
		_robots_dirty = true

	scope_opt.item_selected.connect(func(_idx: int) -> void:
		var sc := scope_opt.get_selected_id()
		if sc == 0:
			fill_target.call(0, "")
			commit.call()
		elif sc == 1:
			fill_target.call(1, "A")
			commit.call()
		else:
			fill_target.call(2, "AA")
			commit.call()
	)
	target_opt.item_selected.connect(func(_idx: int) -> void:
		commit.call()
	)
	return card


func _process(delta: float) -> void:
	if not visible or not _built:
		return
	_robot_refresh_accum += delta
	if _robot_refresh_accum >= 0.35:
		_robot_refresh_accum = 0.0
		var robots := _get_robots()
		var sig := _build_robot_sig(robots)
		if _robots_dirty or sig != _robot_sig:
			_robots_dirty = false
			_rebuild_robots()
		_refresh_money_label()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("shop"):
		get_viewport().set_input_as_handled()
		close()
