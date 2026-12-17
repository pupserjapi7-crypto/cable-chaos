class_name CableManager
extends Node3D
## Cable visuals, local Verlet ropes and all cable interaction entry points.
## 640 cables are rendered as MultiMesh glow tubes. Plugged cables become tidy
## static paths to the row tray. Only a small capped set of nearby/held cables
## uses local Verlet simulation. Host/solo mutates GameState; clients forward
## actions through Net and mirror snapshots.

const Builder = preload("res://scripts/physics/cable_pile_builder.gd")
const RopeSim = preload("res://scripts/physics/cable_rope_sim.gd")

const PILE_POINTS := 14
const PILE_SEGMENTS := 13
const CABLE_RADIUS := 0.030
const PATH_RADIUS := 0.035
const MAX_ACTIVE_ROPES := 24
const MAX_FREE_ACTIVE := 8
const FREE_ACTIVE_RADIUS := 7.0
const LABEL_POOL_SIZE := 18
const INSERT_POOL := 8
const INSERT_DURATION := 0.20
const RECOIL_DURATION := 0.24
const FALLBACK_HEAP_CENTER := Vector3(0.0, 0.0, 11.0)
const FALLBACK_HEAP_SIZE := Vector3(12.4, 1.0, 4.6)
const ROW_COLUMN_X: Array[float] = [-17.7, -5.9, 5.9, 17.7]
const ROW_BAND_Z: Array[float] = [-14.0, -9.0, -4.0, 1.0, 6.0]
const SUB_OFFSETS_4: Array[float] = [-1.965, -0.655, 0.655, 1.965]
const SUB_OFFSETS_3: Array[float] = [-1.31, 0.0, 1.31]

const INSTANCE_COLOR_SHADER := """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
uniform float emission_energy : hint_range(0.0, 8.0) = 2.0;
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.30;
	METALLIC = 0.06;
	SPECULAR = 0.55;
	EMISSION = COLOR.rgb * emission_energy;
}
"""

var _ready_done: bool = false
var _world: Node = null
var _next_world_check: float = 0.0
var _built_seed: int = -999999
var _zero_xf: Transform3D = Transform3D.IDENTITY
var _time: float = 0.0

# --- Multimesh render nodes ---
var _seg_mesh: CylinderMesh
var _plug_mesh: CylinderMesh
var _ring_mesh: CylinderMesh
var _dot_mesh: SphereMesh
var _plug_material: ShaderMaterial
var _dyn_material: ShaderMaterial
var _mark_material: StandardMaterial3D
var _row_mats_pile: Dictionary = {}
var _row_mats_path: Dictionary = {}
var _pile_mms: Dictionary = {}      # row -> MultiMesh
var _path_mms: Dictionary = {}      # row -> MultiMesh
var _plug_mm: MultiMesh
var _ring_mm: MultiMesh
var _dot_mm: MultiMesh
var _dyn_mm: MultiMesh
var _dyn_plug_mm: MultiMesh
var _dyn_mark_mm: MultiMesh
var _insert_mm: MultiMesh
var _insert_anims: Dictionary = {}       # cid -> {t, dur, pos, out, color, clicked}
var _recoil_cid: int = -1
var _recoil_until: float = 0.0

# --- Cached static visuals ---
var _cable_points: Dictionary = {}      # cid -> PackedVector3Array
var _cable_mid: Dictionary = {}         # cid -> Vector3
var _row_cables: Dictionary = {}        # row -> Array[int]
var _seg_ranges_by_row: Dictionary = {} # row -> {cid: [start,count]}
var _seg_transforms_by_row: Dictionary = {} # row -> Array[Transform3D]
var _plug_index_by_cable: Dictionary = {} # cid -> int (-1 none)
var _plug_transforms: Array = []
var _ring_ranges: Dictionary = {}       # cid -> [start,count]
var _ring_transforms: Array = []
var _dot_ranges: Dictionary = {}
var _dot_transforms: Array = []

# --- Dirty batching ---
var _dirty_rows: Dictionary = {}
var _dirty_all: bool = false
var _flush_scheduled: bool = false
var _last_snapshot: Dictionary = {}     # cid -> [state, port_id, insertion_quant]

# --- Carry / ownership mirror ---
var _peer_cables: Dictionary = {}       # peer_id -> Array[int]
var _peer_active: Dictionary = {}       # peer_id -> active cid
var _pending_grabs: Dictionary = {}     # cid -> expiry seconds (client optimistic)
var _robot_cables: Dictionary = {}      # robot_id -> cid
var _holder_to_peer: Dictionary = {}    # instance_id -> peer_id

# --- Rope simulation / labels ---
var _active_ropes: Dictionary = {}      # cid -> CableRopeSim
var _active_order: Array[int] = []
var _refresh_timer: float = 0.0
var _label_pool: Array[Label3D] = []
var _label_entries: Array = []          # [{label, cid, follow}]
var _label_timer: float = 0.0
var _drop_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_colorblind: bool = false


func _ready() -> void:
	if not is_in_group("cable_manager"):
		add_to_group("cable_manager")
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_zero_xf = Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3(0.0, -100.0, 0.0))
	_connect_events()
	_build_render_nodes()
	_build_label_pool()
	call_deferred("_initial_setup")


func _connect_events() -> void:
	Events.game_reset.connect(_on_game_reset)
	Events.game_loaded.connect(_on_game_loaded)
	Events.net_state_applied.connect(_on_net_state_applied)
	Events.settings_changed.connect(_on_settings_changed)
	Events.cable_grabbed.connect(_on_cable_grabbed)
	Events.cable_dropped.connect(_on_cable_dropped)
	Events.cable_plugged.connect(_on_cable_plugged)
	Events.cable_rejected.connect(_on_cable_rejected)
	Events.cable_loosened.connect(_on_cable_loosened)
	Events.cable_pressed.connect(_on_cable_pressed)
	Events.cable_unplugged.connect(_on_cable_unplugged)
	Events.net_event_received.connect(_on_net_event_received)


# ===========================================================================
# Setup helpers
# ===========================================================================

func _build_render_nodes() -> void:
	_seg_mesh = CylinderMesh.new()
	_seg_mesh.top_radius = 1.0
	_seg_mesh.bottom_radius = 1.0
	_seg_mesh.height = 1.0
	_seg_mesh.radial_segments = 8
	_seg_mesh.rings = 1
	_seg_mesh.cap_top = true
	_seg_mesh.cap_bottom = true

	_plug_mesh = CylinderMesh.new()
	_plug_mesh.top_radius = 0.044
	_plug_mesh.bottom_radius = 0.060
	_plug_mesh.height = 0.16
	_plug_mesh.radial_segments = 8
	_plug_mesh.rings = 2

	_ring_mesh = CylinderMesh.new()
	_ring_mesh.top_radius = 0.064
	_ring_mesh.bottom_radius = 0.064
	_ring_mesh.height = 0.024
	_ring_mesh.radial_segments = 10
	_ring_mesh.rings = 1

	_dot_mesh = SphereMesh.new()
	_dot_mesh.radius = 0.018
	_dot_mesh.height = 0.036
	_dot_mesh.radial_segments = 6
	_dot_mesh.rings = 3

	_plug_material = _make_color_material(0.85)
	_dyn_material = _make_color_material(1.15)
	_mark_material = StandardMaterial3D.new()
	_mark_material.albedo_color = Color(1.0, 0.95, 0.86)
	_mark_material.roughness = 0.28
	_mark_material.metallic = 0.05
	_mark_material.emission_enabled = true
	_mark_material.emission = Color(1.0, 0.88, 0.64)
	_mark_material.emission_energy_multiplier = 1.1

	for row_v in ConfigDB.get_row_ids():
		var row_id := str(row_v)
		_row_mats_pile[row_id] = _make_row_material(row_id, false)
		_row_mats_path[row_id] = _make_row_material(row_id, true)
		var pile := _make_mmi("Pile_" + row_id, _seg_mesh, _row_mats_pile[row_id], false, 1)
		var paths := _make_mmi("Paths_" + row_id, _seg_mesh, _row_mats_path[row_id], false, 1)
		_pile_mms[row_id] = pile.multimesh
		_path_mms[row_id] = paths.multimesh

	_plug_mm = _make_mmi("PilePlugs", _plug_mesh, _plug_material, true, 1).multimesh
	_ring_mm = _make_mmi("PileMarkRings", _ring_mesh, _mark_material, false, 1).multimesh
	_dot_mm = _make_mmi("PileMarkDots", _dot_mesh, _mark_material, false, 1).multimesh
	_dyn_mm = _make_mmi("DynamicRopes", _seg_mesh, _dyn_material, true, MAX_ACTIVE_ROPES * PILE_SEGMENTS).multimesh
	_dyn_plug_mm = _make_mmi("DynamicPlugs", _plug_mesh, _plug_material, true, MAX_ACTIVE_ROPES).multimesh
	_dyn_mark_mm = _make_mmi("DynamicMarks", _dot_mesh, _mark_material, false, MAX_ACTIVE_ROPES * 5).multimesh
	_insert_mm = _make_mmi("InsertingPlugs", _plug_mesh, _dyn_material, true, INSERT_POOL).multimesh
	for mm in [_dyn_mm, _dyn_plug_mm, _dyn_mark_mm, _insert_mm]:
		mm.visible_instance_count = 0


func _make_color_material(energy: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = INSTANCE_COLOR_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("emission_energy", energy)
	return mat


func _make_row_material(row_id: String, is_path: bool) -> StandardMaterial3D:
	var col: Color = ConfigDB.get_color_for_row(row_id)
	var m := StandardMaterial3D.new()
	m.albedo_color = col.lightened(0.08) if is_path else col.darkened(0.10)
	m.roughness = 0.24
	m.metallic = 0.04
	m.emission_enabled = true
	m.emission = col.lightened(0.10) if is_path else col
	m.emission_energy_multiplier = 1.45 if is_path else 0.95
	return m


func _make_mmi(node_name: String, mesh: Mesh, mat: Material, use_colors: bool, prealloc: int) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 4.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_colors
	mm.mesh = mesh
	mm.instance_count = maxi(1, prealloc)
	mm.visible_instance_count = 0
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)
	return mmi


func _build_label_pool() -> void:
	for i in range(LABEL_POOL_SIZE):
		var l := Label3D.new()
		l.name = "ColorblindLabel_%02d" % i
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.fixed_size = false
		l.pixel_size = 0.0024
		l.font_size = 56
		l.outline_size = 14
		l.modulate = Color(1.0, 1.0, 1.0, 1.0)
		l.outline_modulate = Color(0.02, 0.03, 0.06, 1.0)
		l.no_depth_test = true
		l.shaded = false
		l.double_sided = true
		l.visible = false
		add_child(l)
		l.top_level = true
		_label_pool.append(l)


func _initial_setup() -> void:
	_resolve_world_now()
	_ready_done = true
	_last_colorblind = bool(GameState.get_setting("colorblind", false))
	_full_rebuild()


func _resolve_world_now() -> void:
	var w: Node = null
	if is_inside_tree():
		w = get_tree().get_first_node_in_group("world")
	if w != null and w != _world:
		_world = w
		_next_world_check = _now() + 0.5


# ===========================================================================
# World / fallback geometry
# ===========================================================================

func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _world_valid() -> bool:
	return _world != null and is_instance_valid(_world) and _world.is_inside_tree()


func _update_world_watch() -> void:
	if _now() < _next_world_check:
		return
	_next_world_check = _now() + 0.5
	var w: Node = get_tree().get_first_node_in_group("world") if is_inside_tree() else null
	if w != _world:
		if w != null and is_instance_valid(w):
			_world = w
			if _ready_done:
				_full_rebuild()
		elif _world != null and not is_instance_valid(_world):
			_world = null
			if _ready_done:
				_full_rebuild()


func _fallback_row_origin(row_id: String) -> Vector3:
	var row_ids: Array = ConfigDB.get_row_ids()
	var idx: int = maxi(0, row_ids.find(row_id.to_upper()))
	var col: int = idx % 4
	var band: int = int(idx / 4) % 5
	return Vector3(ROW_COLUMN_X[col], 0.0, ROW_BAND_Z[band])


func _fallback_rack_transform(rack_id: String) -> Transform3D:
	var rid := rack_id.to_upper()
	var row := ConfigDB.get_row_of_rack(rid)
	var ids: Array = ConfigDB.get_rack_ids_in_row(row)
	var n: int = ids.size()
	var i: int = maxi(0, ids.find(rid))
	var off: float = 0.0
	if n == 4:
		off = SUB_OFFSETS_4[clampi(i, 0, 3)]
	elif n == 3:
		off = SUB_OFFSETS_3[clampi(i, 0, 2)]
	else:
		off = (float(i) - float(maxi(0, n - 1)) * 0.5) * 1.31
	var o := _fallback_row_origin(row)
	return Transform3D(Basis.IDENTITY, o + Vector3(off, 0.0, 0.0))


func _fallback_port_transform(rack_id: String, port: Variant) -> Transform3D:
	var idx: int = 0
	if typeof(port) == TYPE_INT or typeof(port) == TYPE_FLOAT:
		idx = int(port)
	else:
		var ps := str(port)
		var p := ps.rfind("P")
		if p >= 0:
			idx = ps.substr(p + 1).to_int() - 1
	idx = maxi(0, idx)
	var rt := _fallback_rack_transform(rack_id)
	var local := Vector3(-0.24 if idx % 2 == 0 else 0.24, 1.16 + float(idx / 2) * 0.125, 0.505)
	return Transform3D(rt.basis, rt.origin + local)


func _get_pile_center() -> Vector3:
	if _world_valid() and _world.has_method("get_pile_center"):
		return _world.call("get_pile_center")
	return FALLBACK_HEAP_CENTER


func _get_pile_size() -> Vector3:
	if _world_valid() and _world.has_method("get_pile_size"):
		return _world.call("get_pile_size")
	return FALLBACK_HEAP_SIZE


func _sample_pile_point(rng: RandomNumberGenerator) -> Vector3:
	if _world_valid() and _world.has_method("get_pile_sample_point"):
		var p: Variant = _world.call("get_pile_sample_point", rng)
		if typeof(p) == TYPE_VECTOR3:
			return p
	var r: float = sqrt(rng.randf())
	var th: float = rng.randf() * TAU
	var x: float = 6.2 * r * cos(th)
	var z: float = 11.0 + 2.3 * r * sin(th)
	var y: float = 0.04 + 0.86 * pow(maxf(0.0, 1.0 - r * r), 0.6) * rng.randf()
	return Vector3(x, y, z)


func _get_port_transform(rack_id: String, port: Variant) -> Transform3D:
	if _world_valid() and _world.has_method("get_port_transform"):
		var tf: Variant = _world.call("get_port_transform", rack_id, port)
		if typeof(tf) == TYPE_TRANSFORM3D:
			return tf
	return _fallback_port_transform(rack_id, port)


func _get_tray_anchor(rack_id: String) -> Vector3:
	if _world_valid() and _world.has_method("get_rack_tray_anchor"):
		return _world.call("get_rack_tray_anchor", rack_id)
	var rt := _fallback_rack_transform(rack_id)
	return Vector3(rt.origin.x, 3.35, rt.origin.z - 0.12)


func _get_row_center_x(row_id: String, rack_id: String) -> float:
	if _world_valid() and _world.has_method("get_row_center"):
		var c: Variant = _world.call("get_row_center", row_id)
		if typeof(c) == TYPE_VECTOR3:
			return (c as Vector3).x
	return _fallback_rack_transform(rack_id).origin.x


func _get_rack_front(rack_id: String) -> Vector3:
	if _world_valid() and _world.has_method("get_rack_front_position"):
		var p: Variant = _world.call("get_rack_front_position", rack_id)
		if typeof(p) == TYPE_VECTOR3:
			return p
	var rt := _fallback_rack_transform(rack_id)
	return Vector3(rt.origin.x, 0.0, rt.origin.z + 1.25)


func _get_spawn_pos(peer_id: int) -> Vector3:
	if _world_valid() and _world.has_method("get_spawn_transform"):
		var tf: Variant = _world.call("get_spawn_transform", peer_id)
		if typeof(tf) == TYPE_TRANSFORM3D:
			var o: Vector3 = (tf as Transform3D).origin
			return Vector3(o.x, 0.0, o.z)
	var slot: int = posmod(peer_id - 1, 6)
	return Vector3(-2.0 + float(slot) * 0.8, 0.0, 17.2)


# ===========================================================================
# Small math helpers
# ===========================================================================

func _basis_along(dir: Vector3) -> Basis:
	var y: Vector3 = dir.normalized() if dir.length_squared() > 0.000001 else Vector3.UP
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x: Vector3 = y.cross(ref)
	if x.length_squared() < 0.000001:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	return Basis(x, y, z)


func _seg_xf(a: Vector3, b: Vector3, radius: float) -> Transform3D:
	var d: Vector3 = b - a
	var l: float = d.length()
	if l < 0.0001:
		return _zero_xf
	var basis := _basis_along(d)
	basis.x *= radius
	basis.y *= l
	basis.z *= radius
	return Transform3D(basis, (a + b) * 0.5)


func _axis_xf(origin: Vector3, axis: Vector3) -> Transform3D:
	return Transform3D(_basis_along(axis), origin)


# ===========================================================================
# Full rebuild / visual construction
# ===========================================================================

func _on_game_reset() -> void:
	if not _ready_done:
		return
	call_deferred("_deferred_full_rebuild")


func _deferred_full_rebuild() -> void:
	if _ready_done:
		_full_rebuild()


func _full_rebuild() -> void:
	if not _ready_done:
		return
	_resolve_world_now()
	_active_ropes.clear()
	_active_order.clear()
	_insert_anims.clear()
	_recoil_cid = -1
	_recoil_until = 0.0
	if _insert_mm != null:
		_insert_mm.visible_instance_count = 0
	_peer_cables.clear()
	_peer_active.clear()
	_pending_grabs.clear()
	_robot_cables.clear()
	_holder_to_peer.clear()
	_dirty_rows.clear()
	_dirty_all = false
	_label_entries.clear()
	for l in _label_pool:
		l.visible = false
	_row_cables.clear()
	for row_v in ConfigDB.get_row_ids():
		_row_cables[str(row_v)] = []
	_cable_points.clear()
	_cable_mid.clear()
	var center := _get_pile_center()
	var size := _get_pile_size()
	var seed_val: int = int(GameState.session_seed)
	if seed_val == 0:
		seed_val = 424242
	_drop_rng.seed = (seed_val * 7919 + 104729) & 0x7fffffff
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val & 0x7fffffff
	var ids: Array = GameState.cables.keys()
	ids.sort()
	for cid_v in ids:
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid_v]
		if cable == null:
			continue
		var anchor := _sample_pile_point(rng)
		var pts: PackedVector3Array = Builder.generate_pile_polyline(anchor, rng, center, size)
		_cable_points[cid] = pts
		_cable_mid[cid] = pts[pts.size() / 2]
		if not _row_cables.has(cable.row):
			_row_cables[cable.row] = []
		_row_cables[cable.row].append(cid)
	_built_seed = int(GameState.session_seed)
	_rebuild_all_visuals()
	_capture_state_snapshot()
	_reconcile_holders_from_state()
	_refresh_active_ropes()
	_refresh_labels(true)
	_update_dynamic_multimeshes()


func _capture_state_snapshot() -> void:
	var snap: Dictionary = {}
	for cid_v in GameState.cables.keys():
		var cable: CableData = GameState.cables[cid_v]
		if cable == null:
			continue
		snap[int(cid_v)] = [cable.state, cable.port_id, int(round(clampf(cable.insertion, 0.0, 1.0) * 50.0))]
	_last_snapshot = snap


func _rebuild_all_visuals() -> void:
	_dirty_all = false
	_dirty_rows.clear()
	for row_v in ConfigDB.get_row_ids():
		_rebuild_row(str(row_v))
	_rebuild_plugs_and_marks()
	_hide_active_static_all()


func _rebuild_row(row_id: String) -> void:
	if not _pile_mms.has(row_id):
		return
	var seg_transforms: Array = []
	var path_transforms: Array = []
	var ranges: Dictionary = {}
	var center := _get_pile_center()
	var size := _get_pile_size()
	for cid_v in _row_cables.get(row_id, []):
		var cid := int(cid_v)
		var cable: CableData = GameState.cables.get(cid)
		if cable == null:
			continue
		if cable.state == GameTypes.CableState.TANGLED:
			var pts: PackedVector3Array = _cable_points.get(cid, PackedVector3Array())
			if pts.size() < 2:
				continue
			var start: int = seg_transforms.size()
			for i in range(pts.size() - 1):
				var tf: Transform3D = _seg_xf(pts[i], pts[i + 1], CABLE_RADIUS)
				if tf != _zero_xf:
					seg_transforms.append(tf)
			if seg_transforms.size() > start:
				ranges[cid] = [start, seg_transforms.size() - start]
		elif cable.state == GameTypes.CableState.PLUGGED or cable.state == GameTypes.CableState.LOOSE:
			var info := _build_attached_path(cid, cable, center, size)
			if info.is_empty():
				continue
			var ppts: PackedVector3Array = info["points"]
			for i in range(ppts.size() - 1):
				var tf2: Transform3D = _seg_xf(ppts[i], ppts[i + 1], PATH_RADIUS)
				if tf2 != _zero_xf:
					path_transforms.append(tf2)
	_seg_ranges_by_row[row_id] = ranges
	_seg_transforms_by_row[row_id] = seg_transforms
	_apply_mm_transforms(_pile_mms[row_id], seg_transforms)
	_apply_mm_transforms(_path_mms[row_id], path_transforms)


func _build_attached_path(cid: int, cable: CableData, _center: Vector3, _size: Vector3) -> Dictionary:
	var rack_id := cable.target_rack_id
	var rack: RackData = GameState.racks.get(rack_id)
	if rack == null:
		return {}
	var port_id := cable.port_id
	if port_id.is_empty():
		for p in rack.ports:
			if p.occupied and p.cable_id == cid:
				port_id = p.id
				break
	if port_id.is_empty():
		return {}
	var ptf := _get_port_transform(rack_id, port_id)
	var origin: Vector3 = ptf.origin
	var normal: Vector3 = ptf.basis.z
	if normal.length_squared() < 0.01:
		normal = Vector3(0.0, 0.0, 1.0)
	normal = normal.normalized()
	var tray := _get_tray_anchor(rack_id)
	var row_cx := _get_row_center_x(cable.row, rack_id)
	var loose: bool = cable.state == GameTypes.CableState.LOOSE
	var ins: float = clampf(cable.insertion if loose else 1.0, 0.0, 1.0)
	var pts: PackedVector3Array = Builder.build_clean_path(origin, normal, tray, row_cx, cid, loose, ins)
	var axis: Vector3 = (pts[1] - pts[0]).normalized() if pts.size() > 1 else normal
	return {"points": pts, "plug_pos": pts[0], "axis": axis}


func _rebuild_plugs_and_marks() -> void:
	var plug_tf: Array = []
	var plug_colors: Array = []
	var ring_tf: Array = []
	var dot_tf: Array = []
	var plug_index: Dictionary = {}
	var ring_ranges: Dictionary = {}
	var dot_ranges: Dictionary = {}
	var center := _get_pile_center()
	var size := _get_pile_size()
	var ids: Array = GameState.cables.keys()
	ids.sort()
	for cid_v in ids:
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid_v]
		if cable == null:
			continue
		var end_pos := Vector3.ZERO
		var axis := Vector3.UP
		var add_plug: bool = false
		if cable.state == GameTypes.CableState.TANGLED:
			var pts: PackedVector3Array = _cable_points.get(cid, PackedVector3Array())
			if pts.size() < 2:
				continue
			end_pos = pts[pts.size() - 1]
			axis = (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
			add_plug = true
		elif cable.state == GameTypes.CableState.PLUGGED or cable.state == GameTypes.CableState.LOOSE:
			var info := _build_attached_path(cid, cable, center, size)
			if info.is_empty():
				continue
			end_pos = info["plug_pos"]
			axis = info["axis"]
		else:
			plug_index[cid] = -1
			ring_ranges[cid] = [ring_tf.size(), 0]
			dot_ranges[cid] = [dot_tf.size(), 0]
			continue
		var plug_center: Vector3 = end_pos + axis * 0.055
		if add_plug:
			plug_index[cid] = plug_tf.size()
			plug_tf.append(_axis_xf(plug_center, axis))
			plug_colors.append(ConfigDB.get_color_for_row(cable.row))
		else:
			plug_index[cid] = -1
		var mdef: Dictionary = ConfigDB.get_marking_def(cable.marking)
		var stripes: int = int(mdef.get("stripes", 0))
		var dots: int = int(mdef.get("dots", 0))
		var r_start: int = ring_tf.size()
		for s in range(stripes):
			var off: float = 0.0 if stripes == 1 else (-0.028 if s == 0 else 0.028)
			ring_tf.append(_axis_xf(plug_center + axis * (0.015 + off), axis))
		ring_ranges[cid] = [r_start, ring_tf.size() - r_start]
		var d_start: int = dot_tf.size()
		if dots > 0:
			var dc: Vector3 = plug_center + axis * 0.018
			var basis := _basis_along(axis)
			var ux: Vector3 = basis.x
			var uz: Vector3 = basis.z
			for d in range(dots):
				var ang: float = TAU * float(d) / float(maxi(1, dots)) + 0.25
				var pos: Vector3 = dc + (ux * cos(ang) + uz * sin(ang)) * 0.060
				dot_tf.append(Transform3D(Basis.IDENTITY, pos))
		dot_ranges[cid] = [d_start, dot_tf.size() - d_start]
	_plug_index_by_cable = plug_index
	_ring_ranges = ring_ranges
	_dot_ranges = dot_ranges
	_plug_transforms = plug_tf
	_ring_transforms = ring_tf
	_dot_transforms = dot_tf
	_apply_mm_transforms(_plug_mm, plug_tf, plug_colors)
	_apply_mm_transforms(_ring_mm, ring_tf)
	_apply_mm_transforms(_dot_mm, dot_tf)


func _apply_mm_transforms(mm: MultiMesh, arr: Array, colors: Array = []) -> void:
	var n: int = arr.size()
	if n <= 0:
		if mm.instance_count != 1:
			mm.instance_count = 1
		mm.visible_instance_count = 0
		return
	if mm.instance_count != n:
		mm.instance_count = n
	mm.visible_instance_count = n
	if mm.use_colors and colors.size() == n:
		for i in range(n):
			mm.set_instance_transform(i, arr[i])
			mm.set_instance_color(i, colors[i])
	else:
		for i in range(n):
			mm.set_instance_transform(i, arr[i])


# ===========================================================================
# Static hide / restore for active simulated cables
# ===========================================================================

func _hide_active_static_all() -> void:
	for cid_v in _active_ropes.keys():
		_hide_cable_static(int(cid_v))


func _hide_cable_static(cid: int) -> void:
	var cable: CableData = GameState.cables.get(cid)
	if cable == null:
		return
	var row: String = cable.row
	if _seg_ranges_by_row.has(row) and (_seg_ranges_by_row[row] as Dictionary).has(cid):
		var rng: Array = _seg_ranges_by_row[row][cid]
		var mm: MultiMesh = _pile_mms[row]
		for i in range(int(rng[0]), int(rng[0]) + int(rng[1])):
			if i >= 0 and i < mm.instance_count:
				mm.set_instance_transform(i, _zero_xf)
	var pi: int = int(_plug_index_by_cable.get(cid, -1))
	if pi >= 0 and pi < _plug_mm.instance_count:
		_plug_mm.set_instance_transform(pi, _zero_xf)
	if _ring_ranges.has(cid):
		var rr: Array = _ring_ranges[cid]
		for i in range(int(rr[0]), int(rr[0]) + int(rr[1])):
			if i >= 0 and i < _ring_mm.instance_count:
				_ring_mm.set_instance_transform(i, _zero_xf)
	if _dot_ranges.has(cid):
		var dr: Array = _dot_ranges[cid]
		for i in range(int(dr[0]), int(dr[0]) + int(dr[1])):
			if i >= 0 and i < _dot_mm.instance_count:
				_dot_mm.set_instance_transform(i, _zero_xf)


func _restore_cable_static(cid: int) -> void:
	var cable: CableData = GameState.cables.get(cid)
	if cable == null or cable.state != GameTypes.CableState.TANGLED:
		return
	var row: String = cable.row
	if _seg_ranges_by_row.has(row) and (_seg_ranges_by_row[row] as Dictionary).has(cid):
		var rng: Array = _seg_ranges_by_row[row][cid]
		var mm: MultiMesh = _pile_mms[row]
		var cache: Array = _seg_transforms_by_row.get(row, [])
		for i in range(int(rng[0]), int(rng[0]) + int(rng[1])):
			if i >= 0 and i < mm.instance_count and i < cache.size():
				mm.set_instance_transform(i, cache[i])
	var pi: int = int(_plug_index_by_cable.get(cid, -1))
	if pi >= 0 and pi < _plug_mm.instance_count and pi < _plug_transforms.size():
		_plug_mm.set_instance_transform(pi, _plug_transforms[pi])
	if _ring_ranges.has(cid) and _ring_ranges[cid][1] > 0:
		var rr: Array = _ring_ranges[cid]
		for i in range(int(rr[0]), int(rr[0]) + int(rr[1])):
			if i < _ring_mm.instance_count and i < _ring_transforms.size():
				_ring_mm.set_instance_transform(i, _ring_transforms[i])
	if _dot_ranges.has(cid) and _dot_ranges[cid][1] > 0:
		var dr: Array = _dot_ranges[cid]
		for i in range(int(dr[0]), int(dr[0]) + int(dr[1])):
			if i < _dot_mm.instance_count and i < _dot_transforms.size():
				_dot_mm.set_instance_transform(i, _dot_transforms[i])


# ===========================================================================
# Dirty batching and state sync
# ===========================================================================

func _queue_dirty_cable(cid: int) -> void:
	if not _ready_done:
		return
	var cable: CableData = GameState.cables.get(cid)
	if cable != null:
		_dirty_rows[cable.row] = true
	_schedule_flush()


func _queue_dirty_all() -> void:
	if not _ready_done:
		return
	_dirty_all = true
	_schedule_flush()


func _schedule_flush() -> void:
	if _flush_scheduled:
		return
	_flush_scheduled = true
	call_deferred("_deferred_flush")


func _deferred_flush() -> void:
	_flush_scheduled = false
	_flush_visual_dirty()


func _flush_visual_dirty() -> void:
	if not _ready_done:
		return
	if _dirty_all:
		_rebuild_all_visuals()
	else:
		if _dirty_rows.is_empty() and _flush_scheduled:
			return
		for row_v in _dirty_rows.keys():
			_rebuild_row(str(row_v))
		_rebuild_plugs_and_marks()
		_hide_active_static_all()
	_dirty_rows.clear()
	_dirty_all = false
	_refresh_labels(true)


func _event_cable_row(cid: int) -> void:
	_queue_dirty_cable(cid)


func _on_game_loaded() -> void:
	if not _ready_done:
		return
	_sync_from_state_light()


func _on_net_state_applied() -> void:
	if not _ready_done:
		return
	_sync_from_state_light()


func _sync_from_state_light() -> void:
	if not _ready_done:
		return
	if int(GameState.session_seed) != _built_seed:
		_full_rebuild()
		return
	var changed: bool = false
	var new_snap: Dictionary = {}
	for cid_v in GameState.cables.keys():
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid_v]
		if cable == null:
			continue
		var entry: Array = [cable.state, cable.port_id, int(round(clampf(cable.insertion, 0.0, 1.0) * 50.0))]
		new_snap[cid] = entry
		var old: Variant = _last_snapshot.get(cid)
		if old == null:
			changed = true
			_dirty_rows[cable.row] = true
			continue
		var old_arr: Array = old
		if old_arr[0] != entry[0] or old_arr[1] != entry[1] or old_arr[2] != entry[2]:
			changed = true
			_dirty_rows[cable.row] = true
			if entry[0] != GameTypes.CableState.TANGLED and entry[0] != GameTypes.CableState.HELD:
				_deactivate_rope(cid, false)
			elif old_arr[0] == GameTypes.CableState.HELD and entry[0] == GameTypes.CableState.TANGLED:
				_deactivate_rope(cid, false)
			elif entry[0] == GameTypes.CableState.HELD and cable.owner_peer < 0:
				_deactivate_rope(cid, false)
	_last_snapshot = new_snap
	_reconcile_holders_from_state()
	if changed:
		_dirty_all = false
		_schedule_flush()
	_refresh_active_ropes()


func _on_settings_changed() -> void:
	if not _ready_done:
		return
	var cb: bool = bool(GameState.get_setting("colorblind", false))
	if cb != _last_colorblind:
		_last_colorblind = cb
	_refresh_labels(true)


func _on_net_event_received(event_name: String, payload: Dictionary) -> void:
	if event_name != "cable_local_drop":
		return
	var cid: int = int(payload.get("cable_id", -1))
	var pts_v: Variant = payload.get("points", null)
	if cid < 0 or typeof(pts_v) != TYPE_PACKED_VECTOR3_ARRAY:
		return
	var pts: PackedVector3Array = pts_v
	if pts.size() < 2:
		return
	_cable_points[cid] = pts
	_cable_mid[cid] = pts[pts.size() / 2]
	_deactivate_rope(cid, false)
	_queue_dirty_cable(cid)


# ===========================================================================
# Cable event handlers (state already changed by GameState)
# ===========================================================================

func _on_cable_grabbed(cid: int, _peer_id: int) -> void:
	var cable: CableData = GameState.cables.get(cid)
	if cable != null and cable.owner_peer < 0:
		_deactivate_rope(cid, false)
	_event_cable_row(cid)


func _on_cable_dropped(cid: int, _peer_id: int) -> void:
	_deactivate_rope(cid, false)
	_remove_cable_from_all_lists(cid)
	_event_cable_row(cid)


func _on_cable_plugged(cid: int, rack_id: String, port_id: String) -> void:
	_deactivate_rope(cid, false)
	_remove_cable_from_all_lists(cid)
	var cable: CableData = GameState.cables.get(cid)
	if cable != null and not port_id.is_empty():
		var tf: Transform3D = _get_port_transform(rack_id, port_id)
		var out_dir: Vector3 = tf.basis.z.normalized()
		if out_dir.length_squared() < 0.5:
			out_dir = Vector3(0.0, 0.0, 1.0)
		_insert_anims[cid] = {
			"t": 0.0, "dur": INSERT_DURATION, "pos": tf.origin, "out": out_dir,
			"color": ConfigDB.get_color_for_row(cable.row), "clicked": false,
		}
	_event_cable_row(cid)


func _on_cable_rejected(cid: int, _rack_id: String, _reason: String) -> void:
	var cable: CableData = GameState.cables.get(cid)
	if cable != null and cable.owner_peer == Net.local_peer_id():
		_recoil_cid = cid
		_recoil_until = _now() + RECOIL_DURATION


func _on_cable_loosened(cid: int, _rack_id: String, _insertion: float) -> void:
	_deactivate_rope(cid, false)
	_event_cable_row(cid)


func _on_cable_pressed(cid: int, _rack_id: String) -> void:
	_deactivate_rope(cid, false)
	_event_cable_row(cid)


func _on_cable_unplugged(cid: int, rack_id: String) -> void:
	_insert_anims.erase(cid)
	_deactivate_rope(cid, false)
	var cable: CableData = GameState.cables.get(cid)
	if cable != null and cable.state == GameTypes.CableState.TANGLED:
		var front := _get_rack_front(rack_id)
		var base := _clamp_outside_heap(Vector3(front.x + _drop_rng.randf_range(-0.55, 0.55), 0.0, front.z + _drop_rng.randf_range(-0.15, 0.45)))
		var pts: PackedVector3Array = Builder.generate_landed_polyline(base, _drop_rng, _get_pile_center(), _get_pile_size())
		_cable_points[cid] = pts
		_cable_mid[cid] = pts[pts.size() / 2]
		_broadcast_landing_points(cid, pts)
	_remove_cable_from_all_lists(cid)
	_event_cable_row(cid)


func _broadcast_landing_points(cid: int, pts: PackedVector3Array) -> void:
	if Net.is_online() and Net.is_host():
		Net.broadcast_event("cable_local_drop", {"cable_id": cid, "points": pts})


# ===========================================================================
# Carry lists / holders
# ===========================================================================

func _carry_capacity() -> int:
	var d: Dictionary = GameState.get_derived_stats()
	return maxi(1, int(d.get("carry_capacity", 1)))


func _peer_id_for_holder(holder: Node3D) -> int:
	if holder != null and is_instance_valid(holder):
		if holder.is_in_group("local_player"):
			return Net.local_peer_id()
		if holder.has_meta("peer_id"):
			return int(holder.get_meta("peer_id"))
		var hid: int = holder.get_instance_id()
		if _holder_to_peer.has(hid):
			return int(_holder_to_peer[hid])
	return Net.local_peer_id()


func _register_holder(holder: Node3D, peer_id: int) -> void:
	if holder != null and is_instance_valid(holder):
		_holder_to_peer[holder.get_instance_id()] = peer_id


func _find_holder_for_peer(peer_id: int) -> Node3D:
	if peer_id <= 0:
		return null
	var local_id: int = Net.local_peer_id()
	var local_player: Node = get_tree().get_first_node_in_group("local_player") if is_inside_tree() else null
	if peer_id == local_id:
		return local_player as Node3D
	if is_inside_tree():
		for n in get_tree().get_nodes_in_group("remote_player"):
			if n is Node3D and n.has_meta("peer_id") and int(n.get_meta("peer_id")) == peer_id:
				return n as Node3D
		var cur := get_tree().current_scene
		if cur != null:
			var named := cur.find_child("Remote_%d" % peer_id, true, false)
			if named is Node3D:
				return named as Node3D
	return null


func _hand_position(holder: Node3D) -> Vector3:
	if holder == null or not is_instance_valid(holder):
		return Vector3(0.0, 1.25, 17.0)
	if holder.has_method("get_hand_position"):
		var p: Variant = holder.call("get_hand_position")
		if typeof(p) == TYPE_VECTOR3:
			return p
	return holder.global_position + holder.global_basis * Vector3(0.26, 1.26, -0.46)


func _add_to_peer_list(peer_id: int, cid: int) -> void:
	var list: Array = _peer_cables.get(peer_id, [])
	if not list.has(cid):
		list.append(cid)
	_peer_cables[peer_id] = list
	_peer_active[peer_id] = cid


func _remove_from_peer_list(peer_id: int, cid: int) -> void:
	var list: Array = _peer_cables.get(peer_id, [])
	var idx: int = list.find(cid)
	if idx != -1:
		list.remove_at(idx)
	_peer_cables[peer_id] = list
	var active: int = int(_peer_active.get(peer_id, -1))
	if active == cid or not list.has(active):
		_peer_active[peer_id] = int(list[list.size() - 1]) if not list.is_empty() else -1


func _remove_robot_cable(cid: int) -> void:
	for rid_v in _robot_cables.keys():
		if int(_robot_cables[rid_v]) == cid:
			_robot_cables.erase(rid_v)


func _remove_cable_from_all_lists(cid: int) -> void:
	for pid_v in _peer_cables.keys():
		if (_peer_cables[pid_v] as Array).has(cid):
			_remove_from_peer_list(int(pid_v), cid)
	_pending_grabs.erase(cid)
	_remove_robot_cable(cid)


func _reconcile_holders_from_state() -> void:
	var local_id: int = Net.local_peer_id()
	var held_by_peer: Dictionary = {}
	var robot_held: Dictionary = {}
	for cid_v in GameState.cables.keys():
		var cable: CableData = GameState.cables[cid_v]
		if cable == null or cable.state != GameTypes.CableState.HELD:
			continue
		var owner: int = cable.owner_peer
		if owner > 0:
			if not held_by_peer.has(owner):
				held_by_peer[owner] = []
			(held_by_peer[owner] as Array).append(cable.id)
		elif owner < 0:
			robot_held[abs(owner)] = cable.id
	var now: float = _now()
	var old_local: Array = _peer_cables.get(local_id, [])
	var local_held: Array = held_by_peer.get(local_id, [])
	var new_local: Array = []
	if Net.is_client():
		for cid_v in old_local:
			var cid: int = int(cid_v)
			if local_held.has(cid):
				new_local.append(cid)
				_pending_grabs.erase(cid)
				continue
			if _pending_grabs.has(cid):
				var exp: float = float(_pending_grabs[cid])
				var cc: CableData = GameState.cables.get(cid)
				if now <= exp and cc != null and cc.state == GameTypes.CableState.TANGLED and cc.owner_peer == 0:
					new_local.append(cid)
				else:
					_pending_grabs.erase(cid)
		for cid_v in local_held:
			if not new_local.has(cid_v):
				new_local.append(cid_v)
			_pending_grabs.erase(cid_v)
	else:
		new_local = local_held.duplicate()
		_pending_grabs.clear()
	var all_peers: Dictionary = {}
	for pid_v in held_by_peer.keys():
		var pid: int = int(pid_v)
		if pid == local_id:
			all_peers[pid] = new_local
		else:
			all_peers[pid] = (held_by_peer[pid] as Array).duplicate()
	if not all_peers.has(local_id):
		all_peers[local_id] = new_local
	_peer_cables = all_peers
	var new_active: Dictionary = {}
	for pid_v in _peer_cables.keys():
		var pid: int = int(pid_v)
		var list: Array = _peer_cables[pid]
		var prev_active: int = int(_peer_active.get(pid, -1))
		if list.has(prev_active):
			new_active[pid] = prev_active
		elif not list.is_empty():
			new_active[pid] = int(list[list.size() - 1])
		else:
			new_active[pid] = -1
	_peer_active = new_active
	_robot_cables = robot_held


func _cycle_peer(peer_id: int, dir: int = 1) -> int:
	var list: Array = _peer_cables.get(peer_id, [])
	if list.is_empty():
		return -1
	var active: int = int(_peer_active.get(peer_id, -1))
	var idx: int = list.find(active)
	if idx == -1:
		idx = list.size() - 1
	else:
		idx = (idx + (1 if dir >= 0 else -1) + list.size()) % list.size()
	_peer_active[peer_id] = int(list[idx])
	return int(list[idx])


# ===========================================================================
# Public player API
# ===========================================================================

func pickup_info(cid: int) -> Dictionary:
	var pts: PackedVector3Array = _cable_points.get(cid, PackedVector3Array())
	if pts.size() < 2:
		return {"position": Vector3.ZERO, "axis": Vector3.UP}
	var a: Vector3 = pts[pts.size() - 2]
	var b: Vector3 = pts[pts.size() - 1]
	var axis: Vector3 = b - a
	axis = axis.normalized() if axis.length_squared() > 0.000001 else Vector3.UP
	return {"position": b, "axis": axis}


func pick_cable(origin: Vector3, dir: Vector3, max_distance: float) -> Dictionary:
	if not _ready_done or max_distance <= 0.0:
		return {"hit": false, "cable_id": -1, "position": Vector3.ZERO, "distance": 0.0}
	var rd: Vector3 = dir.normalized() if dir.length_squared() > 0.000001 else Vector3.FORWARD
	var best_t: float = max_distance + 0.001
	var best_cid: int = -1
	var best_pos := Vector3.ZERO
	for cid_v in GameState.cables.keys():
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid_v]
		if cable == null or cable.state != GameTypes.CableState.TANGLED or cable.owner_peer != 0:
			continue
		if _pending_grabs.has(cid):
			continue
		var pts: PackedVector3Array
		if _active_ropes.has(cid):
			var rope = _active_ropes[cid]
			pts = rope.points
		else:
			pts = _cable_points.get(cid, PackedVector3Array())
		if pts.size() < 2:
			continue
		# Plug end first (forgiving sphere).
		var plug_center: Vector3 = pts[pts.size() - 1]
		var t_plug: float = _ray_sphere(origin, rd, plug_center, 0.16)
		if t_plug >= 0.0 and t_plug < best_t:
			best_t = t_plug
			best_cid = cid
			best_pos = origin + rd * t_plug
		for i in range(pts.size() - 1):
			var t_hit: float = _ray_segment(rd, origin, pts[i], pts[i + 1], 0.105)
			if t_hit >= 0.0 and t_hit < best_t:
				best_t = t_hit
				best_cid = cid
				best_pos = origin + rd * t_hit
	if best_cid < 0:
		return {"hit": false, "cable_id": -1, "position": Vector3.ZERO, "distance": 0.0}
	return {"hit": true, "cable_id": best_cid, "position": best_pos, "distance": best_t}


func _ray_sphere(origin: Vector3, rd: Vector3, center: Vector3, radius: float) -> float:
	var oc: Vector3 = center - origin
	var t: float = oc.dot(rd)
	if t < 0.0:
		return -1.0
	var d2: float = oc.length_squared() - t * t
	if d2 > radius * radius:
		return -1.0
	return maxf(0.0, t - sqrt(maxf(0.0, radius * radius - d2)))


func _ray_segment(rd: Vector3, origin: Vector3, a: Vector3, b: Vector3, radius: float) -> float:
	var v: Vector3 = b - a
	var w0: Vector3 = origin - a
	var bb: float = rd.dot(v)
	var cc: float = v.dot(v)
	var dd: float = w0.dot(rd)
	var ee: float = w0.dot(v)
	if cc < 0.000001:
		return _ray_sphere(origin, rd, a, radius)
	var denom: float = cc - bb * bb
	var s: float = 0.0
	if denom > 0.000001:
		s = clampf((ee - dd * bb) / denom, 0.0, 1.0)
	# recompute closest ray parameter from unclamped segment first
	var s_unclamped: float = (ee - dd * bb) / denom if denom > 0.000001 else 0.0
	if s_unclamped < 0.0:
		s = 0.0
	elif s_unclamped > 1.0:
		s = 1.0
	var q: Vector3 = a + v * s
	var t: float = (q - origin).dot(rd)
	if t < 0.0:
		t = 0.0
		# nearest segment point to ray origin
		s = clampf((origin - a).dot(v) / cc, 0.0, 1.0)
		q = a + v * s
		if (q - origin).length() > radius:
			return -1.0
		return 0.0
	var closest_ray: Vector3 = origin + rd * t
	if closest_ray.distance_to(q) > radius:
		return -1.0
	return t


func player_grab(cable_id: int, holder: Node3D) -> bool:
	if not _ready_done:
		return false
	var peer_id: int = _peer_id_for_holder(holder)
	var cable: CableData = GameState.cables.get(cable_id)
	if cable == null or cable.state != GameTypes.CableState.TANGLED:
		return false
	if cable.owner_peer != 0 and cable.owner_peer != peer_id:
		return false
	if Net.is_client():
		var list: Array = _peer_cables.get(peer_id, [])
		if list.size() >= _carry_capacity() or list.has(cable_id):
			return false
		list.append(cable_id)
		_peer_cables[peer_id] = list
		_peer_active[peer_id] = cable_id
		_pending_grabs[cable_id] = _now() + 1.0
		_register_holder(holder, peer_id)
		Net.send_action("grab_cable", {"cable_id": cable_id})
		_refresh_active_ropes()
		return true
	return host_grab(cable_id, peer_id, holder)


func player_cycle_held(holder: Node3D, dir: int = 1) -> int:
	return _cycle_peer(_peer_id_for_holder(holder), dir)


func player_drop_held(holder: Node3D, drop_all: bool = false) -> void:
	if not _ready_done:
		return
	var peer_id: int = _peer_id_for_holder(holder)
	var list: Array = _peer_cables.get(peer_id, [])
	if list.is_empty():
		return
	var active: int = int(_peer_active.get(peer_id, int(list[list.size() - 1])))
	var to_drop: Array = []
	if drop_all:
		to_drop = list.duplicate()
	elif list.has(active):
		to_drop = [active]
	else:
		to_drop = [int(list[list.size() - 1])]
	if Net.is_client():
		for cid_v in to_drop:
			var cid: int = int(cid_v)
			Net.send_action("drop_cable", {"cable_id": cid})
			_pending_grabs.erase(cid)
			_remove_from_peer_list(peer_id, cid)
		_refresh_active_ropes()
		return
	for cid_v in to_drop:
		host_drop(int(cid_v), peer_id)


func player_try_plug(holder: Node3D, rack_id: String, port_id: String = "") -> Dictionary:
	if not _ready_done:
		return {"ok": false, "reason": "not_ready"}
	var rid: String = rack_id.to_upper()
	var peer_id: int = _peer_id_for_holder(holder)
	var list: Array = _peer_cables.get(peer_id, [])
	if list.is_empty():
		return {"ok": false, "reason": "nothing_held"}
	var active: int = int(_peer_active.get(peer_id, int(list[list.size() - 1])))
	var chosen: int = -1
	if list.has(active):
		var ac: CableData = GameState.cables.get(active)
		if ac != null and ac.target_rack_id == rid:
			chosen = active
	if chosen == -1:
		for cid_v in list:
			var c: CableData = GameState.cables.get(int(cid_v))
			if c != null and c.target_rack_id == rid:
				chosen = int(cid_v)
				break
	if chosen == -1:
		chosen = active if list.has(active) else int(list[list.size() - 1])
	_peer_active[peer_id] = chosen
	if Net.is_client():
		Net.send_action("plug_cable", {"cable_id": chosen, "rack_id": rid, "port_id": port_id})
		return {"ok": true, "pending": true, "cable_id": chosen, "rack_id": rid, "port_id": port_id}
	return host_plug(chosen, rid, port_id)


func player_press_loose(cable_id: int, _holder: Node3D = null) -> bool:
	if not _ready_done:
		return false
	if Net.is_client():
		var cable: CableData = GameState.cables.get(cable_id)
		if cable == null or cable.state != GameTypes.CableState.LOOSE:
			return false
		Net.send_action("press_cable", {"cable_id": cable_id})
		return true
	return host_press_loose(cable_id)


func get_held_cables(holder: Node3D) -> Array:
	var peer_id: int = _peer_id_for_holder(holder)
	var list: Array = _peer_cables.get(peer_id, [])
	return list.duplicate()


func get_active_cable(holder: Node3D) -> int:
	var peer_id: int = _peer_id_for_holder(holder)
	var list: Array = _peer_cables.get(peer_id, [])
	if list.is_empty():
		return -1
	var active: int = int(_peer_active.get(peer_id, -1))
	if list.has(active):
		return active
	return int(list[list.size() - 1])


# ===========================================================================
# Host-authoritative API
# ===========================================================================

func _clamp_outside_heap(p: Vector3) -> Vector3:
	var c := _get_pile_center()
	var s := _get_pile_size()
	var rx: float = maxf(0.1, s.x * 0.5 + 0.65)
	var rz: float = maxf(0.1, s.z * 0.5 + 0.65)
	var dx: float = (p.x - c.x) / rx
	var dz: float = (p.z - c.z) / rz
	var n: float = sqrt(dx * dx + dz * dz)
	if n < 1.0:
		if n < 0.0001:
			p.z = c.z + rz
		else:
			p.x = c.x + dx / n * rx
			p.z = c.z + dz / n * rz
	p.x = clampf(p.x, -25.2, 25.2)
	p.z = clampf(p.z, -19.2, 19.2)
	p.y = 0.0
	return p


func _landing_base_for_peer(peer_id: int, holder: Node3D, rack_id: String = "") -> Vector3:
	var base := Vector3.ZERO
	if holder != null and is_instance_valid(holder):
		var fwd: Vector3 = -holder.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() < 0.01:
			fwd = Vector3.FORWARD
		fwd = fwd.normalized()
		base = holder.global_position + fwd * 0.75
		base.y = 0.0
	elif not rack_id.is_empty():
		base = _get_rack_front(rack_id)
		base.x += _drop_rng.randf_range(-0.45, 0.45)
		base.z += _drop_rng.randf_range(-0.1, 0.35)
	else:
		base = _get_spawn_pos(peer_id) + Vector3(_drop_rng.randf_range(-0.4, 0.4), 0.0, -0.6)
	return _clamp_outside_heap(base)


func host_grab(cable_id: int, peer_id: int, holder: Node3D = null) -> bool:
	if not _ready_done or Net.is_client():
		return false
	var cable: CableData = GameState.cables.get(cable_id)
	if cable == null or cable.state != GameTypes.CableState.TANGLED:
		return false
	if cable.owner_peer != 0 and cable.owner_peer != peer_id:
		return false
	var list: Array = _peer_cables.get(peer_id, [])
	if list.has(cable_id):
		_peer_active[peer_id] = cable_id
		return true
	if list.size() >= _carry_capacity():
		return false
	if not GameState.hold_cable(cable_id, peer_id):
		return false
	list.append(cable_id)
	_peer_cables[peer_id] = list
	_peer_active[peer_id] = cable_id
	if holder != null and is_instance_valid(holder):
		_register_holder(holder, peer_id)
	_refresh_active_ropes()
	return true


func host_drop(cable_id: int, peer_id: int) -> bool:
	if not _ready_done or Net.is_client():
		return false
	var cable: CableData = GameState.cables.get(cable_id)
	if cable == null or cable.state != GameTypes.CableState.HELD:
		return false
	if cable.owner_peer != 0 and cable.owner_peer != peer_id:
		return false
	var owner_peer: int = peer_id if cable.owner_peer == 0 else cable.owner_peer
	var holder := _find_holder_for_peer(owner_peer)
	if holder == null and owner_peer == peer_id:
		var cur := get_tree().get_first_node_in_group("local_player") if is_inside_tree() else null
		if owner_peer == Net.local_peer_id():
			holder = cur as Node3D
	var base := _landing_base_for_peer(owner_peer, holder)
	var pts: PackedVector3Array = Builder.generate_landed_polyline(base, _drop_rng, _get_pile_center(), _get_pile_size())
	_cable_points[cable_id] = pts
	_cable_mid[cable_id] = pts[pts.size() / 2]
	if not GameState.drop_cable(cable_id, owner_peer):
		return false
	_deactivate_rope(cable_id, false)
	_remove_cable_from_all_lists(cable_id)
	_broadcast_landing_points(cable_id, pts)
	_queue_dirty_cable(cable_id)
	_refresh_active_ropes()
	return true


func host_plug(cable_id: int, rack_id: String, port_id: String = "") -> Dictionary:
	if not _ready_done or Net.is_client():
		return {"ok": false, "reason": "not_host"}
	var cable: CableData = GameState.cables.get(cable_id)
	if cable == null:
		return {"ok": false, "reason": "unknown_cable"}
	var res: Dictionary = GameState.plug_cable(cable_id, rack_id, port_id)
	if bool(res.get("ok", false)):
		_deactivate_rope(cable_id, false)
		_remove_cable_from_all_lists(cable_id)
		_queue_dirty_cable(cable_id)
		_refresh_active_ropes()
	return res


func host_press_loose(cable_id: int) -> bool:
	if not _ready_done or Net.is_client():
		return false
	var ok: bool = GameState.press_cable(cable_id)
	if ok:
		_deactivate_rope(cable_id, false)
		_queue_dirty_cable(cable_id)
	return ok


func robot_reserve_cable(cable_id: int, robot_id: int) -> bool:
	if not _ready_done or Net.is_client():
		return false
	var rid: int = absi(robot_id)
	if rid == 0:
		rid = 1
	var cable: CableData = GameState.cables.get(cable_id)
	if cable == null or cable.state != GameTypes.CableState.TANGLED or cable.owner_peer != 0:
		return false
	if not GameState.hold_cable(cable_id, -rid):
		return false
	_robot_cables[rid] = cable_id
	_deactivate_rope(cable_id, false)
	_queue_dirty_cable(cable_id)
	return true


func robot_plug(cable_id: int, rack_id: String) -> Dictionary:
	if not _ready_done or Net.is_client():
		return {"ok": false, "reason": "not_host"}
	var res: Dictionary = host_plug(cable_id, rack_id, "")
	if bool(res.get("ok", false)):
		_remove_robot_cable(cable_id)
	return res


func robot_release(cable_id: int, robot_id: int) -> void:
	if not _ready_done or Net.is_client():
		return
	var cable: CableData = GameState.cables.get(cable_id)
	if cable == null or cable.state != GameTypes.CableState.HELD:
		return
	var rid: int = absi(robot_id)
	if rid == 0:
		rid = 1
	if cable.owner_peer != 0 and absi(cable.owner_peer) != rid:
		return
	var base := _landing_base_for_peer(0, null, cable.target_rack_id)
	var pts: PackedVector3Array = Builder.generate_landed_polyline(base, _drop_rng, _get_pile_center(), _get_pile_size())
	_cable_points[cable_id] = pts
	_cable_mid[cable_id] = pts[pts.size() / 2]
	if GameState.drop_cable(cable_id, -rid):
		_deactivate_rope(cable_id, false)
		_remove_robot_cable(cable_id)
		_broadcast_landing_points(cable_id, pts)
		_queue_dirty_cable(cable_id)


# ===========================================================================
# Active rope selection and local Verlet simulation
# ===========================================================================

func _deactivate_rope(cid: int, restore_static: bool) -> void:
	if not _active_ropes.has(cid):
		return
	_active_ropes.erase(cid)
	_active_order.erase(cid)
	if restore_static:
		_restore_cable_static(cid)


func _refresh_active_ropes() -> void:
	if not _ready_done:
		return
	var desired: Dictionary = {}      # cid -> mode (0 free, 1 held)
	var held_ids: Array = []
	var free_slots: int = 0
	var local_id: int = Net.local_peer_id()
	# Held cables owned by players (robots hide the cable; their own mesh carries it).
	var held_candidates: Array = []
	for cid_v in GameState.cables.keys():
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid_v]
		if cable == null or cable.state != GameTypes.CableState.HELD or cable.owner_peer <= 0:
			continue
		if cable.owner_peer == local_id:
			held_candidates.insert(0, cid)
		else:
			held_candidates.append(cid)
	for cid_v in held_candidates:
		if held_ids.size() >= MAX_ACTIVE_ROPES:
			break
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid]
		if cable.owner_peer == local_id or _find_holder_for_peer(cable.owner_peer) != null:
			held_ids.append(cid)
			desired[cid] = 1
	free_slots = mini(MAX_FREE_ACTIVE, MAX_ACTIVE_ROPES - held_ids.size())
	if free_slots > 0 and GameState.game_active:
		var local_player := get_tree().get_first_node_in_group("local_player") as Node3D if is_inside_tree() else null
		if local_player != null and is_instance_valid(local_player):
			var ppos: Vector3 = local_player.global_position
			var cand: Array = []
			var max_d2: float = FREE_ACTIVE_RADIUS * FREE_ACTIVE_RADIUS
			for cid_v in GameState.cables.keys():
				var cid := int(cid_v)
				if desired.has(cid) or _pending_grabs.has(cid):
					continue
				var cable: CableData = GameState.cables[cid_v]
				if cable == null or cable.state != GameTypes.CableState.TANGLED or cable.owner_peer != 0:
					continue
				var mid: Vector3 = _cable_mid.get(cid, Vector3.ZERO)
				var d2: float = mid.distance_squared_to(ppos)
				if d2 <= max_d2:
					cand.append([d2, cid])
			cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
			for i in range(mini(free_slots, cand.size())):
				desired[int(cand[i][1])] = 0
	# Prune
	var to_remove: Array = []
	for cid_v in _active_ropes.keys():
		var cid := int(cid_v)
		if not desired.has(cid):
			to_remove.append(cid)
	for cid_v in to_remove:
		var cable: CableData = GameState.cables.get(int(cid_v))
		var restore: bool = cable != null and cable.state == GameTypes.CableState.TANGLED
		_deactivate_rope(int(cid_v), restore)
	# Update existing + add new
	for cid_v in desired.keys():
		var cid := int(cid_v)
		var mode: int = int(desired[cid])
		var cable: CableData = GameState.cables.get(cid)
		if cable == null:
			continue
		if _active_ropes.has(cid):
			var rope = _active_ropes[cid]
			if mode == 1 and rope.mode != 1:
				rope.set_held(cable.owner_peer)
			elif mode == 0 and rope.mode != 0:
				rope.set_free(0)
			continue
		var pts: PackedVector3Array = _cable_points.get(cid, PackedVector3Array())
		if pts.size() < 2:
			continue
		var color: Color = ConfigDB.get_color_for_row(cable.row)
		var new_rope = RopeSim.new()
		new_rope.setup(pts, cable, color, mode, cable.owner_peer if mode == 1 else 0)
		_active_ropes[cid] = new_rope
		if cable.state == GameTypes.CableState.TANGLED:
			_hide_cable_static(cid)
	_active_order.clear()
	for cid_v in desired.keys():
		var cid := int(cid_v)
		if _active_ropes.has(cid):
			_active_order.append(cid)


func _rope_pin_target(rope, cid: int) -> Vector3:
	if rope.mode == 0:
		return rope.anchor_point
	var holder := _find_holder_for_peer(rope.owner_peer)
	if holder == null or not is_instance_valid(holder):
		return rope.points[rope.points.size() - 1]
	var hand := _hand_position(holder)
	var list: Array = _peer_cables.get(rope.owner_peer, [])
	var idx: int = list.find(cid)
	if idx < 0:
		idx = 0
	var right: Vector3 = holder.global_basis.x
	var up: Vector3 = Vector3.UP
	var off: Vector3 = right * (float(idx % 3) * 0.075 - 0.075) + up * (-0.025 * float(idx))
	var target: Vector3 = hand + off
	# Rejected plug: the held cable visibly slides back toward the player.
	if cid == _recoil_cid and _now() < _recoil_until:
		var k: float = clampf((_recoil_until - _now()) / RECOIL_DURATION, 0.0, 1.0)
		target += holder.global_basis.z * (0.26 * k) + Vector3.UP * (0.05 * k)
	return target


func _process(delta: float) -> void:
	_update_world_watch()
	if not _ready_done:
		return
	_time += delta
	_update_insert_anims(delta)
	_refresh_timer -= delta
	_label_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 0.25
		_expire_pending()
		_poll_loose_visuals()
		_refresh_active_ropes()
	if not _active_ropes.is_empty():
		var step: float = clampf(delta, 0.0, 1.0 / 20.0)
		if step > 0.0:
			var substeps: int = 2 if step > 0.022 else 1
			var sub_dt: float = step / float(substeps)
			var center := _get_pile_center()
			var size := _get_pile_size()
			for cid_v in _active_order:
				var cid := int(cid_v)
				if not _active_ropes.has(cid):
					continue
				var rope = _active_ropes[cid]
				var pin := _rope_pin_target(rope, cid)
				for _s in range(substeps):
					rope.simulate(sub_dt, pin, center, size)
				_cable_points[cid] = rope.points
				_cable_mid[cid] = rope.points[rope.points.size() / 2]
		_update_dynamic_multimeshes()
		_update_follow_labels()
	else:
		if _dyn_mm.visible_instance_count != 0:
			_dyn_mm.visible_instance_count = 0
			_dyn_plug_mm.visible_instance_count = 0
			_dyn_mark_mm.visible_instance_count = 0
	if _label_timer <= 0.0:
		_label_timer = 0.25
		_refresh_labels(false)


## Host simulation updates loose cable insertion without Events; poll it so the
## plug keeps sliding out visually until it falls out or gets pressed.
func _poll_loose_visuals() -> void:
	if not _ready_done:
		return
	var changed: bool = false
	for cid_v in GameState.cables.keys():
		var cable: CableData = GameState.cables[cid_v]
		if cable == null or cable.state != GameTypes.CableState.LOOSE:
			continue
		var cid := int(cid_v)
		var q: int = int(round(clampf(cable.insertion, 0.0, 1.0) * 50.0))
		var old: Variant = _last_snapshot.get(cid)
		if old == null or int((old as Array)[0]) != GameTypes.CableState.LOOSE:
			_last_snapshot[cid] = [cable.state, cable.port_id, q]
			_dirty_rows[cable.row] = true
			changed = true
		elif int((old as Array)[2]) != q:
			_last_snapshot[cid] = [cable.state, cable.port_id, q]
			_dirty_rows[cable.row] = true
			changed = true
	if changed:
		_schedule_flush()


func _expire_pending() -> void:
	if _pending_grabs.is_empty():
		return
	var now: float = _now()
	for cid_v in _pending_grabs.keys():
		if float(_pending_grabs[cid_v]) < now:
			_pending_grabs.erase(cid_v)


func _update_dynamic_multimeshes() -> void:
	var seg_mm: MultiMesh = _dyn_mm
	var plug_mm: MultiMesh = _dyn_plug_mm
	var mark_mm: MultiMesh = _dyn_mark_mm
	var seg_idx: int = 0
	var rope_idx: int = 0
	var mark_idx: int = 0
	for cid_v in _active_order:
		var cid := int(cid_v)
		if not _active_ropes.has(cid):
			continue
		var rope = _active_ropes[cid]
		var pts: PackedVector3Array = rope.points
		var n: int = pts.size()
		if n < 2:
			continue
		var col: Color = rope.color
		for i in range(n - 1):
			if seg_idx >= seg_mm.instance_count:
				break
			seg_mm.set_instance_transform(seg_idx, _seg_xf(pts[i], pts[i + 1], 0.036 if rope.mode == 1 else CABLE_RADIUS))
			seg_mm.set_instance_color(seg_idx, col)
			seg_idx += 1
		var endp: Vector3 = pts[n - 1]
		var axis: Vector3 = (pts[n - 1] - pts[n - 2]).normalized()
		if axis.length_squared() < 0.0001:
			axis = Vector3.UP
		var plug_center: Vector3 = endp + axis * 0.055
		if rope_idx < plug_mm.instance_count:
			plug_mm.set_instance_transform(rope_idx, _axis_xf(plug_center, axis))
			plug_mm.set_instance_color(rope_idx, col)
		var mdef: Dictionary = ConfigDB.get_marking_def(rope.marking)
		var stripes: int = int(mdef.get("stripes", 0))
		var dots: int = int(mdef.get("dots", 0))
		var basis := _basis_along(axis)
		var bead_n: int = maxi(stripes, 1 if dots > 0 else 0)
		if stripes > 0 and dots == 0:
			bead_n = stripes
		elif dots > 0:
			bead_n = dots
		else:
			bead_n = 0
		if dots > 0:
			var dc: Vector3 = plug_center + axis * 0.018
			for d in range(dots):
				if mark_idx >= mark_mm.instance_count:
					break
				var ang: float = TAU * float(d) / float(maxi(1, dots)) + 0.25
				var pos: Vector3 = dc + (basis.x * cos(ang) + basis.z * sin(ang)) * 0.060
				mark_mm.set_instance_transform(mark_idx, Transform3D(Basis.IDENTITY, pos))
				mark_idx += 1
		elif stripes > 0:
			for s in range(stripes):
				if mark_idx >= mark_mm.instance_count:
					break
				var off: float = 0.0 if stripes == 1 else (-0.028 if s == 0 else 0.028)
				mark_mm.set_instance_transform(mark_idx, Transform3D(Basis.IDENTITY.scaled(Vector3(1.2, 1.2, 1.2)), plug_center + axis * (0.015 + off)))
				mark_idx += 1
		rope_idx += 1
	seg_mm.visible_instance_count = seg_idx
	plug_mm.visible_instance_count = mini(rope_idx, plug_mm.instance_count)
	mark_mm.visible_instance_count = mark_idx


## Visual insertion progress 0 -> 1: the plug slides from in front of the
## port into the socket and clicks at 1.0 (Rastklick).
func _update_insert_anims(delta: float) -> void:
	if _insert_mm == null:
		return
	if _insert_anims.is_empty():
		if _insert_mm.visible_instance_count != 0:
			_insert_mm.visible_instance_count = 0
		return
	var idx := 0
	var done: Array = []
	for cid_v in _insert_anims.keys():
		var cid := int(cid_v)
		var a: Dictionary = _insert_anims[cid_v]
		a["t"] = float(a.get("t", 0.0)) + delta
		var dur: float = maxf(0.05, float(a.get("dur", INSERT_DURATION)))
		var k: float = clampf(float(a["t"]) / dur, 0.0, 1.0)
		var e: float = 1.0 - pow(1.0 - k, 3.0)
		var out_dir: Vector3 = a.get("out", Vector3(0.0, 0.0, 1.0))
		var port_pos: Vector3 = a.get("pos", Vector3.ZERO)
		var center: Vector3 = port_pos + out_dir * (0.24 * (1.0 - e)) - out_dir * 0.055
		if idx < _insert_mm.instance_count:
			_insert_mm.set_instance_transform(idx, _axis_xf(center, -out_dir))
			_insert_mm.set_instance_color(idx, a.get("color", Color.WHITE))
			idx += 1
		if k >= 1.0:
			if not bool(a.get("clicked", false)):
				a["clicked"] = true
				Events.sfx_requested.emit(GameTypes.SFX_PLUG, port_pos)
			done.append(cid)
	_insert_mm.visible_instance_count = idx
	for cid_v in done:
		_insert_anims.erase(cid_v)


func _update_follow_labels() -> void:
	if _label_entries.is_empty():
		return
	for i in range(mini(_label_entries.size(), _label_pool.size())):
		var e: Dictionary = _label_entries[i]
		if not bool(e.get("follow", false)):
			continue
		var label: Label3D = _label_pool[i]
		var cid: int = int(e.get("cid", -1))
		if _active_ropes.has(cid):
			var rope = _active_ropes[cid]
			var pts: PackedVector3Array = rope.points
			if pts.size() > 0:
				label.global_position = pts[pts.size() - 1] + Vector3(0.0, 0.17, 0.0)


# ===========================================================================
# Colorblind plug labels (pool, near player + active)
# ===========================================================================

func _refresh_labels(force: bool = false) -> void:
	if not _ready_done:
		return
	var cb: bool = bool(GameState.get_setting("colorblind", false))
	if not cb:
		if force or not _label_entries.is_empty():
			_label_entries.clear()
			for l in _label_pool:
				l.visible = false
		return
	var entries: Array = []
	# 1) Active / held cables always get a label.
	for cid_v in _active_order:
		var cid := int(cid_v)
		if not _active_ropes.has(cid):
			continue
		var rope = _active_ropes[cid]
		if entries.size() >= _label_pool.size():
			break
		entries.append({"cid": cid, "follow": true})
	# 2) Nearest TANGLED pile plugs around the local player.
	var free_entries: Array = []
	if GameState.game_active and is_inside_tree():
		var lp := get_tree().get_first_node_in_group("local_player") as Node3D
		if lp != null and is_instance_valid(lp):
			var cam_pos: Vector3 = lp.global_position + Vector3(0.0, 1.5, 0.0)
			if lp.has_method("get_camera_position"):
				var cp: Variant = lp.call("get_camera_position")
				if typeof(cp) == TYPE_VECTOR3:
					cam_pos = cp
			var max_d2: float = 9.0 * 9.0
			for cid_v in GameState.cables.keys():
				var cid := int(cid_v)
				if _active_ropes.has(cid) or _pending_grabs.has(cid):
					continue
				var cable: CableData = GameState.cables[cid_v]
				if cable == null or cable.state != GameTypes.CableState.TANGLED or cable.owner_peer != 0:
					continue
				var pts: PackedVector3Array = _cable_points.get(cid, PackedVector3Array())
				if pts.size() < 2:
					continue
				var pp: Vector3 = pts[pts.size() - 1]
				var d2: float = pp.distance_squared_to(cam_pos)
				if d2 <= max_d2:
					free_entries.append([d2, cid, pp])
			free_entries.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for fe in free_entries:
		if entries.size() >= _label_pool.size():
			break
		entries.append({"cid": int(fe[1]), "follow": false, "pos": fe[2]})
	for i in range(_label_pool.size()):
		var label: Label3D = _label_pool[i]
		if i >= entries.size():
			label.visible = false
			continue
		var e: Dictionary = entries[i]
		var cid: int = int(e["cid"])
		var cable: CableData = GameState.cables.get(cid)
		if cable == null:
			label.visible = false
			continue
		label.text = cable.target_rack_id
		var pos := Vector3.ZERO
		if bool(e.get("follow", false)):
			var rope = _active_ropes.get(cid)
			if rope != null and rope.points.size() > 0:
				pos = rope.points[rope.points.size() - 1] + Vector3(0.0, 0.17, 0.0)
		else:
			pos = (e["pos"] as Vector3) + Vector3(0.0, 0.17, 0.0)
		label.global_position = pos
		label.visible = true
	_label_entries = entries
