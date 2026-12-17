class_name EconomyRobotVisual
extends Node3D
## Original procedural hover-robot visuals for Cable Chaos.
## Purely cosmetic: RobotManager owns logic and calls setup(), set_carrying(), tick().

const HOVER_HEIGHT := 0.68

var kind: String = "helper"
var accent: Color = Color("#FFB23F")
var robot_index: int = 1

var _built: bool = false
var _bob: Node3D = null
var _ring: MeshInstance3D = null
var _rotor: Node3D = null
var _tool_pivot: Node3D = null
var _ant_ball: MeshInstance3D = null
var _carry_node: Node3D = null
var _carry_mat: StandardMaterial3D = null
var _sparkles: Array[MeshInstance3D] = []
var _time: float = 0.0
var _move_blend: float = 0.0
var _work_blend: float = 0.0
var _carry_id: int = -1

static var _mat_cache: Dictionary = {}


func setup(p_kind: String, p_accent: Color, p_index: int) -> void:
	kind = p_kind
	accent = p_accent
	robot_index = p_index
	if _built:
		return
	_build()


func _mat(color: Color, energy: float = 0.0, metallic: float = 0.15, roughness: float = 0.45, alpha: float = 1.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f|%.2f" % [color.to_html(true), energy, metallic, roughness, alpha]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.metallic = metallic
	m.roughness = roughness
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
	if alpha < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_cache[key] = m
	return m


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mat != null:
		mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	if not node_name.is_empty():
		mi.name = node_name
	parent.add_child(mi)
	return mi


func _sphere(radius: float, height: float, segments: int = 16) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = segments
	m.rings = maxi(4, int(segments / 2))
	return m


func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _cyl(top: float, bottom: float, height: float, segments: int = 14) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m


func _torus(inner: float, outer: float, rings: int = 20, ring_segments: int = 8) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = rings
	m.ring_segments = ring_segments
	return m


func _build() -> void:
	_built = true
	_bob = Node3D.new()
	_bob.name = "Bob"
	_bob.position = Vector3(0.0, HOVER_HEIGHT, 0.0)
	add_child(_bob)

	var body_mat := _mat(Color("#EDF2FA"), 0.0, 0.25, 0.32)
	var dark_mat := _mat(Color("#162033"), 0.0, 0.4, 0.4)
	var glass_mat := _mat(Color("#081120"), 0.15, 0.25, 0.15)
	var accent_mat := _mat(accent, 2.2, 0.2, 0.35)
	var soft_accent := _mat(accent.lerp(Color.WHITE, 0.35), 0.55, 0.1, 0.5)
	var eye_mat := _mat(accent.lerp(Color.WHITE, 0.55), 3.2, 0.0, 0.2)
	var glow_mat := _mat(Color("#B9E8FF"), 1.8, 0.0, 0.3, 0.45)
	var metal_mat := _mat(Color("#B8C7DD"), 0.25, 0.75, 0.28)

	# Body, waist ring, visor with eyes, cheeks.
	_add_mesh(_bob, _sphere(0.22, 0.38, 22), body_mat, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector3(1.0, 0.86, 0.94), "Body")
	_add_mesh(_bob, _torus(0.175, 0.228, 24, 8), soft_accent, Vector3(0.0, -0.085, 0.0), Vector3.ZERO, Vector3.ONE, "Collar")
	_add_mesh(_bob, _box(Vector3(0.27, 0.115, 0.075)), glass_mat, Vector3(0.0, 0.038, -0.166), Vector3.ZERO, Vector3.ONE, "Visor")
	_add_mesh(_bob, _box(Vector3(0.285, 0.02, 0.085)), accent_mat, Vector3(0.0, 0.102, -0.158), Vector3.ZERO, Vector3.ONE, "VisorTrim")
	_add_mesh(_bob, _sphere(0.026, 0.052, 12), eye_mat, Vector3(-0.062, 0.042, -0.204), Vector3.ZERO, Vector3.ONE, "EyeL")
	_add_mesh(_bob, _sphere(0.026, 0.052, 12), eye_mat, Vector3(0.062, 0.042, -0.204), Vector3.ZERO, Vector3.ONE, "EyeR")
	_add_mesh(_bob, _sphere(0.014, 0.028, 8), eye_mat, Vector3(-0.105, -0.006, -0.19), Vector3.ZERO, Vector3(1.25, 0.65, 0.6), "CheekL")
	_add_mesh(_bob, _sphere(0.014, 0.028, 8), eye_mat, Vector3(0.105, -0.006, -0.19), Vector3.ZERO, Vector3(1.25, 0.65, 0.6), "CheekR")

	# Side arms / hands.
	_add_mesh(_bob, _cyl(0.028, 0.034, 0.16, 10), dark_mat, Vector3(-0.235, -0.02, 0.0), Vector3(0.0, 0.0, 0.55), Vector3.ONE, "ArmL")
	_add_mesh(_bob, _cyl(0.028, 0.034, 0.16, 10), dark_mat, Vector3(0.235, -0.02, 0.0), Vector3(0.0, 0.0, -0.55), Vector3.ONE, "ArmR")
	_add_mesh(_bob, _sphere(0.048, 0.096, 12), soft_accent, Vector3(-0.285, -0.085, -0.02), Vector3.ZERO, Vector3.ONE, "HandL")
	_add_mesh(_bob, _sphere(0.048, 0.096, 12), soft_accent, Vector3(0.285, -0.085, -0.02), Vector3.ZERO, Vector3.ONE, "HandR")

	# Hover ring, thruster cone, backpack.
	_ring = _add_mesh(_bob, _torus(0.17, 0.275, 32, 8), accent_mat, Vector3(0.0, -0.235, 0.0), Vector3.ZERO, Vector3.ONE, "HoverRing")
	_add_mesh(_bob, _cyl(0.105, 0.03, 0.16, 16), glow_mat, Vector3(0.0, -0.30, 0.0), Vector3.ZERO, Vector3.ONE, "Thruster")
	_add_mesh(_bob, _box(Vector3(0.20, 0.17, 0.08)), dark_mat, Vector3(0.0, 0.02, 0.20), Vector3.ZERO, Vector3.ONE, "Backpack")
	_add_mesh(_bob, _box(Vector3(0.12, 0.04, 0.02)), accent_mat, Vector3(0.0, 0.045, 0.245), Vector3.ZERO, Vector3.ONE, "BackLight")

	# Antenna for three kinds, spinning fan rotor for the cooler.
	if kind == "cooler":
		_rotor = Node3D.new()
		_rotor.name = "Rotor"
		_rotor.position = Vector3(0.0, 0.265, 0.02)
		_bob.add_child(_rotor)
		_add_mesh(_rotor, _cyl(0.036, 0.036, 0.055, 12), dark_mat, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, "Hub")
		var blade_mat := _mat(Color("#D8F6FF"), 1.6, 0.1, 0.3)
		for i in range(4):
			var a := float(i) * TAU / 4.0
			_add_mesh(_rotor, _box(Vector3(0.12, 0.012, 0.05)), blade_mat, Vector3(cos(a) * 0.105, 0.0, sin(a) * 0.105), Vector3(0.0, -a, 0.0), Vector3.ONE, "Blade%d" % i)
	else:
		_add_mesh(_bob, _cyl(0.008, 0.014, 0.13, 8), dark_mat, Vector3(0.0, 0.25, 0.02), Vector3.ZERO, Vector3.ONE, "Antenna")
		_ant_ball = _add_mesh(_bob, _sphere(0.038, 0.076, 12), eye_mat, Vector3(0.0, 0.325, 0.02), Vector3.ZERO, Vector3.ONE, "AntennaBall")

	# Kind-specific tools.
	match kind:
		"helper":
			_add_mesh(_bob, _box(Vector3(0.24, 0.035, 0.16)), soft_accent, Vector3(0.0, -0.315, 0.02), Vector3.ZERO, Vector3.ONE, "CargoTray")
			_add_mesh(_bob, _box(Vector3(0.03, 0.075, 0.03)), dark_mat, Vector3(-0.105, -0.278, 0.0), Vector3.ZERO, Vector3.ONE, "ProngL")
			_add_mesh(_bob, _box(Vector3(0.03, 0.075, 0.03)), dark_mat, Vector3(0.105, -0.278, 0.0), Vector3.ZERO, Vector3.ONE, "ProngR")
		"cleaner":
			_tool_pivot = Node3D.new()
			_tool_pivot.name = "Brush"
			_tool_pivot.position = Vector3(0.0, -0.17, -0.245)
			_bob.add_child(_tool_pivot)
			_add_mesh(_tool_pivot, _cyl(0.05, 0.05, 0.15, 12), accent_mat, Vector3.ZERO, Vector3(deg_to_rad(90), 0.0, 0.0), Vector3.ONE, "BrushHub")
			var bristle_mat := _mat(accent.lerp(Color.WHITE, 0.5), 0.3, 0.0, 0.8)
			for i in range(6):
				var a := float(i) * TAU / 6.0
				_add_mesh(_tool_pivot, _box(Vector3(0.022, 0.115, 0.022)), bristle_mat, Vector3(cos(a) * 0.095, sin(a) * 0.095, 0.0), Vector3(0.0, 0.0, a + PI * 0.5), Vector3.ONE, "Bristle%d" % i)
			_add_mesh(_bob, _sphere(0.07, 0.14, 12), soft_accent, Vector3(-0.18, -0.10, 0.10), Vector3.ZERO, Vector3.ONE, "TankL")
			_add_mesh(_bob, _sphere(0.07, 0.14, 12), soft_accent, Vector3(0.18, -0.10, 0.10), Vector3.ZERO, Vector3.ONE, "TankR")
		"maintenance":
			_tool_pivot = Node3D.new()
			_tool_pivot.name = "WrenchArm"
			_tool_pivot.position = Vector3(0.255, -0.04, -0.06)
			_bob.add_child(_tool_pivot)
			_add_mesh(_tool_pivot, _box(Vector3(0.04, 0.20, 0.04)), accent_mat, Vector3(0.0, -0.09, 0.0), Vector3.ZERO, Vector3.ONE, "WrenchShaft")
			_add_mesh(_tool_pivot, _box(Vector3(0.11, 0.05, 0.045)), metal_mat, Vector3(0.0, -0.19, 0.0), Vector3.ZERO, Vector3.ONE, "WrenchHead")
			_add_mesh(_tool_pivot, _box(Vector3(0.032, 0.062, 0.05)), dark_mat, Vector3(-0.043, -0.225, 0.0), Vector3.ZERO, Vector3.ONE, "JawL")
			_add_mesh(_tool_pivot, _box(Vector3(0.032, 0.062, 0.05)), dark_mat, Vector3(0.043, -0.225, 0.0), Vector3.ZERO, Vector3.ONE, "JawR")
			_add_mesh(_bob, _box(Vector3(0.16, 0.035, 0.02)), accent_mat, Vector3(0.0, -0.06, -0.195), Vector3.ZERO, Vector3.ONE, "ChestBar")
		_:
			pass

	# Carrying coil (shown while a cable is reserved/held).
	_carry_node = Node3D.new()
	_carry_node.name = "Carry"
	_carry_node.position = Vector3(0.0, -0.39, -0.02)
	_carry_node.visible = false
	_bob.add_child(_carry_node)
	_carry_mat = StandardMaterial3D.new()
	_carry_mat.albedo_color = accent
	_carry_mat.emission_enabled = true
	_carry_mat.emission = accent
	_carry_mat.emission_energy_multiplier = 2.4
	_carry_mat.roughness = 0.3
	_add_mesh(_carry_node, _torus(0.055, 0.105, 18, 6), _carry_mat, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, "Coil")
	_add_mesh(_carry_node, _cyl(0.028, 0.028, 0.085, 10), _carry_mat, Vector3(0.0, -0.015, -0.045), Vector3(deg_to_rad(90), 0.0, 0.0), Vector3.ONE, "Plug")

	# Work sparkles/dust puffs in front of the robot.
	var sparkle_color := accent.lerp(Color.WHITE, 0.5)
	if kind == "cleaner":
		sparkle_color = Color("#E2C99F")
	elif kind == "cooler":
		sparkle_color = Color("#C8F2FF")
	var sparkle_mat := _mat(sparkle_color, 2.0, 0.0, 0.5, 0.85)
	for i in range(4):
		var sp := _add_mesh(_bob, _sphere(0.03, 0.06, 8), sparkle_mat, Vector3(0.0, -0.15, -0.3), Vector3.ZERO, Vector3.ONE, "Sparkle%d" % i)
		sp.visible = false
		_sparkles.append(sp)


func set_carrying(cable_id: int, color: Color) -> void:
	_carry_id = cable_id
	if _carry_node == null or _carry_mat == null:
		return
	_carry_node.visible = cable_id >= 0
	if cable_id >= 0:
		_carry_mat.albedo_color = color
		_carry_mat.emission = color
		_carry_mat.emission_energy_multiplier = 2.4


func tick(delta: float, moving: bool, working: bool) -> void:
	if not _built:
		return
	_time += delta
	_move_blend = lerpf(_move_blend, 1.0 if moving else 0.0, clampf(delta * 6.0, 0.0, 1.0))
	_work_blend = lerpf(_work_blend, 1.0 if working else 0.0, clampf(delta * 8.0, 0.0, 1.0))
	if _bob != null:
		_bob.position.y = HOVER_HEIGHT + sin(_time * 2.4 + float(robot_index) * 0.7) * 0.035 + _work_blend * 0.012 * sin(_time * 8.0)
		_bob.rotation.x = lerpf(_bob.rotation.x, -0.13 * _move_blend, clampf(delta * 6.0, 0.0, 1.0))
		_bob.rotation.z = sin(_time * 1.7 + float(robot_index) * 0.5) * 0.035 * (1.0 - _move_blend * 0.4)
	if _ring != null:
		_ring.rotation.y += delta * (1.8 + _move_blend * 3.0)
		var s := 1.0 + 0.05 * sin(_time * 3.0) + 0.06 * _work_blend
		_ring.scale = Vector3(s, 1.0, s)
	if _rotor != null:
		_rotor.rotation.y += delta * lerpf(2.0, 16.0, maxf(_move_blend, _work_blend))
	if _tool_pivot != null:
		if kind == "cleaner":
			_tool_pivot.rotation.z += delta * (1.2 + _work_blend * 14.0)
		elif kind == "maintenance":
			_tool_pivot.rotation.x = lerpf(_tool_pivot.rotation.x, 0.15 + sin(_time * 10.0) * 0.55 * _work_blend, clampf(delta * 10.0, 0.0, 1.0))
	if _carry_node != null and _carry_node.visible:
		_carry_node.rotation.y += delta * 1.6
		_carry_node.position.y = -0.39 + sin(_time * 3.2) * 0.02
	if _ant_ball != null:
		var pulse := 1.0 + 0.12 * sin(_time * 4.0 + float(robot_index))
		_ant_ball.scale = Vector3.ONE * pulse
	for i in range(_sparkles.size()):
		var sp := _sparkles[i]
		if _work_blend > 0.15:
			sp.visible = true
			var ph := _time * (2.2 + float(i) * 0.23) + float(i) * 1.7
			var ang := ph + float(i) * TAU / float(maxi(1, _sparkles.size()))
			var radius := 0.15 + 0.06 * float(i % 2)
			sp.position = Vector3(cos(ang) * radius, -0.15 + sin(ph * 1.6) * 0.10, -0.27 - 0.06 * cos(ph))
			sp.scale = Vector3.ONE * (0.35 + 0.65 * absf(sin(ph * 1.3)))
		else:
			sp.visible = false
