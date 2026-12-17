extends CanvasLayer
## UIRoot: main menu, lobby/join flow, HUD container, pause, settings, shop,
## map, chat coordination and all menu <-> game transitions.

var _root: Control
var _menu_layer: Control
var _hud: CCGameHud
var _pause_overlay: Control
var _reconnect_overlay: Control
var _settings_panel: CCSettingsPanel
var _shop_panel: CCShopPanel
var _map_panel: CCMapPanel

# Menu pages.
var _menu_pages: Dictionary = {}
var _menu_page: String = "main"
var _ui_loc_nodes: Array = []
var _continue_btn: Button
var _solo_btn: Button
var _save_info_label: Label
var _menu_notice_label: Label
var _menu_notice_key: String = ""
var _menu_notice_args: Dictionary = {}
var _menu_notice_tone: String = "warn"
var _lang_quick_btn: Button
var _host_name_edit: LineEdit
var _host_port_edit: LineEdit
var _host_max_opt: OptionButton
var _host_error_label: Label
var _host_error_key: String = ""
var _join_name_edit: LineEdit
var _join_address_edit: LineEdit
var _join_port_edit: LineEdit
var _join_error_label: Label
var _join_error_key: String = ""
var _connecting_title: Label
var _connecting_status: Label
var _connecting_spinner: Label
var _connecting_cancel_btn: Button
var _lobby_room_label: Label
var _lobby_hint: Label
var _lobby_players_box: VBoxContainer
var _lobby_start_btn: Button
var _lobby_leave_btn: Button
var _lobby_connecting: Label

# Pause.
var _pause_title: Label
var _pause_sub: Label
var _pause_continue_btn: Button
var _pause_settings_btn: Button
var _pause_save_btn: Button
var _pause_menu_btn: Button
var _pause_quit_btn: Button
var _pause_summary: Label
var _pause_save_info: Label
var _pause_coop_hint: Label

# Reconnect overlay.
var _reconnect_spinner: Label
var _reconnect_title: Label
var _reconnect_status: Label
var _reconnect_leave_btn: Button

# State.
var _game_visible: bool = false
var _overlay: String = ""             # "" | "pause" | "settings" | "shop" | "map"
var _settings_from: String = "menu"   # "menu" | "pause"
var _chat_active: bool = false
var _in_lobby: bool = false
var _lobby_is_host: bool = false
var _net_mode: String = ""            # "" | "joining" | "client_lobby" | "host_lobby" | "host_game" | "client_game"
var _connect_pending: bool = false
var _returning: bool = false
var _reconnect_shown: bool = false
var _session_is_client: bool = false
var _pending_toast_key: String = ""
var _spinner_time: float = 0.0
var _menu_refresh_accum: float = 0.0
var _built: bool = false

# Client-side reconnect watchdog: ENet can take ~30 s to report a failed connect
# to a closed port. We cap each visual attempt so three attempts finish in a
# reasonable time while a restarted LAN host can still be reached quickly.
const UI_RECONNECT_ATTEMPT_TIMEOUT := 2.5
var _ui_reconnect_attempt: int = 0
var _ui_reconnect_timer: float = 0.0
var _reconnect_watchdog: bool = false
var _reconnect_aborting: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_build_all()
	_connect_events()
	_apply_locale()
	_show_menu_page("main")
	_refresh_menu_static()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_controls()


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

func _build_all() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = CCTheme.make_theme()
	add_child(_root)

	_build_menu()
	_hud = CCGameHud.new()
	_hud.name = "GameHud"
	_root.add_child(_hud)
	_hud.chat_active_changed.connect(_on_chat_active_changed)
	_build_pause_overlay()
	_build_reconnect_overlay()

	_settings_panel = CCSettingsPanel.new()
	_settings_panel.name = "SettingsPanel"
	_root.add_child(_settings_panel)
	_settings_panel.closed.connect(_on_settings_closed)

	_shop_panel = CCShopPanel.new()
	_shop_panel.name = "ShopPanel"
	_root.add_child(_shop_panel)
	_shop_panel.closed.connect(_on_shop_closed)

	_map_panel = CCMapPanel.new()
	_map_panel.name = "MapPanel"
	_root.add_child(_map_panel)
	_map_panel.closed.connect(_on_map_closed)

	_built = true


func _reg(node: Node, key: String) -> void:
	node.set_meta("loc_key", key)
	_ui_loc_nodes.append(node)


func _build_menu() -> void:
	_menu_layer = Control.new()
	_menu_layer.name = "MenuLayer"
	_menu_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_menu_layer)

	# Soft vignette so the 3D hall stays visible on the right.
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.03, 0.06, 0.22)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_layer.add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_layer.add_child(margin)

	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 20)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(layout)

	# Left card with pages.
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(472, 0)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.035, 0.07, 0.13, 0.93), 26, 26, CCTheme.C_BORDER_STRONG, true))
	layout.add_child(card)
	var stack := Control.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stack)
	for page_name in ["main", "host_form", "join_form", "connecting", "lobby"]:
		var page := VBoxContainer.new()
		page.name = "Page_" + page_name
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		page.add_theme_constant_override("separation", 8)
		page.visible = false
		stack.add_child(page)
		_menu_pages[page_name] = page

	_build_menu_main(_menu_pages["main"])
	_build_menu_host(_menu_pages["host_form"])
	_build_menu_join(_menu_pages["join_form"])
	_build_menu_connecting(_menu_pages["connecting"])
	_build_menu_lobby(_menu_pages["lobby"])

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(spacer)

	# Right column: shift board aligned to the bottom.
	var right_col := VBoxContainer.new()
	right_col.alignment = BoxContainer.ALIGNMENT_END
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(right_col)
	right_col.add_child(_build_board_panel())

	# Language quick-toggle, top right.
	_lang_quick_btn = CCTheme.make_button("EN", "chip", true)
	_lang_quick_btn.anchor_left = 1.0
	_lang_quick_btn.anchor_right = 1.0
	_lang_quick_btn.offset_left = -130
	_lang_quick_btn.offset_right = -34
	_lang_quick_btn.offset_top = 22
	_lang_quick_btn.offset_bottom = 60
	_lang_quick_btn.tooltip_text = "DE / EN"
	_lang_quick_btn.pressed.connect(_on_lang_quick_pressed)
	_menu_layer.add_child(_lang_quick_btn)


func _build_menu_main(page: VBoxContainer) -> void:
	var kicker_row := HBoxContainer.new()
	kicker_row.add_theme_constant_override("separation", 8)
	page.add_child(kicker_row)
	var bar := ColorRect.new()
	bar.color = CCTheme.C_AMBER
	bar.custom_minimum_size = Vector2(22, 2)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kicker_row.add_child(bar)
	var kicker := CCTheme.make_label("DEINE SCHICHT BEGINNT", 12, CCTheme.C_AMBER_HI, true)
	_reg(kicker, "menu_kicker")
	kicker_row.add_child(kicker)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	page.add_child(title_row)
	var t1 := CCTheme.make_label("Cable", 56, CCTheme.C_INK, true)
	t1.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.08, 0.65))
	t1.add_theme_constant_override("outline_size", 4)
	title_row.add_child(t1)
	var t2 := CCTheme.make_label("Chaos", 56, CCTheme.C_AMBER, true)
	t2.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.08, 0.65))
	t2.add_theme_constant_override("outline_size", 4)
	title_row.add_child(t2)

	var doodle := CCWidgets.CCCableDoodle.new()
	doodle.custom_minimum_size = Vector2(0, 46)
	page.add_child(doodle)

	var tagline := CCTheme.make_label("", 16, CCTheme.C_MUTED)
	_reg(tagline, "menu_tagline")
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tagline.custom_minimum_size.y = 48
	page.add_child(tagline)
	page.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.2)))

	_solo_btn = CCTheme.make_button("Solo spielen", "primary")
	_solo_btn.custom_minimum_size = Vector2(0, 54)
	_solo_btn.set_meta("loc_key", "menu_solo")
	_ui_loc_nodes.append(_solo_btn)
	_solo_btn.pressed.connect(_on_solo_pressed)
	page.add_child(_solo_btn)

	_continue_btn = CCTheme.make_button("Fortsetzen", "mint")
	_continue_btn.custom_minimum_size = Vector2(0, 46)
	_continue_btn.set_meta("loc_key", "menu_resume")
	_ui_loc_nodes.append(_continue_btn)
	_continue_btn.pressed.connect(_on_continue_pressed)
	page.add_child(_continue_btn)

	var host_btn := CCTheme.make_button("Koop hosten", "secondary")
	host_btn.custom_minimum_size = Vector2(0, 46)
	host_btn.set_meta("loc_key", "menu_host")
	_ui_loc_nodes.append(host_btn)
	host_btn.pressed.connect(_on_menu_page_button.bind("host_form"))
	page.add_child(host_btn)

	var join_btn := CCTheme.make_button("Beitreten", "secondary")
	join_btn.custom_minimum_size = Vector2(0, 46)
	join_btn.set_meta("loc_key", "menu_join")
	_ui_loc_nodes.append(join_btn)
	join_btn.pressed.connect(_on_menu_page_button.bind("join_form"))
	page.add_child(join_btn)

	var small_row := HBoxContainer.new()
	small_row.add_theme_constant_override("separation", 8)
	page.add_child(small_row)
	var settings_btn := CCTheme.make_button("Einstellungen", "ghost", true)
	settings_btn.custom_minimum_size = Vector2(0, 40)
	settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_btn.set_meta("loc_key", "menu_settings")
	_ui_loc_nodes.append(settings_btn)
	settings_btn.pressed.connect(_on_menu_settings_pressed)
	small_row.add_child(settings_btn)
	var quit_btn := CCTheme.make_button("Beenden", "ghost", true)
	quit_btn.custom_minimum_size = Vector2(0, 40)
	quit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit_btn.set_meta("loc_key", "menu_quit")
	_ui_loc_nodes.append(quit_btn)
	quit_btn.pressed.connect(_on_quit_pressed)
	small_row.add_child(quit_btn)

	_save_info_label = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	_save_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_save_info_label.visible = false
	page.add_child(_save_info_label)

	_menu_notice_label = CCTheme.make_label("", 13, CCTheme.C_AMBER_HI, true)
	_menu_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_menu_notice_label.visible = false
	page.add_child(_menu_notice_label)

	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(filler)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	page.add_child(footer)
	var tip := CCTheme.make_label("", 11, CCTheme.C_DIM)
	_reg(tip, "menu_tip")
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(tip)
	var version := CCTheme.make_label("", 11, CCTheme.C_DIM)
	_reg(version, "menu_version")
	version.size_flags_vertical = Control.SIZE_SHRINK_END
	footer.add_child(version)


func _build_board_panel() -> PanelContainer:
	var board := PanelContainer.new()
	board.custom_minimum_size = Vector2(318, 0)
	board.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.035, 0.07, 0.13, 0.84), 18, 18, CCTheme.C_BORDER, true))
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	board.add_child(box)
	var title := CCTheme.make_label("SCHICHTBOARD", 12, CCTheme.C_MUTED, true)
	_reg(title, "menu_board_title")
	box.add_child(title)
	var big_row := HBoxContainer.new()
	big_row.add_theme_constant_override("separation", 10)
	box.add_child(big_row)
	var big := CCTheme.make_label("77", 46, CCTheme.C_AMBER, true)
	big_row.add_child(big)
	var big_col := VBoxContainer.new()
	big_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	big_col.add_theme_constant_override("separation", 0)
	big_row.add_child(big_col)
	var big_lbl := CCTheme.make_label("77 Racks · 20 Reihen", 15, CCTheme.C_INK, true)
	_reg(big_lbl, "menu_board_big")
	big_col.add_child(big_lbl)
	var big_sub := CCTheme.make_label("640 Kabel warten auf ihren Stecker.", 11, CCTheme.C_DIM)
	_reg(big_sub, "menu_board_sub")
	big_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	big_col.add_child(big_sub)
	box.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.18)))
	var features := [
		["menu_feature_rows", CCTheme.C_AMBER],
		["menu_feature_cables", CCTheme.C_MINT],
		["menu_feature_coop", CCTheme.C_BLUE],
		["menu_feature_cozy", Color("#FF8DB5")],
	]
	for f_v in features:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var dot := ColorRect.new()
		dot.color = f_v[1]
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var lbl := CCTheme.make_label("", 13, CCTheme.C_MUTED)
		_reg(lbl, str(f_v[0]))
		row.add_child(lbl)
		box.add_child(row)
	return board


func _make_kicker(parent: VBoxContainer, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var bar := ColorRect.new()
	bar.color = CCTheme.C_AMBER
	bar.custom_minimum_size = Vector2(20, 2)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	var kicker := CCTheme.make_label("", 12, CCTheme.C_AMBER_HI, true)
	_reg(kicker, key)
	row.add_child(kicker)


func _build_menu_host(page: VBoxContainer) -> void:
	_make_kicker(page, "menu_host")
	var title := CCTheme.make_label("", 31, CCTheme.C_INK, true)
	_reg(title, "host_title")
	page.add_child(title)
	var sub := CCTheme.make_label("", 14, CCTheme.C_MUTED)
	_reg(sub, "host_sub")
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)
	page.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.2)))

	_host_name_edit = LineEdit.new()
	_host_name_edit.max_length = 18
	_host_name_edit.custom_minimum_size.y = 42
	_host_name_edit.text = str(GameState.get_setting("player_name", "Techie"))
	page.add_child(_make_field("field_name", _host_name_edit))
	_host_name_edit.text_submitted.connect(func(_t: String) -> void: _on_host_open_pressed())

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	page.add_child(row)
	_host_port_edit = LineEdit.new()
	_host_port_edit.text = "7777"
	_host_port_edit.max_length = 5
	_host_port_edit.custom_minimum_size = Vector2(0, 42)
	_host_port_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_port_edit.text_submitted.connect(func(_t: String) -> void: _on_host_open_pressed())
	row.add_child(_make_field("field_port", _host_port_edit))
	_host_max_opt = OptionButton.new()
	_host_max_opt.custom_minimum_size = Vector2(150, 42)
	for n in range(2, 7):
		_host_max_opt.add_item(str(n), n)
	_host_max_opt.select(4)
	row.add_child(_make_field("field_max_players", _host_max_opt))

	_host_error_label = CCTheme.make_label("", 13, CCTheme.C_CORAL, true)
	_host_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_host_error_label.visible = false
	page.add_child(_host_error_label)
	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(filler)
	var open_btn := CCTheme.make_button("", "primary")
	open_btn.custom_minimum_size = Vector2(0, 50)
	_reg(open_btn, "btn_open_lobby")
	open_btn.pressed.connect(_on_host_open_pressed)
	page.add_child(open_btn)
	var back_btn := CCTheme.make_button("", "ghost")
	back_btn.custom_minimum_size = Vector2(0, 44)
	_reg(back_btn, "btn_back")
	back_btn.pressed.connect(_on_menu_page_button.bind("main"))
	page.add_child(back_btn)


func _build_menu_join(page: VBoxContainer) -> void:
	_make_kicker(page, "menu_join")
	var title := CCTheme.make_label("", 31, CCTheme.C_INK, true)
	_reg(title, "join_title")
	page.add_child(title)
	var sub := CCTheme.make_label("", 14, CCTheme.C_MUTED)
	_reg(sub, "join_sub")
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)
	page.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.2)))

	_join_name_edit = LineEdit.new()
	_join_name_edit.max_length = 18
	_join_name_edit.custom_minimum_size.y = 42
	_join_name_edit.text = str(GameState.get_setting("player_name", "Techie"))
	page.add_child(_make_field("field_name", _join_name_edit))
	_join_address_edit = LineEdit.new()
	_join_address_edit.text = "127.0.0.1"
	_join_address_edit.max_length = 64
	_join_address_edit.custom_minimum_size.y = 42
	_join_address_edit.text_submitted.connect(func(_t: String) -> void: _on_join_connect_pressed())
	page.add_child(_make_field("field_address", _join_address_edit))
	_join_port_edit = LineEdit.new()
	_join_port_edit.text = "7777"
	_join_port_edit.max_length = 5
	_join_port_edit.custom_minimum_size.y = 42
	_join_port_edit.text_submitted.connect(func(_t: String) -> void: _on_join_connect_pressed())
	page.add_child(_make_field("field_port", _join_port_edit))

	_join_error_label = CCTheme.make_label("", 13, CCTheme.C_CORAL, true)
	_join_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_error_label.visible = false
	page.add_child(_join_error_label)
	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(filler)
	var connect_btn := CCTheme.make_button("", "primary")
	connect_btn.custom_minimum_size = Vector2(0, 50)
	_reg(connect_btn, "btn_connect")
	connect_btn.pressed.connect(_on_join_connect_pressed)
	page.add_child(connect_btn)
	var back_btn := CCTheme.make_button("", "ghost")
	back_btn.custom_minimum_size = Vector2(0, 44)
	_reg(back_btn, "btn_back")
	back_btn.pressed.connect(_on_menu_page_button.bind("main"))
	page.add_child(back_btn)


func _build_menu_connecting(page: VBoxContainer) -> void:
	_make_kicker(page, "menu_join")
	_connecting_title = CCTheme.make_label("", 31, CCTheme.C_INK, true)
	_reg(_connecting_title, "join_title")
	page.add_child(_connecting_title)
	var filler_top := Control.new()
	filler_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(filler_top)
	_connecting_spinner = CCTheme.make_label("...", 54, CCTheme.C_AMBER, true)
	_connecting_spinner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(_connecting_spinner)
	_connecting_status = CCTheme.make_label("", 16, CCTheme.C_MUTED)
	_connecting_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_connecting_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_connecting_status)
	var filler_bottom := Control.new()
	filler_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(filler_bottom)
	_connecting_cancel_btn = CCTheme.make_button("", "ghost")
	_connecting_cancel_btn.custom_minimum_size = Vector2(0, 44)
	_reg(_connecting_cancel_btn, "btn_back")
	_connecting_cancel_btn.pressed.connect(_on_connecting_cancel_pressed)
	page.add_child(_connecting_cancel_btn)


func _build_menu_lobby(page: VBoxContainer) -> void:
	_make_kicker(page, "lobby_title")
	var title := CCTheme.make_label("", 31, CCTheme.C_INK, true)
	_reg(title, "lobby_title")
	page.add_child(title)
	_lobby_room_label = CCTheme.make_label("", 14, CCTheme.C_AMBER_HI, true)
	_lobby_room_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_lobby_room_label)
	page.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.2)))
	_lobby_players_box = VBoxContainer.new()
	_lobby_players_box.add_theme_constant_override("separation", 6)
	_lobby_players_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(_lobby_players_box)
	_lobby_connecting = CCTheme.make_label("", 14, CCTheme.C_MINT, true)
	_lobby_connecting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_connecting.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_lobby_connecting)
	_lobby_hint = CCTheme.make_label("", 13, CCTheme.C_MUTED)
	_lobby_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_lobby_hint)
	_lobby_start_btn = CCTheme.make_button("", "primary")
	_lobby_start_btn.custom_minimum_size = Vector2(0, 50)
	_reg(_lobby_start_btn, "btn_start_game")
	_lobby_start_btn.pressed.connect(_on_lobby_start_pressed)
	page.add_child(_lobby_start_btn)
	_lobby_leave_btn = CCTheme.make_button("", "ghost")
	_lobby_leave_btn.custom_minimum_size = Vector2(0, 44)
	_reg(_lobby_leave_btn, "btn_leave_lobby")
	_lobby_leave_btn.pressed.connect(_on_lobby_leave_pressed)
	page.add_child(_lobby_leave_btn)


func _make_field(label_key: String, control: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var lbl := CCTheme.make_label("", 12, CCTheme.C_MUTED, true)
	_reg(lbl, label_key)
	box.add_child(lbl)
	box.add_child(control)
	return box


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_root.add_child(_pause_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)
	var panel := PanelContainer.new()
	CCTheme.style_panel(panel, Color("#0D1A2FF7"), 22, 26, CCTheme.C_BORDER_STRONG, true)
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	_pause_title = CCTheme.make_label("", 34, CCTheme.C_INK, true)
	_reg(_pause_title, "pause_title")
	box.add_child(_pause_title)
	_pause_sub = CCTheme.make_label("", 14, CCTheme.C_MUTED)
	_reg(_pause_sub, "pause_sub")
	_pause_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_pause_sub)
	_pause_coop_hint = CCTheme.make_label("", 13, CCTheme.C_AMBER_HI, true)
	_reg(_pause_coop_hint, "pause_coop_hint")
	_pause_coop_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_pause_coop_hint)
	box.add_child(CCTheme.make_divider())
	_pause_summary = CCTheme.make_label("", 13, CCTheme.C_MUTED)
	_pause_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_pause_summary)
	box.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.16)))

	_pause_continue_btn = CCTheme.make_button("", "primary")
	_pause_continue_btn.custom_minimum_size = Vector2(0, 50)
	_reg(_pause_continue_btn, "pause_continue")
	_pause_continue_btn.pressed.connect(_on_pause_continue_pressed)
	box.add_child(_pause_continue_btn)

	_pause_save_btn = CCTheme.make_button("", "mint")
	_pause_save_btn.custom_minimum_size = Vector2(0, 46)
	_reg(_pause_save_btn, "pause_save")
	_pause_save_btn.pressed.connect(_on_pause_save_pressed)
	box.add_child(_pause_save_btn)

	_pause_settings_btn = CCTheme.make_button("", "secondary")
	_pause_settings_btn.custom_minimum_size = Vector2(0, 46)
	_reg(_pause_settings_btn, "pause_settings")
	_pause_settings_btn.pressed.connect(_on_pause_settings_pressed)
	box.add_child(_pause_settings_btn)

	_pause_menu_btn = CCTheme.make_button("", "ghost")
	_pause_menu_btn.custom_minimum_size = Vector2(0, 44)
	_reg(_pause_menu_btn, "pause_menu")
	_pause_menu_btn.pressed.connect(_on_pause_menu_pressed)
	box.add_child(_pause_menu_btn)

	_pause_quit_btn = CCTheme.make_button("", "ghost")
	_pause_quit_btn.custom_minimum_size = Vector2(0, 44)
	_reg(_pause_quit_btn, "pause_quit")
	_pause_quit_btn.pressed.connect(_on_quit_pressed)
	box.add_child(_pause_quit_btn)

	_pause_save_info = CCTheme.make_label("", 13, CCTheme.C_MINT, true)
	_pause_save_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_save_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_save_info.visible = false
	box.add_child(_pause_save_info)


func _build_reconnect_overlay() -> void:
	_reconnect_overlay = Control.new()
	_reconnect_overlay.name = "ReconnectOverlay"
	_reconnect_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reconnect_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_reconnect_overlay.visible = false
	_root.add_child(_reconnect_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_reconnect_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reconnect_overlay.add_child(center)
	var panel := PanelContainer.new()
	CCTheme.style_panel(panel, Color("#0D1A2FF7"), 22, 26, Color(1.0, 0.7, 0.25, 0.65), true)
	panel.custom_minimum_size = Vector2(460, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_reconnect_spinner = CCTheme.make_label("...", 44, CCTheme.C_AMBER, true)
	_reconnect_spinner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_reconnect_spinner)
	_reconnect_title = CCTheme.make_label("Verbindung verloren", 26, CCTheme.C_INK, true)
	_reg(_reconnect_title, "reconnect_title")
	_reconnect_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_reconnect_title)
	_reconnect_status = CCTheme.make_label("", 15, CCTheme.C_MUTED)
	_reconnect_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reconnect_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_reconnect_status)
	_reconnect_leave_btn = CCTheme.make_button("", "ghost")
	_reconnect_leave_btn.custom_minimum_size = Vector2(0, 44)
	_reg(_reconnect_leave_btn, "btn_to_menu")
	_reconnect_leave_btn.pressed.connect(_on_reconnect_leave_pressed)
	box.add_child(_reconnect_leave_btn)


func _connect_events() -> void:
	Events.game_started.connect(_on_game_started)
	Events.game_reset.connect(_on_game_reset)
	Events.settings_changed.connect(_on_settings_changed)
	Events.connection_changed.connect(_on_connection_changed)
	Events.player_list_changed.connect(_on_player_list_changed)
	Events.toast.connect(_on_ui_toast)


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

func _lang() -> String:
	return str(GameState.get_setting("language", "de"))


func _t(key: String, args: Dictionary = {}) -> String:
	return CCLoc.t(_lang(), key, args)


func _click() -> void:
	Events.sfx_requested.emit(GameTypes.SFX_CLICK, Vector3.ZERO)


func _get_player() -> Node:
	return get_tree().get_first_node_in_group("local_player")


func _get_economy() -> Node:
	return get_tree().get_first_node_in_group("economy")


func _apply_locale() -> void:
	if not _built:
		return
	for node_v in _ui_loc_nodes:
		if not is_instance_valid(node_v):
			continue
		var node: Node = node_v
		var key := str(node.get_meta("loc_key", ""))
		if key.is_empty():
			continue
		if node is Label:
			(node as Label).text = _t(key)
		elif node is Button:
			(node as Button).text = _t(key)
		elif node is LineEdit:
			(node as LineEdit).placeholder_text = _t(key)
		elif node is RichTextLabel:
			(node as RichTextLabel).text = _t(key)
	if _lang_quick_btn != null:
		_lang_quick_btn.text = _t("lang_switch")
	if _host_error_key != "":
		_host_error_label.text = _t(_host_error_key)
	if _join_error_key != "":
		_join_error_label.text = _t(_join_error_key)
	_refresh_menu_static()
	if _in_lobby:
		_refresh_lobby()
	if _reconnect_shown:
		_refresh_reconnect_text()
	if _built:
		_shop_panel.apply_language()
		_map_panel.apply_language()


func _set_host_error(key: String, args: Dictionary = {}) -> void:
	_host_error_key = key
	_host_error_label.text = _t(key, args) if not key.is_empty() else ""
	_host_error_label.visible = not key.is_empty()


func _set_join_error(key: String, args: Dictionary = {}) -> void:
	_join_error_key = key
	_join_error_label.text = _t(key, args) if not key.is_empty() else ""
	_join_error_label.visible = not key.is_empty()


func _set_menu_notice(key: String, args: Dictionary = {}, tone: String = "warn") -> void:
	_menu_notice_key = key
	_menu_notice_args = args
	_menu_notice_tone = tone
	_update_menu_notice()


func _update_menu_notice() -> void:
	if _menu_notice_label == null:
		return
	if _menu_notice_key.is_empty():
		_menu_notice_label.visible = false
		return
	_menu_notice_label.visible = true
	_menu_notice_label.text = _t(_menu_notice_key, _menu_notice_args)
	if _menu_notice_tone == "danger":
		_menu_notice_label.add_theme_color_override("font_color", CCTheme.C_CORAL)
	elif _menu_notice_tone == "success":
		_menu_notice_label.add_theme_color_override("font_color", CCTheme.C_MINT)
	else:
		_menu_notice_label.add_theme_color_override("font_color", CCTheme.C_AMBER_HI)


func _refresh_menu_static() -> void:
	if not _built:
		return
	var eco := _get_economy()
	var has_save := false
	if eco != null and eco.has_method("has_save"):
		has_save = bool(eco.call("has_save"))
	_continue_btn.visible = has_save
	if has_save:
		var info: Dictionary = {}
		if eco.has_method("get_save_info"):
			var r: Variant = eco.call("get_save_info")
			if typeof(r) == TYPE_DICTIONARY:
				info = r as Dictionary
		var info_text := "%s · %d/%d" % [CCTheme.format_money(float(info.get("money", 0.0)), _lang()), int(info.get("sorted", 0)), int(GameState.totals.get("ports", ConfigDB.total_ports))]
		if info.has("play_time"):
			info_text += " · %s" % _format_duration(float(info.get("play_time", 0.0)))
		_save_info_label.visible = true
		_save_info_label.text = _t("menu_save_available", {"info": info_text})
	else:
		_save_info_label.visible = false
	_update_menu_notice()


func _format_duration(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	var mins := int(total / 60.0)
	var secs := total % 60
	if mins >= 60:
		return "%dh %02dm" % [int(mins / 60.0), mins % 60]
	return "%d:%02d" % [mins, secs]


func _show_menu_page(page: String) -> void:
	_menu_page = page
	for k in _menu_pages.keys():
		(_menu_pages[k] as Control).visible = (k == page)
	match page:
		"host_form":
			_set_host_error("")
			_host_name_edit.text = str(GameState.get_setting("player_name", Net.local_name))
			_host_name_edit.grab_focus()
		"join_form":
			_set_join_error("")
			_join_name_edit.text = str(GameState.get_setting("player_name", Net.local_name))
			_join_name_edit.grab_focus()
		"connecting":
			_update_connecting_text()
		"lobby":
			_refresh_lobby()
		"main":
			if _continue_btn.visible:
				_continue_btn.grab_focus()
			else:
				_solo_btn.grab_focus()


# ---------------------------------------------------------------------------
# Main menu button handlers
# ---------------------------------------------------------------------------

func _on_lang_quick_pressed() -> void:
	_click()
	var new_lang := "en" if _lang() == "de" else "de"
	GameState.set_setting("language", new_lang)
	GameState.save_settings()


func _on_menu_page_button(page: String) -> void:
	_click()
	_set_menu_notice("")
	_show_menu_page(page)


func _on_menu_settings_pressed() -> void:
	_click()
	_open_settings("menu")


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_solo_pressed() -> void:
	_click()
	_set_menu_notice("")
	_start_solo_session()


func _start_solo_session() -> void:
	var main := get_tree().current_scene
	if main != null and main.has_method("start_solo_session"):
		main.call("start_solo_session")
	else:
		Net.leave_game()
		get_tree().paused = false
		GameState.start_new_game()
	if not _game_visible:
		_on_game_started(false)


func _on_continue_pressed() -> void:
	_click()
	_set_menu_notice("")
	var eco := _get_economy()
	if eco == null or not eco.has_method("load_game"):
		_set_menu_notice("toast_load_failed", {}, "danger")
		return
	var ok := bool(eco.call("load_game"))
	if ok:
		if not _game_visible:
			_on_game_started(false)
	else:
		_set_menu_notice("toast_load_failed", {}, "danger")


func _parse_port(text: String, fallback: int = 7777) -> int:
	var p := text.strip_edges()
	if not p.is_valid_int():
		return fallback
	return clampi(int(p), 1024, 65535)


func _on_host_open_pressed() -> void:
	_click()
	_set_host_error("")
	var pname := _host_name_edit.text.strip_edges()
	if pname.is_empty():
		pname = "Techie"
	GameState.set_setting("player_name", pname)
	GameState.save_settings()
	var port_text := _host_port_edit.text.strip_edges()
	if not port_text.is_valid_int() or int(port_text) < 1024 or int(port_text) > 65535:
		_set_host_error("toast_host_failed")
		return
	var port := int(port_text)
	var max_players := _host_max_opt.get_selected_id()
	_net_mode = "host_lobby"
	_connect_pending = false
	_lobby_is_host = true
	var err := Net.host_game(port, pname, max_players)
	if err != OK:
		_net_mode = ""
		_lobby_is_host = false
		_in_lobby = false
		_set_host_error("toast_host_failed")
		return
	_in_lobby = true
	_show_menu_page("lobby")


func _on_join_connect_pressed() -> void:
	_click()
	_set_join_error("")
	var pname := _join_name_edit.text.strip_edges()
	if pname.is_empty():
		pname = "Techie"
	GameState.set_setting("player_name", pname)
	GameState.save_settings()
	var addr := _join_address_edit.text.strip_edges()
	if addr.is_empty():
		addr = "127.0.0.1"
	var port_text := _join_port_edit.text.strip_edges()
	if not port_text.is_valid_int() or int(port_text) < 1024 or int(port_text) > 65535:
		_set_join_error("toast_join_failed")
		return
	var port := int(port_text)
	_pending_toast_key = ""
	_host_error_key = ""
	_join_address_edit.text = addr
	_join_port_edit.text = str(port)
	# Net.join_game() calls leave_game() internally, which emits OFFLINE
	# synchronously. Start the request before arming the pending flags so that
	# this internal reset is not mistaken for a failed connection.
	_net_mode = ""
	_connect_pending = false
	_in_lobby = false
	_lobby_is_host = false
	var err := Net.join_game(addr, port, pname)
	if err != OK:
		_show_menu_page("join_form")
		_set_join_error("toast_join_failed")
		return
	_net_mode = "joining"
	_connect_pending = true
	_show_menu_page("connecting")


func _update_connecting_text() -> void:
	if _connecting_status == null:
		return
	var addr := _join_address_edit.text.strip_edges() if _join_address_edit != null else "127.0.0.1"
	var port := _parse_port(_join_port_edit.text if _join_port_edit != null else "7777")
	_connecting_status.text = _t("lobby_connecting", {"addr": addr, "port": port})
	_connecting_title.text = _t("join_title")


func _on_connecting_cancel_pressed() -> void:
	_click()
	_connect_pending = false
	_net_mode = ""
	_pending_toast_key = ""
	Net.leave_game()
	_show_menu_page("join_form")


func _on_lobby_start_pressed() -> void:
	_click()
	if not Net.is_host() or Net.state != Net.ConnState.HOSTING:
		return
	_lobby_start_btn.disabled = true
	_net_mode = "host_game"
	_in_lobby = false
	GameState.start_new_game()
	if not _game_visible:
		_lobby_start_btn.disabled = false


func _on_lobby_leave_pressed() -> void:
	_click()
	_in_lobby = false
	_lobby_is_host = false
	_net_mode = ""
	_connect_pending = false
	Net.leave_game()
	_show_menu_page("main")
	_refresh_menu_static()


func _roster_ready() -> bool:
	return Net.is_client() and Net.players.has(Net.local_peer_id())


# ---------------------------------------------------------------------------
# Lobby / network updates
# ---------------------------------------------------------------------------

func _refresh_lobby() -> void:
	if _lobby_players_box == null or not _in_lobby:
		return
	var is_host := Net.state == Net.ConnState.HOSTING
	_lobby_is_host = is_host
	if is_host:
		_lobby_room_label.text = _t("lobby_room_info", {"port": Net.port, "max": Net.max_players})
		_lobby_hint.text = _t("lobby_host_hint")
		_lobby_start_btn.visible = true
		_lobby_start_btn.disabled = false
		_lobby_connecting.visible = false
	else:
		_lobby_room_label.text = _t("lobby_host_info", {"addr": Net.address, "port": Net.port})
		_lobby_hint.text = _t("lobby_client_hint")
		_lobby_start_btn.visible = false
		_lobby_connecting.visible = true
		if Net.reconnecting or Net.is_connecting():
			_lobby_connecting.text = _t("lobby_reconnecting", {"n": clampi(maxi(1, Net.reconnect_attempt), 1, 3)})
		else:
			_lobby_connecting.text = _t("lobby_waiting_host")

	for c in _lobby_players_box.get_children():
		c.queue_free()
	var players := Net.get_players_sorted()
	var me := Net.local_peer_id()
	var max_slots := clampi(int(Net.max_players), 2, 6)
	if players.size() > max_slots:
		max_slots = players.size()
	for p_v in players:
		var p: Dictionary = p_v
		var pid := int(p.get("id", 0))
		_lobby_players_box.add_child(_make_lobby_row(str(p.get("name", "?")), Net.get_player_color(pid), bool(p.get("host", false)), pid == me))
	for i in range(players.size(), max_slots):
		_lobby_players_box.add_child(_make_lobby_empty_row())


func _make_lobby_row(pname: String, color: Color, is_host: bool, is_me: bool) -> PanelContainer:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", CCTheme.box(Color(0.07, 0.13, 0.23, 0.86), 11, Color(color.r, color.g, color.b, 0.35), 1, 10, 7))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 9)
	row.add_child(hb)
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(18, 18)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", CCTheme.box(color, 9, Color(1, 1, 1, 0.65), 1, 0, 0))
	hb.add_child(dot)
	var name_l := CCTheme.make_label(pname, 17, CCTheme.C_INK, true)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	hb.add_child(name_l)
	if is_host:
		hb.add_child(_make_tag(_t("lobby_host_tag"), CCTheme.C_MINT))
	if is_me:
		hb.add_child(_make_tag(_t("lobby_you"), CCTheme.C_AMBER_HI))
	return row


func _make_lobby_empty_row() -> PanelContainer:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", CCTheme.box(Color(1, 1, 1, 0.025), 11, Color(0.42, 0.55, 0.76, 0.18), 1, 10, 7))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 9)
	row.add_child(hb)
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(18, 18)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", CCTheme.box(Color(1, 1, 1, 0.04), 9, Color(0.42, 0.55, 0.76, 0.25), 1, 0, 0))
	hb.add_child(dot)
	var lbl := CCTheme.make_label(_t("lobby_empty_slot"), 14, CCTheme.C_DIM)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(lbl)
	return row


func _make_tag(text: String, color: Color) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override("panel", CCTheme.box(Color(color.r, color.g, color.b, 0.14), 6, Color(color.r, color.g, color.b, 0.5), 1, 6, 1))
	var lbl := CCTheme.make_label(text, 10, color, true)
	pill.add_child(lbl)
	return pill


func _on_connection_changed(state: int) -> void:
	if _returning or _reconnect_aborting or not _built:
		return
	match state:
		Net.ConnState.HOSTING:
			if _in_lobby and _menu_page == "lobby" and not _game_visible:
				_refresh_lobby()
		Net.ConnState.CLIENT:
			if not _game_visible:
				if _net_mode == "joining" or _net_mode == "client_lobby":
					if _roster_ready():
						_on_join_success()
			elif _reconnect_shown and _roster_ready():
				_hide_reconnect_overlay()
		Net.ConnState.CONNECTING:
			if _game_visible and _session_is_client:
				_show_reconnect_overlay()
			elif _menu_page == "connecting":
				_update_connecting_text()
		Net.ConnState.OFFLINE:
			_handle_offline_state()


func _on_join_success() -> void:
	_connect_pending = false
	_in_lobby = true
	_lobby_is_host = false
	_net_mode = "client_lobby"
	_pending_toast_key = ""
	if not _game_visible:
		_show_menu_page("lobby")
		_refresh_lobby()


func _handle_offline_state() -> void:
	if _reconnect_aborting:
		return
	if _game_visible and _session_is_client:
		if Net.reconnecting:
			_show_reconnect_overlay()
		else:
			_hide_reconnect_overlay()
			_return_to_menu("toast_connection_lost", {}, "danger")
		return
	if _connect_pending and not _game_visible:
		_connect_pending = false
		_net_mode = ""
		var key := "toast_join_failed"
		if _pending_toast_key != "":
			key = _pending_toast_key
		_pending_toast_key = ""
		_show_menu_page("join_form")
		_set_join_error(key)
		return
	if _in_lobby and not _game_visible:
		var was_client := not _lobby_is_host
		_in_lobby = false
		_lobby_is_host = false
		_net_mode = ""
		Net.leave_game()
		_show_menu_page("main")
		_refresh_menu_static()
		if was_client:
			_set_menu_notice("toast_lobby_closed", {}, "warn")
		return


func _on_player_list_changed() -> void:
	if _returning or _reconnect_aborting or not _built:
		return
	if not _game_visible:
		if (_net_mode == "joining" or _net_mode == "client_lobby") and _roster_ready() and not _connect_pending:
			_on_join_success()
		elif _net_mode == "joining" and _roster_ready():
			_on_join_success()
		elif _in_lobby and _menu_page == "lobby":
			_refresh_lobby()
	else:
		if _reconnect_shown and Net.is_client() and _roster_ready():
			_hide_reconnect_overlay()


func _on_ui_toast(key: String, data: Dictionary, tone: String) -> void:
	if _game_visible or _returning:
		return
	var lang := _lang()
	var table: Dictionary = CCLoc.STRINGS.get(lang, CCLoc.STRINGS["de"])
	var use_key := key
	if not table.has(use_key):
		if key.begins_with("toast_join_rejected_"):
			use_key = "toast_join_rejected_other"
		else:
			use_key = ""
	if use_key.is_empty():
		return
	_pending_toast_key = use_key
	if _menu_page == "join_form" or _menu_page == "connecting":
		_set_join_error(use_key)
	elif _in_lobby:
		_lobby_connecting.text = _t(use_key, data)
	else:
		_set_menu_notice(use_key, data, tone)


# ---------------------------------------------------------------------------
# Session enter / leave
# ---------------------------------------------------------------------------

func _on_game_started(is_multiplayer: bool) -> void:
	_enter_game(is_multiplayer)


func _enter_game(_is_multiplayer: bool) -> void:
	get_tree().paused = false
	_returning = false
	_game_visible = true
	_in_lobby = false
	_connect_pending = false
	_overlay = ""
	_session_is_client = Net.is_client()
	if _session_is_client:
		_net_mode = "client_game"
	elif Net.state == Net.ConnState.HOSTING:
		_net_mode = "host_game"
	else:
		_net_mode = ""
	_reconnect_shown = false
	_reconnect_overlay.visible = false
	_pause_overlay.visible = false
	_settings_panel.visible = false
	_shop_panel.visible = false
	_map_panel.visible = false
	_menu_layer.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _session_is_client:
		# The local player spawned offline at slot 1; move to the slot for this peer.
		var p := _get_player()
		if p != null and p.has_method("teleport_to_spawn"):
			p.call("teleport_to_spawn")
	_hud.on_game_entered()
	_hud.set_overlay_open(false)
	_click()
	_update_controls()


func _on_game_reset() -> void:
	if _hud != null:
		_hud.on_game_reset()


func _return_to_menu(notice_key: String = "", args: Dictionary = {}, tone: String = "warn") -> void:
	if _returning:
		return
	_returning = true
	get_tree().paused = false
	_game_visible = false
	_overlay = ""
	_chat_active = false
	_in_lobby = false
	_lobby_is_host = false
	_connect_pending = false
	_net_mode = ""
	_session_is_client = false
	_pending_toast_key = ""
	_pause_overlay.visible = false
	_reconnect_overlay.visible = false
	_reconnect_shown = false
	_settings_panel.visible = false
	_shop_panel.visible = false
	_map_panel.visible = false
	_hud.set_overlay_open(false)
	_hud.visible = false
	_menu_layer.visible = true
	Net.leave_game()
	GameState.stop_game()
	GameState.reset_state()
	var p := _get_player()
	if p != null and p.has_method("teleport_to_spawn"):
		p.call("teleport_to_spawn")
	_show_menu_page("main")
	_set_menu_notice(notice_key, args, tone)
	_refresh_menu_static()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_returning = false
	_update_controls()


# ---------------------------------------------------------------------------
# Pause, settings, shop, map, chat
# ---------------------------------------------------------------------------

func _update_controls() -> void:
	var want := _game_visible and _overlay == "" and not _chat_active and not _hud.is_chat_active() and not _reconnect_shown
	var p := _get_player()
	if p != null and p.has_method("set_controls_enabled"):
		p.call("set_controls_enabled", want)
	if not want:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _hud != null:
		_hud.set_overlay_open(_overlay != "")


func _on_chat_active_changed(active: bool) -> void:
	_chat_active = active
	_update_controls()


func _open_pause() -> void:
	if not _game_visible or _overlay != "" or _hud.is_chat_active() or _reconnect_shown:
		return
	_overlay = "pause"
	_pause_overlay.visible = true
	_pause_save_info.visible = false
	var online := Net.is_online()
	_pause_coop_hint.visible = online
	_pause_save_btn.visible = Net.is_host()
	_pause_save_btn.disabled = false
	var completed_rows := 0
	for rid_v in GameState.row_completed.keys():
		if bool(GameState.row_completed[rid_v]):
			completed_rows += 1
	_pause_summary.text = _t("pause_summary", {
		"cables": GameState.sorted_count,
		"rows": completed_rows,
		"money": CCTheme.format_money(GameState.money, _lang()),
	})
	if not online:
		get_tree().paused = true
	_hud.set_overlay_open(true)
	_update_controls()
	_pause_continue_btn.grab_focus()


func _close_pause() -> void:
	if _overlay != "pause":
		return
	_pause_overlay.visible = false
	_overlay = ""
	get_tree().paused = false
	_hud.set_overlay_open(false)
	_update_controls()


func _on_pause_continue_pressed() -> void:
	_click()
	_close_pause()


func _on_pause_settings_pressed() -> void:
	_click()
	_open_settings("pause")


func _on_pause_save_pressed() -> void:
	var eco := _get_economy()
	var ok := false
	if eco != null and eco.has_method("save_game"):
		ok = bool(eco.call("save_game"))
	if ok:
		_pause_save_info.text = _t("toast_saved")
		_pause_save_info.add_theme_color_override("font_color", CCTheme.C_MINT)
		Events.sfx_requested.emit(GameTypes.SFX_UPGRADE, Vector3.ZERO)
	else:
		_pause_save_info.text = _t("toast_save_failed") if Net.is_host() else _t("toast_save_host_only")
		_pause_save_info.add_theme_color_override("font_color", CCTheme.C_CORAL)
	_pause_save_info.visible = true


func _on_pause_menu_pressed() -> void:
	_click()
	_return_to_menu()


func _open_settings(from: String) -> void:
	_settings_from = from
	_overlay = "settings"
	if from == "pause":
		# Pause overlay stays visible behind the settings sheet.
		_pause_overlay.visible = true
	else:
		_pause_overlay.visible = false
	_settings_panel.open()
	_hud.set_overlay_open(true)
	_update_controls()


func _on_settings_closed() -> void:
	if _settings_from == "pause":
		_overlay = "pause"
		_pause_overlay.visible = true
		_hud.set_overlay_open(true)
		_update_controls()
		_pause_continue_btn.grab_focus()
	else:
		_overlay = ""
		_hud.set_overlay_open(false)
		_update_controls()
		if _menu_page == "main":
			if _continue_btn.visible:
				_continue_btn.grab_focus()
			else:
				_solo_btn.grab_focus()


func _open_shop() -> void:
	if not _game_visible or _overlay != "" or _hud.is_chat_active() or _reconnect_shown:
		return
	_overlay = "shop"
	_shop_panel.open()
	_hud.set_overlay_open(true)
	_update_controls()


func _on_shop_closed() -> void:
	if _overlay != "shop":
		return
	_overlay = ""
	_hud.set_overlay_open(false)
	_update_controls()


func _open_map() -> void:
	if not _game_visible or _overlay != "" or _hud.is_chat_active() or _reconnect_shown:
		return
	_overlay = "map"
	_map_panel.open()
	_hud.set_overlay_open(true)
	_update_controls()


func _on_map_closed() -> void:
	if _overlay != "map":
		return
	_overlay = ""
	_hud.set_overlay_open(false)
	_update_controls()


func _on_settings_changed() -> void:
	_apply_locale()


func _show_reconnect_overlay() -> void:
	if _reconnect_shown:
		_refresh_reconnect_text()
		return
	_reconnect_shown = true
	_reconnect_watchdog = true
	_ui_reconnect_attempt = clampi(maxi(1, Net.reconnect_attempt), 1, 3)
	_ui_reconnect_timer = 0.0
	_reconnect_overlay.visible = true
	_refresh_reconnect_text()
	_hud.set_overlay_open(true)
	_update_controls()


func _hide_reconnect_overlay() -> void:
	_reconnect_shown = false
	_reconnect_watchdog = false
	_reconnect_aborting = false
	_ui_reconnect_attempt = 0
	_ui_reconnect_timer = 0.0
	_reconnect_overlay.visible = false
	_hud.set_overlay_open(_overlay != "")
	_update_controls()


func _refresh_reconnect_text() -> void:
	if _reconnect_status == null:
		return
	var attempt := clampi(maxi(_ui_reconnect_attempt, maxi(1, Net.reconnect_attempt)), 1, 3)
	_reconnect_status.text = _t("lobby_reconnecting", {"n": attempt})


func _reconnect_timeout_step() -> void:
	var attempt_shown := clampi(maxi(1, _ui_reconnect_attempt), 1, 3)
	_reconnect_aborting = true
	Net.leave_game()
	if attempt_shown < 3:
		_ui_reconnect_attempt = attempt_shown + 1
		_ui_reconnect_timer = 0.0
		_reconnect_aborting = false
		Net.reconnect_last()
		_refresh_reconnect_text()
	else:
		_reconnect_aborting = false
		_reconnect_watchdog = false
		_reconnect_shown = false
		_reconnect_overlay.visible = false
		_return_to_menu("toast_connection_lost", {}, "danger")


func _on_reconnect_leave_pressed() -> void:
	_click()
	_hide_reconnect_overlay()
	_return_to_menu()


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		return
	# Overlay-specific close shortcuts.
	if _overlay == "shop":
		if event.is_action_pressed("shop") or event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_shop_panel.close()
		return
	if _overlay == "map":
		if event.is_action_pressed("map") or event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_map_panel.close()
		return
	if _overlay == "settings":
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			get_viewport().set_input_as_handled()
			_settings_panel.close()
		return
	if _overlay == "pause":
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			get_viewport().set_input_as_handled()
			_close_pause()
		return
	if _reconnect_shown:
		return

	if _game_visible:
		if _hud.is_chat_active():
			if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
				get_viewport().set_input_as_handled()
				_hud.close_chat()
			return
		if event.is_action_pressed("chat"):
			get_viewport().set_input_as_handled()
			_hud.open_chat()
		elif event.is_action_pressed("map"):
			get_viewport().set_input_as_handled()
			_open_map()
		elif event.is_action_pressed("shop"):
			get_viewport().set_input_as_handled()
			_open_shop()
		elif event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_open_pause()
		return

	# Menu-only: Esc backs out of host/join forms.
	if _menu_layer != null and _menu_layer.visible and (_menu_page == "host_form" or _menu_page == "join_form"):
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_show_menu_page("main")


func _process(delta: float) -> void:
	if not _built:
		return
	_spinner_time += delta
	var dots := ".".repeat(int(_spinner_time * 3.0) % 4)
	if _menu_layer.visible and _menu_page == "connecting":
		_connecting_spinner.text = dots if not dots.is_empty() else "."
		_update_connecting_text()
	if _reconnect_shown:
		_reconnect_spinner.text = dots if not dots.is_empty() else "."
		if _reconnect_watchdog and _session_is_client:
			if Net.state == Net.ConnState.CONNECTING:
				if _ui_reconnect_attempt <= 0:
					_ui_reconnect_attempt = clampi(maxi(1, Net.reconnect_attempt), 1, 3)
				elif Net.reconnect_attempt > _ui_reconnect_attempt:
					_ui_reconnect_attempt = clampi(Net.reconnect_attempt, 1, 3)
				_ui_reconnect_timer += delta
				if _ui_reconnect_timer >= UI_RECONNECT_ATTEMPT_TIMEOUT:
					_ui_reconnect_timer = 0.0
					_reconnect_timeout_step()
			elif Net.reconnecting and Net.state == Net.ConnState.OFFLINE:
				_ui_reconnect_timer = 0.0
				if Net.reconnect_attempt > _ui_reconnect_attempt:
					_ui_reconnect_attempt = clampi(Net.reconnect_attempt, 1, 3)
		_refresh_reconnect_text()
	if _menu_layer.visible and _menu_page == "lobby" and _in_lobby:
		_menu_refresh_accum += delta
		if _menu_refresh_accum >= 0.4:
			_menu_refresh_accum = 0.0
			if not _lobby_is_host:
				_refresh_lobby()
			elif _lobby_connecting.visible:
				_lobby_connecting.visible = false
