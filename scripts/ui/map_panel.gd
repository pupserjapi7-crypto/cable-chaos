class_name CCMapPanel
extends Control
## Hall map overlay: 4x5 plan per MAP_SPEC, row/rack progress, markers, pings.

signal closed

var _built: bool = false
var _map: CCWidgets.CCWorldMap
var _title_label: Label
var _sub_label: Label
var _legend_title: Label
var _legend_labels: Array = []
var _rows_title: Label
var _ping_hint: Label
var _close_btn: Button
var _rows_box: VBoxContainer
var _rows_scroll: ScrollContainer
var _legend_swatches: Array = []
var _refresh_accum: float = 0.0
var _marker_accum: float = 0.0
var _loc_nodes: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not _built:
		_build()
		_built = true
	Events.map_pinged.connect(_on_map_pinged)
	Events.settings_changed.connect(_on_settings_changed)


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
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var panel := PanelContainer.new()
	CCTheme.style_panel(panel, Color("#0C182CF7"), 22, 22, CCTheme.C_BORDER_STRONG, true)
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
	titles.add_theme_constant_override("separation", 0)
	header.add_child(titles)
	_title_label = CCTheme.make_label("Hallenplan · Halle 01", 30, CCTheme.C_INK, true)
	_title_label.set_meta("loc_key", "map_title")
	titles.add_child(_title_label)
	_sub_label = CCTheme.make_label("", 14, CCTheme.C_MUTED)
	_sub_label.set_meta("loc_key", "map_sub")
	titles.add_child(_sub_label)
	var close_x := CCTheme.make_button("×", "ghost", true)
	close_x.custom_minimum_size = Vector2(40, 38)
	close_x.pressed.connect(close)
	_close_btn = CCTheme.make_button("Karte schließen", "ghost", true)
	_close_btn.custom_minimum_size = Vector2(170, 38)
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)
	header.add_child(close_x)
	root.add_child(CCTheme.make_divider())

	# Body.
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	_map = CCWidgets.CCWorldMap.new()
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.ping_requested.connect(_on_map_clicked)
	body.add_child(_map)

	# Right column.
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 340
	side.size_flags_horizontal = Control.SIZE_SHRINK_END
	side.add_theme_constant_override("separation", 8)
	body.add_child(side)

	var legend_panel := PanelContainer.new()
	CCTheme.style_panel(legend_panel, Color(0.05, 0.095, 0.17, 0.85), 14, 12, CCTheme.C_BORDER, false)
	side.add_child(legend_panel)
	var legend := VBoxContainer.new()
	legend.add_theme_constant_override("separation", 5)
	legend_panel.add_child(legend)
	_legend_title = CCTheme.make_label("Legende", 16, CCTheme.C_AMBER_HI, true)
	_legend_title.set_meta("loc_key", "map_legend_title")
	legend.add_child(_legend_title)

	# Color / marking legend.
	var legend_row1 := _make_legend_row("map_legend_row", _make_legend_swatch(ConfigDB.get_color_for_row("K"), "A"))
	legend.add_child(legend_row1)
	var legend_row2 := _make_legend_row("map_legend_marking", null)
	legend.add_child(legend_row2)
	for mark_v in ["A", "B", "C", "D"]:
		var mark := str(mark_v)
		var label_key := "map_mark_plain" if mark == "A" else ("map_mark_one" if mark == "B" else ("map_mark_two" if mark == "C" else "map_mark_dots"))
		var sample_col := ConfigDB.get_color_for_row(["K", "M", "Q", "T"][["A", "B", "C", "D"].find(mark)])
		var row := _make_legend_row(label_key, _make_legend_swatch(sample_col, mark))
		legend.add_child(row)
	var extra_row := HBoxContainer.new()
	extra_row.add_theme_constant_override("separation", 8)
	var extra_dot := ColorRect.new()
	extra_dot.color = CCTheme.C_MINT
	extra_dot.custom_minimum_size = Vector2(10, 10)
	extra_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	extra_row.add_child(extra_dot)
	var extra_label := CCTheme.make_label("Haken = Rack fertig · Balken = belegt", 13, CCTheme.C_MUTED)
	extra_label.set_meta("loc_key", "map_legend_done")
	extra_row.add_child(extra_label)
	legend.add_child(extra_row)
	_ping_hint = CCTheme.make_label("", 13, CCTheme.C_DIM)
	_ping_hint.set_meta("loc_key", "map_ping_hint")
	_ping_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	legend.add_child(_ping_hint)

	# Row progress list.
	_rows_title = CCTheme.make_label("Reihen-Fortschritt", 16, CCTheme.C_AMBER_HI, true)
	_rows_title.set_meta("loc_key", "map_rows_title")
	side.add_child(_rows_title)
	_rows_scroll = ScrollContainer.new()
	_rows_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(_rows_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 6)
	_rows_scroll.add_child(_rows_box)

	_collect_loc(self)


func _make_legend_swatch(color: Color, marking: String) -> CCWidgets.CCCableSwatch:
	var sw := CCWidgets.CCCableSwatch.new()
	sw.custom_minimum_size = Vector2(46, 28)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.set_data(color, marking, "", false)
	_legend_swatches.append(sw)
	return sw


func _make_legend_row(label_key: String, swatch: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var sw: Control = swatch
	if sw == null:
		sw = Control.new()
		sw.custom_minimum_size = Vector2(46, 1)
	row.add_child(sw)
	var label := CCTheme.make_label("", 13, CCTheme.C_MUTED)
	label.set_meta("loc_key", label_key)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	return row


func _collect_loc(node: Node) -> void:
	if node.has_meta("loc_key"):
		_loc_nodes.append(node)
	for child in node.get_children():
		_collect_loc(child)


func _lang() -> String:
	return str(GameState.get_setting("language", "de"))


func _t(key: String, args: Dictionary = {}) -> String:
	return CCLoc.t(_lang(), key, args)


func _apply_locale() -> void:
	for node_v in _loc_nodes:
		if not is_instance_valid(node_v):
			continue
		var node: Node = node_v
		var key := str(node.get_meta("loc_key"))
		if node is Label:
			(node as Label).text = _t(key)
		elif node is Button:
			(node as Button).text = _t(key)
	# Dynamic hint text on the extra legend row: combine completion + progress hints.
	for child in _legend_title.get_parent().get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Label and str((sub as Label).get_meta("loc_key", "")) == "map_legend_done":
					(sub as Label).text = _t("map_legend_done") + " · " + _t("map_legend_progress")


# ---------------------------------------------------------------------------
# Open / close / refresh
# ---------------------------------------------------------------------------

func open() -> void:
	if not _built:
		_build()
		_built = true
	visible = true
	_apply_locale()
	_refresh_static()
	_refresh_markers()
	_close_btn.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func apply_language() -> void:
	if _built:
		_apply_locale()
		_refresh_static()


func _refresh_static() -> void:
	_map.set_state(GameState.row_progress, GameState.rack_progress)
	_rebuild_rows()


func _rebuild_rows() -> void:
	if _rows_box == null:
		return
	for c in _rows_box.get_children():
		c.queue_free()
	var lang := _lang()
	for row_v in ConfigDB.get_row_ids():
		var row := str(row_v)
		var rp: Dictionary = GameState.row_progress.get(row, {})
		var row_col := ConfigDB.get_color_for_row(row)
		var complete := bool(rp.get("complete", false))
		var item := VBoxContainer.new()
		item.add_theme_constant_override("separation", 3)
		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 6)
		var badge := PanelContainer.new()
		badge.custom_minimum_size = Vector2(28, 22)
		badge.add_theme_stylebox_override("panel", CCTheme.box(row_col.darkened(0.35) if not complete else row_col, 6, row_col.lightened(0.25), 1, 0, 0))
		var bl := CCTheme.make_label(row, 12, CCWidgets.contrast_text(row_col.darkened(0.35) if not complete else row_col) if not complete else CCWidgets.contrast_text(row_col), true)
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_child(bl)
		header.add_child(badge)
		var info := CCTheme.make_label(_t("map_row_entry", {"plugged": int(rp.get("plugged", 0)), "total": int(rp.get("total", 0)), "done": int(rp.get("completed_racks", 0)), "racks": int(rp.get("total_racks", 0))}), 12, CCTheme.C_MUTED)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.clip_text = true
		header.add_child(info)
		if complete:
			var tag := CCTheme.make_label(_t("map_done"), 11, CCTheme.C_MINT, true)
			header.add_child(tag)
		item.add_child(header)
		var cells := HBoxContainer.new()
		cells.add_theme_constant_override("separation", 5)
		for rid_v in ConfigDB.get_rack_ids_in_row(row):
			var rid := str(rid_v)
			var rkp: Dictionary = GameState.rack_progress.get(rid, {})
			var cell := MapRackCell.new()
			cell.custom_minimum_size = Vector2(73, 30)
			cell.set_data(rid, row_col, str(ConfigDB.get_sub_of_rack(rid)), float(rkp.get("ratio", 0.0)), bool(rkp.get("complete", false)), _t("map_done"))
			cells.add_child(cell)
		item.add_child(cells)
		_rows_box.add_child(item)


func _refresh_markers() -> void:
	var markers: Array = []
	var local := get_tree().get_first_node_in_group("local_player")
	if local != null and local is Node3D:
		var me := Net.local_peer_id()
		markers.append({"pos": (local as Node3D).global_position, "color": Net.get_player_color(me), "label": _t("map_you"), "local": true})
	for n in get_tree().get_nodes_in_group("remote_player"):
		if n is Node3D and is_instance_valid(n):
			var pid := 0
			if n.has_meta("peer_id"):
				pid = int(n.get_meta("peer_id"))
			elif "peer_id" in n:
				pid = int(n.get("peer_id"))
			var nm := str(n.name)
			if pid == 0 and nm.begins_with("Remote_"):
				pid = int(nm.substr(7))
			if pid != 0 and pid != Net.local_peer_id():
				markers.append({"pos": (n as Node3D).global_position, "color": Net.get_player_color(pid), "label": Net.get_player_name(pid), "local": false})
	_map.set_markers(markers)


func _on_map_clicked(world_pos: Vector3) -> void:
	Net.send_ping(world_pos)


func _on_map_pinged(world_pos: Vector3, peer_id: int) -> void:
	if _built and _map != null:
		_map.add_ping(world_pos, Net.get_player_color(peer_id), 6.0)


func _on_settings_changed() -> void:
	if _built and visible:
		_apply_locale()
		_refresh_static()


func _process(delta: float) -> void:
	if not visible or not _built:
		return
	_map.tick(delta)
	_refresh_accum += delta
	_marker_accum += delta
	if _refresh_accum >= 0.35:
		_refresh_accum = 0.0
		_map.set_state(GameState.row_progress, GameState.rack_progress)
		_rebuild_rows()
	if _marker_accum >= 0.12:
		_marker_accum = 0.0
		_refresh_markers()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("map"):
		get_viewport().set_input_as_handled()
		close()


# ---------------------------------------------------------------------------
# Small rack cell for the side list: ID + marking + fill bar + check
# ---------------------------------------------------------------------------

class MapRackCell extends Control:
	var rack_id: String = ""
	var base_color: Color = Color("#FFB23F")
	var marking: String = "A"
	var ratio: float = 0.0
	var complete: bool = false
	var done_text: String = "OK"

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS

	func set_data(p_id: String, p_color: Color, p_marking: String, p_ratio: float, p_complete: bool, p_done: String) -> void:
		rack_id = p_id
		base_color = p_color
		marking = p_marking
		ratio = clampf(p_ratio, 0.0, 1.0)
		complete = p_complete
		done_text = p_done
		tooltip_text = "%s · %s" % [rack_id, p_marking]
		queue_redraw()

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var w := size.x
		var h := size.y
		var bg := base_color.darkened(0.58).lerp(base_color, 0.15 + 0.22 * ratio)
		if complete:
			bg = base_color.darkened(0.18)
		var bd := base_color.lightened(0.25) if complete else Color(base_color.r, base_color.g, base_color.b, 0.55)
		draw_style_box(CCTheme.box(bg, 7, bd, 1), Rect2(0, 0, w, h))
		var id_col := CCWidgets.CREAM if not complete else CCWidgets.contrast_text(bg)
		# ID on the left.
		var id_size := 12
		var id_rect := Rect2(5, 2, w - 24, h - 7)
		CCWidgets.paint_text_centered(self, font, id_rect, rack_id, id_size, id_col)
		# Marking window on the right.
		var win := Rect2(w - 20, 4, 16, h - 11)
		draw_style_box(CCTheme.box(Color(0.02, 0.04, 0.08, 0.58), 4), win)
		CCWidgets.paint_marking(self, win.get_center(), win.size.y * 0.62, marking, CCWidgets.CREAM)
		# Bottom progress bar.
		var bx := 5.0
		var bw := w - 10.0
		var by := h - 5.0
		draw_rect(Rect2(bx, by, bw, 2.0), Color(0, 0, 0, 0.35))
		draw_rect(Rect2(bx, by, bw * ratio, 2.0), base_color.lightened(0.25) if not complete else CCTheme.C_MINT)
		if complete:
			# Mint corner check badge.
			var c := Vector2(w - 7.0, 6.0)
			draw_circle(c, 6.0, CCTheme.C_MINT)
			draw_line(c + Vector2(-3.0, 0.0), c + Vector2(-0.8, 2.4), Color("#042018"), 1.7, true)
			draw_line(c + Vector2(-0.8, 2.4), c + Vector2(3.2, -2.5), Color("#042018"), 1.7, true)
