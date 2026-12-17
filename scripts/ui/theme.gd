class_name CCTheme
extends RefCounted
## Visual language for Cable Chaos: deep night-shift navy, warm amber lamp light,
## mint status accents and chunky, friendly rounded panels. All styles are built
## procedurally so the project needs no external theme assets.

const C_BG := Color("#070D18")
const C_BG_2 := Color("#0C1628")
const C_PANEL := Color("#0E1A2F")
const C_PANEL_SOFT := Color(0.059, 0.11, 0.19, 0.93)
const C_PANEL_HI := Color("#172844")
const C_PANEL_HI_2 := Color("#1E3456")
const C_BORDER := Color(0.42, 0.55, 0.76, 0.28)
const C_BORDER_STRONG := Color(0.52, 0.66, 0.86, 0.55)
const C_INK := Color("#F4F7FB")
const C_MUTED := Color("#A9BAD4")
const C_DIM := Color("#7389A9")
const C_AMBER := Color("#FFB23F")
const C_AMBER_HI := Color("#FFC768")
const C_AMBER_DEEP := Color("#FF8E3C")
const C_MINT := Color("#4FF0C8")
const C_CORAL := Color("#FF5E73")
const C_BLUE := Color("#63B8FF")
const C_VIOLET := Color("#B58CFF")
const C_LIME := Color("#B9F26B")
const C_INK_DARK := Color("#141207")
const C_SUCCESS := Color("#4FF0C8")
const C_WARN := Color("#FFB23F")
const C_DANGER := Color("#FF5E73")

const CATEGORY_COLORS: Dictionary = {
	"speed": Color("#FFB23F"),
	"automation": Color("#63B8FF"),
	"tools": Color("#4FF0C8"),
	"player": Color("#B9F26B"),
	"comfort": Color("#FF8DB5"),
}

const CATEGORY_GLYPHS: Dictionary = {
	"speed": "S",
	"automation": "A",
	"tools": "W",
	"player": "P",
	"comfort": "K",
}


static func box(bg: Color, radius: int = 14, border: Color = Color(0, 0, 0, 0), border_w: int = 0, pad_h: int = 0, pad_v: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb


static func box_asym(bg: Color, radius: int, border: Color, border_w: int, pad_h: int, pad_v: int, corners: Array) -> StyleBoxFlat:
	var sb := box(bg, 0, border, border_w, pad_h, pad_v)
	sb.corner_radius_top_left = int(corners[0])
	sb.corner_radius_top_right = int(corners[1])
	sb.corner_radius_bottom_right = int(corners[2])
	sb.corner_radius_bottom_left = int(corners[3])
	return sb


static func panel_box(bg: Color = C_PANEL_SOFT, radius: int = 20, pad: int = 20, border: Color = C_BORDER, with_shadow: bool = true) -> StyleBoxFlat:
	var sb := box(bg, radius, border, 1, pad, pad)
	if with_shadow:
		sb.shadow_color = Color(0.0, 0.02, 0.06, 0.45)
		sb.shadow_size = 14
		sb.shadow_offset = Vector2(0, 6)
	return sb


static func style_panel(panel: PanelContainer, bg: Color = C_PANEL_SOFT, radius: int = 20, pad: int = 20, border: Color = C_BORDER, with_shadow: bool = true) -> void:
	if panel == null:
		return
	panel.add_theme_stylebox_override("panel", panel_box(bg, radius, pad, border, with_shadow))


static func _circle_texture(size: int, fill: Color, ring: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(float(size - 1) * 0.5, float(size - 1) * 0.5)
	var r := float(size) * 0.5 - 0.5
	for y in range(size):
		for x in range(size):
			var d := Vector2(float(x), float(y)).distance_to(c)
			var col := Color(0, 0, 0, 0)
			if d <= r:
				col = ring if d > r - 2.2 else fill
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 18
	theme.set_color("font_color", "Label", C_INK)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	theme.set_font_size("font_size", "Label", 18)

	# Buttons (default secondary; variants override per node).
	theme.set_stylebox("normal", "Button", box(Color("#162742E6"), 12, C_BORDER, 1, 18, 11))
	theme.set_stylebox("hover", "Button", box(Color("#213A5E"), 12, C_BORDER_STRONG, 1, 18, 11))
	theme.set_stylebox("pressed", "Button", box(Color("#0F2038"), 12, C_AMBER, 1, 18, 11))
	theme.set_stylebox("disabled", "Button", box(Color(0.08, 0.12, 0.2, 0.65), 12, Color(0.3, 0.4, 0.55, 0.18), 1, 18, 11))
	theme.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 12, C_MINT, 2, 18, 11))
	theme.set_color("font_color", "Button", C_INK)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", C_AMBER_HI)
	theme.set_color("font_focus_color", "Button", C_INK)
	theme.set_color("font_disabled_color", "Button", Color(0.56, 0.63, 0.74, 0.6))
	theme.set_font_size("font_size", "Button", 18)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_constant("h_separation", "Button", 8)

	# Text input.
	var le_normal := box(Color("#0A1425F2"), 12, Color(0.42, 0.55, 0.76, 0.4), 1, 14, 10)
	var le_focus := box(Color("#0B1830"), 12, C_AMBER, 2, 14, 10)
	theme.set_stylebox("normal", "LineEdit", le_normal)
	theme.set_stylebox("focus", "LineEdit", le_focus)
	theme.set_stylebox("read_only", "LineEdit", le_normal)
	theme.set_color("font_color", "LineEdit", C_INK)
	theme.set_color("font_placeholder_color", "LineEdit", Color(0.55, 0.64, 0.78, 0.65))
	theme.set_color("caret_color", "LineEdit", C_AMBER)
	theme.set_color("selection_color", "LineEdit", Color(1.0, 0.7, 0.25, 0.35))
	theme.set_font_size("font_size", "LineEdit", 18)
	theme.set_constant("minimum_character_width", "LineEdit", 4)

	# OptionButton + PopupMenu.
	theme.set_stylebox("normal", "OptionButton", box(Color("#162742E6"), 10, C_BORDER, 1, 12, 8))
	theme.set_stylebox("hover", "OptionButton", box(Color("#213A5E"), 10, C_BORDER_STRONG, 1, 12, 8))
	theme.set_stylebox("pressed", "OptionButton", box(Color("#0F2038"), 10, C_AMBER, 1, 12, 8))
	theme.set_stylebox("focus", "OptionButton", box(Color(0, 0, 0, 0), 10, C_MINT, 2, 12, 8))
	theme.set_stylebox("disabled", "OptionButton", box(Color(0.08, 0.12, 0.2, 0.65), 10, Color(0.3, 0.4, 0.55, 0.18), 1, 12, 8))
	theme.set_color("font_color", "OptionButton", C_INK)
	theme.set_color("font_hover_color", "OptionButton", Color.WHITE)
	theme.set_color("font_pressed_color", "OptionButton", C_AMBER_HI)
	theme.set_color("font_focus_color", "OptionButton", C_INK)
	theme.set_font_size("font_size", "OptionButton", 16)
	theme.set_stylebox("panel", "PopupMenu", box(Color("#0E1A2FF7"), 10, C_BORDER_STRONG, 1, 8, 8))
	theme.set_stylebox("hover", "PopupMenu", box(Color(1.0, 0.7, 0.25, 0.18), 6, Color(0, 0, 0, 0), 0, 8, 6))
	theme.set_color("font_color", "PopupMenu", C_INK)
	theme.set_color("font_hover_color", "PopupMenu", C_AMBER_HI)
	theme.set_color("font_disabled_color", "PopupMenu", C_DIM)
	theme.set_font_size("font_size", "PopupMenu", 16)
	theme.set_constant("v_separation", "PopupMenu", 6)
	theme.set_constant("item_start_padding", "PopupMenu", 8)
	theme.set_constant("item_end_padding", "PopupMenu", 12)

	# Check boxes / toggles.
	for type_name in ["CheckButton", "CheckBox"]:
		theme.set_color("font_color", type_name, C_INK)
		theme.set_color("font_hover_color", type_name, Color.WHITE)
		theme.set_color("font_pressed_color", type_name, C_AMBER_HI)
		theme.set_color("font_hover_pressed_color", type_name, C_AMBER_HI)
		theme.set_color("font_focus_color", type_name, C_INK)
		theme.set_font_size("font_size", type_name, 17)
		theme.set_stylebox("focus", type_name, box(Color(0, 0, 0, 0), 8, C_MINT, 2, 6, 4))

	# Sliders.
	var track := box(Color("#182A47"), 5, Color(0.42, 0.55, 0.76, 0.35), 1, 0, 4)
	var fill := box(C_AMBER, 5, Color(0, 0, 0, 0), 0, 0, 4)
	var fill_hi := box(C_AMBER_HI, 5, Color(0, 0, 0, 0), 0, 0, 4)
	theme.set_stylebox("slider", "HSlider", track)
	theme.set_stylebox("grabber_area", "HSlider", fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	theme.set_icon("grabber", "HSlider", _circle_texture(20, C_AMBER, Color("#FFF3D6")))
	theme.set_icon("grabber_highlight", "HSlider", _circle_texture(22, C_AMBER_HI, Color.WHITE))
	theme.set_icon("tick", "HSlider", _circle_texture(6, C_BORDER_STRONG, C_BORDER_STRONG))

	# Panels / containers.
	theme.set_stylebox("panel", "PanelContainer", panel_box())
	theme.set_stylebox("panel", "Panel", box(C_PANEL_SOFT, 16, C_BORDER, 1, 0, 0))
	theme.set_stylebox("panel", "ScrollContainer", box(Color(0, 0, 0, 0), 0))
	theme.set_constant("separation", "VBoxContainer", 2)
	theme.set_constant("separation", "HBoxContainer", 2)
	theme.set_stylebox("separator", "HSeparator", box(Color(0.42, 0.55, 0.76, 0.25), 1, Color(0, 0, 0, 0), 0, 0, 1))
	theme.set_constant("separation", "HSeparator", 10)
	theme.set_stylebox("background", "ProgressBar", box(Color("#132139"), 6, Color(0.42, 0.55, 0.76, 0.25), 1, 0, 0))
	theme.set_stylebox("fill", "ProgressBar", box(C_AMBER, 6, Color(0, 0, 0, 0), 0, 0, 0))
	theme.set_font_size("font_size", "ProgressBar", 14)
	theme.set_color("font_color", "ProgressBar", C_INK)

	# Scrollbars (thin, discreet).
	for bar in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", bar, box(Color(0, 0, 0, 0.16), 4, Color(0, 0, 0, 0), 0, 4, 4))
		theme.set_stylebox("scroll_focus", bar, box(Color(0, 0, 0, 0.16), 4, Color(0, 0, 0, 0), 0, 4, 4))
		theme.set_stylebox("grabber", bar, box(Color(0.3, 0.42, 0.62, 0.55), 4, Color(0, 0, 0, 0), 0, 4, 4))
		theme.set_stylebox("grabber_highlight", bar, box(Color(1.0, 0.7, 0.25, 0.7), 4, Color(0, 0, 0, 0), 0, 4, 4))
		theme.set_stylebox("grabber_pressed", bar, box(C_AMBER, 4, Color(0, 0, 0, 0), 0, 4, 4))

	# Tooltips.
	theme.set_stylebox("panel", "TooltipPanel", box(Color("#0B1528F5"), 8, C_BORDER_STRONG, 1, 10, 6))
	theme.set_color("font_color", "TooltipLabel", C_INK)
	theme.set_font_size("font_size", "TooltipLabel", 15)

	# Rich text (chat).
	theme.set_color("default_color", "RichTextLabel", C_INK)
	theme.set_font_size("normal_font_size", "RichTextLabel", 15)
	theme.set_font_size("bold_font_size", "RichTextLabel", 15)
	return theme


static func apply_button(btn: Button, variant: String = "secondary", compact: bool = false) -> void:
	if btn == null:
		return
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var pad_h := 10 if compact else 18
	var pad_v := 7 if compact else 11
	var radius := 10 if compact else 12
	var bg_n := Color("#162742E6")
	var bg_h := Color("#213A5E")
	var bg_p := Color("#0F2038")
	var bg_d := Color(0.08, 0.12, 0.2, 0.65)
	var bd_n := C_BORDER
	var bd_h := C_BORDER_STRONG
	var bd_p := C_AMBER
	var fg_n := C_INK
	var fg_h := Color.WHITE
	var fg_p := C_AMBER_HI
	var fg_d := Color(0.56, 0.63, 0.74, 0.6)
	var bold := false
	match variant:
		"primary":
			bg_n = C_AMBER
			bg_h = C_AMBER_HI
			bg_p = Color("#E39A2C")
			bg_d = Color(0.24, 0.22, 0.17, 0.8)
			bd_n = Color(0, 0, 0, 0)
			bd_h = Color(1, 0.95, 0.8, 0.55)
			bd_p = Color("#FFE0A0")
			fg_n = C_INK_DARK
			fg_h = Color("#0D0B03")
			fg_p = Color("#0D0B03")
			fg_d = Color(0.55, 0.52, 0.45, 0.65)
			bold = true
		"mint":
			bg_n = C_MINT
			bg_h = Color("#7AF6D8")
			bg_p = Color("#35D2AB")
			bd_n = Color(0, 0, 0, 0)
			bd_h = Color(0.9, 1, 0.97, 0.7)
			bd_p = Color("#C9FFF2")
			fg_n = Color("#05201A")
			fg_h = Color("#031410")
			fg_p = Color("#031410")
			fg_d = Color(0.35, 0.42, 0.4, 0.7)
			bold = true
		"ghost":
			bg_n = Color(1, 1, 1, 0.035)
			bg_h = Color(1, 1, 1, 0.09)
			bg_p = Color(1, 1, 1, 0.14)
			bd_n = Color(0.42, 0.55, 0.76, 0.3)
			bd_h = Color(0.52, 0.66, 0.86, 0.55)
			bd_p = C_AMBER
			fg_n = C_MUTED
			fg_h = C_INK
			fg_p = C_AMBER_HI
		"danger":
			bg_n = Color(1.0, 0.37, 0.45, 0.12)
			bg_h = Color(1.0, 0.37, 0.45, 0.22)
			bg_p = Color(1.0, 0.37, 0.45, 0.32)
			bd_n = Color(1.0, 0.37, 0.45, 0.5)
			bd_h = C_CORAL
			bd_p = Color("#FFB3BD")
			fg_n = Color("#FFA9B4")
			fg_h = Color("#FFD5DA")
			fg_p = Color("#FFE9EC")
		"tab":
			bg_n = Color(1, 1, 1, 0.03)
			bg_h = Color(1, 1, 1, 0.08)
			bg_p = Color(1.0, 0.7, 0.25, 0.16)
			bd_n = Color(0, 0, 0, 0)
			bd_h = Color(0.42, 0.55, 0.76, 0.25)
			bd_p = C_AMBER
			fg_n = C_MUTED
			fg_h = C_INK
			fg_p = C_AMBER_HI
		"tab_on":
			bg_n = Color(1.0, 0.7, 0.25, 0.16)
			bg_h = Color(1.0, 0.7, 0.25, 0.22)
			bg_p = Color(1.0, 0.7, 0.25, 0.26)
			bd_n = C_AMBER
			bd_h = C_AMBER_HI
			bd_p = C_AMBER_HI
			fg_n = C_AMBER_HI
			fg_h = Color("#FFE0A0")
			fg_p = Color("#FFE0A0")
			bold = true
		"chip":
			bg_n = Color(1, 1, 1, 0.05)
			bg_h = Color(1, 1, 1, 0.11)
			bg_p = Color(1, 1, 1, 0.16)
			bd_n = Color(0.42, 0.55, 0.76, 0.2)
			bd_h = C_BORDER_STRONG
			bd_p = C_AMBER
			fg_n = C_INK
			fg_h = Color.WHITE
			fg_p = C_AMBER_HI
			pad_h = 12
			pad_v = 7
			radius = 10
	btn.add_theme_stylebox_override("normal", box(bg_n, radius, bd_n, 1 if variant != "tab" else 0, pad_h, pad_v))
	btn.add_theme_stylebox_override("hover", box(bg_h, radius, bd_h, 1 if variant != "tab" else 0, pad_h, pad_v))
	btn.add_theme_stylebox_override("pressed", box(bg_p, radius, bd_p, 1, pad_h, pad_v))
	btn.add_theme_stylebox_override("disabled", box(bg_d, radius, Color(0.3, 0.4, 0.55, 0.16), 1, pad_h, pad_v))
	btn.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), radius, C_MINT, 2, pad_h, pad_v))
	btn.add_theme_color_override("font_color", fg_n)
	btn.add_theme_color_override("font_hover_color", fg_h)
	btn.add_theme_color_override("font_pressed_color", fg_p)
	btn.add_theme_color_override("font_hover_pressed_color", fg_p)
	btn.add_theme_color_override("font_focus_color", fg_h)
	btn.add_theme_color_override("font_disabled_color", fg_d)
	btn.add_theme_font_size_override("font_size", 15 if compact else 18)
	btn.add_theme_constant_override("outline_size", 0)


static func make_label(text: String, size: int = 18, color: Color = C_INK, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.35))
		l.add_theme_constant_override("outline_size", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func make_button(text: String, variant: String = "secondary", compact: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	apply_button(b, variant, compact)
	return b


static func make_divider(color: Color = Color(0.42, 0.55, 0.76, 0.22), thickness: int = 1) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, thickness)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func money_symbol(lang: String) -> String:
	return "€" if lang == "de" else "$"


static func format_money(v: float, lang: String = "de") -> String:
	var symbol := money_symbol(lang)
	if v >= 1_000_000.0:
		return "%s %.2fM" % [symbol, v / 1_000_000.0]
	if v >= 100_000.0:
		return "%s %.0fK" % [symbol, v / 1000.0]
	if v >= 10_000.0:
		return "%s %.1fK" % [symbol, v / 1000.0]
	if v >= 100.0:
		return "%s %s" % [symbol, _thousands(int(floor(v)))]
	if lang == "de":
		return "%s %.2f" % [symbol, v]
	return "%s%.2f" % [symbol, v]


static func format_speed(v: float) -> String:
	if v >= 1_000_000.0:
		return "%.2f Tbit/s" % (v / 1_000_000.0)
	if v >= 1000.0:
		return "%.2f Gbit/s" % (v / 1000.0)
	return "%.1f Mbit/s" % v


static func format_speed_value(v: float) -> String:
	if v >= 1_000_000.0:
		return "%.2f TBit/s" % (v / 1_000_000.0)
	if v >= 1000.0:
		return "%.2f GBit/s" % (v / 1000.0)
	if v >= 100.0:
		return "%.0f MBit/s" % v
	return "%.1f MBit/s" % v


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "." + out
	return out


static func format_percent(v: float, digits: int = 0) -> String:
	return ("%." + str(digits) + "f %%") % (clampf(v, 0.0, 1.0) * 100.0)
