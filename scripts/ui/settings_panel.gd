class_name CCSettingsPanel
extends Control
## Modal settings sheet, usable from the main menu and the pause menu.
## Every change applies immediately and is persisted via GameState.save_settings().

signal closed

var _built: bool = false
var _lang_opt: OptionButton
var _gfx_opt: OptionButton
var _sens_slider: HSlider
var _sens_value: Label
var _master_slider: HSlider
var _master_value: Label
var _music_slider: HSlider
var _music_value: Label
var _sfx_slider: HSlider
var _sfx_value: Label
var _invert_check: CheckButton
var _fullscreen_check: CheckButton
var _colorblind_check: CheckButton
var _colorblind_hint: Label
var _music_check: CheckButton
var _done_btn: Button
var _title_label: Label
var _sub_label: Label
var _audio_hint: Label
var _loc_nodes: Array = []
var _row_labels: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not _built:
		_build()
		_built = true
	refresh_from_settings()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var center := CenterContainer.new()
	margin.add_child(center)

	var panel := PanelContainer.new()
	CCTheme.style_panel(panel, Color("#0D1A2FF7"), 22, 20, CCTheme.C_BORDER_STRONG, true)
	panel.custom_minimum_size = Vector2(780, 0)
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 3)
	panel.add_child(root)

	_title_label = CCTheme.make_label("Einstellungen", 28, CCTheme.C_INK, true)
	_title_label.set_meta("loc_key", "settings_title")
	root.add_child(_title_label)
	_sub_label = CCTheme.make_label("", 15, CCTheme.C_MUTED)
	_sub_label.set_meta("loc_key", "set_sub")
	root.add_child(_sub_label)
	root.add_child(CCTheme.make_divider())

	# Language.
	_lang_opt = OptionButton.new()
	_lang_opt.custom_minimum_size.x = 260
	_lang_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lang_opt.add_item("Deutsch", 0)
	_lang_opt.add_item("English", 1)
	_lang_opt.item_selected.connect(_on_lang_selected)
	root.add_child(_make_row("set_language", _lang_opt))

	# Mouse sensitivity.
	_sens_slider = _make_slider(0.05, 0.8, 0.01)
	_sens_slider.value_changed.connect(_on_sens_changed)
	_sens_value = CCTheme.make_label("0.22", 16, CCTheme.C_AMBER_HI, true)
	_sens_value.custom_minimum_size.x = 56
	_sens_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var sens_wrap := HBoxContainer.new()
	sens_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens_wrap.add_theme_constant_override("separation", 10)
	sens_wrap.add_child(_sens_slider)
	sens_wrap.add_child(_sens_value)
	root.add_child(_make_row("set_sensitivity", sens_wrap))

	# Invert Y.
	_invert_check = CheckButton.new()
	_invert_check.text = ""
	_invert_check.toggled.connect(_on_invert_toggled)
	root.add_child(_make_row("set_invert_y", _invert_check))

	# Volumes.
	_master_slider = _make_slider(0.0, 1.0, 0.01)
	_master_slider.value_changed.connect(_on_master_changed)
	_master_value = _make_value_label("85 %")
	root.add_child(_make_row("set_volume_master", _wrap_slider(_master_slider, _master_value)))

	_music_slider = _make_slider(0.0, 1.0, 0.01)
	_music_slider.value_changed.connect(_on_music_changed)
	_music_value = _make_value_label("55 %")
	root.add_child(_make_row("set_volume_music", _wrap_slider(_music_slider, _music_value)))

	_sfx_slider = _make_slider(0.0, 1.0, 0.01)
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	_sfx_value = _make_value_label("85 %")
	root.add_child(_make_row("set_volume_sfx", _wrap_slider(_sfx_slider, _sfx_value)))

	# Graphics quality.
	_gfx_opt = OptionButton.new()
	_gfx_opt.custom_minimum_size.x = 260
	_gfx_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gfx_opt.add_item("Niedrig", 0)
	_gfx_opt.add_item("Mittel", 1)
	_gfx_opt.add_item("Hoch", 2)
	_gfx_opt.item_selected.connect(_on_gfx_selected)
	root.add_child(_make_row("set_graphics", _gfx_opt))

	# Fullscreen.
	_fullscreen_check = CheckButton.new()
	_fullscreen_check.text = ""
	_fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	root.add_child(_make_row("set_fullscreen", _fullscreen_check))

	# Colorblind + music.
	_colorblind_check = CheckButton.new()
	_colorblind_check.text = ""
	_colorblind_check.toggled.connect(_on_colorblind_toggled)
	root.add_child(_make_row("set_colorblind", _colorblind_check))
	_colorblind_hint = CCTheme.make_label("", 12, CCTheme.C_DIM)
	_colorblind_hint.set_meta("loc_key", "set_colorblind_hint")
	_colorblind_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_indent(_colorblind_hint))

	_music_check = CheckButton.new()
	_music_check.text = ""
	_music_check.toggled.connect(_on_music_toggled)
	root.add_child(_make_row("set_music_enabled", _music_check))

	_audio_hint = CCTheme.make_label("", 12, CCTheme.C_DIM)
	_audio_hint.set_meta("loc_key", "set_audio_hint")
	_audio_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_indent(_audio_hint))

	root.add_child(CCTheme.make_divider())
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(footer)
	_done_btn = CCTheme.make_button("Fertig", "primary")
	_done_btn.set_meta("loc_key", "btn_done")
	_done_btn.custom_minimum_size = Vector2(180, 40)
	_done_btn.pressed.connect(close)
	footer.add_child(_done_btn)

	# Collect localization nodes.
	_collect_loc(self)


func _make_row(label_key: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.custom_minimum_size.y = 33
	var label := CCTheme.make_label(str(label_key), 17, CCTheme.C_INK)
	label.set_meta("loc_key", label_key)
	label.custom_minimum_size.x = 250
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	_row_labels.append(label)
	return row


func _indent(ctrl: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 268)
	m.add_child(ctrl)
	return m


func _make_slider(min_v: float, max_v: float, step: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(240, 22)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return s


func _make_value_label(text: String) -> Label:
	var l := CCTheme.make_label(text, 16, CCTheme.C_AMBER_HI, true)
	l.custom_minimum_size.x = 56
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


func _wrap_slider(slider: HSlider, value_label: Label) -> HBoxContainer:
	var wrap := HBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 10)
	wrap.add_child(slider)
	wrap.add_child(value_label)
	return wrap


func _collect_loc(node: Node) -> void:
	if node.has_meta("loc_key"):
		_loc_nodes.append(node)
	for child in node.get_children():
		_collect_loc(child)


func _lang() -> String:
	return str(GameState.get_setting("language", "de"))


func _t(key: String, args: Dictionary = {}) -> String:
	return CCLoc.t(_lang(), key, args)


# ---------------------------------------------------------------------------
# Open / close / refresh
# ---------------------------------------------------------------------------

func open() -> void:
	if not _built:
		_build()
		_built = true
	refresh_from_settings()
	_apply_locale()
	visible = true
	_done_btn.grab_focus()


func close() -> void:
	if not visible:
		return
	GameState.save_settings()
	_apply_fullscreen()
	visible = false
	closed.emit()


func refresh_from_settings() -> void:
	if not _built:
		return
	_updating = true
	_lang_opt.select(0 if _lang() == "de" else 1)
	_sens_slider.value = float(GameState.get_setting("mouse_sensitivity", 0.22))
	_sens_value.text = "%.2f" % _sens_slider.value
	_invert_check.button_pressed = bool(GameState.get_setting("invert_y", false))
	_master_slider.value = float(GameState.get_setting("volume_master", 0.85))
	_master_value.text = "%d %%" % int(round(_master_slider.value * 100.0))
	_music_slider.value = float(GameState.get_setting("volume_music", 0.55))
	_music_value.text = "%d %%" % int(round(_music_slider.value * 100.0))
	_sfx_slider.value = float(GameState.get_setting("volume_sfx", 0.85))
	_sfx_value.text = "%d %%" % int(round(_sfx_slider.value * 100.0))
	_gfx_opt.select(clampi(int(GameState.get_setting("graphics_quality", 2)), 0, 2))
	_fullscreen_check.button_pressed = bool(GameState.get_setting("fullscreen", false))
	_colorblind_check.button_pressed = bool(GameState.get_setting("colorblind", false))
	_music_check.button_pressed = bool(GameState.get_setting("music_enabled", true))
	_updating = false


var _updating: bool = false


func _apply_locale() -> void:
	var lang := _lang()
	for node in _loc_nodes:
		if not is_instance_valid(node):
			continue
		var key := str(node.get_meta("loc_key"))
		if node is Label:
			(node as Label).text = _t(key)
		elif node is Button:
			(node as Button).text = _t(key)
	if _lang_opt != null:
		_lang_opt.set_item_text(0, _t("lang_de"))
		_lang_opt.set_item_text(1, _t("lang_en"))
	if _gfx_opt != null:
		_gfx_opt.set_item_text(0, _t("gfx_low"))
		_gfx_opt.set_item_text(1, _t("gfx_medium"))
		_gfx_opt.set_item_text(2, _t("gfx_high"))


func _apply_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want_full := bool(GameState.get_setting("fullscreen", false))
	var mode := DisplayServer.window_get_mode()
	if want_full and mode != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not want_full and mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


# ---------------------------------------------------------------------------
# Control callbacks
# ---------------------------------------------------------------------------

func _on_lang_selected(index: int) -> void:
	if _updating:
		return
	GameState.set_setting("language", "de" if index == 0 else "en")
	GameState.save_settings()
	_apply_locale()


func _on_sens_changed(value: float) -> void:
	_sens_value.text = "%.2f" % value
	if _updating:
		return
	GameState.set_setting("mouse_sensitivity", value)


func _on_invert_toggled(pressed: bool) -> void:
	if _updating:
		return
	GameState.set_setting("invert_y", pressed)


func _on_master_changed(value: float) -> void:
	_master_value.text = "%d %%" % int(round(value * 100.0))
	if _updating:
		return
	GameState.set_setting("volume_master", value)


func _on_music_changed(value: float) -> void:
	_music_value.text = "%d %%" % int(round(value * 100.0))
	if _updating:
		return
	GameState.set_setting("volume_music", value)


func _on_sfx_changed(value: float) -> void:
	_sfx_value.text = "%d %%" % int(round(value * 100.0))
	if _updating:
		return
	GameState.set_setting("volume_sfx", value)


func _on_gfx_selected(index: int) -> void:
	if _updating:
		return
	GameState.set_setting("graphics_quality", index)


func _on_fullscreen_toggled(pressed: bool) -> void:
	if _updating:
		return
	GameState.set_setting("fullscreen", pressed)


func _on_colorblind_toggled(pressed: bool) -> void:
	if _updating:
		return
	GameState.set_setting("colorblind", pressed)


func _on_music_toggled(pressed: bool) -> void:
	if _updating:
		return
	GameState.set_setting("music_enabled", pressed)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()
