class_name WorldVisuals
extends Node3D
## Dynamic layer of the hall: per-port LEDs, status bars, dust overlay, heat
## shimmer, warning LEDs, completion glows, light waves, hall-online state,
## scanner beacon, cleaning/venting puffs, display progress, decor and quality.
## Reads GameState (never simulates gameplay).

const SHADER_DIR := "res://scripts/world/shaders/"
const WORLD_AABB := AABB(Vector3(-30, -2, -24), Vector3(60, 16, 48))

var _dc: Node3D
var _info: Dictionary
var _solid_mat: ShaderMaterial
var _add_mat: ShaderMaterial
var _dust_mat: ShaderMaterial
var _heat_mat: ShaderMaterial
var _quad: QuadMesh
var _led_cyl: CylinderMesh
var _sphere: SphereMesh

# Static lookup arrays (index = rack index or row index).
var _rack_ids: Array = []
var _rack_row: Array = []
var _rack_row_i: PackedInt32Array = PackedInt32Array()
var _rack_colors: Array = []
var _rack_x: PackedFloat32Array = PackedFloat32Array()
var _rack_z: PackedFloat32Array = PackedFloat32Array()
var _rack_index: Dictionary = {}
var _row_ids: Array = []
var _row_colors: Array = []
var _row_index: Dictionary = {}
var _row_rack_indices: Array = []
var _row_x_min: PackedFloat32Array = PackedFloat32Array()
var _row_x_max: PackedFloat32Array = PackedFloat32Array()
var _port_start: Dictionary = {}        # rack_id -> first index in LED multimesh
var _port_led_count := 0
var _bar_start: Dictionary = {}         # rack_id -> first index in status multimesh
var _bar_count := 0

# Dynamic MultiMeshes.
var _mm_leds: MultiMeshInstance3D
var _mm_status: MultiMeshInstance3D
var _mm_dust: MultiMeshInstance3D
var _mm_heat: MultiMeshInstance3D
var _mm_warn: MultiMeshInstance3D
var _mm_motes: MultiMeshInstance3D
var _mm_sign_back: MultiMeshInstance3D
var _mm_sign_underline: MultiMeshInstance3D
var _mm_base_glow: MultiMeshInstance3D
var _mm_row_frames: MultiMeshInstance3D
var _mm_tray_strips: MultiMeshInstance3D
var _mm_north_bars: MultiMeshInstance3D
var _mm_fx: MultiMeshInstance3D

# Animation state.
var _anim_time := 0.0
var _active_waves: Array = []
var _online := false
var _hall_wave_active := false
var _hall_wave_t := 0.0
var _hall_wave_done: Dictionary = {}
var _wall_band_mat: ShaderMaterial
var _door_light_mat: StandardMaterial3D
var _beacon: Node3D
var _beacon_arrow: Node3D
var _beacon_ring: MeshInstance3D
var _beacon_mat: ShaderMaterial
var _scanner_rack_i := -1
var _fx_slots: Array = []
var _fx_next := 0
var _last_fx_time: Dictionary = {}
var _quality := 2
var _decor_level := -1
var _last_display_text := ""
var _base_ambient_energy := 0.48
var _rng := RandomNumberGenerator.new()


func setup(dc: Node3D, info: Dictionary) -> void:
	_dc = dc
	_info = info
	name = "WorldDynamic"
	_rng.seed = 987654321
	_solid_mat = ShaderMaterial.new()
	_solid_mat.shader = load(SHADER_DIR + "glow_solid.gdshader")
	_solid_mat.set_shader_parameter("energy", 1.0)
	_add_mat = ShaderMaterial.new()
	_add_mat.shader = load(SHADER_DIR + "glow_add.gdshader")
	_add_mat.set_shader_parameter("energy", 1.0)
	_dust_mat = ShaderMaterial.new()
	_dust_mat.shader = load(SHADER_DIR + "dust_film.gdshader")
	_heat_mat = ShaderMaterial.new()
	_heat_mat.shader = load(SHADER_DIR + "heat_shimmer.gdshader")
	_quad = QuadMesh.new()
	_quad.size = Vector2.ONE
	_led_cyl = CylinderMesh.new()
	_led_cyl.top_radius = 0.5
	_led_cyl.bottom_radius = 0.5
	_led_cyl.height = 1.0
	_led_cyl.radial_segments = 10
	_led_cyl.rings = 1
	_sphere = SphereMesh.new()
	_sphere.radius = 0.5
	_sphere.height = 1.0
	_sphere.radial_segments = 10
	_sphere.rings = 5
	_wall_band_mat = info.get("wall_band_mat", null)
	_door_light_mat = info.get("door_light_mat", null)
	_base_ambient_energy = float(info.get("base_ambient_energy", 0.48))
	_build_lookup()
	_build_dynamic_meshes()
	_build_scanner()


# ---------------------------------------------------------------------------
# Lookup tables
# ---------------------------------------------------------------------------

func _build_lookup() -> void:
	_rack_ids = []
	_rack_row = []
	_rack_row_i = PackedInt32Array()
	_rack_colors = []
	_rack_x = PackedFloat32Array()
	_rack_z = PackedFloat32Array()
	_rack_index = {}
	_row_ids = ConfigDB.get_row_ids()
	_row_colors = []
	_row_index = {}
	_row_rack_indices = []
	_row_x_min = PackedFloat32Array()
	_row_x_max = PackedFloat32Array()
	_port_start = {}
	_bar_start = {}
	_port_led_count = 0
	_bar_count = 0
	for ri in range(_row_ids.size()):
		var row := str(_row_ids[ri])
		_row_index[row] = ri
		_row_colors.append(ConfigDB.get_color_for_row(row))
		_row_rack_indices.append([])
		_row_x_min.append(999.0)
		_row_x_max.append(-999.0)
	for i in range(ConfigDB.rack_defs.size()):
		var d: Dictionary = ConfigDB.rack_defs[i]
		var rack_id := str(d.get("id", ""))
		var row := str(d.get("row", "A"))
		var ri := int(_row_index.get(row, 0))
		var rt := WorldLayout.rack_transform(rack_id)
		_rack_ids.append(rack_id)
		_rack_row.append(row)
		_rack_row_i.append(ri)
		_rack_colors.append(ConfigDB.get_color_for_row(row))
		_rack_x.append(rt.origin.x)
		_rack_z.append(rt.origin.z)
		_rack_index[rack_id] = i
		(_row_rack_indices[ri] as Array).append(i)
		_row_x_min[ri] = minf(_row_x_min[ri], rt.origin.x)
		_row_x_max[ri] = maxf(_row_x_max[ri], rt.origin.x)
		_port_start[rack_id] = _port_led_count
		_port_led_count += int(d.get("ports", 0))
		_bar_start[rack_id] = _bar_count
		_bar_count += 15


# ---------------------------------------------------------------------------
# MultiMesh factory
# ---------------------------------------------------------------------------

func _make_mmi(name: String, mesh: Mesh, mat: Material, transforms: Array, colors: Array = [], shadows: bool = false) -> MultiMeshInstance3D:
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
	mmi.custom_aabb = WORLD_AABB
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


func _rxf(ri: int, local_pos: Vector3, scale: Vector3, rot: Vector3 = Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(rot).scaled(scale), Vector3(_rack_x[ri], 0.0, _rack_z[ri]) + local_pos)


func _build_dynamic_meshes() -> void:
	var led_xf: Array = []
	var led_col_init: Array = []
	var status_xf: Array = []
	var status_col_init: Array = []
	var dust_xf: Array = []
	var dust_col_init: Array = []
	var heat_xf: Array = []
	var heat_col_init: Array = []
	var warn_xf: Array = []
	var warn_col_init: Array = []
	var motes_xf: Array = []
	var motes_col_init: Array = []
	var sign_back_xf: Array = []
	var sign_back_col: Array = []
	var underline_xf: Array = []
	var underline_col: Array = []
	var base_xf: Array = []
	var base_col: Array = []

	for ri in range(_rack_ids.size()):
		var rid := str(_rack_ids[ri])
		var col: Color = _rack_colors[ri]
		var def_d := ConfigDB.get_rack_def(rid)
		var n_ports := int(def_d.get("ports", 0))
		# Port LEDs.
		for p in range(n_ports):
			var lx := -0.24 if p % 2 == 0 else 0.24
			var ly := 1.16 + float(int(p / 2)) * 0.125
			led_xf.append(_rxf(ri, Vector3(lx, ly, 0.5045), Vector3(0.036, 0.012, 0.036), Vector3(PI * 0.5, 0, 0)))
			led_col_init.append(WorldPalette.with_energy(col, 0.2))
		# Status bars: 15 segments = 3 groups x 5.
		for g in range(3):
			for s in range(5):
				var bx := -0.355 + float(g) * 0.255 + float(s) * 0.042
				status_xf.append(_rxf(ri, Vector3(bx, 0.985, 0.4942), Vector3(0.032, 0.034, 1.0)))
				status_col_init.append(Color(0.05, 0.05, 0.06))
		# Dust overlays: vent (index 0), port field (index 1).
		dust_xf.append(_rxf(ri, Vector3(0, 0.52, 0.4965), Vector3(0.84, 0.70, 1.0)))
		dust_col_init.append(Color(1, 1, 1, 0.0))
		dust_xf.append(_rxf(ri, Vector3(0, 1.46, 0.5006), Vector3(0.84, 0.80, 1.0)))
		dust_col_init.append(Color(1, 1, 1, 0.0))
		# Heat shimmer quad above the rack.
		heat_xf.append(_rxf(ri, Vector3(0, 2.66, 0.10), Vector3(0.84, 0.92, 1.0)))
		heat_col_init.append(Color(1, 1, 1, 0.0))
		# Overheat warning LED.
		warn_xf.append(_rxf(ri, Vector3(0.50, 2.125, 0.494), Vector3(0.075, 0.075, 0.075)))
		warn_col_init.append(Color(0.1, 0.02, 0.02))
		# Dust motes (4 per rack, deterministic).
		for m in range(4):
			var mx := _rng.randf_range(-0.42, 0.42)
			var my := _rng.randf_range(0.40, 1.92)
			var mz := _rng.randf_range(0.56, 0.80)
			var ms := _rng.randf_range(0.022, 0.040)
			motes_xf.append(_rxf(ri, Vector3(mx, my, mz), Vector3(ms, ms, 1.0)))
			motes_col_init.append(Color(1, 1, 1, 0.0))
		# Sign backing glow, underline, base strip.
		sign_back_xf.append(_rxf(ri, Vector3(0, 2.0, 0.495), Vector3(0.74, 0.40, 1.0)))
		sign_back_col.append(WorldPalette.with_energy(col, 0.25))
		underline_xf.append(_rxf(ri, Vector3(-0.02, 1.884, 0.5035), Vector3(0.60, 0.024, 1.0)))
		underline_col.append(WorldPalette.with_energy(col, 1.25))
		base_xf.append(_rxf(ri, Vector3(0, 0.115, 0.4955), Vector3(0.98, 0.028, 1.0)))
		base_col.append(WorldPalette.with_energy(col, 0.2))

	_mm_leds = _make_mmi("PortLEDs", _led_cyl, _solid_mat, led_xf, led_col_init)
	_mm_status = _make_mmi("StatusBars", _quad, _solid_mat, status_xf, status_col_init)
	_mm_dust = _make_mmi("DustOverlays", _quad, _dust_mat, dust_xf, dust_col_init)
	_mm_heat = _make_mmi("HeatShimmer", _quad, _heat_mat, heat_xf, heat_col_init)
	_mm_warn = _make_mmi("WarnLEDs", _sphere, _solid_mat, warn_xf, warn_col_init)
	_mm_motes = _make_mmi("DustMotes", _quad, _dust_mat, motes_xf, motes_col_init)
	_mm_sign_back = _make_mmi("SignBackGlow", _quad, _solid_mat, sign_back_xf, sign_back_col)
	_mm_sign_underline = _make_mmi("SignUnderline", _quad, _solid_mat, underline_xf, underline_col)
	_mm_base_glow = _make_mmi("BaseGlow", _quad, _solid_mat, base_xf, base_col)

	# Row frames (front + back of each row sign, 8 bars per row).
	var frame_xf: Array = []
	var frame_col: Array = []
	for ri in range(_row_ids.size()):
		var row := str(_row_ids[ri])
		var pos := WorldLayout.row_sign_position(row)
		var col: Color = _row_colors[ri]
		var bars := [
			[Vector3(0, 0.558, 0), Vector3(1.86, 0.034, 1)],
			[Vector3(0, -0.558, 0), Vector3(1.86, 0.034, 1)],
			[Vector3(-0.933, 0, 0), Vector3(0.034, 1.12, 1)],
			[Vector3(0.933, 0, 0), Vector3(0.034, 1.12, 1)],
		]
		for back in [false, true]:
			for b in bars:
				var lp: Vector3 = b[0]
				var sc: Vector3 = b[1]
				var wp: Vector3
				var basis: Basis
				if back:
					wp = pos + Vector3(-lp.x, lp.y, -0.062)
					basis = Basis.from_euler(Vector3(0, PI, 0)).scaled(sc)
				else:
					wp = pos + Vector3(lp.x, lp.y, 0.062)
					basis = Basis.IDENTITY.scaled(sc)
				frame_xf.append(Transform3D(basis, wp))
				frame_col.append(WorldPalette.with_energy(col, 1.05))
	_mm_row_frames = _make_mmi("RowSignFrames", _quad, _solid_mat, frame_xf, frame_col)

	# Tray strips and north status bars.
	var tray_xf: Array = []
	var tray_col: Array = []
	var north_xf: Array = []
	var north_col: Array = []
	for ri in range(_row_ids.size()):
		var row := str(_row_ids[ri])
		var c := WorldLayout.row_center(row)
		var col: Color = _row_colors[ri]
		tray_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(WorldLayout.tray_length(row), 0.030, 1.0)), Vector3(c.x, WorldLayout.TRAY_Y + 0.085, c.z - 0.12 + 0.295)))
		tray_col.append(WorldPalette.with_energy(col, 0.2))
		var bx := -2.16 + float(ri) * 0.22
		north_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.14, 0.85, 1.0)), Vector3(bx, 3.30, -19.738)))
		north_col.append(WorldPalette.with_energy(col, 0.35))
	_mm_tray_strips = _make_mmi("TrayStrips", _quad, _solid_mat, tray_xf, tray_col)
	_mm_north_bars = _make_mmi("NorthStatusBars", _quad, _solid_mat, north_xf, north_col)

	# FX pool quad (clean/vent puffs).
	var fx_xf: Array = []
	var fx_col: Array = []
	for i in range(32):
		fx_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.001, 0.001, 1)), Vector3(0, -50, 0)))
		fx_col.append(Color(1, 1, 1, 0))
		_fx_slots.append({"active": false, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "age": 0.0, "life": 0.6, "s0": 0.2, "s1": 0.5, "col": Color.WHITE, "alpha": 0.6, "rot": 0.0})
	_mm_fx = _make_mmi("PuffFX", _quad, _add_mat, fx_xf, fx_col)


func _build_scanner() -> void:
	_beacon = Node3D.new()
	_beacon.name = "ScannerBeacon"
	_beacon.visible = false
	add_child(_beacon)
	_beacon_mat = ShaderMaterial.new()
	_beacon_mat.shader = load(SHADER_DIR + "beacon_tint.gdshader")
	_beacon_mat.set_shader_parameter("tint", WorldPalette.mint)
	_beacon_mat.set_shader_parameter("energy", 2.0)

	_beacon_arrow = Node3D.new()
	_beacon_arrow.name = "ArrowRoot"
	_beacon_arrow.position = Vector3(0, 3.0, 0.95)
	_beacon.add_child(_beacon_arrow)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.19
	cone.height = 0.38
	cone.radial_segments = 16
	var arrow := MeshInstance3D.new()
	arrow.mesh = cone
	arrow.material_override = _beacon_mat
	arrow.rotation = Vector3(PI, 0, 0)
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_arrow.add_child(arrow)
	# Small orbiting diamonds around the arrow.
	var s := SphereMesh.new()
	s.radius = 0.055
	s.height = 0.11
	s.radial_segments = 8
	s.rings = 4
	for k in range(3):
		var orb := MeshInstance3D.new()
		orb.mesh = s
		orb.material_override = _beacon_mat
		orb.position = Vector3(cos(float(k) * TAU / 3.0) * 0.34, 0.18, sin(float(k) * TAU / 3.0) * 0.34)
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beacon_arrow.add_child(orb)
	# Floor ring.
	var torus := TorusMesh.new()
	torus.inner_radius = 0.36
	torus.outer_radius = 0.42
	torus.rings = 28
	torus.ring_segments = 8
	_beacon_ring = MeshInstance3D.new()
	_beacon_ring.mesh = torus
	_beacon_ring.material_override = _beacon_mat
	_beacon_ring.position = Vector3(0, 0.07, 1.12)
	_beacon_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(_beacon_ring)
	# Side brackets framing the target rack.
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.04, 2.25, 0.04)
	for sx in [-0.66, 0.66]:
		var bar := MeshInstance3D.new()
		bar.mesh = bar_mesh
		bar.material_override = _beacon_mat
		bar.position = Vector3(float(sx), 1.2, 0.62)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beacon.add_child(bar)


# ---------------------------------------------------------------------------
# Public control API
# ---------------------------------------------------------------------------

func set_scanner_target(rack_id: String, active: bool = true) -> void:
	if not active or rack_id.is_empty() or not _rack_index.has(rack_id.to_upper()):
		_scanner_rack_i = -1
		if _beacon != null:
			_beacon.visible = false
		return
	var ri := int(_rack_index[rack_id.to_upper()])
	_scanner_rack_i = ri
	_beacon.position = Vector3(_rack_x[ri], 0.0, _rack_z[ri])
	var col: Color = _rack_colors[ri]
	_beacon_mat.set_shader_parameter("tint", col)
	_beacon.visible = true


func start_row_wave(row: String) -> void:
	var r := row.to_upper()
	if not _row_index.has(r):
		return
	var ri := int(_row_index[r])
	# Keep at most two temporary wave lights alive so the base budget of 36 stays tight.
	var lit_count := 0
	for w in _active_waves:
		if w.get("light", null) != null:
			lit_count += 1
	if lit_count >= 2:
		for w in _active_waves:
			var old_l = w.get("light", null)
			if old_l != null and is_instance_valid(old_l):
				if old_l.get_parent() != null:
					old_l.get_parent().remove_child(old_l)
				old_l.queue_free()
				w["light"] = null
				break
	var light := OmniLight3D.new()
	light.name = "RowWaveLight_" + r
	var c := WorldLayout.row_center(r)
	light.position = Vector3(c.x, 3.6, c.z + 1.0)
	light.light_color = _row_colors[ri]
	light.light_energy = 2.5
	light.omni_range = 9.0
	light.shadow_enabled = false
	add_child(light)
	_active_waves.append({
		"row_i": ri, "row": r, "t": 0.0, "delay": 0.0, "duration": 3.0,
		"x_min": _row_x_min[ri] - 0.5, "x_max": _row_x_max[ri] + 0.5,
		"light": light,
	})


func start_hall_wave() -> void:
	_online = true
	_hall_wave_active = true
	_hall_wave_t = 0.0
	_hall_wave_done = {}
	_apply_online_boost(1.25)
	if _wall_band_mat != null:
		_wall_band_mat.set_shader_parameter("online_mix", 1.0)
	if _door_light_mat != null:
		_door_light_mat.emission_energy_multiplier = 4.8
	_refresh_all(true)


func reset_visual_state() -> void:
	for w in _active_waves:
		var l = w.get("light", null)
		if l != null and is_instance_valid(l):
			if (l as Node).get_parent() != null:
				(l as Node).get_parent().remove_child(l)
			(l as OmniLight3D).queue_free()
	_active_waves.clear()
	_hall_wave_active = false
	_hall_wave_t = 0.0
	_hall_wave_done = {}
	_online = false
	_scanner_rack_i = -1
	if _beacon != null:
		_beacon.visible = false
	_apply_online_boost(1.0)
	if _wall_band_mat != null:
		_wall_band_mat.set_shader_parameter("online_mix", 0.0)
	if _door_light_mat != null:
		_door_light_mat.emission_energy_multiplier = 2.0
	for s in _fx_slots:
		s["active"] = false
	_last_fx_time.clear()
	_refresh_all(true)


## Called after loading/snapshot: match steady online look without replaying wave.
func sync_online_visuals() -> void:
	if GameState.hall_online and not _online:
		_online = true
		_hall_wave_active = false
		_apply_online_boost(1.10)
		if _wall_band_mat != null:
			_wall_band_mat.set_shader_parameter("online_mix", 0.55)
		if _door_light_mat != null:
			_door_light_mat.emission_energy_multiplier = 4.2
	elif not GameState.hall_online and _online and not _hall_wave_active:
		_online = false
		_apply_online_boost(1.0)
		if _wall_band_mat != null:
			_wall_band_mat.set_shader_parameter("online_mix", 0.0)
		if _door_light_mat != null:
			_door_light_mat.emission_energy_multiplier = 2.0


func _apply_online_boost(factor: float) -> void:
	var env: Environment = _info.get("environment", null)
	if env != null:
		env.ambient_light_energy = _base_ambient_energy * factor
	var pile: Array = _info.get("pile_lights", [])
	var base_e: Array = _info.get("base_pile_energies", [0.9, 0.65, 0.65])
	for i in range(pile.size()):
		if is_instance_valid(pile[i]):
			(pile[i] as OmniLight3D).light_energy = float(base_e[i]) * factor


func apply_decor(level: int) -> void:
	level = clampi(level, 0, 3)
	if level == _decor_level:
		return
	_decor_level = level
	var plants: Node = _info.get("decor_plants", null)
	if plants != null:
		plants.visible = level >= 1
	var neon: Node = _info.get("decor_neon", null)
	if neon != null:
		neon.visible = level >= 2
	var snug: Node = _info.get("decor_snug", null)
	if snug != null:
		snug.visible = level >= 3


func apply_quality(level: int) -> void:
	_quality = clampi(level, 0, 2)
	var env: Environment = _info.get("environment", null)
	if env != null:
		env.ssr_enabled = _quality >= 1
		env.ssao_enabled = _quality >= 1
		env.volumetric_fog_enabled = _quality >= 2
	var loops: MultiMeshInstance3D = _info.get("loop_mmi", null)
	if loops != null and loops.multimesh != null:
		var total: int = loops.multimesh.instance_count
		if _quality >= 2:
			loops.multimesh.visible_instance_count = total
		elif _quality == 1:
			loops.multimesh.visible_instance_count = maxi(1, int(float(total) * 0.55))
		else:
			loops.multimesh.visible_instance_count = maxi(1, int(float(total) * 0.30))
	if _mm_motes != null:
		_mm_motes.visible = _quality >= 1


## 5 Hz state refresh called by DataCenter.
func update_state() -> void:
	apply_decor(int(GameState.get_stat("decor_level")))
	apply_quality(int(GameState.get_setting("graphics_quality", 2)))
	sync_online_visuals()
	_refresh_all(false)


func spawn_clean_fx(rack_id: String) -> void:
	if not _rack_index.has(rack_id):
		return
	var key := "clean:" + rack_id
	if _anim_time - float(_last_fx_time.get(key, -10.0)) < 0.22:
		return
	_last_fx_time[key] = _anim_time
	var ri := int(_rack_index[rack_id])
	var base := Vector3(_rack_x[ri], 0.0, _rack_z[ri])
	for i in range(5):
		var pos := base + Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.35, 1.75), _rng.randf_range(0.62, 0.85))
		_spawn_fx(pos, Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(0.25, 0.55), _rng.randf_range(0.45, 0.85)), 0.72, Vector3(0.14, 0.14, 1.0), Vector3(0.46, 0.46, 1.0), Color(0.80, 0.70, 0.53), 0.72, _rng.randf_range(-0.6, 0.6))


func spawn_vent_fx(rack_id: String) -> void:
	if not _rack_index.has(rack_id):
		return
	var key := "vent:" + rack_id
	if _anim_time - float(_last_fx_time.get(key, -10.0)) < 0.22:
		return
	_last_fx_time[key] = _anim_time
	var ri := int(_rack_index[rack_id])
	var base := Vector3(_rack_x[ri], 0.0, _rack_z[ri])
	for i in range(3):
		var pos := base + Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(1.0, 1.9), _rng.randf_range(0.7, 0.9))
		_spawn_fx(pos, Vector3(_rng.randf_range(-0.2, 0.2), _rng.randf_range(0.35, 0.65), _rng.randf_range(0.6, 1.0)), 0.58, Vector3(0.32, 0.32, 1.0), Vector3(1.05, 1.05, 1.0), Color(0.45, 0.82, 1.0), 0.55, _rng.randf_range(-0.5, 0.5))


func _spawn_fx(pos: Vector3, vel: Vector3, life: float, s0: Vector3, s1: Vector3, col: Color, alpha: float, rot: float) -> void:
	var slot: Dictionary = _fx_slots[_fx_next]
	slot["active"] = true
	slot["pos"] = pos
	slot["vel"] = vel
	slot["age"] = 0.0
	slot["life"] = life
	slot["s0"] = s0
	slot["s1"] = s1
	slot["col"] = col
	slot["alpha"] = alpha
	slot["rot"] = rot
	_fx_next = (_fx_next + 1) % _fx_slots.size()


# ---------------------------------------------------------------------------
# Per-frame animation
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_anim_time += delta
	var dirty := false
	# Row waves.
	var wi := 0
	while wi < _active_waves.size():
		var w: Dictionary = _active_waves[wi]
		var light = w.get("light", null)
		if light != null and is_instance_valid(light):
			(light as OmniLight3D).light_energy = 2.5 * clampf(1.0 - float(w["t"]) / 4.0, 0.0, 1.0)
		w["t"] = float(w["t"]) + delta
		if float(w["t"]) > float(w["duration"]) + 0.1:
			if light != null and is_instance_valid(light):
				if (light as Node).get_parent() != null:
					(light as Node).get_parent().remove_child(light)
				(light as OmniLight3D).queue_free()
			_active_waves.remove_at(wi)
		else:
			wi += 1
		dirty = true
	# Hall online wave A -> T.
	if _hall_wave_active:
		_hall_wave_t += delta
		var n_rows := _row_ids.size()
		for ri in range(n_rows):
			if _hall_wave_done.has(ri):
				continue
			if _hall_wave_t >= float(ri) * 0.26:
				_hall_wave_done[ri] = true
				_active_waves.append({
					"row_i": ri, "row": str(_row_ids[ri]), "t": 0.0, "delay": 0.0, "duration": 1.5,
					"x_min": _row_x_min[ri] - 0.5, "x_max": _row_x_max[ri] + 0.5, "light": null,
				})
		if _hall_wave_t >= 6.0:
			_hall_wave_active = false
			_apply_online_boost(1.10)
			if _wall_band_mat != null:
				_wall_band_mat.set_shader_parameter("online_mix", 0.55)
			if _door_light_mat != null:
				_door_light_mat.emission_energy_multiplier = 4.2
		dirty = true
	# Ceiling fans.
	for f in _info.get("fans", []):
		if is_instance_valid(f):
			(f as Node3D).rotate_z(0.55 * delta)
	# Scanner beacon.
	if _beacon != null and _beacon.visible:
		_beacon_arrow.position.y = 3.0 + sin(_anim_time * 3.0) * 0.08
		_beacon_arrow.rotation.y = _anim_time * 2.2
		var pulse := 0.5 + 0.5 * sin(_anim_time * 4.0)
		_beacon_mat.set_shader_parameter("energy", 1.6 + 0.9 * pulse)
		var rs := 1.0 + 0.08 * sin(_anim_time * 4.0)
		_beacon_ring.scale = Vector3(rs, 1.0, rs)
	# FX pool.
	_update_fx(delta)
	if dirty:
		_refresh_all(false)


func _update_fx(delta: float) -> void:
	if _mm_fx == null:
		return
	var mm := _mm_fx.multimesh
	for i in range(_fx_slots.size()):
		var s: Dictionary = _fx_slots[i]
		if not bool(s["active"]):
			continue
		s["age"] = float(s["age"]) + delta
		var t := clampf(float(s["age"]) / maxf(0.01, float(s["life"])), 0.0, 1.0)
		if t >= 1.0:
			s["active"] = false
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(0.001, 0.001, 1)), Vector3(0, -50, 0)))
			mm.set_instance_color(i, Color(0, 0, 0, 0))
			continue
		var pos: Vector3 = (s["pos"] as Vector3) + (s["vel"] as Vector3) * float(s["age"])
		var sc: Vector3 = (s["s0"] as Vector3).lerp(s["s1"] as Vector3, t)
		var basis := Basis.from_euler(Vector3(0, 0, float(s["rot"]) * float(s["age"]))).scaled(sc)
		mm.set_instance_transform(i, Transform3D(basis, pos))
		var col: Color = s["col"]
		var alpha := float(s["alpha"]) * pow(1.0 - t, 1.4)
		mm.set_instance_color(i, Color(col.r, col.g, col.b, alpha))


# ---------------------------------------------------------------------------
# Color refresh (state-driven)
# ---------------------------------------------------------------------------

func _wave_energy_for(ri: int) -> float:
	var x := _rack_x[ri]
	var row := str(_rack_row[ri])
	var total := 0.0
	for w in _active_waves:
		if str(w["row"]) != row:
			continue
		var t := float(w["t"]) - float(w["delay"])
		if t < 0.0:
			continue
		var dur := maxf(0.05, float(w["duration"]))
		if t > dur:
			continue
		var x_min := float(w["x_min"])
		var x_max := float(w["x_max"])
		var wave_x := lerpf(x_min, x_max, clampf(t / (dur * 0.55), 0.0, 1.0))
		var prox := clampf(1.0 - absf(x - wave_x) / 1.15, 0.0, 1.0)
		var fade := clampf(1.0 - t / dur, 0.0, 1.0)
		total += prox * fade * 1.8
	return total


func _row_flash_for(ri: int) -> float:
	var best := 0.0
	for w in _active_waves:
		if int(w["row_i"]) != ri:
			continue
		var t := float(w["t"]) - float(w["delay"])
		var dur := maxf(0.05, float(w["duration"]))
		if t < 0.0 or t > dur:
			continue
		var k := t / dur
		var f := sin(k * PI)
		best = maxf(best, f * 1.5)
	return best


func _ramp3(v: float, low: Color, mid: Color, high: Color) -> Color:
	if v < 0.5:
		return low.lerp(mid, clampf(v * 2.0, 0.0, 1.0))
	return mid.lerp(high, clampf((v - 0.5) * 2.0, 0.0, 1.0))


func _refresh_all(_force: bool = false) -> void:
	if _mm_leds == null:
		return
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var dust_warn := float(dist.get("dust_warn_threshold", 0.60))
	var heat_warn := float(dist.get("heat_warn_threshold", 0.65))
	var time := _anim_time
	var led_mm := _mm_leds.multimesh
	var status_mm := _mm_status.multimesh
	var dust_mm := _mm_dust.multimesh
	var heat_mm := _mm_heat.multimesh
	var warn_mm := _mm_warn.multimesh
	var motes_mm := _mm_motes.multimesh
	var back_mm := _mm_sign_back.multimesh
	var under_mm := _mm_sign_underline.multimesh
	var base_mm := _mm_base_glow.multimesh

	var c_blue := Color("#59b8ff")
	var c_amber := WorldPalette.amber
	var c_red := WorldPalette.warn_red
	var c_mint := WorldPalette.mint

	for ri in range(_rack_ids.size()):
		var rid := str(_rack_ids[ri])
		var rack: RackData = GameState.racks.get(rid)
		if rack == null:
			continue
		var col: Color = _rack_colors[ri]
		var dust := clampf(rack.dust, 0.0, 1.0)
		var heat := clampf(rack.heat, 0.0, 1.0)
		var cap := maxi(1, rack.ports.size())
		var plugged := rack.get_plugged_count()
		var any_loose := false
		var loose_count := 0
		var wave := _wave_energy_for(ri)
		var dim := 1.0 - 0.55 * dust
		var led_start := int(_port_start.get(rid, 0))
		for pi in range(rack.ports.size()):
			var port: PortData = rack.ports[pi]
			var c: Color
			if port.is_loose():
				any_loose = true
				loose_count += 1
				var pulse := 0.5 + 0.5 * sin(time * TAU * 1.5 + float(pi) * 0.9 + float(ri) * 0.4)
				var bc := Color(1.0, 0.72, 0.28) if pulse > 0.35 else Color(1.0, 0.95, 0.85)
				c = WorldPalette.with_energy(bc, 0.35 + 2.3 * pulse)
			elif port.occupied:
				var e := 2.15 * dim + wave * 2.0
				c = WorldPalette.with_energy(col, e)
				if wave > 0.05:
					c = c.lerp(WorldPalette.with_energy(Color.WHITE, 2.8 * wave), clampf(wave * 0.35, 0.0, 0.6))
			else:
				c = WorldPalette.with_energy(col, 0.20 * (1.0 - 0.5 * dust) + wave * 0.6)
			c.a = 1.0
			led_mm.set_instance_color(led_start + pi, c)

		# 3 x 5 status segments.
		var b_start := int(_bar_start.get(rid, 0))
		var hyg := 1.0 - dust
		var hyg_lit := int(round(hyg * 5.0))
		var hyg_col := _ramp3(hyg, c_red, c_amber, c_mint)
		var heat_lit := int(round(heat * 5.0))
		var heat_col := _ramp3(heat, c_blue, c_amber, c_red)
		var link_fill := float(plugged) / float(cap)
		var link_lit := int(round(link_fill * 5.0))
		var blink_hi := sin(time * TAU * 2.0) > 0.0
		for g in range(3):
			for s in range(5):
				var idx := b_start + g * 5 + s
				var lit: bool = s < (hyg_lit if g == 0 else (heat_lit if g == 1 else link_lit))
				var c2: Color
				if g == 0:
					c2 = WorldPalette.with_energy(hyg_col, 1.9) if lit else WorldPalette.with_energy(hyg_col, 0.10)
				elif g == 1:
					var e_heat := 1.9 + (0.6 * sin(time * TAU * 2.0) if heat > heat_warn else 0.0)
					c2 = WorldPalette.with_energy(heat_col, e_heat) if lit else WorldPalette.with_energy(heat_col, 0.10)
				else:
					if any_loose and s == 2:
						var lc := Color(1.0, 0.82, 0.45) if blink_hi else Color(1.0, 1.0, 1.0)
						c2 = WorldPalette.with_energy(lc, 2.4)
					else:
						c2 = WorldPalette.with_energy(col, 1.9) if lit else WorldPalette.with_energy(col, 0.10)
				c2.a = 1.0
				status_mm.set_instance_color(idx, c2)

		# Dust overlays.
		var da := 0.55 * dust
		dust_mm.set_instance_color(ri * 2, Color(1, 1, 1, da))
		dust_mm.set_instance_color(ri * 2 + 1, Color(1, 1, 1, da))
		# Dust motes.
		var mote_a := 0.75 * clampf((dust - 0.20) / 0.80, 0.0, 1.0)
		for m in range(4):
			motes_mm.set_instance_color(ri * 4 + m, Color(1, 1, 1, mote_a))
		# Heat shimmer.
		var ha := clampf((heat - heat_warn) * 1.4, 0.0, 0.35)
		heat_mm.set_instance_color(ri, Color(1, 1, 1, ha))
		# Warning LED.
		if heat > heat_warn:
			var blink := 0.5 + 0.5 * sin(time * TAU * 2.0)
			warn_mm.set_instance_color(ri, Color(1.0 * (0.35 + 2.6 * blink), 0.14 * (0.35 + 2.6 * blink), 0.10 * (0.35 + 2.6 * blink), 1.0))
		else:
			warn_mm.set_instance_color(ri, Color(0.10, 0.025, 0.025, 1.0))

		# Rack completion / sign glow.
		var completed := rack.completed
		var sb := WorldPalette.with_energy(col, 0.26 + (1.95 if completed else 0.0) + wave * 2.6)
		sb.a = 1.0
		back_mm.set_instance_color(ri, sb)
		var under_e := 1.25 + (0.55 if completed else 0.0) + wave * 2.2
		var uc := WorldPalette.with_energy(col, under_e)
		if any_loose:
			var flick := 0.70 + 0.30 * (1.0 if sin(time * TAU * 7.0 + float(ri)) > 0.0 else 0.0)
			uc = WorldPalette.with_energy(col, under_e * flick)
		uc.a = 1.0
		under_mm.set_instance_color(ri, uc)
		var bg := WorldPalette.with_energy(col, 0.20 + (2.3 if completed else 0.0) + wave * 3.2)
		bg.a = 1.0
		base_mm.set_instance_color(ri, bg)

	# Row-level visuals.
	var frame_mm := _mm_row_frames.multimesh
	var tray_mm := _mm_tray_strips.multimesh
	var north_mm := _mm_north_bars.multimesh
	for ri in range(_row_ids.size()):
		var row := str(_row_ids[ri])
		var col: Color = _row_colors[ri]
		var row_done := bool(GameState.row_completed.get(row, false))
		var flash := _row_flash_for(ri)
		var frame_e := 1.05 + (1.65 if row_done else 0.0) + flash * 3.2
		var fc := WorldPalette.with_energy(col, frame_e)
		fc.a = 1.0
		for f in range(8):
			frame_mm.set_instance_color(ri * 8 + f, fc)
		var tray_e := 0.20 + (1.75 if row_done else 0.0) + flash * 3.0
		if row_done:
			tray_e += 0.15 * sin(time * 2.0 + float(ri))
		var tc := WorldPalette.with_energy(col, tray_e)
		tc.a = 1.0
		tray_mm.set_instance_color(ri, tc)
		var prog: Dictionary = GameState.row_progress.get(row, {})
		var ratio := float(prog.get("ratio", 0.0))
		var north_e := 2.0 if row_done else (0.30 + 0.65 * ratio)
		var nc := WorldPalette.with_energy(col, north_e)
		nc.a = 1.0
		north_mm.set_instance_color(ri, nc)

	# Control station progress display.
	var total_ports := maxi(1, int(GameState.totals.get("ports", ConfigDB.total_ports)))
	var progress := clampf(float(GameState.sorted_count) / float(total_ports), 0.0, 1.0)
	var fill: MeshInstance3D = _info.get("display_fill", null)
	if fill != null:
		var w := maxf(0.001, 4.4 * progress)
		fill.scale = Vector3(w, 0.085, 0.03)
		fill.position.x = -12.2 + w * 0.5
		fill.visible = progress > 0.0005
	var dl: Label3D = _info.get("display_label", null)
	if dl != null:
		var txt := "%d %%" % int(round(progress * 100.0))
		if txt != _last_display_text:
			_last_display_text = txt
			dl.text = txt
