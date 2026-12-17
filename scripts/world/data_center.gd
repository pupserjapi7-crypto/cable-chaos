class_name DataCenter
extends Node3D
## Cable Chaos - Halle 01. Procedural data center hall built from MAP_SPEC.md.
## World API is binding for all other modules (see MAP_SPEC section 11).
## The world never simulates gameplay: it reads GameState and animates.

const HALL_MIN := WorldLayout.HALL_MIN
const HALL_MAX := WorldLayout.HALL_MAX
const COLUMN_X: Array[float] = WorldLayout.COLUMN_X
const BAND_Z: Array[float] = WorldLayout.BAND_Z
const RACK_SIZE := WorldLayout.RACK_SIZE
const TRAY_Y := WorldLayout.TRAY_Y
const MAIN_HEAP_CENTER := WorldLayout.MAIN_HEAP_CENTER
const MAIN_HEAP_SIZE := WorldLayout.MAIN_HEAP_SIZE
const SPAWN_POINT := WorldLayout.SPAWN_POINT
const SHOP_TERMINAL_POS := WorldLayout.SHOP_TERMINAL_POS
const CONSOLE_POS := WorldLayout.CONSOLE_POS

var _nav: WorldNavGrid
var _visuals: WorldVisuals
var _static_info: Dictionary = {}
var _built := false
var _state_timer := 0.0
var _scanner_target := ""
var _rack_boxes: Array = []


func _ready() -> void:
	add_to_group("world")
	_build()


func _build() -> void:
	if _built:
		return
	var t0 := Time.get_ticks_msec()
	_nav = WorldNavGrid.new()
	_nav.build()
	# Analytic rack boxes for get_rack_interaction (independent of physics).
	_rack_boxes.clear()
	for d in ConfigDB.rack_defs:
		var rid := str(d.get("id", ""))
		var rt := WorldLayout.rack_transform(rid)
		_rack_boxes.append({
			"id": rid,
			"center": Vector3(rt.origin.x, 1.10, rt.origin.z),
			"half": Vector3(1.15 * 0.5, 2.20 * 0.5, 0.95 * 0.5),
			"x": rt.origin.x,
			"z": rt.origin.z,
		})
	var builder := HallBuilder.new()
	_static_info = builder.build(self)
	_visuals = WorldVisuals.new()
	add_child(_visuals)
	_visuals.setup(self, _static_info)
	_visuals.update_state()
	_connect_events()
	_built = true
	print("[World] Halle 01 built in %d ms (racks=%d, ports=%d)" % [Time.get_ticks_msec() - t0, ConfigDB.total_racks, ConfigDB.total_ports])


func _connect_events() -> void:
	if not Events.game_reset.is_connected(_on_game_reset):
		Events.game_reset.connect(_on_game_reset)
	if not Events.game_started.is_connected(_on_game_started):
		Events.game_started.connect(_on_game_started)
	if not Events.game_loaded.is_connected(_on_state_changed):
		Events.game_loaded.connect(_on_state_changed)
	if not Events.net_state_applied.is_connected(_on_state_changed):
		Events.net_state_applied.connect(_on_state_changed)
	if not Events.upgrade_purchased.is_connected(_on_upgrade_purchased):
		Events.upgrade_purchased.connect(_on_upgrade_purchased)
	if not Events.settings_changed.is_connected(_on_settings_changed):
		Events.settings_changed.connect(_on_settings_changed)
	if not Events.row_completed.is_connected(_on_row_completed):
		Events.row_completed.connect(_on_row_completed)
	if not Events.hall_online.is_connected(_on_hall_online):
		Events.hall_online.connect(_on_hall_online)
	if not Events.rack_cleaned.is_connected(_on_rack_cleaned):
		Events.rack_cleaned.connect(_on_rack_cleaned)
	if not Events.rack_vented.is_connected(_on_rack_vented):
		Events.rack_vented.connect(_on_rack_vented)


func _process(delta: float) -> void:
	if not _built:
		return
	_state_timer -= delta
	if _state_timer <= 0.0:
		_state_timer = 0.2
		if _visuals != null:
			_visuals.update_state()


func _refresh_immediate() -> void:
	if _visuals != null:
		_visuals.update_state()


# ---------------------------------------------------------------------------
# Event reactions
# ---------------------------------------------------------------------------

func _on_game_reset() -> void:
	_scanner_target = ""
	if _visuals != null:
		_visuals.reset_visual_state()
		_visuals.update_state()


func _on_game_started(_is_multiplayer: bool) -> void:
	_refresh_immediate()


func _on_state_changed() -> void:
	_refresh_immediate()


func _on_upgrade_purchased(_id: String, _level: int) -> void:
	_refresh_immediate()


func _on_settings_changed() -> void:
	_refresh_immediate()


func _on_row_completed(row: String, _reward: float) -> void:
	if _visuals != null:
		_visuals.start_row_wave(row)


func _on_hall_online(_reward: float) -> void:
	if _visuals != null:
		_visuals.start_hall_wave()


func _on_rack_cleaned(rack_id: String, amount: float) -> void:
	if _visuals != null and amount > 0.0:
		_visuals.spawn_clean_fx(rack_id)


func _on_rack_vented(rack_id: String, amount: float) -> void:
	if _visuals != null and amount > 0.0:
		_visuals.spawn_vent_fx(rack_id)


# ---------------------------------------------------------------------------
# Public World API (MAP_SPEC section 11)
# ---------------------------------------------------------------------------

func get_spawn_transform(peer_id: int = 1) -> Transform3D:
	# Online: use the stable roster color index as the spawn slot. Sorting by
	# peer id would shift slots when a client joins late and can put a late
	# joiner on a spawn slot that another player already occupies.
	var slot := posmod(peer_id - 1, 6)
	if Net.is_online() and not Net.players.is_empty():
		var info: Dictionary = Net.players.get(peer_id, {})
		if not info.is_empty() and info.has("color_index"):
			slot = posmod(int(info.get("color_index", 0)), 6)
	return WorldLayout.spawn_transform(slot + 1)


func get_shop_terminal_position() -> Vector3:
	return SHOP_TERMINAL_POS


func get_console_position() -> Vector3:
	return CONSOLE_POS


func get_robot_dock(slot: int) -> Vector3:
	return WorldLayout.robot_dock(slot)


func get_rack_transform(rack_id: String) -> Transform3D:
	return WorldLayout.rack_transform(rack_id)


func get_rack_front_position(rack_id: String) -> Vector3:
	return WorldLayout.rack_front_position(rack_id)


func get_rack_sign_position(rack_id: String) -> Vector3:
	return WorldLayout.rack_sign_position(rack_id)


func get_rack_tray_anchor(rack_id: String) -> Vector3:
	return WorldLayout.rack_tray_anchor(rack_id)


func get_port_transform(rack_id: String, port: Variant) -> Transform3D:
	return WorldLayout.port_transform(rack_id, port)


func get_rack_port_positions(rack_id: String) -> Array[Vector3]:
	return WorldLayout.port_positions(rack_id)


func get_row_transform(row: String) -> Transform3D:
	return WorldLayout.row_transform(row)


func get_row_center(row: String) -> Vector3:
	return WorldLayout.row_center(row)


func get_row_sign_position(row: String) -> Vector3:
	return WorldLayout.row_sign_position(row)


func get_pile_center() -> Vector3:
	return MAIN_HEAP_CENTER


func get_pile_size() -> Vector3:
	return MAIN_HEAP_SIZE


func get_pile_sample_point(rng: RandomNumberGenerator) -> Vector3:
	return WorldLayout.pile_sample_point(rng)


func is_walkable(x: float, z: float) -> bool:
	return _nav.is_walkable(x, z) if _nav != null else false


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if _nav == null:
		return PackedVector3Array()
	return _nav.find_path(from, to)


## Scanner highlight extension (pulsing arrow, ring and frame around the rack).
func set_scanner_target(rack_id: String, active: bool = true) -> void:
	var rid := rack_id.to_upper()
	if not active or rid.is_empty() or not ConfigDB.has_rack(rid):
		_scanner_target = ""
		if _visuals != null:
			_visuals.set_scanner_target("", false)
		return
	_scanner_target = rid
	if _visuals != null:
		_visuals.set_scanner_target(rid, true)


func get_scanner_target() -> String:
	return _scanner_target


# ---------------------------------------------------------------------------
# Analytic rack interaction (headless-safe, no physics needed)
# ---------------------------------------------------------------------------

func _ray_aabb(origin: Vector3, dir: Vector3, center: Vector3, half: Vector3) -> Array:
	var tmin := -1.0e20
	var tmax := 1.0e20
	var normal := Vector3.ZERO
	for axis in range(3):
		var o: float
		var d: float
		var c: float
		var h: float
		if axis == 0:
			o = origin.x; d = dir.x; c = center.x; h = half.x
		elif axis == 1:
			o = origin.y; d = dir.y; c = center.y; h = half.y
		else:
			o = origin.z; d = dir.z; c = center.z; h = half.z
		if absf(d) < 1.0e-8:
			if o < c - h or o > c + h:
				return [false, 0.0, Vector3.ZERO]
			continue
		var inv := 1.0 / d
		var t1 := (c - h - o) * inv
		var t2 := (c + h - o) * inv
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		if t1 > tmin:
			tmin = t1
			var s := -1.0 if d > 0.0 else 1.0
			if axis == 0:
				normal = Vector3(s, 0, 0)
			elif axis == 1:
				normal = Vector3(0, s, 0)
			else:
				normal = Vector3(0, 0, s)
		if t1 > tmax:
			return [false, 0.0, Vector3.ZERO]
		if t2 < tmax:
			tmax = t2
		if tmin > tmax:
			return [false, 0.0, Vector3.ZERO]
	if tmax < 0.0:
		return [false, 0.0, Vector3.ZERO]
	if tmin >= 0.0:
		return [true, tmin, normal]
	return [true, tmax, Vector3.ZERO]


func get_rack_interaction(camera_origin: Vector3, camera_dir: Vector3, max_distance: float = 5.0) -> Dictionary:
	var max_d := maxf(0.05, max_distance)
	var result := {
		"hit": false, "kind": "none", "rack_id": "", "port_id": "",
		"loose_cable_id": -1, "distance": max_d,
		"position": camera_origin + camera_dir * max_d, "normal": Vector3.ZERO,
	}
	if camera_dir.length_squared() < 1.0e-10:
		return result
	var dir := camera_dir.normalized()
	var best_t := max_d + 0.001
	var best_id := ""
	var best_normal := Vector3.ZERO
	for rb in _rack_boxes:
		var box: Dictionary = rb
		var hit := _ray_aabb(camera_origin, dir, box["center"], box["half"])
		if bool(hit[0]) and float(hit[1]) >= 0.0 and float(hit[1]) <= max_d and float(hit[1]) < best_t:
			best_t = float(hit[1])
			best_id = str(box["id"])
			best_normal = hit[2]
	if best_id.is_empty():
		return result

	var hit_pos := camera_origin + dir * best_t
	var rack: RackData = GameState.racks.get(best_id)
	var chosen_port_id := ""
	var loose_id := -1
	var kind := "rack"
	var port_positions: Array[Vector3] = WorldLayout.port_positions(best_id)
	if rack != null:
		# Find loose cable near the ray or near the surface hit first.
		var best_loose_d := 999.0
		for i in range(mini(rack.ports.size(), port_positions.size())):
			var port: PortData = rack.ports[i]
			if not (port.occupied and port.quality < 0.99):
				continue
			var ppos := port_positions[i]
			var plug_pos := ppos + Vector3(0, 0, 0.14)
			var tc := clampf((plug_pos - camera_origin).dot(dir), 0.0, max_d + 0.15)
			var closest := camera_origin + dir * tc
			var d_ray := plug_pos.distance_to(closest)
			var d_hit := hit_pos.distance_to(ppos)
			var d_port := hit_pos.distance_to(ppos)
			if tc <= max_d + 0.15 and (d_ray <= 0.24 or d_hit <= 0.24):
				var score := minf(d_ray, d_hit)
				if score < best_loose_d:
					best_loose_d = score
					loose_id = port.cable_id
					chosen_port_id = port.id
					kind = "loose"
					best_t = tc if tc >= 0.0 else best_t
		# Otherwise nearest FREE port to the hit point. If the rack is full,
		# leave port_id empty so GameState reports "rack_full" (not port_occupied).
		if chosen_port_id.is_empty():
			var nearest_d := 999.0
			for i in range(mini(rack.ports.size(), port_positions.size())):
				var port: PortData = rack.ports[i]
				if port.occupied:
					continue
				var d := hit_pos.distance_to(port_positions[i])
				if d < nearest_d:
					nearest_d = d
					chosen_port_id = port.id
	result["hit"] = true
	result["kind"] = kind
	result["rack_id"] = best_id
	result["port_id"] = chosen_port_id
	result["loose_cable_id"] = loose_id
	result["distance"] = best_t
	result["position"] = camera_origin + dir * best_t
	result["normal"] = best_normal
	return result
