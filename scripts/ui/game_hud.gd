class_name CCGameHud
extends Control
## In-game HUD: money/speed, hall progress A–T, carried cable card, scanner
## target, dynamic crosshair, rack gaze overlay, robots, team list, chat,
## toasts and completion banners. Reads live state from GameState/Player/CableManager.

signal chat_active_changed(active: bool)

const REFRESH_INTERVAL := 0.10

var _player: Node = null
var _loc_nodes: Array = []
var _built: bool = false
var _overlay_open: bool = false
var _hud_accum: float = 0.0
var _hover_row: String = ""
var _mode_was: int = -1
var _hall_state_was: int = -1
var _banner_tween: Tween = null
var _loose_prev: Dictionary = {}
var _loose_warn_ms: Dictionary = {}
var _reject_last_ms: int = 0
var _reject_flash: ColorRect = null
var _reject_tween: Tween = null
var _chat_active: bool = false
var _chat_hide_timer: float = 0.0
var _chat_lines: Array = []

# Top-left brand.
var _brand_mode_pill: PanelContainer
var _brand_mode_label: Label
# Top-center progress.
var _progress_panel: PanelContainer
var _hud_progress_title: Label
var _hud_progress_count: Label
var _hud_progress_bar: ProgressBar
var _hud_row_meter: CCWidgets.CCRowMeter
var _hud_row_hover: Label
# Top-right money.
var _hud_money: Label
var _hud_mbps: Label
var _hud_income: Label
# Carry card.
var _carry_panel: PanelContainer
var _carry_title: Label
var _carry_count: Label
var _carry_empty_box: VBoxContainer
var _carry_filled_box: VBoxContainer
var _carry_swatch: CCWidgets.CCCableSwatch
var _carry_color_label: Label
var _carry_marking_label: Label
var _carry_cblind_label: Label
var _carry_more_label: Label
var _carry_target_box: VBoxContainer
var _carry_target_title: Label
var _carry_target_row: HBoxContainer
var _carry_target_id: Label
var _carry_scanner_chip: Label
var _carry_target_hint: Label
# Aim feedback.
var _crosshair: CCWidgets.CCCrosshair
var _aim_hint: Label
# Rack gaze overlay.
var _rack_overlay: PanelContainer
var _rack_dot: PanelContainer
var _rack_id_label: Label
var _rack_state_label: Label
var _rack_color_label: Label
var _rack_hyg_label: Label
var _rack_heat_label: Label
var _rack_speed_label: Label
var _rack_hyg_bar: ProgressBar
var _rack_heat_bar: ProgressBar
var _rack_link_bar: ProgressBar
var _rack_status_label: Label
var _rack_hint_label: Label
var _rack_loose_hint: Label
# Robots.
var _robot_panel: PanelContainer
var _robot_title: Label
var _robot_grid: GridContainer
var _robot_empty_label: Label
var _robot_count_labels: Dictionary = {}
# Team.
var _team_panel: PanelContainer
var _team_title: Label
var _team_rows: VBoxContainer
var _team_sig: String = ""
# Chat.
var _chat_panel: PanelContainer
var _chat_log: RichTextLabel
var _chat_edit: LineEdit
var _hints_label: RichTextLabel
# Toast + banner.
var _toast_box: VBoxContainer
var _banner_wrap: Control
var _banner_panel: PanelContainer
var _banner_accent: ColorRect
var _banner_title: Label
var _banner_sub: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not _built:
		_build()
		_built = true
	Events.game_reset.connect(_on_game_reset)
	Events.toast.connect(_on_toast_event)
	Events.upgrade_purchased.connect(_on_upgrade_purchased)
	Events.rack_completed.connect(_on_rack_completed)
	Events.row_completed.connect(_on_row_completed)
	Events.hall_online.connect(_on_hall_online)
	Events.cable_rejected.connect(_on_cable_rejected)
	Events.settings_changed.connect(_on_settings_changed)
	Events.chat_message.connect(_on_chat_message)
	Events.player_joined.connect(_on_player_joined)
	Events.player_left.connect(_on_player_left)
	_apply_locale()


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

func _reg(node: Node, key: String) -> void:
	node.set_meta("loc_key", key)
	_loc_nodes.append(node)


func _build() -> void:
	_build_brand()
	_build_progress()
	_build_money()
	_build_carry()
	_build_crosshair()
	_build_rack_overlay()
	_build_chat_and_hints()
	_build_bottom_right()
	_build_banner()
	# Full-screen red flash on rejected plugs (under the toasts).
	_reject_flash = ColorRect.new()
	_reject_flash.name = "RejectFlash"
	_reject_flash.color = Color(1.0, 0.18, 0.14, 0.0)
	_reject_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reject_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_reject_flash)
	_toast_box = VBoxContainer.new()
	_toast_box.name = "Toasts"
	_toast_box.alignment = BoxContainer.ALIGNMENT_END
	_toast_box.add_theme_constant_override("separation", 6)
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.anchor_left = 0.5
	_toast_box.anchor_right = 0.5
	_toast_box.anchor_top = 1.0
	_toast_box.anchor_bottom = 1.0
	_toast_box.offset_left = -320
	_toast_box.offset_right = 320
	_toast_box.offset_top = -372
	_toast_box.offset_bottom = -50
	add_child(_toast_box)


func _build_brand() -> void:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 0)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.offset_left = 20
	wrap.offset_top = 14
	wrap.offset_right = 312
	wrap.offset_bottom = 74
	add_child(wrap)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(row)
	var title := CCTheme.make_label("CABLE CHAOS", 17, CCTheme.C_INK, true)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	_brand_mode_pill = PanelContainer.new()
	_brand_mode_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brand_mode_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_brand_mode_pill.add_theme_stylebox_override("panel", CCTheme.box(Color(1.0, 0.7, 0.25, 0.15), 8, Color(CCTheme.C_AMBER, 0.55), 1, 8, 2))
	_brand_mode_label = CCTheme.make_label("SOLO", 11, CCTheme.C_AMBER_HI, true)
	_brand_mode_pill.add_child(_brand_mode_label)
	row.add_child(_brand_mode_pill)
	var sub := CCTheme.make_label("HALLE 01 · NACHTSCHICHT", 10, CCTheme.C_DIM)
	_reg(sub, "game_subtitle")
	wrap.add_child(sub)


func _build_progress() -> void:
	_progress_panel = PanelContainer.new()
	_progress_panel.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.045, 0.085, 0.155, 0.92), 16, 12, CCTheme.C_BORDER, true))
	_progress_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_progress_panel.anchor_left = 0.5
	_progress_panel.anchor_right = 0.5
	_progress_panel.offset_left = -320
	_progress_panel.offset_right = 320
	_progress_panel.offset_top = 12
	_progress_panel.offset_bottom = 136
	add_child(_progress_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_progress_panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	_hud_progress_title = CCTheme.make_label("HALLE WIRD ONLINE GESCHALTET", 13, CCTheme.C_AMBER_HI, true)
	_hud_progress_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_hud_progress_title)
	_hud_progress_count = CCTheme.make_label("0 / 640 Kabel", 12, CCTheme.C_MUTED)
	head.add_child(_hud_progress_count)
	_hud_progress_bar = ProgressBar.new()
	_hud_progress_bar.max_value = 1.0
	_hud_progress_bar.step = 0.0
	_hud_progress_bar.show_percentage = false
	_hud_progress_bar.custom_minimum_size = Vector2(0, 10)
	_hud_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_hud_progress_bar)
	_hud_row_meter = CCWidgets.CCRowMeter.new()
	_hud_row_meter.custom_minimum_size = Vector2(0, 36)
	_hud_row_meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_row_meter.setup()
	_hud_row_meter.row_hovered.connect(_on_row_hovered)
	box.add_child(_hud_row_meter)
	_hud_row_hover = CCTheme.make_label("", 11, CCTheme.C_MUTED)
	_hud_row_hover.clip_text = true
	box.add_child(_hud_row_hover)


func _build_money() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.045, 0.085, 0.155, 0.92), 16, 12, CCTheme.C_BORDER, true))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -300
	panel.offset_right = -20
	panel.offset_top = 12
	panel.offset_bottom = 112
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	_hud_money = CCTheme.make_label("€ 0,00", 28, CCTheme.C_INK, true)
	_hud_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_hud_money)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var dot := ColorRect.new()
	dot.color = CCTheme.C_MINT
	dot.custom_minimum_size = Vector2(4, 18)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	_hud_mbps = CCTheme.make_label("0.0 MBit/s", 15, CCTheme.C_MINT, true)
	_hud_mbps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_mbps.clip_text = true
	row.add_child(_hud_mbps)
	_hud_income = CCTheme.make_label("+ 0,00 €/s", 14, CCTheme.C_AMBER_HI, true)
	_hud_income.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_hud_income)


func _build_carry() -> void:
	_carry_panel = PanelContainer.new()
	_carry_panel.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.045, 0.085, 0.155, 0.93), 18, 14, CCTheme.C_BORDER, true))
	_carry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carry_panel.offset_left = 20
	_carry_panel.offset_top = 146
	_carry_panel.offset_right = 388
	_carry_panel.offset_bottom = 400
	add_child(_carry_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_carry_panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	box.add_child(head)
	_carry_title = CCTheme.make_label("IN DER HAND", 13, CCTheme.C_AMBER_HI, true)
	_reg(_carry_title, "hud_carry_title")
	_carry_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_carry_title)
	_carry_count = CCTheme.make_label("", 12, CCTheme.C_DIM)
	head.add_child(_carry_count)
	box.add_child(CCTheme.make_divider(Color(0.42, 0.55, 0.76, 0.18)))

	# Empty state.
	_carry_empty_box = VBoxContainer.new()
	_carry_empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_carry_empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_carry_empty_box.add_theme_constant_override("separation", 4)
	box.add_child(_carry_empty_box)
	var empty_swatch := CCWidgets.CCCableSwatch.new()
	empty_swatch.custom_minimum_size = Vector2(70, 46)
	empty_swatch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	empty_swatch.set_data(Color("#23395B"), "A", "", false)
	empty_swatch.dimmed = true
	empty_swatch.modulate.a = 0.7
	_carry_empty_box.add_child(empty_swatch)
	var empty_title := CCTheme.make_label("Kein Kabel in der Hand", 17, CCTheme.C_INK, true)
	_empty_label = empty_title
	_reg(empty_title, "hud_carry_empty")
	empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_carry_empty_box.add_child(empty_title)
	var empty_hint := CCTheme.make_label("Linksklick auf ein Kabel im Haufen", 12, CCTheme.C_MUTED)
	_reg(empty_hint, "hud_carry_empty_hint")
	empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_carry_empty_box.add_child(empty_hint)

	# Filled state.
	_carry_filled_box = VBoxContainer.new()
	_carry_filled_box.add_theme_constant_override("separation", 6)
	_carry_filled_box.visible = false
	box.add_child(_carry_filled_box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_carry_filled_box.add_child(top)
	_carry_swatch = CCWidgets.CCCableSwatch.new()
	_carry_swatch.custom_minimum_size = Vector2(104, 82)
	top.add_child(_carry_swatch)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(info)
	_carry_color_label = CCTheme.make_label("", 21, CCTheme.C_INK, true)
	_carry_color_label.clip_text = true
	info.add_child(_carry_color_label)
	_carry_marking_label = CCTheme.make_label("", 14, CCTheme.C_MUTED)
	_carry_marking_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_carry_marking_label)
	_carry_cblind_label = CCTheme.make_label("", 12, CCTheme.C_AMBER_HI, true)
	_carry_cblind_label.visible = false
	_carry_cblind_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_carry_cblind_label)
	_carry_more_label = CCTheme.make_label("", 11, CCTheme.C_DIM)
	_carry_more_label.visible = false
	info.add_child(_carry_more_label)

	_carry_target_box = VBoxContainer.new()
	_carry_target_box.add_theme_constant_override("separation", 1)
	_carry_target_box.add_theme_stylebox_override("panel", CCTheme.box(Color(0.03, 0.06, 0.11, 0.6), 10, Color(0.42, 0.55, 0.76, 0.2), 1, 10, 7))
	_carry_filled_box.add_child(_carry_target_box)
	_carry_target_title = CCTheme.make_label("ZIEL-RACK", 11, CCTheme.C_AMBER_HI, true)
	_reg(_carry_target_title, "hud_target")
	_carry_target_box.add_child(_carry_target_title)
	_carry_target_row = HBoxContainer.new()
	_carry_target_row.add_theme_constant_override("separation", 10)
	_carry_target_box.add_child(_carry_target_row)
	_carry_target_id = CCTheme.make_label("KB", 34, CCTheme.C_AMBER_HI, true)
	_carry_target_row.add_child(_carry_target_id)
	_carry_scanner_chip = CCTheme.make_label("SCANNER AKTIV", 11, CCTheme.C_MINT, true)
	_carry_scanner_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_carry_target_row.add_child(_carry_scanner_chip)
	_carry_target_hint = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	_carry_target_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_carry_target_box.add_child(_carry_target_hint)


var _empty_label: Label


func _build_crosshair() -> void:
	_crosshair = CCWidgets.CCCrosshair.new()
	_crosshair.anchor_left = 0.5
	_crosshair.anchor_right = 0.5
	_crosshair.anchor_top = 0.5
	_crosshair.anchor_bottom = 0.5
	_crosshair.offset_left = -32
	_crosshair.offset_right = 32
	_crosshair.offset_top = -32
	_crosshair.offset_bottom = 32
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)
	_aim_hint = CCTheme.make_label("", 13, CCTheme.C_MINT, true)
	_aim_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aim_hint.anchor_left = 0.5
	_aim_hint.anchor_right = 0.5
	_aim_hint.anchor_top = 0.5
	_aim_hint.anchor_bottom = 0.5
	_aim_hint.offset_left = -170
	_aim_hint.offset_right = 170
	_aim_hint.offset_top = 38
	_aim_hint.offset_bottom = 60
	_aim_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_hint.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.08, 0.85))
	_aim_hint.add_theme_constant_override("outline_size", 4)
	add_child(_aim_hint)


func _build_rack_overlay() -> void:
	_rack_overlay = PanelContainer.new()
	_rack_overlay.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.045, 0.085, 0.155, 0.93), 16, 11, CCTheme.C_BORDER, true))
	_rack_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rack_overlay.anchor_left = 1.0
	_rack_overlay.anchor_right = 1.0
	_rack_overlay.anchor_top = 0.5
	_rack_overlay.anchor_bottom = 0.5
	_rack_overlay.offset_left = -332
	_rack_overlay.offset_right = -20
	_rack_overlay.offset_top = -180
	_rack_overlay.offset_bottom = 74
	_rack_overlay.visible = false
	add_child(_rack_overlay)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	_rack_overlay.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 7)
	box.add_child(head)
	_rack_dot = PanelContainer.new()
	_rack_dot.custom_minimum_size = Vector2(14, 14)
	_rack_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rack_dot.add_theme_stylebox_override("panel", CCTheme.box(CCTheme.C_AMBER, 7, Color(1, 1, 1, 0.6), 1, 0, 0))
	head.add_child(_rack_dot)
	_rack_id_label = CCTheme.make_label("AA", 26, CCTheme.C_INK, true)
	_rack_id_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_rack_id_label)
	_rack_state_label = CCTheme.make_label("", 11, CCTheme.C_MINT, true)
	_rack_state_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_rack_state_label)
	_rack_color_label = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	box.add_child(_rack_color_label)
	_rack_hyg_label = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	box.add_child(_rack_hyg_label)
	_rack_hyg_bar = _make_meter_bar()
	box.add_child(_rack_hyg_bar)
	_rack_heat_label = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	box.add_child(_rack_heat_label)
	_rack_heat_bar = _make_meter_bar()
	box.add_child(_rack_heat_bar)
	_rack_speed_label = CCTheme.make_label("", 12, CCTheme.C_MUTED)
	box.add_child(_rack_speed_label)
	_rack_link_bar = _make_meter_bar()
	box.add_child(_rack_link_bar)
	_rack_status_label = CCTheme.make_label("", 12, CCTheme.C_MINT, true)
	_rack_status_label.clip_text = true
	box.add_child(_rack_status_label)
	_rack_hint_label = CCTheme.make_label("", 11, CCTheme.C_DIM)
	_reg(_rack_hint_label, "hud_rack_clean_hint")
	_rack_hint_label.clip_text = true
	box.add_child(_rack_hint_label)
	_rack_loose_hint = CCTheme.make_label("", 11, CCTheme.C_AMBER_HI, true)
	_reg(_rack_loose_hint, "hud_rack_loose_hint")
	_rack_loose_hint.clip_text = true
	_rack_loose_hint.visible = false
	box.add_child(_rack_loose_hint)


func _make_meter_bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 6)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", CCTheme.box(Color(1, 1, 1, 0.08), 3, Color(0, 0, 0, 0), 0, 0, 2))
	return bar


func _build_chat_and_hints() -> void:
	_chat_panel = PanelContainer.new()
	_chat_panel.add_theme_stylebox_override("panel", CCTheme.box(Color(0.03, 0.06, 0.11, 0.72), 12, Color(0.42, 0.55, 0.76, 0.2), 1, 10, 6))
	_chat_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_panel.anchor_top = 1.0
	_chat_panel.anchor_bottom = 1.0
	_chat_panel.offset_left = 20
	_chat_panel.offset_right = 482
	_chat_panel.offset_top = -246
	_chat_panel.offset_bottom = -82
	_chat_panel.visible = false
	add_child(_chat_panel)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.scroll_following = true
	_chat_log.fit_content = false
	_chat_log.selection_enabled = false
	_chat_log.custom_minimum_size = Vector2(430, 120)
	_chat_log.add_theme_font_size_override("normal_font_size", 13)
	_chat_log.add_theme_font_size_override("bold_font_size", 13)
	_chat_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_panel.add_child(_chat_log)

	_chat_edit = LineEdit.new()
	_chat_edit.anchor_top = 1.0
	_chat_edit.anchor_bottom = 1.0
	_chat_edit.offset_left = 20
	_chat_edit.offset_right = 482
	_chat_edit.offset_top = -75
	_chat_edit.offset_bottom = -39
	_chat_edit.max_length = 160
	_chat_edit.visible = false
	_chat_edit.add_theme_font_size_override("font_size", 15)
	_chat_edit.text_submitted.connect(_on_chat_submitted)
	_reg(_chat_edit, "hud_chat_placeholder")
	add_child(_chat_edit)

	_hints_label = RichTextLabel.new()
	_hints_label.bbcode_enabled = true
	_hints_label.fit_content = true
	_hints_label.scroll_active = false
	_hints_label.selection_enabled = false
	_hints_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints_label.anchor_top = 1.0
	_hints_label.anchor_bottom = 1.0
	_hints_label.offset_left = 22
	_hints_label.offset_right = 910
	_hints_label.offset_top = -32
	_hints_label.offset_bottom = -10
	_hints_label.add_theme_font_size_override("normal_font_size", 12)
	_hints_label.add_theme_color_override("default_color", Color(0.72, 0.8, 0.9, 0.9))
	_reg(_hints_label, "hud_hints_line")
	add_child(_hints_label)


func _build_bottom_right() -> void:
	var wrap := VBoxContainer.new()
	wrap.alignment = BoxContainer.ALIGNMENT_END
	wrap.add_theme_constant_override("separation", 6)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.anchor_left = 1.0
	wrap.anchor_right = 1.0
	wrap.anchor_top = 1.0
	wrap.anchor_bottom = 1.0
	wrap.offset_left = -336
	wrap.offset_right = -20
	wrap.offset_top = -252
	wrap.offset_bottom = -12
	add_child(wrap)

	# Team panel.
	_team_panel = PanelContainer.new()
	_team_panel.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.045, 0.085, 0.155, 0.9), 14, 9, CCTheme.C_BORDER, false))
	_team_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_team_panel.visible = false
	wrap.add_child(_team_panel)
	var team_box := VBoxContainer.new()
	team_box.add_theme_constant_override("separation", 3)
	_team_panel.add_child(team_box)
	_team_title = CCTheme.make_label("TEAM", 12, CCTheme.C_AMBER_HI, true)
	_reg(_team_title, "hud_players_title")
	team_box.add_child(_team_title)
	_team_rows = VBoxContainer.new()
	_team_rows.add_theme_constant_override("separation", 2)
	team_box.add_child(_team_rows)

	# Robot panel.
	_robot_panel = PanelContainer.new()
	_robot_panel.add_theme_stylebox_override("panel", CCTheme.panel_box(Color(0.045, 0.085, 0.155, 0.9), 14, 9, CCTheme.C_BORDER, false))
	_robot_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(_robot_panel)
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 4)
	_robot_panel.add_child(rbox)
	_robot_title = CCTheme.make_label("ROBOTER", 12, CCTheme.C_BLUE, true)
	_reg(_robot_title, "hud_robots_title")
	rbox.add_child(_robot_title)
	_robot_empty_label = CCTheme.make_label("", 12, CCTheme.C_DIM)
	_reg(_robot_empty_label, "hud_robots_none")
	rbox.add_child(_robot_empty_label)
	_robot_grid = GridContainer.new()
	_robot_grid.columns = 2
	_robot_grid.add_theme_constant_override("h_separation", 12)
	_robot_grid.add_theme_constant_override("v_separation", 2)
	_robot_grid.visible = false
	rbox.add_child(_robot_grid)
	for kind in ["helper", "cleaner", "maintenance", "cooler"]:
		var lbl := CCTheme.make_label("", 12, CCTheme.C_MUTED)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_robot_grid.add_child(lbl)
		_robot_count_labels[kind] = lbl


func _build_banner() -> void:
	_banner_wrap = Control.new()
	_banner_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.anchor_left = 0.5
	_banner_wrap.anchor_right = 0.5
	_banner_wrap.offset_left = -350
	_banner_wrap.offset_right = 350
	_banner_wrap.offset_top = 148
	_banner_wrap.offset_bottom = 232
	_banner_wrap.visible = false
	add_child(_banner_wrap)
	_banner_panel = PanelContainer.new()
	_banner_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_banner_panel.add_theme_stylebox_override("panel", CCTheme.box(Color(0.035, 0.07, 0.13, 0.95), 18, Color(CCTheme.C_AMBER, 0.7), 2, 16, 10))
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.add_child(_banner_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_banner_panel.add_child(row)
	_banner_accent = ColorRect.new()
	_banner_accent.color = CCTheme.C_AMBER
	_banner_accent.custom_minimum_size = Vector2(6, 0)
	row.add_child(_banner_accent)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	_banner_title = CCTheme.make_label("", 23, CCTheme.C_INK, true)
	col.add_child(_banner_title)
	_banner_sub = CCTheme.make_label("", 13, CCTheme.C_MUTED)
	_banner_sub.clip_text = true
	col.add_child(_banner_sub)


# ---------------------------------------------------------------------------
# Public API used by UIRoot
# ---------------------------------------------------------------------------

func set_overlay_open(open: bool) -> void:
	_overlay_open = open
	if not open:
		_hud_accum = REFRESH_INTERVAL
	_refresh_crosshair()


func on_game_entered() -> void:
	visible = true
	_hud_accum = REFRESH_INTERVAL
	_mode_was = -1
	_hall_state_was = -1
	_hover_row = ""
	_chat_active = false
	_chat_edit.visible = false
	_chat_panel.visible = not _chat_lines.is_empty()
	_chat_hide_timer = 0.0
	_loose_prev.clear()
	_loose_warn_ms.clear()
	_initialize_loose_tracking()
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_wrap.visible = false
	_refresh_hud()
	_refresh_crosshair()


func on_game_reset() -> void:
	_clear_toasts()
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_wrap.visible = false
	_loose_prev.clear()
	_loose_warn_ms.clear()
	_hover_row = ""
	_chat_lines.clear()
	_chat_log.clear()
	_chat_panel.visible = false
	if _chat_active:
		_chat_active = false
		_chat_edit.visible = false
		_chat_edit.release_focus()
		chat_active_changed.emit(false)
	_initialize_loose_tracking()


func is_chat_active() -> bool:
	return _chat_active


func open_chat() -> void:
	if _chat_active or not visible:
		return
	_chat_active = true
	_chat_panel.visible = true
	_chat_edit.visible = true
	_chat_edit.text = ""
	_chat_edit.grab_focus()
	_chat_hide_timer = 0.0
	chat_active_changed.emit(true)


func close_chat() -> void:
	if not _chat_active:
		return
	_chat_active = false
	_chat_edit.visible = false
	_chat_edit.release_focus()
	_chat_hide_timer = 7.0
	chat_active_changed.emit(false)


func show_toast(text: String, tone: String = "info") -> void:
	if text.is_empty() or not _built:
		return
	var border := CCTheme.C_BORDER_STRONG
	var accent := CCTheme.C_BLUE
	if tone == "warn":
		border = Color(1.0, 0.7, 0.25, 0.65)
		accent = CCTheme.C_AMBER
	elif tone == "success":
		border = Color(0.31, 0.94, 0.78, 0.6)
		accent = CCTheme.C_MINT
	elif tone == "danger":
		border = Color(1.0, 0.37, 0.45, 0.65)
		accent = CCTheme.C_CORAL
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", CCTheme.box(Color(0.035, 0.07, 0.13, 0.94), 11, border, 1, 12, 7))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.modulate.a = 0.0
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var bar := ColorRect.new()
	bar.color = accent
	bar.custom_minimum_size = Vector2(4, 0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var label := CCTheme.make_label(text, 14, CCTheme.C_INK)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 420
	row.add_child(label)
	_toast_box.add_child(panel)
	while _toast_box.get_child_count() > 4:
		var old := _toast_box.get_child(0)
		_toast_box.remove_child(old)
		old.queue_free()
	# Tween is bound to the panel, so clearing toasts kills its tween safely.
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.14)
	tw.tween_interval(3.6)
	tw.tween_property(panel, "modulate:a", 0.0, 0.35)
	tw.tween_callback(panel.queue_free)


func show_banner(title: String, sub: String, color: Color = CCTheme.C_AMBER) -> void:
	if not _built:
		return
	_banner_title.text = title
	_banner_sub.text = sub
	_banner_accent.color = color
	_banner_panel.add_theme_stylebox_override("panel", CCTheme.box(Color(0.035, 0.07, 0.13, 0.95), 18, Color(color.r, color.g, color.b, 0.8), 2, 16, 10))
	_banner_wrap.visible = true
	_banner_wrap.modulate.a = 0.0
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner_wrap, "modulate:a", 1.0, 0.22)
	_banner_tween.tween_interval(3.6)
	_banner_tween.tween_property(_banner_wrap, "modulate:a", 0.0, 0.45)
	_banner_tween.tween_callback(_hide_banner)


func _hide_banner() -> void:
	if _banner_wrap != null:
		_banner_wrap.visible = false


func _clear_toasts() -> void:
	if _toast_box == null:
		return
	for c in _toast_box.get_children():
		c.queue_free()


# ---------------------------------------------------------------------------
# Localization
# ---------------------------------------------------------------------------

func _lang() -> String:
	return str(GameState.get_setting("language", "de"))


func _t(key: String, args: Dictionary = {}) -> String:
	return CCLoc.t(_lang(), key, args)


func _apply_locale() -> void:
	if not _built:
		return
	for node_v in _loc_nodes:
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
	_refresh_hud()
	_refresh_crosshair()


func _on_settings_changed() -> void:
	_apply_locale()


# ---------------------------------------------------------------------------
# Event handlers
# ---------------------------------------------------------------------------

func _on_toast_event(key: String, data: Dictionary, tone: String) -> void:
	if not _built or not visible:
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
	show_toast(CCLoc.t(lang, use_key, data), tone)


func _on_upgrade_purchased(upgrade_id: String, level: int) -> void:
	if not _built:
		return
	var u := ConfigDB.get_upgrade(upgrade_id)
	if u.is_empty():
		return
	var lang := _lang()
	var effect := str(u.get("effect", ""))
	var kind_name := ""
	match effect:
		"robot_helper":
			kind_name = "helper"
		"robot_cleaner":
			kind_name = "cleaner"
		"robot_maintenance":
			kind_name = "maintenance"
		"auto_cooling":
			kind_name = "cooler"
	if not kind_name.is_empty():
		var rname := "%s %d" % [CCLoc.robot_kind_name(kind_name, lang), level]
		show_toast(_t("toast_robot_new", {"name": rname}), "success")
	else:
		var name := CCLoc.upgrade_name(u, lang)
		show_toast(_t("toast_upgrade_bought", {"name": name, "level": level}), "success")


func _on_rack_completed(rack_id: String) -> void:
	show_toast(_t("toast_rack_done", {"rack": rack_id}), "success")


func _on_row_completed(row: String, reward: float) -> void:
	var col := ConfigDB.get_color_for_row(row)
	show_banner(_t("banner_row_title", {"row": row}), _t("banner_row_sub", {"reward": CCTheme.format_money(reward, _lang())}), col)


func _on_hall_online(reward: float) -> void:
	show_banner(_t("banner_hall_title"), _t("banner_hall_sub", {"reward": CCTheme.format_money(reward, _lang())}), CCTheme.C_MINT)


func _flash_reject() -> void:
	if _reject_flash == null:
		return
	if _reject_tween != null and _reject_tween.is_valid():
		_reject_tween.kill()
	_reject_flash.color = Color(1.0, 0.18, 0.14, 0.26)
	_reject_tween = create_tween()
	_reject_tween.tween_property(_reject_flash, "color", Color(1.0, 0.18, 0.14, 0.0), 0.32)


func _on_cable_rejected(_cable_id: int, _rack_id: String, reason: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _reject_last_ms < 260:
		return
	_reject_last_ms = now
	_flash_reject()
	if reason == "wrong_rack":
		show_toast(_t("reject_wrong_rack"), "danger")
	elif reason == "rack_full" or reason == "port_occupied":
		show_toast(_t("reject_rack_full"), "warn")


func _on_player_joined(peer_id: int, info: Dictionary) -> void:
	if not visible or not GameState.game_active:
		return
	if peer_id == Net.local_peer_id():
		return
	show_toast(_t("toast_player_joined", {"name": str(info.get("name", "?"))}), "info")


func _on_player_left(peer_id: int) -> void:
	if not visible or not GameState.game_active:
		return
	if peer_id == Net.local_peer_id():
		return
	var nm := str(_known_names.get(peer_id, _t("lobby_empty_slot")))
	_known_names.erase(peer_id)
	show_toast(_t("toast_player_left", {"name": nm}), "info")


var _known_names: Dictionary = {}


func _on_game_reset() -> void:
	on_game_reset()


# ---------------------------------------------------------------------------
# Chat
# ---------------------------------------------------------------------------

func _escape_bb(text: String) -> String:
	return text.replace("[", "[lb]")


func _on_chat_message(peer_id: int, sender_name: String, text: String) -> void:
	if not _built:
		return
	var col := Net.get_player_color(peer_id)
	var hex := col.to_html(false)
	var line := "[color=#%s][b]%s:[/b][/color] %s" % [hex, _escape_bb(sender_name), _escape_bb(text)]
	_chat_lines.append(line)
	if _chat_lines.size() > 40:
		_chat_lines.pop_front()
	_chat_log.clear()
	for l in _chat_lines:
		_chat_log.append_text(str(l) + "\n")
	_chat_panel.visible = true
	_chat_hide_timer = 8.0


func _on_chat_submitted(text: String) -> void:
	var msg := text.strip_edges()
	if not msg.is_empty():
		Net.send_chat(msg)
	close_chat()


func _process(delta: float) -> void:
	if not visible or not _built:
		return
	if _chat_hide_timer > 0.0 and not _chat_active:
		_chat_hide_timer -= delta
		if _chat_hide_timer <= 0.0 and _chat_lines.is_empty():
			_chat_panel.visible = false
		elif _chat_hide_timer <= 0.0:
			_chat_panel.visible = false
	_hud_accum += delta
	if _hud_accum >= REFRESH_INTERVAL:
		_hud_accum = 0.0
		_refresh_hud()
	_refresh_crosshair()


# ---------------------------------------------------------------------------
# Live refresh
# ---------------------------------------------------------------------------

func _get_player() -> Node:
	if _player != null and is_instance_valid(_player) and _player.is_inside_tree():
		return _player
	_player = get_tree().get_first_node_in_group("local_player")
	return _player


func _get_cm() -> Node:
	return get_tree().get_first_node_in_group("cable_manager")


func _get_target_info() -> Dictionary:
	var p := _get_player()
	if p != null and p.has_method("get_target_info"):
		var r: Variant = p.call("get_target_info")
		if typeof(r) == TYPE_DICTIONARY:
			return r as Dictionary
	return {}


func _get_carried() -> Array:
	var p := _get_player()
	if p != null and p.has_method("get_carried_cables"):
		var r: Variant = p.call("get_carried_cables")
		if typeof(r) == TYPE_ARRAY:
			return r as Array
	var cm := _get_cm()
	if cm != null and p != null and cm.has_method("get_held_cables"):
		var r2: Variant = cm.call("get_held_cables", p)
		if typeof(r2) == TYPE_ARRAY:
			return r2 as Array
	return []


func _get_active_cable_id() -> int:
	var p := _get_player()
	if p != null and p.has_method("get_active_cable_id"):
		var r: Variant = p.call("get_active_cable_id")
		if typeof(r) == TYPE_INT or typeof(r) == TYPE_FLOAT:
			return int(r)
	var cm := _get_cm()
	if cm != null and p != null and cm.has_method("get_active_cable"):
		var r2: Variant = cm.call("get_active_cable", p)
		if typeof(r2) == TYPE_INT or typeof(r2) == TYPE_FLOAT:
			return int(r2)
	return -1


func _initialize_loose_tracking() -> void:
	_loose_prev.clear()
	for rid_v in ConfigDB.rack_defs:
		var rid := str((rid_v as Dictionary).get("id", ""))
		var rack: RackData = GameState.racks.get(rid)
		if rack != null:
			_loose_prev[rid] = rack.get_loose_ports().size()


func _refresh_crosshair() -> void:
	if not _built:
		return
	var show := visible and not _overlay_open and not _chat_active
	if not show:
		_crosshair.visible = false
		_aim_hint.visible = false
		return
	_crosshair.visible = true
	var p := _get_player()
	if p == null:
		_crosshair.set_state("idle", false)
		_aim_hint.visible = false
		return
	var info := _get_target_info()
	var carried := _get_carried()
	var kind := str(info.get("kind", "none"))
	var rack_id := str(info.get("rack_id", ""))
	var loose_id := int(info.get("loose_cable_id", -1))
	var hit_cid := int(info.get("hit_cable_id", -1))
	var scanner := false
	if p.has_method("is_scanner_active"):
		scanner = bool(p.call("is_scanner_active"))
	var mode := "idle"
	var hint := ""
	if kind == "loose" and loose_id >= 0:
		mode = "press"
		hint = _t("hud_aim_press")
	elif not rack_id.is_empty() and not carried.is_empty():
		mode = "plug"
		hint = _t("hud_aim_plug")
	elif hit_cid >= 0:
		mode = "grab"
		hint = _t("hud_aim_grab")
	elif not rack_id.is_empty():
		mode = "clean"
		hint = _t("hud_aim_clean_vent")
	_crosshair.set_state(mode, scanner)
	if mode == "idle" or hint.is_empty():
		_aim_hint.visible = false
	else:
		_aim_hint.visible = true
		_aim_hint.text = hint
		var hc := CCTheme.C_MINT
		if mode == "press":
			hc = CCTheme.C_AMBER
		elif mode == "clean":
			hc = CCTheme.C_BLUE
		_aim_hint.add_theme_color_override("font_color", hc)


func _on_row_hovered(row: String) -> void:
	_hover_row = row
	_update_row_hover_text()


func _update_row_hover_text() -> void:
	if _hud_row_hover == null:
		return
	if _hover_row.is_empty():
		_hud_row_hover.text = _t("hud_hover_hint")
		return
	var rp: Dictionary = GameState.row_progress.get(_hover_row, {})
	_hud_row_hover.text = _t("hud_row_hover", {
		"row": _hover_row,
		"plugged": int(rp.get("plugged", 0)),
		"total": int(rp.get("total", 0)),
		"done": int(rp.get("completed_racks", 0)),
		"racks": int(rp.get("total_racks", 0)),
	})


func _refresh_hud() -> void:
	if not _built:
		return
	var lang := _lang()
	# Brand mode.
	var is_coop := Net.is_online() or Net.players.size() > 1
	var mode_id := 1 if is_coop else 0
	if mode_id != _mode_was:
		_mode_was = mode_id
		if is_coop:
			_brand_mode_label.text = _t("hud_coop_tag")
			_brand_mode_label.add_theme_color_override("font_color", CCTheme.C_MINT)
			_brand_mode_pill.add_theme_stylebox_override("panel", CCTheme.box(Color(0.31, 0.94, 0.78, 0.14), 8, Color(CCTheme.C_MINT, 0.55), 1, 8, 2))
		else:
			_brand_mode_label.text = _t("hud_solo_tag")
			_brand_mode_label.add_theme_color_override("font_color", CCTheme.C_AMBER_HI)
			_brand_mode_pill.add_theme_stylebox_override("panel", CCTheme.box(Color(1.0, 0.7, 0.25, 0.15), 8, Color(CCTheme.C_AMBER, 0.55), 1, 8, 2))

	# Money + speed.
	_hud_money.text = CCTheme.format_money(GameState.money, lang)
	_hud_mbps.text = CCTheme.format_speed_value(GameState.mbps)
	_hud_income.text = "+ %s/s" % CCTheme.format_money(GameState.income_per_sec, lang)

	# Hall progress.
	var online := GameState.hall_online
	var state_id := 1 if online else 0
	_hud_progress_title.text = _t("hud_progress_done") if online else _t("hud_progress_title")
	_hud_progress_title.add_theme_color_override("font_color", CCTheme.C_MINT if online else CCTheme.C_AMBER_HI)
	_hud_progress_count.text = _t("hud_progress_count", {"sorted": GameState.sorted_count, "total": int(GameState.totals.get("ports", ConfigDB.total_ports))})
	_hud_progress_bar.value = GameState.get_hall_progress()
	if state_id != _hall_state_was:
		_hall_state_was = state_id
		var fill_col := CCTheme.C_MINT if online else CCTheme.C_AMBER
		_hud_progress_bar.add_theme_stylebox_override("fill", CCTheme.box(fill_col, 6, Color(0, 0, 0, 0), 0, 0, 0))
	_hud_row_meter.update_from_state()
	_update_row_hover_text()

	# Carry card.
	_refresh_carry(lang)

	# Rack gaze overlay.
	_refresh_rack_overlay(lang)

	# Robots + team.
	_refresh_robots(lang)
	_refresh_team(lang)

	# Loose cable warnings (works on host and clients via polling).
	_check_loose_warnings(lang)


func _refresh_carry(lang: String) -> void:
	var carried := _get_carried()
	var cap := 1
	var ds: Dictionary = GameState.get_derived_stats()
	cap = int(ds.get("carry_capacity", 1))
	_carry_count.text = _t("hud_carry_count", {"n": carried.size(), "max": cap})
	if carried.is_empty():
		_carry_empty_box.visible = true
		_carry_filled_box.visible = false
		_carry_target_row.visible = false
		return
	_carry_empty_box.visible = false
	_carry_filled_box.visible = true
	_carry_target_row.visible = true
	var active_id := _get_active_cable_id()
	if active_id < 0 and carried.size() > 0:
		active_id = int(carried[0]) if (typeof(carried[0]) == TYPE_INT or typeof(carried[0]) == TYPE_FLOAT) else -1
	var cable: CableData = GameState.cables.get(active_id)
	if cable == null:
		# Carried list may briefly reference a stale id; fall back to the first valid cable.
		for cid_v in carried:
			var c: CableData = GameState.cables.get(int(cid_v))
			if c != null:
				cable = c
				break
	if cable == null:
		_carry_empty_box.visible = true
		_carry_filled_box.visible = false
		return
	var color := ConfigDB.get_color_for_row(cable.row)
	var color_name := ConfigDB.get_row_color_name(cable.row, lang)
	var marking_label := ConfigDB.get_marking_label(cable.marking, lang)
	var colorblind := bool(GameState.get_setting("colorblind", false))
	_carry_swatch.set_data(color, cable.marking, cable.marking, colorblind)
	_carry_color_label.text = color_name
	_carry_color_label.add_theme_color_override("font_color", color.lightened(0.35))
	_carry_marking_label.text = "%s: %s  ·  %s" % [_t("hud_marking"), marking_label, cable.marking]
	_carry_cblind_label.visible = colorblind
	if colorblind:
		_carry_cblind_label.text = _t("hud_cblind_label", {"letter": cable.marking})
	if carried.size() > 1:
		_carry_more_label.visible = true
		_carry_more_label.text = "%s · %s" % [_t("hud_carry_more", {"n": carried.size() - 1}), _t("hud_carry_next")]
	else:
		_carry_more_label.visible = false

	# Scanner-only target rack reveal.
	var p := _get_player()
	var scanner_active := false
	var target_id := ""
	if p != null:
		if p.has_method("is_scanner_active"):
			scanner_active = bool(p.call("is_scanner_active"))
		if scanner_active and p.has_method("get_scanner_target_id"):
			target_id = str(p.call("get_scanner_target_id"))
	if scanner_active and not target_id.is_empty():
		_carry_target_row.visible = true
		_carry_target_title.visible = true
		_carry_target_id.visible = true
		_carry_target_id.text = target_id
		var tcol := ConfigDB.get_color_for_rack(target_id)
		_carry_target_id.add_theme_color_override("font_color", tcol.lightened(0.3))
		_carry_scanner_chip.visible = true
		_carry_scanner_chip.text = _t("hud_scanner_on")
		_carry_scanner_chip.add_theme_color_override("font_color", CCTheme.C_MINT)
		_carry_target_hint.visible = false
	else:
		# Never expose the target ID without an active scanner.
		_carry_target_row.visible = false
		_carry_target_id.visible = false
		_carry_scanner_chip.visible = false
		_carry_target_title.visible = true
		_carry_target_hint.visible = true
		var hint_key := "hud_no_scanner"
		if scanner_active:
			hint_key = "hud_no_scanner"
		_carry_target_hint.text = _t("hud_no_scanner") + "\n" + _t("hud_no_scanner_hint")


func _refresh_rack_overlay(lang: String) -> void:
	if _overlay_open or _chat_active:
		_rack_overlay.visible = false
		return
	var info := _get_target_info()
	var rack_id := str(info.get("rack_id", ""))
	if rack_id.is_empty():
		_rack_overlay.visible = false
		return
	var rack: RackData = GameState.racks.get(rack_id)
	if rack == null:
		_rack_overlay.visible = false
		return
	_rack_overlay.visible = true
	var col := ConfigDB.get_color_for_row(rack.row)
	_rack_dot.add_theme_stylebox_override("panel", CCTheme.box(col, 7, Color(1, 1, 1, 0.65), 1, 0, 0))
	_rack_id_label.text = rack.id
	_rack_color_label.text = "%s · %s" % [ConfigDB.get_row_color_name(rack.row, lang), ConfigDB.get_marking_label(rack.marking, lang)]
	var hygiene := rack.get_hygiene()
	var heat := clampf(rack.heat, 0.0, 1.0)
	var plugged := rack.get_plugged_count()
	var cap := maxi(1, rack.ports.size())
	var loose := rack.get_loose_ports().size()
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var heat_warn := float(dist.get("heat_warn_threshold", 0.65))
	var dust_warn := float(dist.get("dust_warn_threshold", 0.60))
	if loose > 0:
		_rack_state_label.text = _t("hud_rack_loose")
		_rack_state_label.add_theme_color_override("font_color", CCTheme.C_CORAL)
	elif plugged == 0:
		_rack_state_label.text = _t("hud_rack_empty")
		_rack_state_label.add_theme_color_override("font_color", CCTheme.C_DIM)
	elif plugged >= cap:
		_rack_state_label.text = _t("hud_rack_full")
		_rack_state_label.add_theme_color_override("font_color", CCTheme.C_MINT)
	else:
		_rack_state_label.text = _t("hud_rack_partial", {"p": plugged, "t": cap})
		_rack_state_label.add_theme_color_override("font_color", CCTheme.C_MUTED)

	_rack_hyg_label.text = "%s  ·  %d %%" % [_t("hud_rack_hygiene"), int(round(hygiene * 100.0))]
	_rack_hyg_bar.value = hygiene
	_rack_hyg_bar.add_theme_stylebox_override("fill", CCTheme.box(_tone_color(hygiene, true), 3, Color(0, 0, 0, 0), 0, 0, 2))
	_rack_hyg_label.add_theme_color_override("font_color", CCTheme.C_CORAL if hygiene < (1.0 - dust_warn) else CCTheme.C_MUTED)

	_rack_heat_label.text = "%s  ·  %d %%" % [_t("hud_rack_heat"), int(round(heat * 100.0))]
	_rack_heat_bar.value = heat
	_rack_heat_bar.add_theme_stylebox_override("fill", CCTheme.box(_tone_color(heat, false), 3, Color(0, 0, 0, 0), 0, 0, 2))
	_rack_heat_label.add_theme_color_override("font_color", CCTheme.C_CORAL if heat >= heat_warn else CCTheme.C_MUTED)

	var est := _estimate_rack_mbps(rack)
	_rack_speed_label.text = "%s  ·  ~%s" % [_t("hud_rack_speed"), CCTheme.format_speed_value(est)]
	_rack_link_bar.value = float(plugged) / float(cap)
	_rack_link_bar.add_theme_stylebox_override("fill", CCTheme.box(col.lightened(0.15), 3, Color(0, 0, 0, 0), 0, 0, 2))

	if loose > 0:
		_rack_status_label.text = _t("hud_rack_loose")
		_rack_status_label.add_theme_color_override("font_color", CCTheme.C_CORAL)
	elif heat >= heat_warn:
		_rack_status_label.text = _t("hud_rack_heat_warn") + " · V"
		_rack_status_label.add_theme_color_override("font_color", CCTheme.C_CORAL)
	elif hygiene < (1.0 - dust_warn):
		_rack_status_label.text = _t("hud_rack_dust_warn") + " · RMB"
		_rack_status_label.add_theme_color_override("font_color", CCTheme.C_AMBER_HI)
	elif plugged == 0:
		_rack_status_label.text = _t("hud_rack_empty")
		_rack_status_label.add_theme_color_override("font_color", CCTheme.C_MUTED)
	else:
		_rack_status_label.text = _t("hud_rack_ok")
		_rack_status_label.add_theme_color_override("font_color", CCTheme.C_MINT)
	_rack_loose_hint.visible = loose > 0


func _tone_color(value: float, hygiene_mode: bool) -> Color:
	if hygiene_mode:
		if value >= 0.65:
			return CCTheme.C_MINT
		if value >= 0.4:
			return CCTheme.C_AMBER
		return CCTheme.C_CORAL
	if value <= 0.35:
		return CCTheme.C_BLUE
	if value <= 0.65:
		return CCTheme.C_AMBER
	return CCTheme.C_CORAL


func _estimate_rack_mbps(rack: RackData) -> float:
	var eco: Dictionary = ConfigDB.balance.get("economy", {})
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var base := (float(eco.get("base_cable_mbps", 1.0)) + GameState.get_stat("base_value_add")) * (1.0 + GameState.get_stat("base_value_mult_add"))
	var rg := float(eco.get("rack_sequence_growth", 0.16)) + GameState.get_stat("rack_growth_add")
	var rb := float(eco.get("rack_complete_bonus", 0.15)) + GameState.get_stat("rack_bonus_add")
	var env := (1.0 - float(dist.get("dust_max_penalty", 0.35)) * clampf(rack.dust, 0.0, 1.0)) * (1.0 - float(dist.get("heat_max_penalty", 0.45)) * clampf(rack.heat, 0.0, 1.0))
	var loose_base := float(dist.get("loose_speed_factor", 0.45))
	var sum := 0.0
	var seen := 0
	for port in rack.ports:
		if not port.occupied:
			continue
		var ins := clampf(port.insertion, 0.0, 1.0)
		var val := base * (1.0 + rg * float(seen)) * env
		if port.quality < 0.99:
			val *= loose_base + (1.0 - loose_base) * minf(ins, clampf(port.quality, 0.0, 1.0))
		sum += val
		seen += 1
	if rack.completed or rack.is_full():
		sum *= (1.0 + rb)
	return sum * (1.0 + GameState.get_stat("mbps_mult_add"))


func _refresh_robots(lang: String) -> void:
	var total := 0
	for kind in ["helper", "cleaner", "maintenance", "cooler"]:
		var count := GameState.get_robot_count(kind)
		total += count
		var lbl: Label = _robot_count_labels.get(kind)
		if lbl != null:
			lbl.text = "%s %d" % [_t("hud_robot_" + kind), count]
			lbl.add_theme_color_override("font_color", CCTheme.C_MUTED if count > 0 else CCTheme.C_DIM)
	_robot_empty_label.visible = total == 0
	_robot_empty_label.text = _t("hud_robots_none")
	_robot_grid.visible = total > 0


func _refresh_team(lang: String) -> void:
	var online := Net.is_online() or Net.players.size() > 1
	_team_panel.visible = online
	if not online:
		return
	var players := Net.get_players_sorted()
	var sig_parts: PackedStringArray = PackedStringArray()
	for p_v in players:
		var p: Dictionary = p_v
		_known_names[int(p.get("id", 0))] = str(p.get("name", "?"))
		sig_parts.append("%d:%s:%s" % [int(p.get("id", 0)), str(p.get("name", "")), str(bool(p.get("host", false)))])
	var sig := "|".join(sig_parts) + "|" + lang + "|" + str(Net.local_peer_id())
	_team_title.text = "%s · %d/%d" % [_t("hud_players_title"), players.size(), maxi(int(Net.max_players), players.size())]
	if sig == _team_sig:
		return
	_team_sig = sig
	for c in _team_rows.get_children():
		c.queue_free()
	var me := Net.local_peer_id()
	for p_v in players:
		var p: Dictionary = p_v
		var pid := int(p.get("id", 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.custom_minimum_size.y = 18
		var dot := PanelContainer.new()
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var pcol := Net.get_player_color(pid)
		dot.add_theme_stylebox_override("panel", CCTheme.box(pcol, 5, Color(1, 1, 1, 0.55), 1, 0, 0))
		row.add_child(dot)
		var name_l := CCTheme.make_label(str(p.get("name", "?")), 13, CCTheme.C_INK)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		row.add_child(name_l)
		if bool(p.get("host", false)):
			row.add_child(CCTheme.make_label(_t("lobby_host_tag"), 10, CCTheme.C_MINT, true))
		if pid == me:
			row.add_child(CCTheme.make_label(_t("lobby_you"), 10, CCTheme.C_AMBER_HI, true))
		_team_rows.add_child(row)


func _check_loose_warnings(lang: String) -> void:
	if not visible or _overlay_open:
		return
	var now := Time.get_ticks_msec()
	for rid_v in ConfigDB.rack_defs:
		var rid := str((rid_v as Dictionary).get("id", ""))
		var rack: RackData = GameState.racks.get(rid)
		if rack == null:
			continue
		var now_loose := rack.get_loose_ports().size()
		var was := int(_loose_prev.get(rid, 0))
		if GameState.game_active and now_loose > was:
			var last := int(_loose_warn_ms.get(rid, 0))
			if now - last > 3500:
				_loose_warn_ms[rid] = now
				show_toast(_t("toast_loose_warning", {"rack": rid}), "warn")
		_loose_prev[rid] = now_loose
