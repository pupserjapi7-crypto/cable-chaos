class_name RemotePlayer
extends Node3D
## Cable Chaos - remote co-op player avatar.
##
## A friendly, original procedurally built "cable technician" in a cozy
## retro-astronaut suit: cream suit, dark visor with glowing eyes, colored
## ear cups / cuffs / backpack roll in the player's network color, name tag,
## emote speech bubble, carried-cable coil and soft walk / emote animation.
## No external assets. Front of the model is local -Z (same as the local player).
##
## API (CONTRACTS.md section 6): setup, set_net_target, set_emote, set_held_cable.

const EMOTE_TEXTS_DE: Dictionary = {
	"wave": "Hallo!",
	"thumbs_up": "Top!",
	"dance": "Tanzen!",
	"coffee": "Kaffee!",
	"hello": "Hallo!",
	"gg": "Gut gespielt!",
	"thanks": "Danke!",
	"help": "Hilfe!",
}
const EMOTE_TEXTS_EN: Dictionary = {
	"wave": "Hi!",
	"thumbs_up": "Nice!",
	"dance": "Dance!",
	"coffee": "Coffee!",
	"hello": "Hello!",
	"gg": "Good game!",
	"thanks": "Thanks!",
	"help": "Help!",
}
const EMOTE_DURATION := 2.6
const INTERP_POS_RATE := 14.0
const INTERP_YAW_RATE := 16.0
const SNAP_DISTANCE := 9.0
const EYE_OPEN_Y := 1.15
const EYE_BLINK_Y := 0.18

# Identity
var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color("#4FF0C8")
var _info: Dictionary = {}

# Network interpolation
var _target_pos: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _has_target: bool = false
var _snap_next: bool = true

# Build state
var _built: bool = false

# Scene graph (built in code)
var _model: Node3D = null
var _leg_l: Node3D = null
var _leg_r: Node3D = null
var _arm_l: Node3D = null
var _arm_r: Node3D = null
var _head_pivot: Node3D = null
var _eye_l: MeshInstance3D = null
var _eye_r: MeshInstance3D = null
var _name_label: Label3D = null
var _glow_ring: MeshInstance3D = null
var _bubble_root: Node3D = null
var _bubble_label: Label3D = null
var _held_root: Node3D = null
var _held_mesh: MeshInstance3D = null
var _held_plug: MeshInstance3D = null

# Materials
var _suit_mat: StandardMaterial3D = null
var _suit_dark_mat: StandardMaterial3D = null
var _pants_mat: StandardMaterial3D = null
var _boot_mat: StandardMaterial3D = null
var _belt_mat: StandardMaterial3D = null
var _metal_mat: StandardMaterial3D = null
var _visor_mat: StandardMaterial3D = null
var _eye_mat: StandardMaterial3D = null
var _accent_mat: StandardMaterial3D = null
var _glow_mat: StandardMaterial3D = null
var _panel_mat: StandardMaterial3D = null
var _shadow_mat: StandardMaterial3D = null
var _ring_mat: StandardMaterial3D = null
var _bubble_border_mat: StandardMaterial3D = null
var _bubble_bg_mat: StandardMaterial3D = null
var _held_mat: StandardMaterial3D = null

# Animation state
var _anim_time: float = 0.0
var _walk_phase: float = 0.0
var _anim_speed: float = 0.0
var _blink_clock: float = 0.0
var _emote_id: String = ""
var _emote_time: float = 0.0
var _emote_scale_t: float = 0.0


func _ready() -> void:
	add_to_group("remote_player")
	_build_visuals()
	_apply_colors()
	_apply_identity()
	if is_inside_tree():
		_target_pos = global_position
		_target_yaw = rotation.y
	_has_target = true


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func setup(p_peer_id: int, info: Dictionary) -> void:
	peer_id = p_peer_id
	_info = info.duplicate(true) if info != null else {}
	set_meta("peer_id", peer_id)
	if not is_in_group("remote_player"):
		add_to_group("remote_player")
	player_name = str(_info.get("name", "Spieler %d" % peer_id))
	if player_name.strip_edges().is_empty():
		player_name = "Spieler %d" % peer_id
	# Prefer Net roster color; accept an explicit "color" hint when present.
	var col: Color = Net.get_player_color(peer_id)
	if _info.has("color"):
		var c: Variant = _info["color"]
		if typeof(c) == TYPE_COLOR:
			col = c
		elif typeof(c) == TYPE_STRING:
			col = Color.from_string(str(c), col)
	player_color = col
	_build_visuals()
	_apply_colors()
	_apply_identity()
	if not _has_target and is_inside_tree():
		_target_pos = global_position
		_target_yaw = rotation.y
		_has_target = true


func set_net_target(pos: Vector3, yaw: float) -> void:
	if not is_finite(pos.x) or not is_finite(pos.y) or not is_finite(pos.z) or not is_finite(yaw):
		return
	_has_target = true
	if not is_inside_tree():
		position = pos
		rotation.y = yaw
		_target_pos = pos
		_target_yaw = yaw
		_snap_next = false
		return
	if _snap_next or global_position.distance_to(pos) > SNAP_DISTANCE:
		global_position = pos
		rotation.y = yaw
		_snap_next = false
		_target_pos = pos
		_target_yaw = yaw
		_anim_speed = 0.0
		return
	_target_pos = pos
	_target_yaw = yaw


func set_emote(emote_id: String) -> void:
	_build_visuals()
	if emote_id.is_empty():
		_hide_emote()
		return
	_emote_id = emote_id
	_emote_time = EMOTE_DURATION
	_emote_scale_t = 0.0
	if _bubble_label != null:
		_bubble_label.text = _emote_text(emote_id)
	if _bubble_root != null:
		_bubble_root.visible = true
		_bubble_root.scale = Vector3.ONE * 0.6


func set_held_cable(cable_id: int) -> void:
	_build_visuals()
	if _held_root == null:
		return
	if cable_id < 0 or not GameState.cables.has(cable_id):
		_held_root.visible = false
		return
	var cable: CableData = GameState.cables[cable_id]
	var col := ConfigDB.get_color_for_row(cable.row)
	if _held_mat != null:
		_held_mat.albedo_color = col.lightened(0.1)
		_held_mat.emission_enabled = true
		_held_mat.emission = col
		_held_mat.emission_energy_multiplier = 1.9
	_held_root.visible = true


func get_peer_id() -> int:
	return peer_id


func get_display_name() -> String:
	return player_name


## Compatibility helper (some callers might query held state).
func is_showing_emote() -> bool:
	return _emote_time > 0.0


# ---------------------------------------------------------------------------
# Visual construction
# ---------------------------------------------------------------------------

func _build_visuals() -> void:
	if _built:
		return
	_built = true

	_suit_mat = _make_mat(Color("#ece5d6"), 0.72, 0.0)
	_suit_dark_mat = _make_mat(Color("#cfc5b2"), 0.75, 0.0)
	_pants_mat = _make_mat(Color("#223250"), 0.78, 0.0)
	_boot_mat = _make_mat(Color("#111b2c"), 0.55, 0.05)
	_belt_mat = _make_mat(Color("#314462"), 0.62, 0.15)
	_metal_mat = _make_mat(Color("#9db1ce"), 0.32, 0.65)
	_panel_mat = _make_mat(Color("#142137"), 0.42, 0.25)
	_shadow_mat = _make_unshaded(Color(0.02, 0.035, 0.07, 0.38), true, false)
	_bubble_bg_mat = _make_unshaded(Color(0.045, 0.08, 0.14, 0.94), true, false)
	_bubble_bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bubble_bg_mat.render_priority = 7
	_bubble_border_mat = _make_unshaded(Color("#4FF0C8"), true, false)
	_bubble_border_mat.render_priority = 5
	_ring_mat = _make_unshaded(Color(0.31, 0.94, 0.78, 0.55), true, false)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.render_priority = 1

	_visor_mat = _make_mat(Color("#0a1322"), 0.12, 0.35)
	_visor_mat.emission_enabled = true
	_visor_mat.emission = player_color
	_visor_mat.emission_energy_multiplier = 0.32
	_eye_mat = _make_mat(Color("#eafffb"), 0.25, 0.0, 2.6)
	_eye_mat.emission = Color("#d8fff5")
	_accent_mat = _make_mat(player_color, 0.42, 0.1, 1.1)
	_glow_mat = _make_mat(player_color.lightened(0.15), 0.3, 0.0, 3.0)
	_held_mat = _make_mat(Color("#FF5B9D"), 0.38, 0.0, 1.8)

	# ---- Floor marker / shadow (not affected by walk bob) ----
	var shadow_mesh := CylinderMesh.new()
	shadow_mesh.top_radius = 0.37
	shadow_mesh.bottom_radius = 0.37
	shadow_mesh.height = 0.008
	shadow_mesh.radial_segments = 20
	var shadow := _add_mesh(self, shadow_mesh, _shadow_mat, Vector3(0.0, 0.012, 0.0), Vector3.ZERO, Vector3.ONE, "GroundShadow", false)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.34
	ring_mesh.outer_radius = 0.395
	ring_mesh.rings = 20
	ring_mesh.ring_segments = 6
	_glow_ring = _add_mesh(self, ring_mesh, _ring_mat, Vector3(0.0, 0.028, 0.0), Vector3.ZERO, Vector3.ONE, "PlayerRing", false)
	_glow_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# ---- Character model ----
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)

	_build_legs()
	_build_torso()
	_build_backpack()
	_build_arms()
	_build_head()
	_build_held_cable()
	_build_nameplate()
	_build_bubble()


func _build_legs() -> void:
	var leg_mesh_r := 0.095
	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = leg_mesh_r
	leg_mesh.height = 0.68
	leg_mesh.radial_segments = 12
	leg_mesh.rings = 4

	var boot_mesh := BoxMesh.new()
	boot_mesh.size = Vector3(0.175, 0.14, 0.29)

	var sole_mesh := BoxMesh.new()
	sole_mesh.size = Vector3(0.19, 0.035, 0.30)

	var cuff_mesh := CylinderMesh.new()
	cuff_mesh.top_radius = 0.103
	cuff_mesh.bottom_radius = 0.108
	cuff_mesh.height = 0.055
	cuff_mesh.radial_segments = 12

	for side in [-1, 1]:
		var pivot := Node3D.new()
		pivot.name = "LegL" if side < 0 else "LegR"
		pivot.position = Vector3(0.135 * side, 0.86, 0.0)
		_model.add_child(pivot)
		_add_mesh(pivot, leg_mesh, _pants_mat, Vector3(0.0, -0.34, 0.0), Vector3.ZERO, Vector3.ONE, "Leg")
		_add_mesh(pivot, cuff_mesh, _accent_mat, Vector3(0.0, -0.685, 0.0), Vector3.ZERO, Vector3.ONE, "AnkleCuff")
		_add_mesh(pivot, boot_mesh, _boot_mat, Vector3(0.0, -0.785, -0.045), Vector3.ZERO, Vector3.ONE, "Boot")
		_add_mesh(pivot, sole_mesh, _metal_mat, Vector3(0.0, -0.855, -0.045), Vector3.ZERO, Vector3.ONE, "Sole")
		if side < 0:
			_leg_l = pivot
		else:
			_leg_r = pivot


func _build_torso() -> void:
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.255
	torso_mesh.height = 0.76
	torso_mesh.radial_segments = 20
	torso_mesh.rings = 8
	_add_mesh(_model, torso_mesh, _suit_mat, Vector3(0.0, 1.13, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 0.82), "Torso")

	# Belt, buckle and hip pouches.
	var belt_mesh := CylinderMesh.new()
	belt_mesh.top_radius = 0.268
	belt_mesh.bottom_radius = 0.272
	belt_mesh.height = 0.078
	belt_mesh.radial_segments = 20
	_add_mesh(_model, belt_mesh, _belt_mat, Vector3(0.0, 0.875, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 0.84), "Belt")

	var buckle_mesh := BoxMesh.new()
	buckle_mesh.size = Vector3(0.105, 0.078, 0.038)
	_add_mesh(_model, buckle_mesh, _accent_mat, Vector3(0.0, 0.875, -0.228), Vector3.ZERO, Vector3.ONE, "Buckle")

	var pouch_mesh := BoxMesh.new()
	pouch_mesh.size = Vector3(0.105, 0.13, 0.085)
	for side in [-1, 1]:
		_add_mesh(_model, pouch_mesh, _belt_mat, Vector3(0.262 * side, 0.835, -0.015), Vector3.ZERO, Vector3.ONE, "Pouch")
		_add_mesh(_model, _make_box_mesh(Vector3(0.06, 0.026, 0.03)), _metal_mat, Vector3(0.262 * side, 0.875, -0.062), Vector3.ZERO, Vector3.ONE, "PouchClasp", false)

	# Chest control panel with tiny status lights.
	var panel_mesh := BoxMesh.new()
	panel_mesh.size = Vector3(0.30, 0.205, 0.055)
	_add_mesh(_model, panel_mesh, _panel_mat, Vector3(0.0, 1.235, -0.208), Vector3.ZERO, Vector3.ONE, "ChestPanel")

	var mint_mat := _make_mat(Color("#4FF0C8"), 0.35, 0.0, 2.0)
	var amber_mat := _make_mat(Color("#FFB23F"), 0.35, 0.0, 2.0)
	var led_mesh := BoxMesh.new()
	led_mesh.size = Vector3(0.038, 0.046, 0.022)
	_add_mesh(_model, led_mesh, _glow_mat, Vector3(-0.084, 1.275, -0.241), Vector3.ZERO, Vector3.ONE, "ChestLed1", false)
	_add_mesh(_model, led_mesh, mint_mat, Vector3(0.0, 1.275, -0.241), Vector3.ZERO, Vector3.ONE, "ChestLed2", false)
	_add_mesh(_model, led_mesh, amber_mat, Vector3(0.084, 1.275, -0.241), Vector3.ZERO, Vector3.ONE, "ChestLed3", false)

	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.20, 0.022, 0.02)
	_add_mesh(_model, bar_mesh, _metal_mat, Vector3(0.0, 1.185, -0.24), Vector3.ZERO, Vector3.ONE, "ChestBar", false)

	# Shoulder harness straps.
	var strap_mesh := BoxMesh.new()
	strap_mesh.size = Vector3(0.045, 0.33, 0.028)
	for side in [-1, 1]:
		_add_mesh(_model, strap_mesh, _belt_mat, Vector3(0.205 * side, 1.22, -0.196), Vector3(0.0, 0.0, -0.10 * side), Vector3.ONE, "Strap", false)


func _build_backpack() -> void:
	var pack_mesh := BoxMesh.new()
	pack_mesh.size = Vector3(0.36, 0.40, 0.19)
	_add_mesh(_model, pack_mesh, _belt_mat, Vector3(0.0, 1.18, 0.262), Vector3.ZERO, Vector3.ONE, "Backpack")

	var pack_top_mesh := BoxMesh.new()
	pack_top_mesh.size = Vector3(0.38, 0.07, 0.21)
	_add_mesh(_model, pack_top_mesh, _panel_mat, Vector3(0.0, 1.395, 0.262), Vector3.ZERO, Vector3.ONE, "BackpackTop")

	var roll_mesh := CylinderMesh.new()
	roll_mesh.top_radius = 0.066
	roll_mesh.bottom_radius = 0.066
	roll_mesh.height = 0.42
	roll_mesh.radial_segments = 14
	_add_mesh(_model, roll_mesh, _accent_mat, Vector3(0.0, 1.47, 0.275), Vector3(0.0, 0.0, PI * 0.5), Vector3.ONE, "CableRoll")

	var strap_mesh := BoxMesh.new()
	strap_mesh.size = Vector3(0.042, 0.08, 0.43)
	for side in [-1, 1]:
		_add_mesh(_model, strap_mesh, _metal_mat, Vector3(0.12 * side, 1.47, 0.275), Vector3(0.0, 0.0, PI * 0.5), Vector3.ONE, "RollStrap", false)

	var light_mesh := SphereMesh.new()
	light_mesh.radius = 0.036
	light_mesh.height = 0.072
	light_mesh.radial_segments = 12
	light_mesh.rings = 6
	_add_mesh(_model, light_mesh, _glow_mat, Vector3(0.12, 1.285, 0.365), Vector3.ZERO, Vector3.ONE, "PackLight", false)

	var vent_mesh := BoxMesh.new()
	vent_mesh.size = Vector3(0.18, 0.025, 0.02)
	for i in range(3):
		_add_mesh(_model, vent_mesh, _metal_mat, Vector3(-0.03, 1.18 - float(i) * 0.045, 0.362), Vector3.ZERO, Vector3.ONE, "PackVent", false)


func _build_arms() -> void:
	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.082
	arm_mesh.height = 0.50
	arm_mesh.radial_segments = 12
	arm_mesh.rings = 4

	var shoulder_mesh := SphereMesh.new()
	shoulder_mesh.radius = 0.115
	shoulder_mesh.height = 0.23
	shoulder_mesh.radial_segments = 14
	shoulder_mesh.rings = 7

	var cuff_mesh := CylinderMesh.new()
	cuff_mesh.top_radius = 0.09
	cuff_mesh.bottom_radius = 0.094
	cuff_mesh.height = 0.055
	cuff_mesh.radial_segments = 12

	var hand_mesh := SphereMesh.new()
	hand_mesh.radius = 0.075
	hand_mesh.height = 0.15
	hand_mesh.radial_segments = 12
	hand_mesh.rings = 6

	for side in [-1, 1]:
		var pivot := Node3D.new()
		pivot.name = "ArmL" if side < 0 else "ArmR"
		pivot.position = Vector3(0.365 * side, 1.345, 0.0)
		pivot.rotation = Vector3(0.0, 0.0, 0.12 * side)
		_model.add_child(pivot)
		_add_mesh(pivot, shoulder_mesh, _suit_dark_mat, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector3(1.0, 0.88, 0.96), "ShoulderPad")
		_add_mesh(pivot, arm_mesh, _suit_mat, Vector3(0.0, -0.24, 0.0), Vector3.ZERO, Vector3.ONE, "Arm")
		_add_mesh(pivot, cuff_mesh, _accent_mat, Vector3(0.0, -0.405, 0.0), Vector3.ZERO, Vector3.ONE, "Cuff")
		_add_mesh(pivot, hand_mesh, _boot_mat, Vector3(0.0, -0.505, 0.0), Vector3.ZERO, Vector3.ONE, "Hand")
		if side < 0:
			_arm_l = pivot
		else:
			_arm_r = pivot


func _build_head() -> void:
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 1.69, 0.0)
	_model.add_child(_head_pivot)

	var neck_mesh := CylinderMesh.new()
	neck_mesh.top_radius = 0.155
	neck_mesh.bottom_radius = 0.18
	neck_mesh.height = 0.075
	neck_mesh.radial_segments = 18
	_add_mesh(_head_pivot, neck_mesh, _belt_mat, Vector3(0.0, -0.215, 0.0), Vector3.ZERO, Vector3.ONE, "NeckRing")

	var helmet_mat := _make_mat(Color("#f6f0e4"), 0.36, 0.08)
	var helmet_mesh := SphereMesh.new()
	helmet_mesh.radius = 0.245
	helmet_mesh.height = 0.49
	helmet_mesh.radial_segments = 28
	helmet_mesh.rings = 14
	_add_mesh(_head_pivot, helmet_mesh, helmet_mat, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector3(1.0, 1.02, 0.96), "Helmet")

	var visor_mesh := SphereMesh.new()
	visor_mesh.radius = 0.18
	visor_mesh.height = 0.36
	visor_mesh.radial_segments = 24
	visor_mesh.rings = 12
	_add_mesh(_head_pivot, visor_mesh, _visor_mat, Vector3(0.0, 0.012, -0.175), Vector3.ZERO, Vector3(0.92, 0.70, 0.42), "Visor")

	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.022
	eye_mesh.height = 0.044
	eye_mesh.radial_segments = 10
	eye_mesh.rings = 5
	_eye_l = _add_mesh(_head_pivot, eye_mesh, _eye_mat, Vector3(-0.062, 0.036, -0.253), Vector3.ZERO, Vector3(1.0, EYE_OPEN_Y, 0.42), "EyeL", false)
	_eye_r = _add_mesh(_head_pivot, eye_mesh, _eye_mat, Vector3(0.062, 0.036, -0.253), Vector3.ZERO, Vector3(1.0, EYE_OPEN_Y, 0.42), "EyeR", false)

	# A small smile arc made of three tiny glowing blocks under the eyes.
	var smile_mat := _make_mat(Color("#d8fff5"), 0.3, 0.0, 1.2)
	var smile_mid := _make_box_mesh(Vector3(0.062, 0.012, 0.014))
	var smile_side := _make_box_mesh(Vector3(0.036, 0.012, 0.014))
	_add_mesh(_head_pivot, smile_mid, smile_mat, Vector3(0.0, -0.038, -0.254), Vector3.ZERO, Vector3.ONE, "SmileMid", false)
	_add_mesh(_head_pivot, smile_side, smile_mat, Vector3(-0.052, -0.026, -0.251), Vector3(0.0, 0.0, 0.55), Vector3.ONE, "SmileL", false)
	_add_mesh(_head_pivot, smile_side, smile_mat, Vector3(0.052, -0.026, -0.251), Vector3(0.0, 0.0, -0.55), Vector3.ONE, "SmileR", false)

	# Ear cups in the player color.
	var cup_mesh := CylinderMesh.new()
	cup_mesh.top_radius = 0.082
	cup_mesh.bottom_radius = 0.082
	cup_mesh.height = 0.07
	cup_mesh.radial_segments = 16
	var cup_cap_mesh := CylinderMesh.new()
	cup_cap_mesh.top_radius = 0.045
	cup_cap_mesh.bottom_radius = 0.045
	cup_cap_mesh.height = 0.082
	cup_cap_mesh.radial_segments = 12
	for side in [-1, 1]:
		_add_mesh(_head_pivot, cup_mesh, _accent_mat, Vector3(0.232 * side, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Vector3.ONE, "EarCup")
		_add_mesh(_head_pivot, cup_cap_mesh, _metal_mat, Vector3(0.236 * side, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Vector3.ONE, "EarCap", false)

	# Top ridge and antenna with glow tip.
	var ridge_mesh := BoxMesh.new()
	ridge_mesh.size = Vector3(0.07, 0.05, 0.24)
	_add_mesh(_head_pivot, ridge_mesh, _accent_mat, Vector3(0.0, 0.238, 0.02), Vector3.ZERO, Vector3.ONE, "HelmetRidge")
	var ridge_block := BoxMesh.new()
	ridge_block.size = Vector3(0.10, 0.055, 0.07)
	_add_mesh(_head_pivot, ridge_block, _panel_mat, Vector3(0.0, 0.247, 0.04), Vector3.ZERO, Vector3.ONE, "HelmetBox")

	var antenna_mesh := CylinderMesh.new()
	antenna_mesh.top_radius = 0.011
	antenna_mesh.bottom_radius = 0.014
	antenna_mesh.height = 0.17
	antenna_mesh.radial_segments = 8
	_add_mesh(_head_pivot, antenna_mesh, _metal_mat, Vector3(0.108, 0.30, 0.035), Vector3.ZERO, Vector3.ONE, "Antenna", false)
	var tip_mesh := SphereMesh.new()
	tip_mesh.radius = 0.038
	tip_mesh.height = 0.076
	tip_mesh.radial_segments = 12
	tip_mesh.rings = 6
	_add_mesh(_head_pivot, tip_mesh, _glow_mat, Vector3(0.108, 0.388, 0.035), Vector3.ZERO, Vector3.ONE, "AntennaTip", false)


func _build_held_cable() -> void:
	_held_root = Node3D.new()
	_held_root.name = "HeldCable"
	_held_root.position = Vector3(0.0, -0.60, -0.10)
	_held_root.visible = false
	_arm_r.add_child(_held_root)

	var coil_mesh := TorusMesh.new()
	coil_mesh.inner_radius = 0.064
	coil_mesh.outer_radius = 0.102
	coil_mesh.rings = 14
	coil_mesh.ring_segments = 6
	_held_mesh = _add_mesh(_held_root, coil_mesh, _held_mat, Vector3(0.0, -0.015, 0.0), Vector3(deg_to_rad(78.0), 0.0, 0.0), Vector3.ONE, "CableCoil", false)
	_add_mesh(_held_root, coil_mesh, _held_mat, Vector3(0.0, -0.11, 0.025), Vector3(deg_to_rad(64.0), 0.35, 0.0), Vector3(0.9, 0.9, 0.9), "CableCoil2", false)

	var plug_mesh := BoxMesh.new()
	plug_mesh.size = Vector3(0.072, 0.12, 0.05)
	_held_plug = _add_mesh(_held_root, plug_mesh, _suit_mat, Vector3(0.01, -0.235, -0.02), Vector3.ZERO, Vector3.ONE, "Plug", false)
	var band_mesh := BoxMesh.new()
	band_mesh.size = Vector3(0.078, 0.024, 0.056)
	_add_mesh(_held_root, band_mesh, _metal_mat, Vector3(0.01, -0.218, -0.02), Vector3.ZERO, Vector3.ONE, "PlugBand", false)


func _build_nameplate() -> void:
	_name_label = Label3D.new()
	_name_label.name = "Nameplate"
	_name_label.text = player_name if not player_name.is_empty() else "Spieler"
	_name_label.position = Vector3(0.0, 2.23, 0.0)
	_name_label.font_size = 64
	_name_label.pixel_size = 0.0052
	_name_label.outline_size = 12
	_name_label.modulate = player_color.lightened(0.28)
	_name_label.outline_modulate = Color(0.02, 0.035, 0.07, 1.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	_name_label.fixed_size = false
	_name_label.shaded = false
	_name_label.double_sided = true
	_name_label.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	_name_label.render_priority = 6
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_name_label)


func _build_bubble() -> void:
	_bubble_root = Node3D.new()
	_bubble_root.name = "EmoteBubble"
	_bubble_root.position = Vector3(0.0, 2.86, 0.0)
	_bubble_root.visible = false
	add_child(_bubble_root)

	var outer_mesh := QuadMesh.new()
	outer_mesh.size = Vector2(1.78, 0.58)
	var outer := _add_mesh(_bubble_root, outer_mesh, _bubble_border_mat, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, "BubbleBorder", false)
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var inner_mesh := QuadMesh.new()
	inner_mesh.size = Vector2(1.69, 0.49)
	var inner := _add_mesh(_bubble_root, inner_mesh, _bubble_bg_mat, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, "BubbleBg", false)
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_bubble_label = Label3D.new()
	_bubble_label.name = "BubbleText"
	_bubble_label.text = ""
	_bubble_label.position = Vector3(0.0, 0.0, 0.0)
	_bubble_label.font_size = 46
	_bubble_label.pixel_size = 0.0052
	_bubble_label.outline_size = 8
	_bubble_label.modulate = Color(0.98, 0.99, 1.0, 1.0)
	_bubble_label.outline_modulate = Color(0.03, 0.05, 0.09, 1.0)
	_bubble_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble_label.no_depth_test = true
	_bubble_label.fixed_size = false
	_bubble_label.shaded = false
	_bubble_label.double_sided = true
	_bubble_label.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	_bubble_label.render_priority = 8
	_bubble_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bubble_root.add_child(_bubble_label)


func _make_box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _make_mat(color: Color, roughness: float = 0.65, metallic: float = 0.0, emission_energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = emission_energy
	return mat


func _make_unshaded(color: Color, billboard: bool, transparent: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	if billboard:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, part_name: String = "Part", cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _apply_colors() -> void:
	if not _built:
		return
	var c := player_color
	if _accent_mat != null:
		_accent_mat.albedo_color = c
		_accent_mat.emission_enabled = true
		_accent_mat.emission = c
		_accent_mat.emission_energy_multiplier = 1.1
	if _glow_mat != null:
		_glow_mat.albedo_color = c.lightened(0.18)
		_glow_mat.emission_enabled = true
		_glow_mat.emission = c
		_glow_mat.emission_energy_multiplier = 3.0
	if _visor_mat != null:
		_visor_mat.emission_enabled = true
		_visor_mat.emission = c
		_visor_mat.emission_energy_multiplier = 0.32
	if _ring_mat != null:
		_ring_mat.albedo_color = Color(c.r, c.g, c.b, 0.55)
		_ring_mat.emission_enabled = true
		_ring_mat.emission = c
		_ring_mat.emission_energy_multiplier = 1.3
	if _bubble_border_mat != null:
		_bubble_border_mat.albedo_color = c
	if _name_label != null:
		_name_label.modulate = c.lightened(0.28)
		_name_label.outline_modulate = Color(0.02, 0.035, 0.07, 1.0)


func _apply_identity() -> void:
	if _name_label != null:
		_name_label.text = player_name if not player_name.is_empty() else "Spieler"
	if _bubble_label != null and _emote_time > 0.0 and not _emote_id.is_empty():
		_bubble_label.text = _emote_text(_emote_id)


func _emote_text(emote_id: String) -> String:
	var lang := str(GameState.get_setting("language", "de"))
	var table: Dictionary = EMOTE_TEXTS_EN if lang == "en" else EMOTE_TEXTS_DE
	return str(table.get(emote_id, emote_id.capitalize()))


# ---------------------------------------------------------------------------
# Per-frame interpolation and animation
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _built:
		return
	_anim_time += delta
	_update_interpolation(delta)
	_update_animation(delta)


func _update_interpolation(delta: float) -> void:
	if _has_target and is_inside_tree():
		var old_pos := global_position
		if old_pos.distance_squared_to(_target_pos) > 0.000002:
			var weight := 1.0 - exp(-INTERP_POS_RATE * maxf(delta, 0.0))
			global_position = old_pos.lerp(_target_pos, weight)
		var moved := global_position.distance_to(old_pos)
		var inst_speed := moved / maxf(delta, 0.001)
		_anim_speed = lerpf(_anim_speed, inst_speed, 1.0 - exp(-12.0 * delta))
		var yaw_weight := 1.0 - exp(-INTERP_YAW_RATE * maxf(delta, 0.0))
		rotation.y = lerp_angle(rotation.y, _target_yaw, yaw_weight)
	else:
		_anim_speed = lerpf(_anim_speed, 0.0, 1.0 - exp(-8.0 * delta))


func _update_animation(delta: float) -> void:
	var moving := clampf(_anim_speed / 4.2, 0.0, 1.3)
	if moving > 0.04:
		_walk_phase += delta * (5.2 + _anim_speed * 1.15)
	var swing := sin(_walk_phase) * 0.62 * moving
	var breath := sin(_anim_time * 1.8) * 0.008

	# Defaults
	var arm_l_x := -swing * 0.8
	var arm_l_z := -0.12
	var arm_r_x := swing * 0.8
	var arm_r_z := 0.12
	var model_bob := absf(sin(_walk_phase)) * 0.045 * moving + breath
	var model_lean := 0.04 * moving
	var model_twist := 0.0
	var head_rot := Vector3(sin(_anim_time * 1.15) * 0.02, 0.0, sin(_anim_time * 0.7) * 0.02)
	var extra_bounce := 0.0

	_leg_l.rotation.x = swing
	_leg_r.rotation.x = -swing

	if _emote_time > 0.0:
		var t := EMOTE_DURATION - _emote_time
		match _emote_id:
			"wave":
				arm_r_x = 0.05
				arm_r_z = 2.42 + sin(t * 11.0) * 0.28
				head_rot.z = 0.07
				extra_bounce = absf(sin(t * 5.5)) * 0.018
			"thumbs_up":
				arm_r_x = 1.18
				arm_r_z = 0.42 + sin(t * 9.0) * 0.06
				extra_bounce = sin(clampf(t / 0.24, 0.0, 1.0) * PI) * 0.045
				head_rot.x -= 0.04
			"dance":
				arm_l_z = -(2.25 + sin(t * 6.4) * 0.32)
				arm_r_z = 2.25 - sin(t * 6.4) * 0.32
				arm_l_x = 0.10
				arm_r_x = 0.10
				model_twist = sin(t * 4.4) * 0.26
				extra_bounce = absf(sin(t * 6.4)) * 0.075
				head_rot.z = sin(t * 4.4) * 0.09
			"coffee":
				arm_r_x = 1.34 + sin(t * 2.2) * 0.05
				arm_r_z = 0.34
				head_rot.z = 0.07
				extra_bounce = sin(clampf(t / 0.26, 0.0, 1.0) * PI) * 0.025
			_:
				arm_r_x = 0.05
				arm_r_z = 2.42 + sin(t * 11.0) * 0.26
		_emote_time = maxf(0.0, _emote_time - delta)
		if _emote_time <= 0.0:
			_hide_emote()
		_update_bubble(delta)

	_arm_l.rotation = Vector3(arm_l_x, 0.0, arm_l_z)
	_arm_r.rotation = Vector3(arm_r_x, 0.0, arm_r_z)
	_model.position = Vector3(0.0, model_bob + extra_bounce, 0.0)
	_model.rotation = Vector3(model_lean, model_twist, 0.0)
	_head_pivot.rotation = head_rot

	# Eye blink (and happy squint while dancing).
	_blink_clock += delta
	var blinking := fmod(_blink_clock, 3.9) > 3.74
	var eye_y := EYE_BLINK_Y if blinking else EYE_OPEN_Y
	if _emote_time > 0.0 and _emote_id == "dance":
		eye_y = 0.55
	if _eye_l != null:
		_eye_l.scale.y = lerpf(_eye_l.scale.y, eye_y, 1.0 - exp(-28.0 * delta))
	if _eye_r != null:
		_eye_r.scale.y = _eye_l.scale.y

	# Soft pulsing floor ring.
	if _glow_ring != null:
		var pulse := 0.5 + 0.5 * sin(_anim_time * 1.9)
		_glow_ring.scale = Vector3(1.0 + 0.03 * pulse, 1.0, 1.0 + 0.03 * pulse)
	if _ring_mat != null:
		var c := player_color
		_ring_mat.albedo_color = Color(c.r, c.g, c.b, 0.42 + 0.16 * (0.5 + 0.5 * sin(_anim_time * 1.9)))


func _update_bubble(delta: float) -> void:
	if _bubble_root == null:
		return
	_emote_scale_t += delta
	var s := clampf(_emote_scale_t / 0.16, 0.0, 1.0)
	var popped := 0.65 + 0.35 * ease(s, 0.35) + 0.08 * sin(s * PI)
	_bubble_root.scale = Vector3.ONE * popped
	_bubble_root.position = Vector3(0.0, 2.86 + sin(_anim_time * 2.6) * 0.028, 0.0)
	if _name_label != null:
		_name_label.position = Vector3(0.0, 2.23 + sin(_anim_time * 2.6) * 0.012, 0.0)


func _hide_emote() -> void:
	_emote_time = 0.0
	_emote_id = ""
	_emote_scale_t = 0.0
	if _bubble_root != null:
		_bubble_root.visible = false
	if _name_label != null:
		_name_label.position = Vector3(0.0, 2.23, 0.0)

