class_name CCWidgets
extends RefCounted
## Shared drawing helpers for the custom UI widgets (cable swatches, markings,
## row meter, crosshair, cable doodle, hall map).

const CREAM := Color("#FFF6E4")


static func paint_marking(ci: CanvasItem, center: Vector2, span: float, marking: String, color: Color) -> void:
	var m := marking.to_upper()
	if m == "B":
		var bw := maxf(2.0, span * 0.16)
		ci.draw_rect(Rect2(center.x - bw * 0.5, center.y - span * 0.5, bw, span), color)
	elif m == "C":
		var bw2 := maxf(1.8, span * 0.14)
		var gap := maxf(2.2, span * 0.22)
		ci.draw_rect(Rect2(center.x - gap * 0.5 - bw2, center.y - span * 0.5, bw2, span), color)
		ci.draw_rect(Rect2(center.x + gap * 0.5, center.y - span * 0.5, bw2, span), color)
	elif m == "D":
		var d := span * 0.27
		var r := maxf(1.2, span * 0.10)
		ci.draw_circle(center + Vector2(-d, -d), r, color)
		ci.draw_circle(center + Vector2(d, -d), r, color)
		ci.draw_circle(center, r, color)
		ci.draw_circle(center + Vector2(-d, d), r, color)
		ci.draw_circle(center + Vector2(d, d), r, color)


static func text_width(font: Font, text: String, font_size: int) -> float:
	if font == null:
		return 0.0
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


static func paint_text_centered(ci: CanvasItem, font: Font, rect: Rect2, text: String, font_size: int, color: Color) -> void:
	if font == null or text.is_empty():
		return
	var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var asc := font.get_ascent(font_size)
	var desc := font.get_descent(font_size)
	var pos := Vector2(rect.position.x + (rect.size.x - ts.x) * 0.5, rect.position.y + (rect.size.y - (asc + desc)) * 0.5 + asc)
	ci.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


static func contrast_text(bg: Color) -> Color:
	var lum := 0.2126 * bg.r + 0.7152 * bg.g + 0.0722 * bg.b
	return Color("#0B1220") if lum > 0.62 else Color("#FFF9EE")


# ---------------------------------------------------------------------------
# Cable plug swatch: base hue + marking window + optional letter label
# ---------------------------------------------------------------------------

class CCCableSwatch extends Control:
	var base_color: Color = Color("#FFB23F")
	var marking: String = "A"
	var letter: String = ""
	var show_letter: bool = false
	var dimmed: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(132, 88)

	func set_data(p_color: Color, p_marking: String, p_letter: String = "", p_show_letter: bool = false) -> void:
		base_color = p_color
		marking = str(p_marking).to_upper()
		letter = p_letter
		show_letter = p_show_letter
		queue_redraw()

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var w := size.x
		var h := size.y
		if w <= 2.0 or h <= 2.0:
			return
		var radius := int(clampf(h * 0.26, 6.0, 18.0))
		var col := base_color
		if dimmed:
			col = col.darkened(0.45)
			col.a = 0.75
		var border := col.lightened(0.38)
		border.a = 0.85
		var rect := Rect2(0, 0, w, h)
		draw_style_box(CCTheme.box(col.darkened(0.08), radius, border, 2), rect)
		# Soft top sheen.
		var sheen := Rect2(w * 0.07, h * 0.09, w * 0.86, h * 0.22)
		draw_style_box(CCTheme.box(Color(1, 1, 1, 0.16), int(maxf(3.0, h * 0.09))), sheen)
		# Dark marking window on the right.
		var win_w := clampf(w * (0.36 if show_letter else 0.42), 26.0, h * 0.78)
		var win_rect := Rect2(w - win_w - h * 0.10, h * 0.16, win_w, h * 0.68)
		draw_style_box(CCTheme.box(Color(0.025, 0.05, 0.10, 0.68), int(clampf(h * 0.11, 4.0, 10.0))), win_rect)
		CCWidgets.paint_marking(self, win_rect.get_center(), win_rect.size.y * 0.56, marking, CCWidgets.CREAM)
		# Letter / target ID on the left.
		if show_letter and not letter.is_empty():
			var text_col := CCWidgets.contrast_text(col)
			var fs := int(clampf(h * (0.40 if letter.length() <= 2 else 0.30), 12.0, 44.0))
			var left_rect := Rect2(w * 0.06, 0, w - win_w - h * 0.17, h)
			CCWidgets.paint_text_centered(self, font, left_rect, letter, fs, text_col)
		# Small cable stub on the left edge for a plug-like silhouette.
		draw_style_box(CCTheme.box(col.darkened(0.32), 4, border, 1), Rect2(-2.0, h * 0.36, maxf(8.0, h * 0.10), h * 0.28))


# ---------------------------------------------------------------------------
# Decorative hero cable doodle for the main menu
# ---------------------------------------------------------------------------

class CCCableDoodle extends Control:
	var phase: float = 0.0
	var animate: bool = true
	var colors: Array = [Color("#4FF0C8"), Color("#FFB23F"), Color("#FF6B9D"), Color("#63B8FF")]

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(300, 58)

	func _process(delta: float) -> void:
		if animate and is_visible_in_tree():
			phase += delta * 0.65
			queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 10.0:
			return
		for k in range(colors.size()):
			var col: Color = colors[k]
			var pts := PackedVector2Array()
			var amp := 0.20 + 0.05 * float((k * 3) % 4)
			for i in range(49):
				var t := float(i) / 48.0
				var env := pow(sin(t * PI), 0.75)
				var x := 20.0 + t * (w - 44.0)
				var y := h * 0.5 + sin(t * TAU * (1.15 + 0.17 * k) + phase * (0.65 + 0.14 * k) + float(k) * 1.9) * h * amp * env
				y += (float(k) - 1.5) * h * 0.075
				pts.append(Vector2(x, y))
			draw_polyline(pts, Color(col.r, col.g, col.b, 0.16), 8.0, true)
			draw_polyline(pts, col, 3.0, true)
			# Plug head at the right end.
			var end_p := pts[pts.size() - 1]
			draw_circle(end_p, 5.5, col)
			draw_circle(end_p, 2.2, Color("#081120"))
			draw_line(end_p + Vector2(4, -2.5), end_p + Vector2(9, -3.5), Color(CCWidgets.CREAM, 0.9), 1.6, true)
			draw_line(end_p + Vector2(4, 2.5), end_p + Vector2(9, 3.5), Color(CCWidgets.CREAM, 0.9), 1.6, true)


# ---------------------------------------------------------------------------
# 20-row progress meter A..T
# ---------------------------------------------------------------------------

class CCRowMeter extends Control:
	signal row_hovered(row: String)

	var row_ids: Array = []
	var colors: Dictionary = {}
	var progress: Dictionary = {}
	var _hover: int = -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(560, 38)
		mouse_exited.connect(_on_mouse_exited)

	func setup() -> void:
		row_ids = ConfigDB.get_row_ids()
		colors = {}
		for row in row_ids:
			colors[row] = ConfigDB.get_color_for_row(row)
		queue_redraw()

	func update_from_state() -> void:
		progress = GameState.row_progress
		if row_ids.is_empty():
			setup()
		queue_redraw()

	func _row_at(pos: Vector2) -> int:
		var n := row_ids.size()
		if n == 0 or size.x <= 1.0:
			return -1
		var gap := 4.0
		var cw := (size.x - gap * float(n - 1)) / float(n)
		if cw <= 0.0:
			return -1
		for i in range(n):
			var x := float(i) * (cw + gap)
			if pos.x >= x and pos.x <= x + cw:
				return i
		return -1

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var idx := _row_at((event as InputEventMouseMotion).position)
			if idx != _hover:
				_hover = idx
				queue_redraw()
				if idx >= 0 and idx < row_ids.size():
					row_hovered.emit(str(row_ids[idx]))
				else:
					row_hovered.emit("")

	func _on_mouse_exited() -> void:
		if _hover != -1:
			_hover = -1
			queue_redraw()
			row_hovered.emit("")

	func _draw() -> void:
		if row_ids.is_empty():
			return
		var font := ThemeDB.fallback_font
		var n := row_ids.size()
		var gap := 4.0
		var cw := (size.x - gap * float(n - 1)) / float(n)
		var h := size.y
		for i in range(n):
			var row := str(row_ids[i])
			var col: Color = colors.get(row, Color("#9FB2CF"))
			var p: Dictionary = progress.get(row, {})
			var ratio := clampf(float(p.get("ratio", 0.0)), 0.0, 1.0)
			var complete := bool(p.get("complete", false))
			var rect := Rect2(float(i) * (cw + gap), 0.0, cw, h)
			var bg := Color("#13223A")
			var bd := Color(col.r, col.g, col.b, 0.42)
			if complete:
				bg = col.darkened(0.40)
				bd = col.lightened(0.22)
			if i == _hover:
				bg = bg.lightened(0.10)
				bd = CCTheme.C_AMBER_HI
			draw_style_box(CCTheme.box(bg, 8, bd, 2 if (complete or i == _hover) else 1), rect)
			var bar_x := rect.position.x + 5.0
			var bar_w := maxf(2.0, cw - 10.0)
			var bar_y := rect.position.y + h - 8.0
			draw_style_box(CCTheme.box(Color(1, 1, 1, 0.10), 2), Rect2(bar_x, bar_y, bar_w, 4.0))
			if ratio > 0.01:
				draw_style_box(CCTheme.box(col.lightened(0.12) if not complete else col.lightened(0.28), 2), Rect2(bar_x, bar_y, bar_w * ratio, 4.0))
			var txt_col := CCTheme.C_INK if complete else CCTheme.C_MUTED
			var text_rect := Rect2(rect.position.x, rect.position.y + 3.0, rect.size.x, h - 13.0)
			CCWidgets.paint_text_centered(self, font, text_rect, row, 14, txt_col)
			if complete:
				# Tiny check mark in the upper right corner.
				var c := Vector2(rect.position.x + cw - 8.0, rect.position.y + 8.0)
				draw_line(c + Vector2(-3.0, 0.0), c + Vector2(-0.8, 2.4), CCTheme.C_MINT, 1.8, true)
				draw_line(c + Vector2(-0.8, 2.4), c + Vector2(3.4, -2.4), CCTheme.C_MINT, 1.8, true)


# ---------------------------------------------------------------------------
# Crosshair with aim-driven mode + scanner ring
# ---------------------------------------------------------------------------

class CCCrosshair extends Control:
	var mode: String = "idle"        # idle | grab | plug | press | clean | vent
	var scanner_active: bool = false
	var _phase: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(64, 64)
		size = Vector2(64, 64)

	func set_state(p_mode: String, p_scanner: bool) -> void:
		if p_mode != mode or p_scanner != scanner_active:
			mode = p_mode
			scanner_active = p_scanner
			queue_redraw()

	func _process(delta: float) -> void:
		if scanner_active or mode == "press":
			_phase += delta * 1.8
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var col := Color(0.96, 0.98, 1.0, 0.86)
		match mode:
			"grab", "plug", "press":
				col = CCTheme.C_MINT
			"clean":
				col = CCTheme.C_BLUE
			"vent":
				col = Color("#9FE7FF")
			"idle":
				col = Color(0.93, 0.96, 1.0, 0.55)
		if mode == "press":
			col = CCTheme.C_AMBER
		# Center dot.
		draw_circle(c, 2.2, col)
		var gap := 7.0
		var length := 8.0
		var wdt := 2.2
		# Four arms.
		draw_line(c + Vector2(-gap - length, 0), c + Vector2(-gap, 0), col, wdt, true)
		draw_line(c + Vector2(gap, 0), c + Vector2(gap + length, 0), col, wdt, true)
		draw_line(c + Vector2(0, -gap - length), c + Vector2(0, -gap), col, wdt, true)
		draw_line(c + Vector2(0, gap), c + Vector2(0, gap + length), col, wdt, true)
		if mode == "plug":
			# Friendly inward chevrons to suggest plugging in.
			draw_line(c + Vector2(-17, -5), c + Vector2(-12, 0), col, 2.0, true)
			draw_line(c + Vector2(-17, 5), c + Vector2(-12, 0), col, 2.0, true)
			draw_line(c + Vector2(17, -5), c + Vector2(12, 0), col, 2.0, true)
			draw_line(c + Vector2(17, 5), c + Vector2(12, 0), col, 2.0, true)
		if scanner_active:
			var a0 := _phase
			for k in range(4):
				var start := a0 + float(k) * PI * 0.5
				draw_arc(c, 18.0, start, start + 0.82, 12, Color(CCTheme.C_AMBER, 0.85), 2.0, true)
			draw_arc(c, 23.0, -_phase * 0.5, -_phase * 0.5 + 1.3, 10, Color(CCTheme.C_MINT, 0.55), 1.6, true)


# ---------------------------------------------------------------------------
# Hall map (north up, 4 columns x 5 bands per MAP_SPEC)
# ---------------------------------------------------------------------------

class CCWorldMap extends Control:
	signal ping_requested(world_pos: Vector3)

	const COL_X: Array[float] = [-17.7, -5.9, 5.9, 17.7]
	const BAND_Z: Array[float] = [-14.0, -9.0, -4.0, 1.0, 6.0]
	const OFFSETS_4: Array[float] = [-1.965, -0.655, 0.655, 1.965]
	const OFFSETS_3: Array[float] = [-1.31, 0.0, 1.31]
	const HALL_W := 52.0
	const HALL_D := 40.0

	var row_ids: Array = []
	var row_progress: Dictionary = {}
	var rack_progress: Dictionary = {}
	var markers: Array = []
	var pings: Array = []
	var show_labels: bool = true

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(620, 470)
		mouse_default_cursor_shape = Control.CURSOR_CROSS

	func _ready() -> void:
		if row_ids.is_empty():
			row_ids = ConfigDB.get_row_ids()

	func set_state(p_row_progress: Dictionary, p_rack_progress: Dictionary) -> void:
		row_progress = p_row_progress
		rack_progress = p_rack_progress
		if row_ids.is_empty():
			row_ids = ConfigDB.get_row_ids()
		queue_redraw()

	func set_markers(p_markers: Array) -> void:
		markers = p_markers
		queue_redraw()

	func add_ping(world_pos: Vector3, color: Color, ttl: float = 6.0) -> void:
		pings.append({"pos": world_pos, "color": color, "age": 0.0, "ttl": ttl})
		queue_redraw()

	func tick(delta: float) -> void:
		var changed := false
		if not pings.is_empty():
			changed = true
			for i in range(pings.size() - 1, -1, -1):
				pings[i]["age"] = float(pings[i]["age"]) + delta
				if float(pings[i]["age"]) >= float(pings[i]["ttl"]):
					pings.remove_at(i)
		if changed:
			queue_redraw()

	func _map_rect() -> Rect2:
		var pad_l := 14.0
		var pad_r := 14.0
		var pad_t := 24.0
		var pad_b := 14.0
		var avail_w := maxf(10.0, size.x - pad_l - pad_r)
		var avail_h := maxf(10.0, size.y - pad_t - pad_b)
		var scale := minf(avail_w / HALL_W, avail_h / HALL_D)
		var mw := HALL_W * scale
		var mh := HALL_D * scale
		return Rect2(pad_l + (avail_w - mw) * 0.5, pad_t + (avail_h - mh) * 0.5, mw, mh)

	func _w2m(x: float, z: float, mr: Rect2) -> Vector2:
		return Vector2(mr.position.x + (x + 26.0) / HALL_W * mr.size.x, mr.position.y + (z + 20.0) / HALL_D * mr.size.y)

	func _m2w(p: Vector2, mr: Rect2) -> Vector3:
		var x := -26.0 + (p.x - mr.position.x) / maxf(1.0, mr.size.x) * HALL_W
		var z := -20.0 + (p.y - mr.position.y) / maxf(1.0, mr.size.y) * HALL_D
		return Vector3(clampf(x, -25.0, 25.0), 0.0, clampf(z, -19.0, 19.0))

	func _wrect(x0: float, z0: float, x1: float, z1: float, mr: Rect2) -> Rect2:
		var a := _w2m(x0, z0, mr)
		var b := _w2m(x1, z1, mr)
		return Rect2(a, b - a)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var mr := _map_rect()
				if mr.has_point(mb.position):
					ping_requested.emit(_m2w(mb.position, mr))
					accept_event()

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var mr := _map_rect()
		var scale := mr.size.x / HALL_W
		# Outer frame.
		draw_style_box(CCTheme.box(Color("#081222F2"), 16, CCTheme.C_BORDER, 1), Rect2(Vector2.ZERO, size))
		draw_style_box(CCTheme.box(Color("#0D1B31"), 10, Color(0.42, 0.55, 0.76, 0.35), 1), mr)

		# Floor grid (2m panels, subtle).
		var gx := -26.0
		while gx <= 26.01:
			var a := _w2m(gx, -20.0, mr)
			var b := _w2m(gx, 20.0, mr)
			draw_line(a, b, Color(1, 1, 1, 0.035), 1.0)
			gx += 2.0
		var gz := -20.0
		while gz <= 20.01:
			var a2 := _w2m(-26.0, gz, mr)
			var b2 := _w2m(26.0, gz, mr)
			draw_line(a2, b2, Color(1, 1, 1, 0.035), 1.0)
			gz += 2.0
		# Walkable avenues (light tint).
		for ax in [-11.8, 0.0, 11.8]:
			draw_rect(_wrect(ax - 3.1, -19.5, ax + 3.1, 19.5, mr), Color(1, 1, 1, 0.028))
		for az in [-11.5, -6.5, -1.5, 3.5, 15.5]:
			draw_rect(_wrect(-25.0, az - 1.75, 25.0, az + 1.75, mr), Color(1, 1, 1, 0.022))

		# Central cable heap.
		var heap_pts := PackedVector2Array()
		var hc := _w2m(0.0, 11.0, mr)
		for i in range(40):
			var ang := TAU * float(i) / 40.0
			heap_pts.append(_w2m(cos(ang) * 6.2, 11.0 + sin(ang) * 2.3, mr))
		draw_colored_polygon(heap_pts, Color(1.0, 0.70, 0.25, 0.13))
		# Tangled cable scribbles inside the heap.
		var scribble_cols: Array[Color] = [Color("#4FF0C8"), Color("#FFB23F"), Color("#FF6B9D"), Color("#63B8FF"), Color("#B58CFF")]
		for k in range(5):
			var pts := PackedVector2Array()
			for i in range(21):
				var t := float(i) / 20.0
				var wx := -4.8 + t * 9.6
				var wz := 11.0 + sin(t * TAU * (1.2 + 0.25 * k) + k * 1.4) * 1.35 * (1.0 - pow(absf(t - 0.5) * 2.0, 2.0) * 0.55)
				pts.append(_w2m(wx, wz, mr))
			draw_polyline(pts, Color(scribble_cols[k], 0.45), maxf(1.4, scale * 0.10), true)
		# Heap outline.
		var closed := heap_pts.duplicate()
		closed.append(heap_pts[0])
		draw_polyline(closed, Color(CCTheme.C_AMBER, 0.45), 1.4, true)
		if show_labels:
			CCWidgets.paint_text_centered(self, font, Rect2(hc.x - 60, hc.y - 9, 120, 18), CCLoc.t(_lang(), "map_heap"), 11, Color(1.0, 0.88, 0.68, 0.95))

		# South wall landmarks: entrance, shop kiosk, console desk, docks.
		var door := _wrect(-1.8, 19.2, 1.8, 20.0, mr)
		draw_style_box(CCTheme.box(Color("#123B38"), 3, CCTheme.C_MINT, 1), door)
		draw_rect(_wrect(-0.15, 19.3, 0.15, 19.95, mr), Color(CCTheme.C_MINT, 0.85))
		var shop := _wrect(-5.5, 18.1, -4.3, 19.1, mr)
		draw_style_box(CCTheme.box(Color("#3B2B12"), 3, CCTheme.C_AMBER, 1), shop)
		var desk := _wrect(-13.0, 18.2, -7.0, 19.95, mr)
		draw_style_box(CCTheme.box(Color("#182A47"), 3, Color(0.42, 0.55, 0.76, 0.65), 1), desk)
		for slot in range(6):
			var dp := _w2m(7.5 + slot * 1.3, 17.4, mr)
			draw_circle(dp, maxf(2.0, scale * 0.20), Color(CCTheme.C_MINT, 0.65))
		if show_labels and mr.size.x > 520.0:
			CCWidgets.paint_text_centered(self, font, Rect2(door.position.x - 24, door.position.y - 16, door.size.x + 48, 14), CCLoc.t(_lang(), "map_entrance"), 11, Color(0.72, 1.0, 0.93, 0.95))
			CCWidgets.paint_text_centered(self, font, Rect2(shop.position.x - 86, shop.position.y - 2, 78, 14), CCLoc.t(_lang(), "map_shop"), 10, Color(1.0, 0.85, 0.6, 0.9))

		# 20 rack clusters.
		if row_ids.is_empty():
			row_ids = ConfigDB.get_row_ids()
		for r_idx in range(row_ids.size()):
			var row := str(row_ids[r_idx])
			var col_idx := r_idx % 4
			var band := int(r_idx / 4)
			if col_idx >= COL_X.size() or band >= BAND_Z.size():
				continue
			var cx := COL_X[col_idx]
			var cz := BAND_Z[band]
			var rack_ids: Array = ConfigDB.get_rack_ids_in_row(row)
			var row_col := ConfigDB.get_color_for_row(row)
			var n := rack_ids.size()
			var offsets: Array = OFFSETS_4 if n == 4 else OFFSETS_3
			var rp: Dictionary = row_progress.get(row, {})
			var row_done := bool(rp.get("complete", false))

			# Row letter badge above the cluster.
			var badge_p := _w2m(cx, cz - 1.42, mr)
			var br := maxf(8.5, scale * 0.66)
			draw_circle(badge_p, br + 1.5, Color("#081222"))
			draw_circle(badge_p, br, row_col.darkened(0.30) if not row_done else row_col)
			draw_arc(badge_p, br, 0.0, TAU, 24, row_col.lightened(0.35) if not row_done else CCWidgets.CREAM, 1.4, true)
			CCWidgets.paint_text_centered(self, font, Rect2(badge_p.x - br, badge_p.y - br, br * 2.0, br * 2.0), row, int(maxf(10.0, br * 1.25)), CCWidgets.contrast_text(row_col.darkened(0.3) if not row_done else row_col) if row_done else CCWidgets.CREAM)

			# Subrack cells.
			var half_w := (float(n) - 1.0) * 0.655 + 0.58
			for j in range(n):
				var rid := str(rack_ids[j])
				var wx := cx + float(offsets[j])
				var cell := _wrect(wx - 0.52, cz - 0.43, wx + 0.52, cz + 0.43, mr)
				var rkp: Dictionary = rack_progress.get(rid, {})
				var ratio := clampf(float(rkp.get("ratio", 0.0)), 0.0, 1.0)
				var done := bool(rkp.get("complete", false))
				var base_bg := row_col.darkened(0.62).lerp(row_col, 0.18 + 0.22 * ratio)
				if done:
					base_bg = row_col.darkened(0.12)
				var cell_bd := row_col.lightened(0.2) if done else Color(row_col.r, row_col.g, row_col.b, 0.62)
				draw_style_box(CCTheme.box(base_bg, maxi(3, int(scale * 0.22)), cell_bd, 1), cell)
				# Marking window.
				var win := Rect2(cell.position.x + cell.size.x * 0.17, cell.position.y + cell.size.y * 0.13, cell.size.x * 0.66, cell.size.y * 0.74)
				draw_style_box(CCTheme.box(Color(0.02, 0.04, 0.08, 0.55), maxi(2, int(scale * 0.14))), win)
				var marking := str(ConfigDB.get_sub_of_rack(rid))
				CCWidgets.paint_marking(self, win.get_center(), win.size.y * 0.70, marking, CCWidgets.CREAM)
				if done:
					var cpos := Vector2(cell.position.x + cell.size.x - 3.0, cell.position.y + 3.0)
					draw_circle(cpos, 4.2, CCTheme.C_MINT)
					draw_line(cpos + Vector2(-2.0, 0.0), cpos + Vector2(-0.5, 1.6), Color("#042018"), 1.5, true)
					draw_line(cpos + Vector2(-0.5, 1.6), cpos + Vector2(2.2, -1.7), Color("#042018"), 1.5, true)
			# Row progress bar in front of the cluster (constant screen height).
			var bar_h := maxf(3.0, scale * 0.22)
			var bar_x := _w2m(cx - half_w, cz + 0.68, mr).x
			var bar_w := (half_w * 2.0) * scale
			var bar_y := _w2m(cx, cz + 0.68, mr).y
			draw_style_box(CCTheme.box(Color(0, 0, 0, 0.35), 2), Rect2(bar_x, bar_y, bar_w, bar_h))
			var rr := clampf(float(rp.get("ratio", 0.0)), 0.0, 1.0)
			if rr > 0.01:
				draw_style_box(CCTheme.box(row_col if not row_done else row_col.lightened(0.3), 2), Rect2(bar_x, bar_y, bar_w * rr, bar_h))
			if row_done:
				# small crown tick at cluster right.
				var tp := Vector2(bar_x + bar_w + 6.0, bar_y - 1.0)
				draw_line(tp + Vector2(-3.0, 0.0), tp + Vector2(-0.8, 2.8), CCTheme.C_MINT, 1.8, true)
				draw_line(tp + Vector2(-0.8, 2.8), tp + Vector2(4.0, -3.0), CCTheme.C_MINT, 1.8, true)

		# Pings.
		for ping_v in pings:
			var ping: Dictionary = ping_v
			var ppos: Vector3 = ping["pos"]
			var pp := _w2m(ppos.x, ppos.z, mr)
			var t := clampf(float(ping["age"]) / float(ping["ttl"]), 0.0, 1.0)
			var pcol: Color = ping["color"]
			var pulse := fmod(float(ping["age"]) * 1.2, 1.0)
			draw_arc(pp, 6.0 + pulse * 16.0, 0.0, TAU, 24, Color(pcol, (1.0 - pulse) * (1.0 - t * 0.6)), 2.2, true)
			draw_arc(pp, 5.0, 0.0, TAU, 16, Color(pcol, 1.0 - t * 0.5), 2.0, true)
			draw_circle(pp, 2.4, Color(pcol, 1.0 - t * 0.4))

		# Player markers.
		for marker_v in markers:
			var m: Dictionary = marker_v
			var mw: Vector3 = m.get("pos", Vector3.ZERO)
			var mp := _w2m(mw.x, mw.z, mr)
			var mcol: Color = m.get("color", CCTheme.C_MINT)
			var local := bool(m.get("local", false))
			if local:
				draw_circle(mp, 8.0, Color(0.03, 0.06, 0.11, 0.9))
				draw_arc(mp, 8.0, 0.0, TAU, 20, Color.WHITE, 2.0, true)
				draw_circle(mp, 4.3, mcol)
				CCWidgets.paint_text_centered(self, font, Rect2(mp.x - 28, mp.y + 7, 56, 14), str(m.get("label", CCLoc.t(_lang(), "map_you"))), 10, Color.WHITE)
			else:
				draw_circle(mp, 6.0, Color(0.03, 0.06, 0.11, 0.9))
				draw_circle(mp, 4.2, mcol)
				draw_arc(mp, 6.0, 0.0, TAU, 16, Color(mcol, 0.9), 1.2, true)
				CCWidgets.paint_text_centered(self, font, Rect2(mp.x - 32, mp.y + 5, 64, 13), str(m.get("label", "")), 10, Color(0.9, 0.95, 1.0, 0.9))

		# North arrow + hint.
		var fsize := 11
		draw_line(Vector2(18, 20), Vector2(18, 8), CCTheme.C_AMBER, 2.0, true)
		draw_line(Vector2(18, 8), Vector2(14, 12), CCTheme.C_AMBER, 2.0, true)
		draw_line(Vector2(18, 8), Vector2(22, 12), CCTheme.C_AMBER, 2.0, true)
		draw_string(font, Vector2(26, 18), CCLoc.t(_lang(), "map_north"), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(1.0, 0.88, 0.68, 0.9))

	func _lang() -> String:
		return str(GameState.get_setting("language", "de"))
