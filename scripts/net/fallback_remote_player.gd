class_name NetFallbackRemotePlayer
extends Node3D
## Minimal original placeholder used only if res://scenes/player/remote_player.tscn
## is missing (for example during isolated multiplayer tests). It implements
## the RemotePlayer contract used by NetController.

var peer_id: int = 0
var target_pos: Vector3 = Vector3.ZERO
var target_yaw: float = 0.0
var player_color: Color = Color("#4FF0C8")

var _has_target: bool = false
var _built: bool = false
var _name_label: Label3D
var _emote_label: Label3D
var _cable_orb: MeshInstance3D
var _cable_mat: StandardMaterial3D
var _emote_left: float = 0.0
var _time: float = 0.0
var _base_y: float = 0.0

const EMOTE_TEXT: Dictionary = {
	"wave": "Hallo!",
	"thumbs_up": "Stark!",
	"dance": "♪ Tanz ♪",
	"coffee": "Kaffeepause",
}


func _ready() -> void:
	add_to_group("remote_player")
	_ensure_built()


func setup(p_peer_id: int, info: Dictionary) -> void:
	peer_id = p_peer_id
	set_meta("peer_id", peer_id)
	add_to_group("remote_player")
	_ensure_built()
	player_color = Net.get_player_color(peer_id)
	var display_name := str(info.get("name", Net.get_player_name(peer_id)))
	if _name_label != null:
		_name_label.text = display_name
		_name_label.modulate = player_color.lightened(0.25)
	_apply_color()


func set_net_target(pos: Vector3, yaw: float) -> void:
	target_pos = pos
	target_yaw = yaw
	if not _has_target:
		_has_target = true
		if is_inside_tree():
			global_position = pos
		else:
			position = pos
		rotation.y = yaw


func set_emote(emote_id: String) -> void:
	_ensure_built()
	if _emote_label == null:
		return
	_emote_label.text = str(EMOTE_TEXT.get(emote_id, emote_id.capitalize()))
	_emote_label.visible = true
	_emote_left = 2.4


func set_held_cable(cable_id: int) -> void:
	_ensure_built()
	if _cable_orb == null:
		return
	if cable_id <= 0:
		_cable_orb.visible = false
		return
	_cable_orb.visible = true
	if _cable_mat != null:
		var cable: CableData = GameState.cables.get(cable_id)
		if cable != null:
			_cable_mat.albedo_color = ConfigDB.get_color_for_row(cable.row)
			_cable_mat.emission = ConfigDB.get_color_for_row(cable.row)


func _process(delta: float) -> void:
	_time += delta
	if _has_target:
		var weight := 1.0 - exp(-12.0 * delta)
		global_position = global_position.lerp(target_pos, weight)
		rotation.y = lerp_angle(rotation.y, target_yaw, weight)
	if _emote_left > 0.0:
		_emote_left -= delta
		if _emote_left <= 0.0 and _emote_label != null:
			_emote_label.visible = false
	# Gentle hover bob to tell remote players apart from props.
	if _built and _emote_label != null:
		rotation.z = sin(_time * 2.0) * 0.015


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	var suit_mat := StandardMaterial3D.new()
	suit_mat.albedo_color = Color("#22324f")
	suit_mat.roughness = 0.55
	suit_mat.metallic = 0.2

	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = player_color
	accent_mat.emission_enabled = true
	accent_mat.emission = player_color
	accent_mat.emission_energy_multiplier = 1.2
	accent_mat.roughness = 0.35
	set_meta("_accent_mat", accent_mat)

	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.3
	capsule.height = 1.2
	body.mesh = capsule
	body.position = Vector3(0.0, 0.8, 0.0)
	body.material_override = suit_mat
	add_child(body)

	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	head.mesh = sphere
	head.position = Vector3(0.0, 1.55, 0.0)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color("#dbe7f7")
	head_mat.roughness = 0.4
	head.material_override = head_mat
	add_child(head)

	var visor := MeshInstance3D.new()
	var visor_mesh := BoxMesh.new()
	visor_mesh.size = Vector3(0.34, 0.12, 0.08)
	visor.mesh = visor_mesh
	visor.position = Vector3(0.0, 1.58, -0.22)
	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color("#0a101c")
	visor_mat.emission_enabled = true
	visor_mat.emission = player_color
	visor_mat.emission_energy_multiplier = 1.8
	visor.material_override = visor_mat
	add_child(visor)

	var pack := MeshInstance3D.new()
	var pack_mesh := BoxMesh.new()
	pack_mesh.size = Vector3(0.38, 0.5, 0.2)
	pack.mesh = pack_mesh
	pack.position = Vector3(0.0, 0.95, 0.26)
	var pack_mat := StandardMaterial3D.new()
	pack_mat.albedo_color = Color("#1a2334")
	pack_mat.roughness = 0.6
	pack.material_override = pack_mat
	add_child(pack)

	var shoulder := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.3
	torus.outer_radius = 0.37
	shoulder.mesh = torus
	shoulder.position = Vector3(0.0, 1.25, 0.0)
	shoulder.material_override = accent_mat
	add_child(shoulder)

	_cable_orb = MeshInstance3D.new()
	var orb := SphereMesh.new()
	orb.radius = 0.09
	orb.height = 0.18
	_cable_orb.mesh = orb
	_cable_orb.position = Vector3(0.42, 1.02, 0.1)
	_cable_orb.visible = false
	_cable_mat = StandardMaterial3D.new()
	_cable_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_setup_cable_orb_color()
	_cable_orb.material_override = _cable_mat
	add_child(_cable_orb)

	_name_label = Label3D.new()
	_name_label.text = "Spieler %d" % peer_id
	_name_label.position = Vector3(0.0, 2.12, 0.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.font_size = 44
	_name_label.pixel_size = 0.004
	_name_label.outline_size = 14
	_name_label.outline_modulate = Color("#070d18")
	_name_label.no_depth_test = false
	add_child(_name_label)

	_emote_label = Label3D.new()
	_emote_label.position = Vector3(0.0, 2.45, 0.0)
	_emote_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_emote_label.font_size = 56
	_emote_label.pixel_size = 0.004
	_emote_label.outline_size = 16
	_emote_label.outline_modulate = Color("#070d18")
	_emote_label.modulate = Color("#ffe0a0")
	_emote_label.visible = false
	_emote_label.no_depth_test = false
	add_child(_emote_label)


func _setup_cable_orb_color() -> void:
	if _cable_mat == null:
		return
	_cable_mat.albedo_color = Color("#4ff0c8")
	_cable_mat.emission_enabled = true
	_cable_mat.emission = Color("#4ff0c8")
	_cable_mat.emission_energy_multiplier = 1.6


func _apply_color() -> void:
	var accent_v: Variant = get_meta("_accent_mat", null)
	if accent_v is StandardMaterial3D:
		var m: StandardMaterial3D = accent_v
		m.albedo_color = player_color
		m.emission = player_color
