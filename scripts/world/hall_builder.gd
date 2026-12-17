class_name HallBuilder
extends RefCounted
## Builds the static hall "Halle 01" from MAP_SPEC.md procedurally:
## shell, floor, walls, ceiling, pillars, 77 rack bodies, trays, signs, lights,
## environment, control station, shop kiosk, tech niche, decor and collisions.
## Dynamic visuals live in WorldVisuals (scripts/world/world_visuals.gd).

const SHADER_DIR := "res://scripts/world/shaders/"

var _parent: Node3D
var _root: Node3D
var _info: Dictionary
var _unit_box: BoxMesh
var _unit_quad: QuadMesh
var _unit_cyl: CylinderMesh
var _mats: Dictionary = {}
var _glow_static: ShaderMaterial
var _rack_transforms: Dictionary = {}


func build(p_parent: Node3D) -> Dictionary:
	_parent = p_parent
	_root = Node3D.new()
	_root.name = "Static"
	_parent.add_child(_root)
	_info = {"root": _root, "fans": [], "glow_transforms": [], "glow_colors": [], "all_glow_xf": [], "all_glow_col": []}
	_init_assets()
	_build_environment()
	_build_floor()
	_build_walls()
	_build_ceiling()
	_build_pillars()
	_build_racks_static()
	_build_trays()
	_build_row_signs()
	_build_ceiling_letters()
	_build_floor_details()
	_build_wayfinding()
	_build_entrance()
	_build_control_station()
	_build_shop_kiosk()
	_build_tech_niche()
	_build_back_wall_details()
	_build_decor()
	_build_pile_area()
	_build_lights()
	_build_collision()
	# Static glowing geometry (glyphs, chips, docks, strings) as one MultiMesh.
	_add_mmi("StaticGlowDetails", _unit_quad, _glow_static, _info["all_glow_xf"], _info["all_glow_col"], _root, 1.0)
	_info.erase("all_glow_xf")
	_info.erase("all_glow_col")
	return _info


# ---------------------------------------------------------------------------
# Assets / helpers
# ---------------------------------------------------------------------------

func _init_assets() -> void:
	_unit_box = BoxMesh.new()
	_unit_box.size = Vector3.ONE
	_unit_quad = QuadMesh.new()
	_unit_quad.size = Vector2.ONE
	_unit_cyl = CylinderMesh.new()
	_unit_cyl.top_radius = 0.5
	_unit_cyl.bottom_radius = 0.5
	_unit_cyl.height = 1.0
	_unit_cyl.radial_segments = 12
	_unit_cyl.rings = 1
	_glow_static = ShaderMaterial.new()
	_glow_static.shader = load(SHADER_DIR + "glow_solid.gdshader")
	_glow_static.set_shader_parameter("energy", 1.0)


func _mat(key: String, color: Color, roughness: float = 0.7, metallic: float = 0.0, emission: Color = Color.BLACK, emission_energy: float = 0.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	_mats[key] = m
	return m


func _mat_emit(key: String, color: Color, energy: float) -> StandardMaterial3D:
	return _mat(key, color, 0.4, 0.0, color, energy)


func _bx(size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(rot).scaled(size), pos)


func _mx(pos: Vector3, scale: Vector3, rot: Vector3 = Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(rot).scaled(scale), pos)


func _add_mi(parent: Node, name: String, mesh: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, scale: Vector3 = Vector3.ONE, shadows: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scale
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_box(parent: Node, name: String, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, shadows: bool = false) -> MeshInstance3D:
	return _add_mi(parent, name, _unit_box, mat, pos, rot, size, shadows)


func _add_mmi(name: String, mesh: Mesh, mat: Material, transforms: Array, colors: Array = [], parent: Node = null, energy: float = 1.0, shadows: bool = false) -> MultiMeshInstance3D:
	if transforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i] as Transform3D)
		if not colors.is_empty() and i < colors.size():
			mm.set_instance_color(i, colors[i] as Color)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else _root).add_child(mmi)
	return mmi


func _label(parent: Node, text: String, pos: Vector3, font_size: int, pixel_size: float, color: Color, outline: int = 12, rot: Vector3 = Vector3.ZERO, name: String = "Label") -> Label3D:
	var l := Label3D.new()
	l.name = name
	l.text = text
	l.font_size = font_size
	l.pixel_size = pixel_size
	l.modulate = color
	l.outline_size = outline
	l.outline_modulate = Color(0.01, 0.015, 0.03, 0.95)
	l.shaded = false
	l.double_sided = false
	l.no_depth_test = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = pos
	l.rotation = rot
	parent.add_child(l)
	return l


func _push_glow(list_xf: Array, list_col: Array, xf: Transform3D, col: Color) -> void:
	list_xf.append(xf)
	list_col.append(col)
	_info["all_glow_xf"].append(xf)
	_info["all_glow_col"].append(col)


func _sign_local_xf(sign_pos: Vector3, local_pos: Vector3, scale: Vector3, back: bool) -> Transform3D:
	if back:
		return Transform3D(Basis.from_euler(Vector3(0, PI, 0)).scaled(scale), sign_pos + Vector3(-local_pos.x, local_pos.y, -local_pos.z))
	return Transform3D(Basis.IDENTITY.scaled(scale), sign_pos + local_pos)


# ---------------------------------------------------------------------------
# Environment, lighting
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = WorldPalette.bg
	env.background_energy_multiplier = 0.55
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#6e88bc")
	env.ambient_light_energy = 0.48
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.08
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_strength = 1.0
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.8
	env.ssao_power = 1.5
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.25
	env.fog_enabled = true
	env.fog_light_color = Color("#173052")
	env.fog_density = 0.0045
	env.fog_sky_affect = 0.4
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color("#a9c2ea")
	env.volumetric_fog_emission = Color("#10213a")
	env.volumetric_fog_emission_energy = 0.4
	env.volumetric_fog_length = 64.0
	env.volumetric_fog_ambient_inject = 0.2
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	_root.add_child(we)
	var probe := ReflectionProbe.new()
	probe.name = "HallReflectionProbe"
	probe.position = Vector3(0, 5.5, 0)
	probe.size = Vector3(52, 11, 40)
	probe.intensity = 0.8
	probe.max_distance = 80.0
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_root.add_child(probe)
	_info["environment"] = env
	_info["world_environment"] = we
	_info["reflection_probe"] = probe


func _build_lights() -> void:
	var lights := Node3D.new()
	lights.name = "Lights"
	_root.add_child(lights)
	_info["lights_node"] = lights
	# 1 shadow-casting cool key light.
	var dir := DirectionalLight3D.new()
	dir.name = "KeyLight"
	dir.rotation_degrees = Vector3(-55, -35, 0)
	dir.light_color = WorldPalette.cool
	dir.light_energy = 0.45
	dir.shadow_enabled = true
	dir.directional_shadow_max_distance = 60.0
	dir.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	lights.add_child(dir)
	_info["dir_light"] = dir

	# 20 row spots.
	var spots: Array = []
	for r in ConfigDB.rows:
		var row := str(r.get("id", "A"))
		var c := WorldLayout.row_center(row)
		var sp := SpotLight3D.new()
		sp.name = "RowSpot_" + row
		sp.light_color = WorldPalette.cool_light
		sp.light_energy = 1.1
		sp.spot_range = 8.5
		sp.spot_angle = 58.0
		sp.spot_attenuation = 1.0
		sp.shadow_enabled = false
		lights.add_child(sp)
		sp.look_at_from_position(Vector3(c.x, 6.8, c.z + 1.6), Vector3(c.x, 1.1, c.z), Vector3.UP)
		spots.append(sp)
	_info["spots"] = spots

	# 11 warm wall omnis.
	var warm: Array = []
	var warm_pos: Array[Vector3] = []
	for x in [-20.0, -10.0, 0.0, 10.0, 20.0]:
		warm_pos.append(Vector3(x, 4.0, -19.2))
	for z in [-9.0, 2.0, 12.0]:
		warm_pos.append(Vector3(-25.2, 4.0, z))
		warm_pos.append(Vector3(25.2, 4.0, z))
	for i in range(warm_pos.size()):
		var om := OmniLight3D.new()
		om.name = "WarmWall_%d" % i
		om.position = warm_pos[i]
		om.light_color = WorldPalette.warm
		om.light_energy = 1.3
		om.omni_range = 9.5
		om.omni_attenuation = 1.0
		om.shadow_enabled = false
		lights.add_child(om)
		warm.append(om)
	_info["warm_lights"] = warm

	# 3 pile glows + 1 bridge light = total 36 lights.
	var pile: Array = []
	var pile_defs := [
		[Vector3(0.0, 1.8, 10.2), Color("#ffe2b8"), 0.9, 7.0, "PileWarm"],
		[Vector3(-3.4, 1.4, 11.4), Color("#ff5bb0"), 0.65, 7.0, "PileMagenta"],
		[Vector3(3.4, 1.4, 11.4), Color("#4fdcff"), 0.65, 7.0, "PileCyan"],
	]
	for d in pile_defs:
		var om := OmniLight3D.new()
		om.name = str(d[4])
		om.position = d[0]
		om.light_color = d[1]
		om.light_energy = d[2]
		om.omni_range = d[3]
		om.shadow_enabled = false
		lights.add_child(om)
		pile.append(om)
	var bridge := OmniLight3D.new()
	bridge.name = "BridgeWarm"
	bridge.position = Vector3(0, 6.9, -10.5)
	bridge.light_color = Color("#ffb46a")
	bridge.light_energy = 0.9
	bridge.omni_range = 8.0
	bridge.shadow_enabled = false
	lights.add_child(bridge)
	_info["pile_lights"] = pile
	_info["bridge_light"] = bridge
	_info["base_pile_energies"] = [0.9, 0.65, 0.65]
	_info["base_warm_energies"] = [1.3, 1.3, 1.3, 1.3, 1.3, 1.3, 1.3, 1.3, 1.3, 1.3, 1.3]
	_info["base_ambient_energy"] = 0.48


# ---------------------------------------------------------------------------
# Floor, walls, ceiling
# ---------------------------------------------------------------------------

func _build_floor() -> void:
	var fm := ShaderMaterial.new()
	fm.shader = load(SHADER_DIR + "floor_grid.gdshader")
	var plane := PlaneMesh.new()
	plane.size = Vector2(52.0, 40.0)
	var floor_mi := _add_mi(_root, "Floor", plane, fm, Vector3(0, 0, 0))
	_info["floor"] = floor_mi

	# Grates in front and behind each row.
	var grate_back_xf: Array = []
	var grate_slat_xf: Array = []
	var grate_cross_xf: Array = []
	for r in ConfigDB.rows:
		var row := str(r.get("id", "A"))
		var c := WorldLayout.row_center(row)
		var width := WorldLayout.cluster_width(ConfigDB.get_rack_ids_in_row(row).size()) + 0.8
		for side in [1.0, -1.0]:
			var zc: float = c.z + side * 0.98
			grate_back_xf.append(_bx(Vector3(width, 0.014, 0.96), Vector3(c.x, 0.007, zc)))
			var count := int(floor((width - 0.10) / 0.105))
			for i in range(count):
				var x := c.x - width * 0.5 + 0.10 + float(i) * 0.105
				grate_slat_xf.append(_bx(Vector3(0.055, 0.022, 0.86), Vector3(x, 0.019, zc)))
			for j in range(3):
				grate_cross_xf.append(_bx(Vector3(width, 0.020, 0.04), Vector3(c.x, 0.015, zc - 0.30 + float(j) * 0.30)))
	_add_mmi("GrateBases", _unit_box, _mat("grate_base", Color("#0b1320"), 0.55, 0.3), grate_back_xf)
	_add_mmi("GrateSlats", _unit_box, _mat("grate", Color("#2e415e"), 0.42, 0.55), grate_slat_xf)
	_add_mmi("GrateCross", _unit_box, _mat("grate_cross", Color("#40557a"), 0.45, 0.45), grate_cross_xf)

	# Dark work-zone frame around the heap (0.8 m offset).
	var frame_col := Color("#26344d")
	var frame_xf: Array = []
	var x0 := -7.0
	var x1 := 7.0
	var z0 := 7.9
	var z1 := 14.1
	frame_xf.append(_bx(Vector3(14.0, 0.012, 0.055), Vector3(0, 0.012, z0)))
	frame_xf.append(_bx(Vector3(14.0, 0.012, 0.055), Vector3(0, 0.012, z1)))
	frame_xf.append(_bx(Vector3(0.055, 0.012, 6.2), Vector3(x0, 0.012, 11.0)))
	frame_xf.append(_bx(Vector3(0.055, 0.012, 6.2), Vector3(x1, 0.012, 11.0)))
	_add_mmi("HeapZoneFrame", _unit_box, _mat("heap_zone", frame_col, 0.4, 0.2), frame_xf)

	# White floor chevrons in the south forecourt and cross aisles.
	var chev_xf: Array = []
	var arrow_positions: Array = []
	for i in range(5):
		arrow_positions.append([Vector3(0.0, 0.0, 16.55 - float(i) * 0.55), 0.0])
	for b in [-11.5, -6.5, -1.5, 3.5]:
		arrow_positions.append([Vector3(5.2, 0.0, float(b)), -PI * 0.5])
		arrow_positions.append([Vector3(-5.2, 0.0, float(b)), PI * 0.5])
	for a in arrow_positions:
		var base: Vector3 = a[0]
		var yaw: float = a[1]
		var ang := 0.605
		for s in [-1.0, 1.0]:
			var local := Vector3(float(s) * 0.10, 0.0, 0.06)
			var wp := base + local.rotated(Vector3.UP, yaw)
			chev_xf.append(_mx(wp, Vector3(0.34, 0.012, 0.055), Vector3(0, yaw + float(s) * ang, 0)))
	_add_mmi("FloorChevrons", _unit_box, _mat_emit("chevron", Color("#c9d7ec"), 0.32), chev_xf)


func _build_walls() -> void:
	var wall_mat := _mat("wall", WorldPalette.wall_dark, 0.72, 0.14)
	# Walls sit outside the inner faces at +-26 / +-20.
	_add_box(_root, "WallNorth", Vector3(52.6, 11.0, 0.3), Vector3(0, 5.5, -20.15), wall_mat)
	_add_box(_root, "WallSouth", Vector3(52.6, 11.0, 0.3), Vector3(0, 5.5, 20.15), wall_mat)
	_add_box(_root, "WallWest", Vector3(0.3, 11.0, 40.3), Vector3(-26.15, 5.5, 0), wall_mat)
	_add_box(_root, "WallEast", Vector3(0.3, 11.0, 40.3), Vector3(26.15, 5.5, 0), wall_mat)

	# Panel seams (horizontal bands + vertical joints) inside the hall.
	var seam_xf: Array = []
	for y in [2.0, 4.0, 6.0, 8.0, 10.0]:
		seam_xf.append(_bx(Vector3(52.0, 0.04, 0.035), Vector3(0, float(y), -19.97)))
		seam_xf.append(_bx(Vector3(52.0, 0.04, 0.035), Vector3(0, float(y), 19.97)))
		seam_xf.append(_bx(Vector3(0.035, 0.04, 40.0), Vector3(-25.97, float(y), 0)))
		seam_xf.append(_bx(Vector3(0.035, 0.04, 40.0), Vector3(25.97, float(y), 0)))
	for x in range(-24, 25, 2):
		seam_xf.append(_bx(Vector3(0.04, 11.0, 0.035), Vector3(float(x), 5.5, -19.97)))
		seam_xf.append(_bx(Vector3(0.04, 11.0, 0.035), Vector3(float(x), 5.5, 19.97)))
	for z in range(-18, 19, 2):
		seam_xf.append(_bx(Vector3(0.035, 11.0, 0.04), Vector3(-25.97, 5.5, float(z))))
		seam_xf.append(_bx(Vector3(0.035, 11.0, 0.04), Vector3(25.97, 5.5, float(z))))
	_add_mmi("WallSeams", _unit_box, _mat("wall_seam", WorldPalette.wall_seam, 0.8, 0.1), seam_xf)

	# Baseboard + top trim.
	var base_mat := _mat("baseboard", Color("#0e1626"), 0.65, 0.2)
	_add_box(_root, "BaseboardN", Vector3(52.0, 0.5, 0.07), Vector3(0, 0.25, -19.96), base_mat)
	_add_box(_root, "BaseboardS", Vector3(52.0, 0.5, 0.07), Vector3(0, 0.25, 19.96), base_mat)
	_add_box(_root, "BaseboardW", Vector3(0.07, 0.5, 40.0), Vector3(-25.96, 0.25, 0), base_mat)
	_add_box(_root, "BaseboardE", Vector3(0.07, 0.5, 40.0), Vector3(25.96, 0.25, 0), base_mat)

	# Amber wall light band at y=4.25, with bright core.
	_info["wall_band_mat"] = _make_wall_band_material()
	var band_mat: ShaderMaterial = _info["wall_band_mat"]
	var core_mat := _mat_emit("band_core", WorldPalette.amber_core, 5.0)
	var band_defs := [
		[Vector3(51.7, 0.11, 0.05), Vector3(0, 4.25, -19.93)],
		[Vector3(0.05, 0.11, 39.7), Vector3(-25.93, 4.25, 0)],
		[Vector3(0.05, 0.11, 39.7), Vector3(25.93, 4.25, 0)],
		[Vector3(23.6, 0.11, 0.05), Vector3(-14.1, 4.25, 19.93)],
		[Vector3(23.6, 0.11, 0.05), Vector3(14.1, 4.25, 19.93)],
	]
	for i in range(band_defs.size()):
		var bd = band_defs[i]
		_add_box(_root, "WallBand_%d" % i, bd[0], bd[1], band_mat)
		var sz: Vector3 = bd[0]
		var pos: Vector3 = bd[1]
		if sz.x > sz.z:
			pos.z += 0.035 if pos.z < 0.0 else -0.035
		else:
			pos.x += 0.035 if pos.x < 0.0 else -0.035
		_add_box(_root, "WallBandCore_%d" % i, Vector3(maxf(sz.x * 0.999, 0.03), 0.04, maxf(sz.z, 0.03)), pos, core_mat)
	# Warm wash light cove panels under the band on the north wall.
	var wash_mat := _mat("wall_wash", Color("#3a2a36"), 0.7, 0.0)
	_add_box(_root, "NorthTechPanel", Vector3(16.0, 2.6, 0.10), Vector3(14.0, 2.6, -19.92), wash_mat)
	_add_box(_root, "NorthTechPanel2", Vector3(9.0, 3.2, 0.10), Vector3(-18.5, 2.9, -19.92), wash_mat)
	_info["door_light_mat"] = _mat_emit("door_mint", WorldPalette.mint, 2.0)


func _make_wall_band_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_DIR + "wall_band.gdshader")
	m.set_shader_parameter("energy", 4.0)
	m.set_shader_parameter("online_mix", 0.0)
	return m


func _build_ceiling() -> void:
	var ceil_mat := _mat("ceiling", Color("#0b1424"), 0.8, 0.1)
	_add_box(_root, "CeilingSlab", Vector3(52.6, 0.3, 40.6), Vector3(0, 11.15, 0), ceil_mat)

	# Roof trusses at z = -18, -13, ..., 17.
	var chord_xf: Array = []
	var web_xf: Array = []
	var diag_xf: Array = []
	for z in [-18.0, -13.0, -8.0, -3.0, 2.0, 7.0, 12.0, 17.0]:
		chord_xf.append(_bx(Vector3(51.8, 0.14, 0.16), Vector3(0, 10.72, z)))
		chord_xf.append(_bx(Vector3(51.8, 0.16, 0.16), Vector3(0, 10.22, z)))
		for x in range(-25, 26, 3):
			web_xf.append(_bx(Vector3(0.07, 0.48, 0.07), Vector3(float(x), 10.47, z)))
		for x in range(-24, 25, 3):
			diag_xf.append(_bx(Vector3(0.06, 0.62, 0.06), Vector3(float(x) + 0.5, 10.47, z), Vector3(0, 0, 0.82)))
			diag_xf.append(_bx(Vector3(0.06, 0.62, 0.06), Vector3(float(x) + 2.0, 10.47, z), Vector3(0, 0, -0.82)))
	for x in [-13.0, 13.0]:
		chord_xf.append(_bx(Vector3(0.22, 0.25, 39.6), Vector3(x, 10.5, 0)))
	_add_mmi("TrussChords", _unit_box, _mat("truss_dark", Color("#1f2f49"), 0.55, 0.45), chord_xf)
	_add_mmi("TrussWebs", _unit_box, _mat("truss_edge", Color("#334a6a"), 0.5, 0.45), web_xf)
	_add_mmi("TrussDiagonals", _unit_box, _mat("truss_diag", Color("#2b405f"), 0.55, 0.4), diag_xf)

	# Catwalk along north, east, west walls (top surface y=7.40).
	var deck_mat := _mat("catwalk_deck", Color("#1a2436"), 0.55, 0.5)
	var rail_mat := _mat("catwalk_rail", Color("#3b506e"), 0.4, 0.65)
	_add_box(_root, "CatwalkNorthDeck", Vector3(51.2, 0.12, 1.2), Vector3(0, 7.34, -19.3), deck_mat)
	_add_box(_root, "CatwalkWestDeck", Vector3(1.2, 0.12, 37.0), Vector3(-25.3, 7.34, -0.1), deck_mat)
	_add_box(_root, "CatwalkEastDeck", Vector3(1.2, 0.12, 37.0), Vector3(25.3, 7.34, -0.1), deck_mat)
	# Cross bridge (top y=7.55) at z=-10.5.
	_add_box(_root, "BridgeDeck", Vector3(49.4, 0.12, 1.3), Vector3(0, 7.49, -10.5), deck_mat)
	_add_box(_root, "BridgeBeam", Vector3(49.4, 0.16, 0.12), Vector3(0, 7.30, -9.85), deck_mat)
	_add_box(_root, "BridgeBeam2", Vector3(49.4, 0.16, 0.12), Vector3(0, 7.30, -11.15), deck_mat)

	var rails: Array = []
	var posts: Array = []
	# North inner railing at z=-18.72.
	rails.append(_bx(Vector3(50.6, 0.055, 0.055), Vector3(0, 8.42, -18.72)))
	rails.append(_bx(Vector3(50.6, 0.04, 0.04), Vector3(0, 7.92, -18.72)))
	for x in range(-25, 26, 2):
		posts.append(_bx(Vector3(0.055, 1.0, 0.055), Vector3(float(x), 7.90, -18.72)))
	# West/East inner railings.
	for side in [-1.0, 1.0]:
		var x: float = 24.72 * side
		rails.append(_bx(Vector3(0.055, 0.055, 35.8), Vector3(x, 8.42, 0.1)))
		rails.append(_bx(Vector3(0.04, 0.04, 35.8), Vector3(x, 7.92, 0.1)))
		for z in range(-17, 19, 2):
			posts.append(_bx(Vector3(0.055, 1.0, 0.055), Vector3(x, 7.90, float(z))))
	# Bridge railings both sides, posts every ~2.5 m.
	for side in [-1.0, 1.0]:
		var z: float = -10.5 + 0.66 * side
		rails.append(_bx(Vector3(49.4, 0.055, 0.055), Vector3(0, 8.55, z)))
		rails.append(_bx(Vector3(49.4, 0.04, 0.04), Vector3(0, 8.05, z)))
		for x in range(-24, 25, 3):
			posts.append(_bx(Vector3(0.055, 1.0, 0.055), Vector3(float(x), 8.04, z)))
	_add_mmi("CatwalkRails", _unit_box, rail_mat, rails)
	_add_mmi("CatwalkPosts", _unit_box, rail_mat, posts)

	# 3 warm mini light fixtures on the bridge (emissive, no extra real lights).
	for x in [-12.0, 0.0, 12.0]:
		_add_box(_root, "BridgeFixture", Vector3(0.42, 0.08, 0.16), Vector3(x, 7.28, -10.5), _mat_emit("bridge_fixture", WorldPalette.warm, 3.0))

	# Pipes under the ceiling.
	var pipe_mat := _mat("pipe", Color("#162133"), 0.45, 0.6)
	var pipe_defs := [
		[Vector3(0, 9.45, -16.5), Vector3(0, 0, PI * 0.5), 0.36, 50.0],
		[Vector3(0, 9.85, -7.5), Vector3(0, 0, PI * 0.5), 0.24, 50.0],
		[Vector3(0, 9.25, 3.0), Vector3(0, 0, PI * 0.5), 0.42, 50.0],
		[Vector3(-19.5, 9.6, 0), Vector3(PI * 0.5, 0, 0), 0.30, 38.0],
		[Vector3(19.5, 9.5, 0), Vector3(PI * 0.5, 0, 0), 0.34, 38.0],
		[Vector3(7.0, 9.95, 0), Vector3(PI * 0.5, 0, 0), 0.20, 38.0],
	]
	for i in range(pipe_defs.size()):
		var d = pipe_defs[i]
		_add_mi(_root, "Pipe_%d" % i, _unit_cyl, pipe_mat, d[0], d[1], Vector3(float(d[2]) * 2.0, float(d[3]), float(d[2]) * 2.0))

	# Decorative hanging cable loops (upper zone only, lowest y >= 5.6).
	var loop_xf: Array = []
	var loop_col: Array = []
	var hues := ["A", "D", "G", "J", "K", "M", "P", "Q", "S", "T", "F", "B"]
	var anchors := [
		[-22.8, -14.0, 2.6], [-21.5, -3.0, 2.2], [-22.4, 6.5, 2.8], [22.6, -13.0, 2.6],
		[21.8, -2.8, 2.4], [22.2, 7.0, 2.8], [-13.5, -16.5, 2.0], [13.5, -16.5, 2.0],
	]
	var segs := 16
	for li in range(anchors.size()):
		var a = anchors[li]
		var ax: float = float(a[0])
		var az: float = float(a[1])
		var span: float = float(a[2])
		for strand in range(3):
			var col := ConfigDB.get_color_for_row(hues[(li * 3 + strand) % hues.size()])
			var sag := 2.7 + float((li + strand) % 3) * 0.45
			var off := (float(strand) - 1.0) * 0.34
			var p0 := Vector3(ax + off, 10.0, az - span * 0.5)
			var p1 := Vector3(ax + off, 10.0, az + span * 0.5)
			var prev := p0
			for s in range(1, segs + 1):
				var t := float(s) / float(segs)
				var p := p0.lerp(p1, t) + Vector3(0, -sag * sin(PI * t), 0)
				var mid := (prev + p) * 0.5
				var dir := (p - prev)
				var length := dir.length()
				if length > 0.001:
					var up := dir / length
					var xaxis := up.cross(Vector3(0, 0, 1))
					if xaxis.length() < 0.01:
						xaxis = up.cross(Vector3(1, 0, 0))
					xaxis = xaxis.normalized()
					var zaxis := xaxis.cross(up).normalized()
					var b := Basis(xaxis, up, zaxis).scaled(Vector3(0.065, length * 1.06, 0.065))
					loop_xf.append(Transform3D(b, mid))
					loop_col.append(WorldPalette.with_energy(col, 1.9))
				prev = p
	_info["loop_mmi"] = _add_mmi("DecoCableLoops", _unit_cyl, _glow_static, loop_xf, loop_col, _root, 1.65)
	_info["loop_count"] = loop_xf.size()


func _build_pillars() -> void:
	var shaft_xf: Array = []
	var base_xf: Array = []
	var ring_xf: Array = []
	var base_mat := _mat("pillar", WorldPalette.pillar, 0.55, 0.28)
	var dark_mat := _mat("pillar_base", Color("#1b2840"), 0.6, 0.3)
	var ring_mat := _mat_emit("pillar_ring", Color("#ff9a3d"), 2.5)
	for p in [Vector2(-23.8, -13.5), Vector2(23.8, -13.5), Vector2(-23.8, 3.5), Vector2(23.8, 3.5)]:
		shaft_xf.append(_mx(Vector3(p.x, 5.5, p.y), Vector3(1.10, 11.0, 1.10)))
		base_xf.append(_mx(Vector3(p.x, 0.25, p.y), Vector3(1.38, 0.5, 1.38)))
		ring_xf.append(_mx(Vector3(p.x, 5.4, p.y), Vector3(1.20, 0.13, 1.20)))
	_add_mmi("PillarShafts", _unit_cyl, base_mat, shaft_xf, [], _root, 1.0, true)
	_add_mmi("PillarBases", _unit_cyl, dark_mat, base_xf)
	_add_mmi("PillarRings", _unit_cyl, ring_mat, ring_xf)


# ---------------------------------------------------------------------------
# Racks (static geometry via MultiMeshes)
# ---------------------------------------------------------------------------

func _build_racks_static() -> void:
	var body_xf: Array = []
	var plinth_xf: Array = []
	var front_xf: Array = []
	var cap_xf: Array = []
	var trim_xf: Array = []
	var vent_xf: Array = []
	var plate_xf: Array = []
	var sign_panel_xf: Array = []
	var sign_chip_xf: Array = []
	var bezel_xf: Array = []
	var socket_xf: Array = []

	for d in ConfigDB.rack_defs:
		var rack_id := str(d.get("id", ""))
		var rt := WorldLayout.rack_transform(rack_id)
		_rack_transforms[rack_id] = rt
		var x := rt.origin.x
		var z := rt.origin.z
		var row := str(d.get("row", "A"))
		var col := ConfigDB.get_color_for_row(row)
		body_xf.append(_bx(Vector3(1.15, 2.20, 0.95), Vector3(x, 1.10, z)))
		plinth_xf.append(_bx(Vector3(1.17, 0.06, 0.97), Vector3(x, 0.03, z)))
		front_xf.append(_bx(Vector3(1.04, 2.06, 0.03), Vector3(x, 1.10, z + 0.478)))
		cap_xf.append(_bx(Vector3(1.17, 0.05, 0.97), Vector3(x, 2.185, z)))
		trim_xf.append(_bx(Vector3(0.055, 2.04, 0.03), Vector3(x - 0.505, 1.10, z + 0.492)))
		trim_xf.append(_bx(Vector3(0.055, 2.04, 0.03), Vector3(x + 0.505, 1.10, z + 0.492)))
		for i in range(7):
			vent_xf.append(_bx(Vector3(0.78, 0.034, 0.018), Vector3(x, 0.25 + float(i) * 0.09, z + 0.495)))
		plate_xf.append(_bx(Vector3(0.84, 0.84, 0.012), Vector3(x, 1.46, z + 0.497)))
		sign_panel_xf.append(_bx(Vector3(0.68, 0.34, 0.024), Vector3(x, 2.0, z + 0.49)))

		# Rack ID label.
		_label(_root, rack_id, Vector3(x - 0.06, 2.035, z + 0.507), 68, 0.0029, WorldPalette.sign_white, 12, Vector3.ZERO, "RackID_" + rack_id)

		# Marking glyph next to the ID.
		var gy := 2.03
		var gz := z + 0.505
		var gcol := Color(col.r, col.g, col.b).lerp(WorldPalette.sign_white, 0.65)
		gcol = WorldPalette.with_energy(gcol, 2.0)
		var sub := str(d.get("sub", "A"))
		match sub:
			"A":
				_push_glow([], [], _mx(Vector3(x + 0.235, gy, gz), Vector3(0.10, 0.10, 1.0)), WorldPalette.with_energy(col, 1.5))
			"B":
				_push_glow([], [], _mx(Vector3(x + 0.235, gy, gz), Vector3(0.032, 0.15, 1.0)), gcol)
			"C":
				_push_glow([], [], _mx(Vector3(x + 0.203, gy, gz), Vector3(0.030, 0.15, 1.0)), gcol)
				_push_glow([], [], _mx(Vector3(x + 0.267, gy, gz), Vector3(0.030, 0.15, 1.0)), gcol)
			_:
				var dots := [Vector2(0, 0), Vector2(0, 0.062), Vector2(0, -0.062), Vector2(-0.062, 0), Vector2(0.062, 0)]
				for dd in dots:
					_push_glow([], [], _mx(Vector3(x + 0.235 + dd.x, gy + dd.y, gz), Vector3(0.032, 0.032, 1.0)), gcol)

		# Port bezels / sockets (static).
		var n_ports := int(d.get("ports", 0))
		for i in range(n_ports):
			var lx := -0.24 if i % 2 == 0 else 0.24
			var ly := 1.16 + float(int(i / 2)) * 0.125
			bezel_xf.append(_mx(Vector3(x + lx, ly, z + 0.497), Vector3(0.068, 0.016, 0.068), Vector3(PI * 0.5, 0, 0)))
			socket_xf.append(_mx(Vector3(x + lx, ly, z + 0.499), Vector3(0.044, 0.018, 0.044), Vector3(PI * 0.5, 0, 0)))

	_add_mmi("RackBodies", _unit_box, _mat("rack_body", WorldPalette.rack_body, 0.58, 0.28), body_xf, [], _root, 1.0, true)
	_add_mmi("RackPlinths", _unit_box, _mat("rack_plinth", Color("#0c1320"), 0.62, 0.3), plinth_xf)
	_add_mmi("RackFronts", _unit_box, _mat("rack_front", WorldPalette.rack_front, 0.55, 0.3), front_xf)
	_add_mmi("RackCaps", _unit_box, _mat("rack_cap", Color("#2c3e5e"), 0.5, 0.35), cap_xf)
	_add_mmi("RackTrim", _unit_box, _mat("rack_edge", WorldPalette.rack_edge, 0.45, 0.5), trim_xf)
	_add_mmi("RackVents", _unit_box, _mat("rack_vent", Color("#0a111c"), 0.7, 0.25), vent_xf)
	_add_mmi("RackPortPlates", _unit_box, _mat("rack_plate", Color("#0a1220"), 0.5, 0.35), plate_xf)
	_add_mmi("RackSignPanels", _unit_box, _mat("rack_sign", Color("#080e18"), 0.5, 0.25), sign_panel_xf)
	_add_mmi("RackPortBezels", _unit_cyl, _mat("port_bezel", Color("#3a4e70"), 0.4, 0.6), bezel_xf)
	_add_mmi("RackPortSockets", _unit_cyl, _mat("port_socket", Color("#05090f"), 0.6, 0.2), socket_xf)


# ---------------------------------------------------------------------------
# Trays, row signs, ceiling letters, floor labels
# ---------------------------------------------------------------------------

func _build_trays() -> void:
	var rails: Array = []
	var rungs: Array = []
	var rods: Array = []
	for r in ConfigDB.rows:
		var row := str(r.get("id", "A"))
		var c := WorldLayout.tray_center(row)
		var length := WorldLayout.tray_length(row)
		for side in [-1.0, 1.0]:
			rails.append(_bx(Vector3(length, 0.10, 0.06), Vector3(c.x, WorldLayout.TRAY_Y, c.z + float(side) * 0.26)))
		var n_rungs := int(floor(length / 0.35))
		for i in range(n_rungs + 1):
			var x := c.x - length * 0.5 + 0.10 + float(i) * ((length - 0.20) / float(maxi(1, n_rungs)))
			rungs.append(_bx(Vector3(0.06, 0.045, 0.52), Vector3(x, WorldLayout.TRAY_Y - 0.04, c.z)))
		for sx in [-0.36, -0.12, 0.12, 0.36]:
			var rx: float = c.x + length * sx
			var h := 10.22 - (WorldLayout.TRAY_Y + 0.05)
			rods.append(_mx(Vector3(rx, WorldLayout.TRAY_Y + 0.05 + h * 0.5, c.z), Vector3(0.032, h, 0.032)))
	_add_mmi("TrayRails", _unit_box, _mat("tray_rail", WorldPalette.tray_a, 0.45, 0.55), rails)
	_add_mmi("TrayRungs", _unit_box, _mat("tray_rung", WorldPalette.tray_b, 0.5, 0.5), rungs)
	_add_mmi("TrayHangers", _unit_cyl, _mat("tray_hanger", Color("#263a57"), 0.5, 0.5), rods)


func _build_row_signs() -> void:
	var rods: Array = []
	var chip_panels: Array = []
	var sign_root := Node3D.new()
	sign_root.name = "RowSigns"
	_root.add_child(sign_root)
	for r in ConfigDB.rows:
		var row := str(r.get("id", "A"))
		var row_ids := ConfigDB.get_rack_ids_in_row(row)
		var c := WorldLayout.row_center(row)
		var pos := WorldLayout.row_sign_position(row)
		var col := ConfigDB.get_color_for_row(row)
		var sr := Node3D.new()
		sr.name = "RowSign_" + row
		sr.position = pos
		sign_root.add_child(sr)
		# Plate (1.90 x 1.15 x 0.08).
		_add_box(sr, "Plate", Vector3(1.90, 1.15, 0.08), Vector3.ZERO, _mat("row_sign_plate", Color("#080d17"), 0.5, 0.3))
		# Hanging rods.
		for sx in [-0.78, 0.78]:
			var top_y := 10.25
			var bottom_y := pos.y + 0.575
			var h := top_y - bottom_y
			rods.append(_mx(Vector3(pos.x + float(sx), bottom_y + h * 0.5, pos.z), Vector3(0.036, h, 0.036)))
		# Front + back readable content.
		for back in [false, true]:
			var holder: Node3D = sr
			var zsign := 1.0
			if back:
				var bh := Node3D.new()
				bh.name = "BackFace"
				bh.rotation = Vector3(0, PI, 0)
				sr.add_child(bh)
				holder = bh
			var lcol := WorldPalette.with_energy(col.lerp(WorldPalette.sign_white, 0.35), 1.45)
			_label(holder, row, Vector3(-0.50, 0.19, 0.046), 200, 0.0028, lcol, 18, Vector3.ZERO, "BigLetter")
			var range_txt := "%s-%s" % [row_ids[0], row_ids[row_ids.size() - 1]] if row_ids.size() > 1 else str(row_ids[0])
			_label(holder, "REIHE %s\n%s" % [row, range_txt], Vector3(-0.50, -0.34, 0.046), 48, 0.0027, WorldPalette.sign_white, 10, Vector3.ZERO, "RowInfo")
			# Underline in row color below the big letter.
			_push_glow([], [], _sign_local_xf(pos, Vector3(-0.52, -0.105, 0.050), Vector3(0.74, 0.028, 1.0), back), WorldPalette.with_energy(col, 1.8))
			# Marking chips on the right side. Panels are 0.016 thick, glyphs sit in front.
			var n := row_ids.size()
			for j in range(n):
				var sub := str(ConfigDB.get_sub_of_rack(row_ids[j]))
				var cy := 0.42 - float(j) * (0.84 / float(maxi(1, n - 1))) if n > 1 else 0.0
				var chip_local := Vector3(0.60, cy, 0.050)
				chip_panels.append(_sign_local_xf(pos, chip_local, Vector3(0.50, 0.21, 0.016), back))
				_push_glow([], [], _sign_local_xf(pos, Vector3(0.60, cy - 0.068, 0.061), Vector3(0.42, 0.020, 1.0), back), WorldPalette.with_energy(col, 1.6))
				var gcol := WorldPalette.with_energy(col.lerp(WorldPalette.sign_white, 0.65), 2.1)
				match sub:
					"A":
						_push_glow([], [], _sign_local_xf(pos, Vector3(0.66, cy + 0.012, 0.062), Vector3(0.085, 0.085, 1.0), back), WorldPalette.with_energy(col, 1.7))
					"B":
						_push_glow([], [], _sign_local_xf(pos, Vector3(0.66, cy + 0.012, 0.062), Vector3(0.028, 0.125, 1.0), back), gcol)
					"C":
						_push_glow([], [], _sign_local_xf(pos, Vector3(0.634, cy + 0.012, 0.062), Vector3(0.026, 0.125, 1.0), back), gcol)
						_push_glow([], [], _sign_local_xf(pos, Vector3(0.686, cy + 0.012, 0.062), Vector3(0.026, 0.125, 1.0), back), gcol)
					_:
						for dd in [Vector2(0, 0), Vector2(0, 0.052), Vector2(0, -0.052), Vector2(-0.052, 0), Vector2(0.052, 0)]:
							_push_glow([], [], _sign_local_xf(pos, Vector3(0.66 + dd.x, cy + 0.012 + dd.y, 0.062), Vector3(0.026, 0.026, 1.0), back), gcol)
	_add_mmi("RowSignRods", _unit_cyl, _mat("sign_rod", Color("#324861"), 0.45, 0.55), rods)
	_add_mmi("RowSignChipPanels", _unit_box, _mat("chip_panel", Color("#121c30"), 0.5, 0.3), chip_panels)


func _build_ceiling_letters() -> void:
	var parent := Node3D.new()
	parent.name = "CeilingLetters"
	_root.add_child(parent)
	for r in ConfigDB.rows:
		var row := str(r.get("id", "A"))
		var c := WorldLayout.row_center(row)
		var col := ConfigDB.get_color_for_row(row)
		var y := WorldLayout.CEILING_LETTER_Y
		var z := c.z - 0.2
		var lcol := WorldPalette.with_energy(col.lerp(WorldPalette.sign_white, 0.25), 2.1)
		_label(parent, row, Vector3(c.x, y, z + 0.025), 230, 0.0098, lcol, 22, Vector3(0, 0, 0), "CeilFront_" + row)
		_label(parent, row, Vector3(c.x, y, z - 0.025), 230, 0.0098, lcol, 22, Vector3(0, PI, 0), "CeilBack_" + row)


func _build_floor_details() -> void:
	var strip_xf: Array = []
	var strip_col: Array = []
	var parent := Node3D.new()
	parent.name = "FloorLabels"
	_root.add_child(parent)
	for r in ConfigDB.rows:
		var row := str(r.get("id", "A"))
		var row_ids := ConfigDB.get_rack_ids_in_row(row)
		var c := WorldLayout.row_center(row)
		var col := ConfigDB.get_color_for_row(row)
		var width := WorldLayout.cluster_width(row_ids.size()) + 1.2
		strip_xf.append(_mx(Vector3(c.x, 0.010, c.z + 1.82), Vector3(width, 0.012, 0.14)))
		strip_col.append(WorldPalette.with_energy(col, 1.25))
		var range_txt := "%s-%s" % [row_ids[0], row_ids[row_ids.size() - 1]] if row_ids.size() > 1 else str(row_ids[0])
		_label(parent, "REIHE %s  ·  %s" % [row, range_txt], Vector3(c.x, 0.030, c.z + 2.36), 54, 0.0030, col.lerp(WorldPalette.sign_white, 0.55), 14, Vector3(-PI * 0.5, 0, 0), "FloorLabel_" + row)
	_add_mmi("RowFloorStrips", _unit_box, _glow_static, strip_xf, strip_col, _root, 1.0)


func _build_wayfinding() -> void:
	var boards := [
		[Vector3(-11.8, 5.4, 15.5), "GANG 1   A · E · I · M · Q\nGANG 2   B · F · J · N · R"],
		[Vector3(11.8, 5.4, 15.5), "GANG 3   C · G · K · O · S\nGANG 4   D · H · L · P · T"],
	]
	var rods: Array = []
	for b in boards:
		var pos: Vector3 = b[0]
		var text: String = b[1]
		var br := Node3D.new()
		br.position = pos
		_root.add_child(br)
		_add_box(br, "Board", Vector3(4.6, 1.55, 0.08), Vector3.ZERO, _mat("way_board", Color("#0a111e"), 0.5, 0.3))
		_add_box(br, "BoardTop", Vector3(4.66, 0.05, 0.10), Vector3(0, 0.80, 0), _mat_emit("way_strip", WorldPalette.amber, 1.6))
		for sx in [-1.9, 1.9]:
			var top_y := 10.25
			var bottom_y := pos.y + 0.775
			var h := top_y - bottom_y
			rods.append(_mx(Vector3(pos.x + float(sx), bottom_y + h * 0.5, pos.z), Vector3(0.04, h, 0.04)))
		_label(br, text, Vector3(0, 0.02, 0.046), 64, 0.0031, Color("#e7f1ff"), 12, Vector3.ZERO, "WayFront")
		var bh := Node3D.new()
		bh.rotation = Vector3(0, PI, 0)
		br.add_child(bh)
		_label(bh, text, Vector3(0, 0.02, 0.046), 64, 0.0031, Color("#e7f1ff"), 12, Vector3.ZERO, "WayBack")
	_add_mmi("WayfindingRods", _unit_cyl, _mat("way_rod", Color("#324861"), 0.45, 0.55), rods)


# ---------------------------------------------------------------------------
# Entrance, control station, shop, tech niche, back wall
# ---------------------------------------------------------------------------

func _build_entrance() -> void:
	var ent := Node3D.new()
	ent.name = "Entrance"
	ent.position = Vector3(0, 0, 19.90)
	_root.add_child(ent)
	var frame_mat := _mat("door_frame", Color("#26344d"), 0.5, 0.35)
	var leaf_mat := _mat("door_leaf", Color("#1e2a40"), 0.45, 0.4)
	_add_box(ent, "DoorFrameTop", Vector3(4.0, 0.25, 0.18), Vector3(0, 3.33, 0), frame_mat)
	_add_box(ent, "DoorFrameL", Vector3(0.22, 3.25, 0.18), Vector3(-1.91, 1.62, 0), frame_mat)
	_add_box(ent, "DoorFrameR", Vector3(0.22, 3.25, 0.18), Vector3(1.91, 1.62, 0), frame_mat)
	_add_box(ent, "DoorLeafL", Vector3(1.72, 3.08, 0.10), Vector3(-0.88, 1.54, -0.02), leaf_mat)
	_add_box(ent, "DoorLeafR", Vector3(1.72, 3.08, 0.10), Vector3(0.88, 1.54, -0.02), leaf_mat)
	_add_box(ent, "DoorHandleL", Vector3(0.05, 0.55, 0.08), Vector3(-0.16, 1.35, -0.09), _mat("door_handle", WorldPalette.rack_edge, 0.3, 0.75))
	_add_box(ent, "DoorHandleR", Vector3(0.05, 0.55, 0.08), Vector3(0.16, 1.35, -0.09), _mat("door_handle", WorldPalette.rack_edge, 0.3, 0.75))
	var mint_mat: StandardMaterial3D = _info["door_light_mat"]
	_add_box(ent, "DoorSlitCenter", Vector3(0.055, 3.08, 0.05), Vector3(0.0, 1.54, -0.085), mint_mat)
	_add_box(ent, "DoorSlitL", Vector3(0.035, 3.08, 0.05), Vector3(-1.78, 1.54, -0.085), mint_mat)
	_add_box(ent, "DoorSlitR", Vector3(0.035, 3.08, 0.05), Vector3(1.78, 1.54, -0.085), mint_mat)
	_add_box(ent, "DoorThreshold", Vector3(3.9, 0.035, 0.5), Vector3(0, 0.02, -0.25), _mat_emit("threshold_mint", WorldPalette.mint, 0.8))
	_label(ent, "HALLE 01", Vector3(0, 3.72, 0.04), 120, 0.0030, WorldPalette.with_energy(WorldPalette.mint, 1.6), 14, Vector3(0, PI, 0), "HallSign")
	# Side posters / small light panels flanking the door.
	for side in [-1.0, 1.0]:
		_add_box(ent, "DoorPoster", Vector3(0.9, 1.4, 0.06), Vector3(float(side) * 2.65, 1.9, -0.02), _mat("poster", Color("#101b30"), 0.5, 0.2))
		_add_box(ent, "DoorPosterLine", Vector3(0.62, 0.05, 0.03), Vector3(float(side) * 2.65, 2.25, -0.06), _mat_emit("poster_line", WorldPalette.amber if side < 0 else WorldPalette.mint, 1.2))


func _build_control_station() -> void:
	var cs := Node3D.new()
	cs.name = "ControlStation"
	_root.add_child(cs)
	var panel_mat := _mat("display_glass", Color("#060b14"), 0.25, 0.4, Color("#0b2038"), 0.4)
	_add_box(cs, "WallDisplay", Vector3(6.4, 2.6, 0.10), Vector3(-10.0, 2.9, 19.82), panel_mat)
	var frame_mat := _mat("display_frame", WorldPalette.pillar, 0.45, 0.5)
	_add_box(cs, "DisplayFrameTop", Vector3(6.56, 0.10, 0.12), Vector3(-10.0, 4.25, 19.76), frame_mat)
	_add_box(cs, "DisplayFrameBottom", Vector3(6.56, 0.10, 0.12), Vector3(-10.0, 1.55, 19.76), frame_mat)
	_add_box(cs, "DisplayFrameL", Vector3(0.10, 2.6, 0.12), Vector3(-13.24, 2.9, 19.76), frame_mat)
	_add_box(cs, "DisplayFrameR", Vector3(0.10, 2.6, 0.12), Vector3(-6.76, 2.9, 19.76), frame_mat)
	# Display dot matrix (subtle).
	var dots_xf: Array = []
	var dots_col: Array = []
	for gy in range(7):
		for gx in range(25):
			dots_xf.append(_mx(Vector3(-12.75 + float(gx) * 0.23, 2.28 + float(gy) * 0.22, 19.758), Vector3(0.028, 0.028, 1.0)))
			dots_col.append(Color(0.22, 0.45, 0.65, 0.40))
	_add_mmi("DisplayDots", _unit_quad, _glow_static, dots_xf, dots_col, cs, 1.0, false)
	# Progress track + fill.
	_add_box(cs, "DisplayBarTrack", Vector3(4.5, 0.12, 0.03), Vector3(-10.0, 2.0, 19.752), _mat("bar_track", Color("#12243a"), 0.5, 0.2))
	var fill := MeshInstance3D.new()
	fill.name = "DisplayFill"
	fill.mesh = _unit_box
	fill.material_override = _mat_emit("display_fill", WorldPalette.mint, 2.8)
	fill.position = Vector3(-12.2, 2.0, 19.735)
	fill.scale = Vector3(0.001, 0.085, 0.03)
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cs.add_child(fill)
	_info["display_fill"] = fill
	var dl := _label(cs, "0 %", Vector3(-10.0, 3.16, 19.73), 180, 0.0033, WorldPalette.with_energy(WorldPalette.cool_light, 1.5), 16, Vector3(0, PI, 0), "DisplayPercent")
	_info["display_label"] = dl
	_label(cs, "HALLENSTATUS", Vector3(-10.0, 3.86, 19.73), 52, 0.0030, Color("#9fc4e8"), 10, Vector3(0, PI, 0), "DisplayTitle")
	# Console desk + 3 monitors + chair.
	var desk_mat := _mat("desk", Color("#1a2436"), 0.5, 0.4)
	var top_mat := _mat("desk_top", Color("#24324a"), 0.4, 0.45)
	_add_box(cs, "DeskTop", Vector3(5.6, 0.10, 0.86), Vector3(-10.0, 1.02, 18.95), top_mat, Vector3.ZERO, true)
	_add_box(cs, "DeskBase", Vector3(5.2, 0.96, 0.16), Vector3(-10.0, 0.50, 19.25), desk_mat)
	_add_box(cs, "DeskLegL", Vector3(0.18, 1.0, 0.72), Vector3(-12.65, 0.50, 18.95), desk_mat)
	_add_box(cs, "DeskLegR", Vector3(0.18, 1.0, 0.72), Vector3(-7.35, 0.50, 18.95), desk_mat)
	var mon_cols := [Color("#2e86ab"), Color("#4ff0c8"), Color("#ffb23f")]
	for i in range(3):
		var mx := -11.25 + float(i) * 1.25
		var mr := Node3D.new()
		mr.position = Vector3(mx, 1.38, 18.92)
		mr.rotation = Vector3(0, PI, 0)
		cs.add_child(mr)
		_add_box(mr, "MonitorFrame", Vector3(0.92, 0.56, 0.06), Vector3.ZERO, desk_mat)
		_add_box(mr, "MonitorScreen", Vector3(0.82, 0.46, 0.02), Vector3(0, 0, 0.036), _mat_emit("monitor_%d" % i, mon_cols[i], 1.5))
		_add_box(mr, "MonitorStand", Vector3(0.10, 0.20, 0.08), Vector3(0, -0.36, -0.02), desk_mat)
	_add_box(cs, "DeskChairSeat", Vector3(0.6, 0.10, 0.6), Vector3(-10.0, 0.55, 19.35), _mat("chair", Color("#2a3a56"), 0.7, 0.15))
	_add_box(cs, "DeskChairBack", Vector3(0.6, 0.8, 0.10), Vector3(-10.0, 1.0, 19.62), _mat("chair", Color("#2a3a56"), 0.7, 0.15))
	_add_box(cs, "DeskChairPost", Vector3(0.10, 0.55, 0.10), Vector3(-10.0, 0.27, 19.35), desk_mat)
	# Small coffee / accessory boxes on desk.
	_add_box(cs, "DeskMug", Vector3(0.11, 0.14, 0.11), Vector3(-8.15, 1.14, 18.86), _mat_emit("mug", WorldPalette.mint, 0.7))
	_add_box(cs, "DeskKeyboard", Vector3(0.9, 0.035, 0.28), Vector3(-9.8, 1.08, 18.78), _mat("keyboard", Color("#0d1727"), 0.6, 0.2))


func _build_shop_kiosk() -> void:
	var kiosk := Node3D.new()
	kiosk.name = "ShopKiosk"
	kiosk.position = Vector3(-4.9, 0.0, 18.7)
	kiosk.rotation = Vector3(0, PI, 0)  # front (+Z local) faces the hall (-Z world)
	_root.add_child(kiosk)
	var body_mat := _mat("kiosk_body", WorldPalette.pillar, 0.45, 0.45)
	var dark_mat := _mat("kiosk_dark", Color("#151f33"), 0.5, 0.4)
	_add_box(kiosk, "KioskPedestal", Vector3(1.0, 1.18, 0.68), Vector3(0, 0.59, 0), body_mat, Vector3.ZERO, true)
	_add_box(kiosk, "KioskBase", Vector3(1.06, 0.10, 0.74), Vector3(0, 0.05, 0), dark_mat)
	_add_box(kiosk, "KioskScreenFrame", Vector3(0.98, 0.72, 0.16), Vector3(0, 1.58, 0.08), dark_mat)
	_add_box(kiosk, "KioskScreen", Vector3(0.84, 0.54, 0.04), Vector3(0, 1.58, 0.17), _mat_emit("kiosk_screen", WorldPalette.amber, 1.8))
	_add_box(kiosk, "KioskHeader", Vector3(0.98, 0.22, 0.18), Vector3(0, 1.97, 0.06), body_mat)
	_add_box(kiosk, "KioskMintStripe", Vector3(0.86, 0.04, 0.03), Vector3(0, 1.19, 0.35), _mat_emit("kiosk_mint", WorldPalette.mint, 2.6))
	# Screen glyph (plug + coins motif as simple bars).
	for i in range(4):
		_add_box(kiosk, "ScreenBar", Vector3(0.12 + float(i % 2) * 0.08, 0.07, 0.03), Vector3(-0.25 + float(i) * 0.17, 1.56 + float(i % 2) * 0.12, 0.20), _mat_emit("kiosk_bar", Color("#1a1a1a") if i % 2 == 0 else Color("#fff0cf"), 0.15))
	_add_box(kiosk, "KioskSlot", Vector3(0.30, 0.035, 0.04), Vector3(0.0, 1.31, 0.35), _mat_emit("kiosk_slot", WorldPalette.amber, 1.4))
	# Side trims.
	for sx in [-0.46, 0.46]:
		_add_box(kiosk, "KioskSideTrim", Vector3(0.06, 1.15, 0.04), Vector3(float(sx), 0.62, 0.35), _mat("kiosk_trim", WorldPalette.rack_edge, 0.4, 0.55))
	_label(kiosk, "KABELBÖRSE", Vector3(0, 1.985, 0.20), 46, 0.0026, Color("#ffe6b8"), 10, Vector3.ZERO, "KioskLabel")


func _build_tech_niche() -> void:
	var niche := Node3D.new()
	niche.name = "TechNiche"
	_root.add_child(niche)
	var body_mat := _mat("tech_body", WorldPalette.pillar, 0.5, 0.4)
	var slat_mat := _mat("tech_slat", Color("#0e1727"), 0.6, 0.3)
	var led_xf: Array = []
	var led_col: Array = []
	var slats: Array = []
	for i in range(4):
		var x := 8.0 + float(i) * 2.0
		_add_box(niche, "TechCabinet_%d" % i, Vector3(1.24, 2.4, 0.8), Vector3(x, 1.2, 19.35), body_mat, Vector3.ZERO, true)
		for s in range(8):
			slats.append(_bx(Vector3(0.94, 0.075, 0.03), Vector3(x, 0.55 + float(s) * 0.15, 18.935)))
		led_xf.append(_mx(Vector3(x - 0.36, 2.15, 18.928), Vector3(0.055, 0.055, 1.0)))
		led_col.append(WorldPalette.with_energy(WorldPalette.mint if i % 2 == 0 else WorldPalette.amber, 2.2))
		led_xf.append(_mx(Vector3(x - 0.24, 2.15, 18.928), Vector3(0.055, 0.055, 1.0)))
		led_col.append(Color(0.4, 0.45, 0.55, 0.5))
	_add_mmi("TechCabinetSlats", _unit_box, slat_mat, slats, [], niche)
	_add_mmi("TechCabinetLEDs", _unit_quad, _glow_static, led_xf, led_col, niche, 1.0, false)
	# 6 robot docks: flat plates with mint rings at (7.5 + slot*1.3, 0.02, 17.6).
	var plates: Array = []
	var rings_xf: Array = []
	var ring_col: Array = []
	for slot in range(6):
		var dx := 7.5 + float(slot) * 1.3
		plates.append(_bx(Vector3(0.82, 0.03, 0.82), Vector3(dx, 0.015, 17.6)))
		var bits := [
			[_mx(Vector3(dx, 0.035, 17.6 + 0.36), Vector3(0.62, 0.035, 1.0))],
			[_mx(Vector3(dx, 0.035, 17.6 - 0.36), Vector3(0.62, 0.035, 1.0))],
			[_mx(Vector3(dx - 0.36, 0.035, 17.6), Vector3(0.035, 0.62, 1.0), Vector3(-PI * 0.5, 0, 0))],
			[_mx(Vector3(dx + 0.36, 0.035, 17.6), Vector3(0.035, 0.62, 1.0), Vector3(-PI * 0.5, 0, 0))],
		]
		for arr in bits:
			for xf in arr:
				rings_xf.append(xf)
				ring_col.append(WorldPalette.with_energy(WorldPalette.mint, 1.5))
	_add_mmi("RobotDockPlates", _unit_box, _mat("dock_plate", WorldPalette.out_blue, 0.5, 0.35), plates, [], niche)
	_add_mmi("RobotDockRings", _unit_quad, _glow_static, rings_xf, ring_col, niche, 1.0, false)


func _build_back_wall_details() -> void:
	var wall := Node3D.new()
	wall.name = "NorthWallTech"
	_root.add_child(wall)
	var mat := _mat("back_panel", Color("#1f2c45"), 0.6, 0.3)
	var mat2 := _mat("back_panel2", Color("#142035"), 0.65, 0.25)
	for i in range(4):
		var x := -20.0 + float(i) * 2.4
		_add_box(wall, "NorthPanel", Vector3(2.0, 4.4, 0.12), Vector3(x, 2.8, -19.90), mat if i % 2 == 0 else mat2)
	# North status monitor at x=0, y 3.3.
	_add_box(wall, "NorthMonitorFrame", Vector3(4.8, 2.0, 0.10), Vector3(0, 3.35, -19.84), _mat("north_frame", WorldPalette.pillar, 0.45, 0.5))
	_add_box(wall, "NorthMonitorGlass", Vector3(4.56, 1.76, 0.05), Vector3(0, 3.35, -19.77), _mat("north_glass", Color("#060b14"), 0.25, 0.4, Color("#0b2038"), 0.4))
	# Wall fans at x=+-8.5, y=5.8.
	for fx in [-8.5, 8.5]:
		var fan := Node3D.new()
		fan.name = "WallFan"
		fan.position = Vector3(fx, 5.8, -19.86)
		wall.add_child(fan)
		_add_mi(fan, "FanRing", _unit_cyl, _mat("fan_ring", Color("#26344d"), 0.45, 0.55), Vector3.ZERO, Vector3(PI * 0.5, 0, 0), Vector3(1.5, 0.10, 1.5))
		_add_mi(fan, "FanHub", _unit_cyl, _mat("fan_hub", Color("#3a4e70"), 0.4, 0.6), Vector3(0, 0, 0.08), Vector3(PI * 0.5, 0, 0), Vector3(0.34, 0.12, 0.34))
		var blades := Node3D.new()
		blades.name = "Blades"
		blades.position = Vector3(0, 0, 0.10)
		fan.add_child(blades)
		for b in range(4):
			var blade := _add_box(blades, "Blade", Vector3(0.16, 0.58, 0.035), Vector3(0, 0, 0), _mat("fan_blade", Color("#314561"), 0.5, 0.5))
			blade.rotation = Vector3(0, 0, float(b) * PI * 0.5)
		_info["fans"].append(blades)
	# Dark conduits and vents on the north wall.
	for x in [-23.5, -12.0, 12.0, 23.5]:
		_add_box(wall, "NorthConduit", Vector3(0.16, 7.5, 0.10), Vector3(x, 5.2, -19.90), mat2)
	_add_box(wall, "NorthBenchRail", Vector3(34.0, 0.14, 0.14), Vector3(0, 1.1, -19.88), mat)


# ---------------------------------------------------------------------------
# Decor (controlled by GameState.get_stat("decor_level"))
# ---------------------------------------------------------------------------

func _build_decor() -> void:
	var plants := Node3D.new()
	plants.name = "DecorPlants"
	_root.add_child(plants)
	var pot_mat := _mat("pot", Color("#6b4634"), 0.7, 0.05)
	var leaf_a := _mat("leaf_a", Color("#3fa66c"), 0.7, 0.0)
	var leaf_b := _mat("leaf_b", Color("#58c27d"), 0.65, 0.0)
	var plant_pos := [Vector3(-21.5, 0, 16.8), Vector3(21.5, 0, 16.8), Vector3(-8.3, 0, 15.6), Vector3(8.3, 0, 15.6)]
	for i in range(plant_pos.size()):
		var p: Vector3 = plant_pos[i]
		_add_mi(plants, "Pot", _unit_cyl, pot_mat, p + Vector3(0, 0.32, 0), Vector3.ZERO, Vector3(0.52, 0.64, 0.52))
		for b in range(5):
			var ang := float(b) * TAU / 5.0 + float(i)
			var off := Vector3(cos(ang) * 0.18, 0.86 + float(b % 3) * 0.18, sin(ang) * 0.18)
			_add_mi(plants, "Leaf", _unit_box, leaf_a if b % 2 == 0 else leaf_b, p + off, Vector3(0.4 * sin(ang), ang, 0.35 * cos(ang)), Vector3(0.22, 0.62, 0.10))
		_add_mi(plants, "LeafTop", _unit_box, leaf_b, p + Vector3(0, 1.28, 0), Vector3(0, float(i), 0), Vector3(0.24, 0.56, 0.12))
	plants.visible = false
	_info["decor_plants"] = plants

	var neon := Node3D.new()
	neon.name = "DecorNeon"
	_root.add_child(neon)
	var arch_cols := [WorldPalette.amber, WorldPalette.magenta, WorldPalette.mint]
	for ai in range(3):
		var col: Color = arch_cols[ai]
		var mat := _mat_emit("neon_%d" % ai, col, 3.2)
		var radius := 3.5 + float(ai) * 0.35
		for k in range(15):
			var ang := PI * (0.12 + 0.76 * float(k) / 14.0)
			var x := -cos(ang) * radius
			var y := 4.55 + sin(ang) * (1.15 + float(ai) * 0.25)
			_add_mi(neon, "ArchBulb", _unit_cyl, mat, Vector3(x, y, 19.55), Vector3(PI * 0.5, 0, 0), Vector3(0.10, 0.12, 0.10))
	# Warm string lights on the west forecourt.
	var strand_mat := _mat_emit("string_bulb", Color("#ffd48a"), 2.6)
	for i in range(18):
		var t := float(i) / 17.0
		var x := -15.5 + t * 10.5
		var y := 3.25 - sin(t * PI) * 0.45
		_add_mi(neon, "StringBulb", _unit_cyl, strand_mat, Vector3(x, y, 16.4), Vector3(PI * 0.5, 0, 0), Vector3(0.09, 0.10, 0.09))
	neon.visible = false
	_info["decor_neon"] = neon

	var snug := Node3D.new()
	snug.name = "DecorSnug"
	_root.add_child(snug)
	var bean_cols := [Color("#d36a78"), Color("#5a7dd6")]
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var base := Vector3(side * 21.0, 0.0, 14.6)
		_add_mi(snug, "Beanbag", _unit_cyl, _mat("bean_%d" % i, bean_cols[i], 0.9, 0.0), base + Vector3(0, 0.40, 0), Vector3.ZERO, Vector3(1.15, 0.8, 1.05))
		_add_mi(snug, "Cushion", _unit_cyl, _mat("cushion", Color("#f1d18a"), 0.9, 0.0), base + Vector3(0, 0.82, 0), Vector3.ZERO, Vector3(0.55, 0.18, 0.55))
		# Floor lamp.
		var lp := base + Vector3(-side * 1.1, 0.0, -0.7)
		_add_mi(snug, "LampPole", _unit_cyl, _mat("lamp_pole", Color("#2b3a52"), 0.4, 0.6), lp + Vector3(0, 0.95, 0), Vector3.ZERO, Vector3(0.06, 1.9, 0.06))
		_add_mi(snug, "LampShade", _unit_cyl, _mat_emit("lamp_shade", Color("#ffd18a"), 2.2), lp + Vector3(0, 2.02, 0), Vector3.ZERO, Vector3(0.48, 0.46, 0.48))
		_add_mi(snug, "LampBase", _unit_cyl, _mat("lamp_base", Color("#2b3a52"), 0.4, 0.6), lp + Vector3(0, 0.04, 0), Vector3.ZERO, Vector3(0.42, 0.08, 0.42))
	snug.visible = false
	_info["decor_snug"] = snug


# ---------------------------------------------------------------------------
# Collisions (all static bodies on layer 1)
# ---------------------------------------------------------------------------

func _col_box(parent: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = center
	parent.add_child(cs)


func _col_cyl(parent: StaticBody3D, center: Vector3, radius: float, height: float) -> void:
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	cs.position = center
	parent.add_child(cs)


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "WorldCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	_root.add_child(body)
	# Floor, ceiling, walls.
	_col_box(body, Vector3(0, -0.25, 0), Vector3(52.6, 0.5, 40.6))
	_col_box(body, Vector3(0, 11.15, 0), Vector3(52.6, 0.3, 40.6))
	_col_box(body, Vector3(0, 5.5, -20.15), Vector3(52.6, 11.0, 0.3))
	_col_box(body, Vector3(0, 5.5, 20.15), Vector3(52.6, 11.0, 0.3))
	_col_box(body, Vector3(-26.15, 5.5, 0), Vector3(0.3, 11.0, 40.6))
	_col_box(body, Vector3(26.15, 5.5, 0), Vector3(0.3, 11.0, 40.6))
	# 77 racks.
	for d in ConfigDB.rack_defs:
		var rt := WorldLayout.rack_transform(str(d.get("id", "")))
		_col_box(body, Vector3(rt.origin.x, 1.10, rt.origin.z), Vector3(1.15, 2.20, 0.95))
	# Heap: 5 overlapping boxes along the ellipse, height 0.9.
	for cx in [-4.9, -2.45, 0.0, 2.45, 4.9]:
		var hz := 2.3 * sqrt(maxf(0.08, 1.0 - pow(float(cx) / 6.2, 2.0)))
		_col_box(body, Vector3(float(cx), 0.43, 11.0), Vector3(2.42, 0.86, hz * 2.0))
	# Pillars.
	for p in [Vector2(-23.8, -13.5), Vector2(23.8, -13.5), Vector2(-23.8, 3.5), Vector2(23.8, 3.5)]:
		_col_cyl(body, Vector3(p.x, 5.5, p.y), 0.62, 11.0)
	# Console desk, shop kiosk, tech cabinets.
	_col_box(body, Vector3(-10.0, 0.65, 19.05), Vector3(6.0, 1.3, 1.7))
	_col_box(body, Vector3(-4.9, 1.0, 18.7), Vector3(1.0, 2.0, 0.7))
	_col_box(body, Vector3(11.0, 1.2, 19.35), Vector3(7.2, 2.4, 0.8))
	_info["collision_body"] = body


# ---------------------------------------------------------------------------
# Heap border glow (tiny marker ring for screenshots before cables load)
# ---------------------------------------------------------------------------

func _build_pile_area() -> void:
	# Soft glowing edge markers on the work zone corners.
	var xf: Array = []
	var col: Array = []
	for p in [Vector2(-7.0, 7.9), Vector2(7.0, 7.9), Vector2(-7.0, 14.1), Vector2(7.0, 14.1)]:
		xf.append(_mx(Vector3(p.x, 0.035, p.y), Vector3(0.34, 0.086, 0.086)))
		col.append(WorldPalette.with_energy(WorldPalette.amber, 0.75))
	_add_mmi("HeapZoneCorners", _unit_box, _glow_static, xf, col, _root, 1.0)
