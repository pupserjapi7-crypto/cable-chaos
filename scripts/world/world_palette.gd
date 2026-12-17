class_name WorldPalette
extends RefCounted
## Hall palette derived from the reference screenshots (see MAP_SPEC section 1.1).

static var bg := Color("#070d18")
static var wall_dark := Color("#1b2740")
static var wall_seam := Color("#0d1525")
static var pillar := Color("#26344d")
static var rack_body := Color("#1a2334")
static var rack_front := Color("#243250")
static var rack_edge := Color("#3a4e70")
static var floor_light := Color("#7c8ea8")
static var floor_seam := Color("#2b384d")
static var grate := Color("#121a29")
static var amber := Color("#ffb23f")
static var amber_core := Color("#ffe0a0")
static var warm := Color("#ff8e3c")
static var cool := Color("#8faeff")
static var cool_light := Color("#d6e4ff")
static var sign_dark := Color("#0a101c")
static var sign_white := Color("#f4f7fb")
static var mint := Color("#4ff0c8")
static var warn_red := Color("#ff4a3d")
static var magenta := Color("#ff4fa3")
static var dust := Color("#c9b48c")
static var deep_steel := Color("#162133")
static var steel_edge := Color("#2a3c56")
static var tray_a := Color("#415a7a")
static var tray_b := Color("#2a3b55")
static var out_blue := Color("#233450")


static func with_energy(c: Color, mult: float) -> Color:
	return Color(c.r * mult, c.g * mult, c.b * mult, c.a)


static func mix(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, clampf(t, 0.0, 1.0))
