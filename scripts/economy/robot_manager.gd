class_name RobotManager
extends Node3D
## Host-simulated helper robots (sorting, cleaning, maintenance, cooling).
## Visible on every peer; clients only interpolate replicated states from
## EconomySim.apply_robot_state(). Uses World.find_path and CableManager's
## robot_* API, with tolerant fallbacks when a module is absent.

const RobotVisualScript := preload("res://scripts/economy/robot_visual.gd")
const KINDS: Array[String] = ["helper", "cleaner", "maintenance", "cooler"]
const KIND_NUMERIC_BASE: Dictionary = {"helper": 1000, "cleaner": 2000, "maintenance": 3000, "cooler": 4000}
const KIND_ACCENTS: Dictionary = {
	"helper": Color("#FFB23F"),
	"cleaner": Color("#4FF0C8"),
	"maintenance": Color("#FF7DA8"),
	"cooler": Color("#59C7FF"),
}
# Fallbacks matching MAP_SPEC, used only when World is not available.
const FALLBACK_COLUMN_X := [-17.7, -5.9, 5.9, 17.7]
const FALLBACK_BAND_Z := [-14.0, -9.0, -4.0, 1.0, 6.0]
const OFFSETS_4 := [-1.965, -0.655, 0.655, 1.965]
const OFFSETS_3 := [-1.31, 0.0, 1.31]

var economy: Node = null

var _world: Node = null
var _cable_manager: Node = null
var _robots: Dictionary = {}
var _visuals: Dictionary = {}
var _order: Array = []
var _assignments: Dictionary = {}
var _last_counts: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _rack_front_cache: Dictionary = {}
var _rack_front_world_id: int = 0


func _ready() -> void:
	add_to_group("robots")
	if economy == null:
		economy = get_parent()
	_reset_rng()
	sync_from_game_state()


func setup_economy(econ: Node) -> void:
	economy = econ


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func get_robots() -> Array:
	var result: Array = []
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if robot.is_empty():
			continue
		result.append({
			"id": str(robot["id"]),
			"kind": str(robot["kind"]),
			"index": int(robot["index"]),
			"assignment": str(robot["assignment"]),
			"state": _display_state(robot),
			"detail_state": str(robot["state"]),
			"position": robot["pos"],
			"carrying_cable": int(robot["carrying_cable"]),
			"target_rack": str(robot["target_rack"]),
		})
	return result


## Coarse state names used by the UI/localization (idle, moving, carrying, working).
func _display_state(robot: Dictionary) -> String:
	var state := str(robot["state"])
	match state:
		"idle":
			return "idle"
		"to_heap":
			return "moving"
		"to_rack":
			return "carrying" if int(robot["carrying_cable"]) >= 0 else "moving"
		"returning":
			return "moving"
		"picking", "plugging", "cleaning", "cooling", "maintenance":
			return "working"
	return "working"


func get_assignments() -> Dictionary:
	var out: Dictionary = {}
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if not robot.is_empty():
			out[str(robot["id"])] = str(robot["assignment"])
	return out


func get_robot_visual(robot_id: String) -> Node3D:
	var vis: Variant = _visuals.get(robot_id)
	if vis != null and is_instance_valid(vis):
		return vis as Node3D
	return null


func export_robot_state() -> Array:
	var states: Array = []
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if robot.is_empty():
			continue
		var pos: Vector3 = robot["pos"]
		states.append({
			"id": str(robot["id"]),
			"kind": str(robot["kind"]),
			"index": int(robot["index"]),
			"assignment": str(robot["assignment"]),
			"pos": Vector3(snappedf(pos.x, 0.001), 0.0, snappedf(pos.z, 0.001)),
			"yaw": snappedf(float(robot["yaw"]), 0.001),
			"state": str(robot["state"]),
			"carrying_cable": int(robot["carrying_cable"]),
			"target_rack": str(robot["target_rack"]),
		})
	return states


func apply_robot_state(states: Array) -> void:
	var seen: Dictionary = {}
	for state_v in states:
		if typeof(state_v) != TYPE_DICTIONARY:
			continue
		var sd: Dictionary = state_v
		var robot_id := str(sd.get("id", ""))
		if robot_id.is_empty():
			continue
		var kind := str(sd.get("kind", _kind_from_id(robot_id)))
		if not KINDS.has(kind):
			kind = _kind_from_id(robot_id)
		if not KINDS.has(kind):
			continue
		var index := int(sd.get("index", _index_from_id(robot_id)))
		if index <= 0:
			index = maxi(1, _index_from_id(robot_id))
		var is_new := not _robots.has(robot_id)
		if is_new:
			_create_robot(robot_id, kind, index)
		var robot: Dictionary = _robots[robot_id]
		var new_assignment := _sanitize_assignment(str(sd.get("assignment", robot["assignment"])))
		if new_assignment != "" and new_assignment != str(robot["assignment"]):
			robot["assignment"] = new_assignment
			_assignments[robot_id] = new_assignment
			Events.robot_assignment_changed.emit(robot_id, new_assignment)
		robot["state"] = str(sd.get("state", robot["state"]))
		robot["target_rack"] = str(sd.get("target_rack", ""))
		robot["carrying_cable"] = int(sd.get("carrying_cable", -1))
		var pos_v: Variant = sd.get("pos", robot["pos"])
		var net_pos: Vector3 = robot["pos"]
		if pos_v is Vector3:
			net_pos = Vector3((pos_v as Vector3).x, 0.0, (pos_v as Vector3).z)
		robot["net_pos"] = net_pos
		robot["net_yaw"] = float(sd.get("yaw", robot["yaw"]))
		if is_new:
			robot["pos"] = net_pos
			robot["yaw"] = float(robot["net_yaw"])
		seen[robot_id] = true
	# States are a full snapshot: drop robots that are no longer present.
	for robot_id_v in _robots.keys().duplicate():
		if not seen.has(str(robot_id_v)):
			_remove_robot(str(robot_id_v), false)
	_rebuild_order()
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if not robot.is_empty():
			_update_visual(robot, 0.0, true)


## Host/local assignment API. Validates scope and cancels a current task.
func assign_robot(robot_id: String, assignment: String) -> bool:
	if not Net.is_host() or not _robots.has(robot_id):
		return false
	var clean := _sanitize_assignment(assignment)
	if clean == "":
		return false
	var robot: Dictionary = _robots[robot_id]
	_assignments[robot_id] = clean
	if str(robot["assignment"]) == clean:
		return true
	robot["assignment"] = clean
	if Net.is_host() and int(robot["carrying_cable"]) >= 0:
		_release_robot_cable(robot)
	_release_claim(robot, null)
	robot["state"] = "idle"
	robot["cooldown"] = 0.25
	robot["path"] = PackedVector3Array()
	robot["path_index"] = 0
	robot["target_rack"] = ""
	robot["target_cable"] = -1
	Events.robot_assignment_changed.emit(robot_id, clean)
	return true


func _sanitize_assignment(raw: String) -> String:
	var s := raw.strip_edges().to_upper()
	if s.is_empty() or s == "ALL":
		return "ALL"
	if s.begins_with("ROW:"):
		var row := s.substr(4).strip_edges()
		if ConfigDB.get_row_ids().has(row):
			return "ROW:" + row
		return ""
	if s.begins_with("RACK:") or s.begins_with("SUB:"):
		var rid := s.substr(5).strip_edges() if s.begins_with("RACK:") else s.substr(4).strip_edges()
		if ConfigDB.has_rack(rid):
			return "RACK:" + rid
		return ""
	return ""


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func on_session_reset() -> void:
	var had := _last_counts.duplicate()
	_clear_all_robots()
	_assignments.clear()
	_last_counts.clear()
	_reset_rng()
	for kind in KINDS:
		if int(had.get(kind, 0)) > 0:
			Events.robot_changed.emit(kind, 0)
	sync_from_game_state()


func on_session_loaded(saved_assignments: Dictionary) -> void:
	var had := _last_counts.duplicate()
	_clear_all_robots()
	_assignments.clear()
	_last_counts.clear()
	for id_v in saved_assignments.keys():
		var clean := _sanitize_assignment(str(saved_assignments[id_v]))
		if clean != "":
			_assignments[str(id_v)] = clean
	_reset_rng()
	for kind in KINDS:
		if int(had.get(kind, 0)) > 0:
			Events.robot_changed.emit(kind, 0)
	sync_from_game_state()


func sync_from_game_state() -> void:
	var desired: Dictionary = {}
	for kind in KINDS:
		desired[kind] = maxi(0, GameState.get_robot_count(kind))
	var had := _last_counts.duplicate()
	var touched: Dictionary = {}
	# Remove robots above the desired count.
	for robot_id_v in _robots.keys().duplicate():
		var robot_id := str(robot_id_v)
		var robot: Dictionary = _robots[robot_id]
		var kind := str(robot["kind"])
		if int(robot["index"]) > int(desired.get(kind, 0)):
			_remove_robot(robot_id, true)
			touched[kind] = true
	# Add missing robots.
	for kind in KINDS:
		for i in range(1, int(desired[kind]) + 1):
			var robot_id := "%s_%d" % [kind, i]
			if not _robots.has(robot_id):
				_create_robot(robot_id, kind, i)
				touched[kind] = true
	_rebuild_order()
	for kind in KINDS:
		var count := int(desired[kind])
		if int(_last_counts.get(kind, 0)) != count:
			touched[kind] = true
		_last_counts[kind] = count
	for kind in KINDS:
		if touched.has(kind):
			var count := int(desired[kind])
			if count > 0 or int(had.get(kind, 0)) > 0:
				Events.robot_changed.emit(kind, count)


func _reset_rng() -> void:
	_rng.seed = (int(GameState.session_seed) ^ 0x0B07C0DE) & 0x7FFFFFFF


func _clear_all_robots() -> void:
	for robot_id_v in _visuals.keys().duplicate():
		_free_visual(str(robot_id_v))
	_visuals.clear()
	_robots.clear()
	_order.clear()


func _remove_robot(robot_id: String, release_cable: bool) -> void:
	if not _robots.has(robot_id):
		return
	var robot: Dictionary = _robots[robot_id]
	if release_cable and Net.is_host() and int(robot["carrying_cable"]) >= 0:
		_release_robot_cable(robot)
	_free_visual(robot_id)
	_robots.erase(robot_id)
	_assignments.erase(robot_id)


func _free_visual(robot_id: String) -> void:
	var vis: Variant = _visuals.get(robot_id)
	if vis != null and is_instance_valid(vis):
		var node := vis as Node3D
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()
	_visuals.erase(robot_id)


func _create_robot(robot_id: String, kind: String, index: int) -> void:
	if _robots.has(robot_id):
		return
	var idx_order := _robots.size()
	var slot := idx_order % 6
	var ring := int(idx_order / 6)
	var dock := _compute_dock(slot, ring)
	var accent: Color = KIND_ACCENTS.get(kind, Color("#FFB23F"))
	var assignment := _sanitize_assignment(str(_assignments.get(robot_id, "ALL")))
	if assignment == "":
		assignment = "ALL"
	_assignments[robot_id] = assignment
	var numeric_id := int(KIND_NUMERIC_BASE.get(kind, 9000)) + index
	var robot: Dictionary = {
		"id": robot_id,
		"kind": kind,
		"index": index,
		"numeric_id": numeric_id,
		"assignment": assignment,
		"pos": dock,
		"yaw": 0.0,
		"state": "idle",
		"target_rack": "",
		"target_cable": -1,
		"carrying_cable": -1,
		"claim_key": "",
		"path": PackedVector3Array(),
		"path_index": 0,
		"work_timer": 0.0,
		"work_elapsed": 0.0,
		"work_tick": 0.0,
		"action_timer": 0.0,
		"cooldown": 0.45 + 0.12 * float(index),
		"dock_slot": slot,
		"dock_ring": ring,
		"order": idx_order,
		"net_pos": dock,
		"net_yaw": 0.0,
		"visual_carry": -2,
		"accent": accent,
	}
	_robots[robot_id] = robot
	var visual: Node3D = RobotVisualScript.new() as Node3D
	visual.name = "Visual_" + robot_id
	add_child(visual)
	if visual.has_method("setup"):
		visual.call("setup", kind, accent, index)
	_visuals[robot_id] = visual
	_rebuild_order()
	_update_visual(robot, 0.0, true)


func _rebuild_order() -> void:
	_order.clear()
	for kind in KINDS:
		var ids: Array = []
		for robot_id_v in _robots.keys():
			if str((_robots[robot_id_v] as Dictionary)["kind"]) == kind:
				ids.append(str(robot_id_v))
		ids.sort_custom(func(a: String, b: String) -> bool:
			return int((_robots[a] as Dictionary)["index"]) < int((_robots[b] as Dictionary)["index"])
		)
		_order.append_array(ids)
	for n in range(_order.size()):
		var robot: Dictionary = _robots[_order[n]]
		robot["order"] = n
		robot["dock_slot"] = n % 6
		robot["dock_ring"] = int(n / 6)


# ---------------------------------------------------------------------------
# Processing
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	if Net.is_host():
		if GameState.game_active:
			_simulate_host(dt)
		else:
			for robot_id_v in _order:
				var robot: Dictionary = _robots.get(robot_id_v, {})
				if not robot.is_empty():
					_update_visual(robot, dt, false)
	else:
		_simulate_client(dt)


func _simulate_client(dt: float) -> void:
	var blend := 1.0 - exp(-12.0 * dt)
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if robot.is_empty():
			continue
		var target_pos: Vector3 = robot.get("net_pos", robot["pos"])
		var pos: Vector3 = (robot["pos"] as Vector3).lerp(target_pos, blend)
		pos.y = 0.0
		robot["pos"] = pos
		robot["yaw"] = lerp_angle(float(robot["yaw"]), float(robot.get("net_yaw", robot["yaw"])), blend)
		_update_visual(robot, dt, false)


func _simulate_host(dt: float) -> void:
	if _robots.is_empty():
		return
	var derived: Dictionary = GameState.get_derived_stats()
	var claims: Dictionary = {}
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if robot.is_empty():
			continue
		var key := str(robot["claim_key"])
		if key != "":
			claims[key] = str(robot_id_v)
	var move_speed := _move_speed(derived)
	for robot_id_v in _order:
		var robot: Dictionary = _robots.get(robot_id_v, {})
		if robot.is_empty():
			continue
		_simulate_robot(robot, dt, derived, claims, move_speed)
		_update_visual(robot, dt, false)


func _simulate_robot(robot: Dictionary, dt: float, derived: Dictionary, claims: Dictionary, move_speed: float) -> void:
	match str(robot["state"]):
		"idle":
			robot["cooldown"] = float(robot["cooldown"]) - dt
			if float(robot["cooldown"]) <= 0.0:
				_decide_work(robot, claims, derived)
		"to_heap", "to_rack", "returning":
			if _move_along_path(robot, dt, move_speed):
				_handle_arrival(robot, derived, claims)
		"picking":
			_tick_picking(robot, dt, claims)
		"plugging":
			_tick_plugging(robot, dt, claims)
		"cleaning":
			_tick_cleaning(robot, dt, derived, claims)
		"cooling":
			_tick_cooling(robot, dt, derived, claims)
		"maintenance":
			_tick_maintenance(robot, dt, derived, claims)
		_:
			_reset_task(robot, claims, 0.3)


func _decide_work(robot: Dictionary, claims: Dictionary, derived: Dictionary) -> void:
	var kind := str(robot["kind"])
	var handled := false
	match kind:
		"helper":
			handled = _decide_helper(robot, claims, derived)
		"cleaner":
			var rid := _pick_rack(robot, claims, "clean:", "clean")
			handled = rid != "" and _start_rack_job(robot, "clean:" + rid, rid, claims)
		"cooler":
			var rid2 := _pick_rack(robot, claims, "cool:", "cool")
			handled = rid2 != "" and _start_rack_job(robot, "cool:" + rid2, rid2, claims)
		"maintenance":
			var rid3 := _pick_rack(robot, claims, "maint:", "maintenance")
			handled = rid3 != "" and _start_rack_job(robot, "maint:" + rid3, rid3, claims)
	if not handled:
		_head_to_dock_or_wait(robot, claims)


func _decide_helper(robot: Dictionary, claims: Dictionary, _derived: Dictionary) -> bool:
	var cid := _pick_helper_cable(robot, claims)
	if cid < 0:
		return false
	var cable: CableData = GameState.cables.get(cid)
	if cable == null:
		return false
	if not _acquire_claim(robot, "cable:%d" % cid, claims):
		return false
	robot["target_cable"] = cid
	robot["target_rack"] = str(cable.target_rack_id)
	var path := _build_path(robot["pos"], _pile_sample())
	robot["path"] = path
	robot["path_index"] = 0
	robot["state"] = "to_heap"
	if path.is_empty():
		_reset_task(robot, claims, 0.4)
	return true


func _start_rack_job(robot: Dictionary, claim_key: String, rack_id: String, claims: Dictionary) -> bool:
	if not _acquire_claim(robot, claim_key, claims):
		return false
	var path := _build_path(robot["pos"], _get_rack_front(rack_id))
	if path.is_empty():
		_reset_task(robot, claims, 0.35)
		return true
	robot["target_rack"] = rack_id
	robot["target_cable"] = -1
	robot["path"] = path
	robot["path_index"] = 0
	robot["state"] = "to_rack"
	return true


func _head_to_dock_or_wait(robot: Dictionary, claims: Dictionary) -> void:
	_release_claim(robot, claims)
	robot["target_rack"] = ""
	robot["target_cable"] = -1
	var dock := _dock_for_robot(robot)
	if _dist_2d(robot["pos"], dock) > 0.85:
		var path := _build_path(robot["pos"], dock)
		if not path.is_empty():
			robot["path"] = path
			robot["path_index"] = 0
			robot["state"] = "returning"
			return
	robot["state"] = "idle"
	robot["cooldown"] = 0.55 + 0.12 * float(robot["index"])


func _reset_task(robot: Dictionary, claims: Dictionary, cooldown: float) -> void:
	_release_claim(robot, claims)
	robot["state"] = "idle"
	robot["cooldown"] = cooldown
	robot["path"] = PackedVector3Array()
	robot["path_index"] = 0
	robot["target_rack"] = ""
	robot["target_cable"] = -1
	robot["work_timer"] = 0.0
	robot["work_elapsed"] = 0.0
	robot["work_tick"] = 0.0
	robot["action_timer"] = 0.0


func _finish_work_at_rack(robot: Dictionary, claims: Dictionary) -> void:
	_reset_task(robot, claims, 0.15)


# ---------------------------------------------------------------------------
# Arrival and work ticks
# ---------------------------------------------------------------------------

func _handle_arrival(robot: Dictionary, derived: Dictionary, claims: Dictionary) -> void:
	var prev_state := str(robot["state"])
	robot["path"] = PackedVector3Array()
	robot["path_index"] = 0
	match prev_state:
		"returning":
			robot["state"] = "idle"
			robot["cooldown"] = 0.35
		"to_heap":
			var cid := int(robot["target_cable"])
			var cable: CableData = GameState.cables.get(cid)
			if cable != null and cable.state == GameTypes.CableState.TANGLED and cable.owner_peer == 0:
				robot["state"] = "picking"
				robot["work_timer"] = maxf(0.15, _helper_pick_time(derived))
			else:
				_reset_task(robot, claims, 0.3)
		"to_rack":
			var kind := str(robot["kind"])
			var rid := str(robot["target_rack"])
			if kind == "helper":
				var cid2 := int(robot["target_cable"])
				var cable2: CableData = GameState.cables.get(cid2)
				var owned := cable2 != null and cable2.state == GameTypes.CableState.HELD and cable2.owner_peer == -int(robot["numeric_id"])
				var can_plug := bool(GameState.can_accept_cable(cid2, rid).get("ok", false))
				if owned and can_plug:
					robot["state"] = "plugging"
					robot["work_timer"] = maxf(0.2, _helper_place_time(derived))
				else:
					_release_robot_cable(robot)
					_reset_task(robot, claims, 0.4)
			elif kind == "cleaner":
				var rack: RackData = GameState.racks.get(rid)
				if rack != null and rack.dust > 0.005:
					robot["state"] = "cleaning"
					robot["work_elapsed"] = 0.0
					robot["work_tick"] = 0.0
				else:
					_reset_task(robot, claims, 0.12)
			elif kind == "cooler":
				var rack2: RackData = GameState.racks.get(rid)
				if rack2 != null and rack2.heat > 0.005:
					robot["state"] = "cooling"
					robot["work_elapsed"] = 0.0
					robot["work_tick"] = 0.0
				else:
					_reset_task(robot, claims, 0.12)
			elif kind == "maintenance":
				var rack3: RackData = GameState.racks.get(rid)
				if rack3 != null and rack3.get_loose_ports().size() > 0:
					robot["state"] = "maintenance"
					robot["work_elapsed"] = 0.0
					robot["action_timer"] = _maintenance_interval(derived) * 0.45
				else:
					_reset_task(robot, claims, 0.15)
			else:
				_reset_task(robot, claims, 0.3)
		_:
			_reset_task(robot, claims, 0.3)


func _tick_picking(robot: Dictionary, dt: float, claims: Dictionary) -> void:
	robot["work_timer"] = float(robot["work_timer"]) - dt
	if float(robot["work_timer"]) > 0.0:
		return
	var cid := int(robot["target_cable"])
	var cable: CableData = GameState.cables.get(cid)
	if cable == null or cable.state != GameTypes.CableState.TANGLED or cable.owner_peer != 0:
		_reset_task(robot, claims, 0.3)
		return
	if not bool(GameState.can_accept_cable(cid, str(cable.target_rack_id)).get("ok", false)):
		_reset_task(robot, claims, 0.3)
		return
	var numeric := int(robot["numeric_id"])
	var cm := _get_cable_manager()
	var ok := false
	if cm != null and cm.has_method("robot_reserve_cable"):
		ok = bool(cm.call("robot_reserve_cable", cid, numeric))
	else:
		ok = GameState.hold_cable(cid, -numeric)
	if not ok:
		_reset_task(robot, claims, 0.3)
		return
	cable = GameState.cables.get(cid)
	if cable == null or cable.state != GameTypes.CableState.HELD or cable.owner_peer != -numeric:
		if cable != null and cable.state == GameTypes.CableState.HELD and cable.owner_peer == -numeric:
			GameState.drop_cable(cid, -numeric)
		_reset_task(robot, claims, 0.3)
		return
	robot["carrying_cable"] = cid
	robot["target_rack"] = str(cable.target_rack_id)
	var path := _build_path(robot["pos"], _get_rack_front(str(cable.target_rack_id)))
	robot["path"] = path
	robot["path_index"] = 0
	if path.is_empty():
		_release_robot_cable(robot)
		_reset_task(robot, claims, 0.35)
		return
	robot["state"] = "to_rack"


func _tick_plugging(robot: Dictionary, dt: float, claims: Dictionary) -> void:
	robot["work_timer"] = float(robot["work_timer"]) - dt
	if float(robot["work_timer"]) > 0.0:
		return
	var cid := int(robot["carrying_cable"])
	var rid := str(robot["target_rack"])
	if cid < 0:
		_reset_task(robot, claims, 0.25)
		return
	if not bool(GameState.can_accept_cable(cid, rid).get("ok", false)):
		_release_robot_cable(robot)
		_reset_task(robot, claims, 0.35)
		return
	var cm := _get_cable_manager()
	var result: Variant = null
	if cm != null and cm.has_method("robot_plug"):
		result = cm.call("robot_plug", cid, rid)
	else:
		result = GameState.plug_cable(cid, rid)
	var ok := false
	if typeof(result) == TYPE_DICTIONARY:
		ok = bool((result as Dictionary).get("ok", false))
	elif typeof(result) == TYPE_BOOL:
		ok = bool(result)
	if ok:
		GameState.stats["robots_delivered"] = int(GameState.stats.get("robots_delivered", 0)) + 1
		robot["carrying_cable"] = -1
		robot["visual_carry"] = -2
		_reset_task(robot, claims, 0.15)
	else:
		_release_robot_cable(robot)
		_reset_task(robot, claims, 0.4)


func _tick_cleaning(robot: Dictionary, dt: float, derived: Dictionary, claims: Dictionary) -> void:
	var rid := str(robot["target_rack"])
	var rack: RackData = GameState.racks.get(rid)
	if rack == null:
		_reset_task(robot, claims, 0.2)
		return
	robot["work_elapsed"] = float(robot["work_elapsed"]) + dt
	robot["work_tick"] = float(robot["work_tick"]) + dt
	if rack.dust <= 0.02 or float(robot["work_elapsed"]) >= 12.0:
		_finish_work_at_rack(robot, claims)
		return
	if float(robot["work_tick"]) >= 0.1:
		var step := float(robot["work_tick"])
		robot["work_tick"] = 0.0
		var rate := ConfigDB.get_balance_float("disturbances.robot_cleaning_per_sec", 0.11) * float(derived.get("robot_speed_mult", 1.0))
		var actual := _apply_robot_tool("robot_clean", rid, rate * step)
		if actual <= 0.0 and rack.dust <= 0.02:
			_finish_work_at_rack(robot, claims)


func _tick_cooling(robot: Dictionary, dt: float, derived: Dictionary, claims: Dictionary) -> void:
	var rid := str(robot["target_rack"])
	var rack: RackData = GameState.racks.get(rid)
	if rack == null:
		_reset_task(robot, claims, 0.2)
		return
	robot["work_elapsed"] = float(robot["work_elapsed"]) + dt
	robot["work_tick"] = float(robot["work_tick"]) + dt
	if rack.heat <= 0.04 or float(robot["work_elapsed"]) >= 12.0:
		_finish_work_at_rack(robot, claims)
		return
	if float(robot["work_tick"]) >= 0.1:
		var step := float(robot["work_tick"])
		robot["work_tick"] = 0.0
		var rate := ConfigDB.get_balance_float("disturbances.robot_cooling_per_sec", 0.14)
		rate *= float(derived.get("cooling_power_mult", 1.0)) * float(derived.get("robot_speed_mult", 1.0))
		var actual := _apply_robot_tool("robot_cool", rid, rate * step)
		if actual <= 0.0 and rack.heat <= 0.04:
			_finish_work_at_rack(robot, claims)


func _tick_maintenance(robot: Dictionary, dt: float, derived: Dictionary, claims: Dictionary) -> void:
	var rid := str(robot["target_rack"])
	var rack: RackData = GameState.racks.get(rid)
	if rack == null:
		_reset_task(robot, claims, 0.2)
		return
	robot["work_elapsed"] = float(robot["work_elapsed"]) + dt
	if float(robot["work_elapsed"]) >= 20.0:
		_finish_work_at_rack(robot, claims)
		return
	var loose: Array = rack.get_loose_ports()
	if loose.is_empty():
		_finish_work_at_rack(robot, claims)
		return
	robot["action_timer"] = float(robot["action_timer"]) - dt
	if float(robot["action_timer"]) <= 0.0:
		robot["action_timer"] = _maintenance_interval(derived)
		for port in loose:
			if int(port.cable_id) >= 0:
				_press_loose(int(port.cable_id))
				break


# ---------------------------------------------------------------------------
# Cable / tool helpers
# ---------------------------------------------------------------------------

func _release_robot_cable(robot: Dictionary) -> void:
	var cid := int(robot["carrying_cable"])
	robot["carrying_cable"] = -1
	robot["visual_carry"] = -2
	if cid < 0:
		return
	var cable: CableData = GameState.cables.get(cid)
	if cable == null:
		return
	var numeric := int(robot["numeric_id"])
	var cm := _get_cable_manager()
	if cm != null and cm.has_method("robot_release"):
		cm.call("robot_release", cid, numeric)
	elif cable.state == GameTypes.CableState.HELD and cable.owner_peer == -numeric:
		GameState.drop_cable(cid, -numeric)


func _press_loose(cid: int) -> bool:
	var cm := _get_cable_manager()
	if cm != null and cm.has_method("host_press_loose"):
		return bool(cm.call("host_press_loose", cid))
	return GameState.press_cable(cid)


func _apply_robot_tool(method_name: String, rack_id: String, amount: float) -> float:
	if economy != null and is_instance_valid(economy) and economy.has_method(method_name):
		return float(economy.call(method_name, rack_id, amount))
	var rack: RackData = GameState.racks.get(rack_id)
	if rack == null:
		return 0.0
	if method_name == "robot_clean":
		var actual := minf(rack.dust, maxf(0.0, amount))
		rack.dust = maxf(0.0, rack.dust - actual)
		if actual > 0.0:
			Events.rack_cleaned.emit(rack_id, actual)
			GameState.recalculate_speed(true)
		return actual
	if method_name == "robot_cool":
		var actual2 := minf(rack.heat, maxf(0.0, amount))
		rack.heat = maxf(0.0, rack.heat - actual2)
		if actual2 > 0.0:
			Events.rack_vented.emit(rack_id, actual2)
			GameState.recalculate_speed(true)
		return actual2
	return 0.0


# ---------------------------------------------------------------------------
# Claims / scopes / selection
# ---------------------------------------------------------------------------

func _acquire_claim(robot: Dictionary, key: String, claims: Dictionary) -> bool:
	if claims.has(key) and str(claims[key]) != str(robot["id"]):
		return false
	var old_key := str(robot["claim_key"])
	if old_key != "" and old_key != key:
		_release_claim(robot, claims)
	robot["claim_key"] = key
	if claims != null:
		claims[key] = str(robot["id"])
	return true


func _release_claim(robot: Dictionary, claims: Variant) -> void:
	var key := str(robot.get("claim_key", ""))
	if key != "" and claims is Dictionary:
		var claim_map: Dictionary = claims
		if str(claim_map.get(key, "")) == str(robot["id"]):
			claim_map.erase(key)
	robot["claim_key"] = ""


func _in_scope(robot: Dictionary, rack_id: String, row: String) -> bool:
	var assignment := str(robot["assignment"])
	if assignment == "" or assignment == "ALL":
		return true
	if assignment.begins_with("ROW:"):
		return row == assignment.substr(4)
	if assignment.begins_with("RACK:"):
		return rack_id == assignment.substr(5)
	return true


func _pick_helper_cable(robot: Dictionary, claims: Dictionary) -> int:
	var best_id := -1
	var best_score := INF
	for cid_v in GameState.cables.keys():
		var cid := int(cid_v)
		var cable: CableData = GameState.cables[cid]
		if cable == null or cable.state != GameTypes.CableState.TANGLED or cable.owner_peer != 0:
			continue
		var rack: RackData = GameState.racks.get(cable.target_rack_id)
		if rack == null or not rack.has_free_port():
			continue
		if not _in_scope(robot, cable.target_rack_id, cable.row):
			continue
		if claims.has("cable:%d" % cid):
			continue
		var front := _get_rack_front(cable.target_rack_id)
		var pos: Vector3 = robot["pos"]
		var dx := front.x - pos.x
		var dz := front.z - pos.z
		var score := sqrt(dx * dx + dz * dz) - float(rack.get_plugged_count()) * 0.35 + _rng.randf() * 1.2
		if score < best_score:
			best_score = score
			best_id = cid
	return best_id


func _pick_rack(robot: Dictionary, claims: Dictionary, claim_prefix: String, mode: String) -> String:
	var best_id := ""
	var best_score := -INF
	var pos: Vector3 = robot["pos"]
	for rack_id_v in GameState.racks.keys():
		var rid := str(rack_id_v)
		if claims.has(claim_prefix + rid):
			continue
		var rack: RackData = GameState.racks[rack_id_v]
		if rack == null or not _in_scope(robot, rid, rack.row):
			continue
		var eligible := false
		var metric := 0.0
		match mode:
			"clean":
				eligible = rack.dust > 0.04
				metric = rack.dust * 10.0
			"cool":
				eligible = rack.heat > 0.06
				metric = rack.heat * 10.0
			"maintenance":
				var loose_count := rack.get_loose_ports().size()
				eligible = loose_count > 0
				metric = float(loose_count) * 3.0
		if not eligible:
			continue
		var front := _get_rack_front(rid)
		var dx := front.x - pos.x
		var dz := front.z - pos.z
		var score := metric - sqrt(dx * dx + dz * dz) * 0.06 + _rng.randf() * 0.25
		if score > best_score:
			best_score = score
			best_id = rid
	return best_id


# ---------------------------------------------------------------------------
# Movement helpers
# ---------------------------------------------------------------------------

func _move_along_path(robot: Dictionary, dt: float, move_speed: float) -> bool:
	var path: PackedVector3Array = robot["path"]
	var idx := int(robot["path_index"])
	if idx >= path.size():
		return true
	var pos: Vector3 = robot["pos"]
	pos.y = 0.0
	var remaining := move_speed * dt
	var last_dir := Vector3.ZERO
	while remaining > 0.0 and idx < path.size():
		var target: Vector3 = path[idx]
		var dx := target.x - pos.x
		var dz := target.z - pos.z
		var dist := sqrt(dx * dx + dz * dz)
		if dist <= 0.001:
			idx += 1
			continue
		var step := minf(dist, remaining)
		pos.x += dx / dist * step
		pos.z += dz / dist * step
		remaining -= step
		last_dir = Vector3(dx, 0.0, dz)
		if step >= dist - 0.0001:
			idx += 1
	robot["pos"] = Vector3(pos.x, 0.0, pos.z)
	robot["path_index"] = idx
	if last_dir.length_squared() > 0.000001:
		var target_yaw := atan2(-last_dir.x, -last_dir.z)
		robot["yaw"] = lerp_angle(float(robot["yaw"]), target_yaw, 1.0 - exp(-9.0 * dt))
	return idx >= path.size()


func _build_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var f := Vector3(from.x, 0.0, from.z)
	var t := Vector3(to.x, 0.0, to.z)
	var w := _get_world()
	if w != null and w.has_method("find_path"):
		var res: Variant = w.call("find_path", f, t)
		var path := PackedVector3Array()
		if res is PackedVector3Array:
			path = res
		elif res is Array:
			for p_v in (res as Array):
				if p_v is Vector3:
					path.append(Vector3((p_v as Vector3).x, 0.0, (p_v as Vector3).z))
		if path.is_empty():
			if f.distance_to(t) <= 0.15:
				path.append(t)
				return path
			return PackedVector3Array()
		for i in range(path.size()):
			path[i] = Vector3(path[i].x, 0.0, path[i].z)
		# Start at the first waypoint that is not already under the robot.
		var start_idx := 0
		while start_idx < path.size():
			var p: Vector3 = path[start_idx]
			if Vector2(p.x - f.x, p.z - f.z).length() > 0.08:
				break
			start_idx += 1
		if start_idx > 0:
			var trimmed := PackedVector3Array()
			for i in range(start_idx, path.size()):
				trimmed.append(path[i])
			path = trimmed
		if path.is_empty():
			path.append(t)
		return path
	# No world available: straight fallback.
	var straight := PackedVector3Array()
	straight.append(t)
	return straight


func _dist_2d(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _speed_factor(derived: Dictionary) -> float:
	var factor := ConfigDB.get_balance_float("economy.robot_speed_duration_factor", 0.6)
	return maxf(0.1, lerpf(1.0, float(derived.get("robot_speed_mult", 1.0)), factor))


func _move_speed(derived: Dictionary) -> float:
	var base := ConfigDB.get_balance_float("disturbances.robot_move_speed_base", 3.4)
	var factor := ConfigDB.get_balance_float("economy.robot_speed_move_factor", 0.55)
	return maxf(0.5, base * lerpf(1.0, float(derived.get("robot_speed_mult", 1.0)), factor))


func _helper_pick_time(derived: Dictionary) -> float:
	var cycle := ConfigDB.get_balance_float("disturbances.robot_helper_cycle_time", 4.5)
	return cycle * 0.35 / _speed_factor(derived)


func _helper_place_time(derived: Dictionary) -> float:
	var cycle := ConfigDB.get_balance_float("disturbances.robot_helper_cycle_time", 4.5)
	return cycle * 0.65 / _speed_factor(derived)


func _maintenance_interval(derived: Dictionary) -> float:
	var base := ConfigDB.get_balance_float("disturbances.robot_maintenance_interval", 3.0)
	return maxf(0.2, base / _speed_factor(derived))


# ---------------------------------------------------------------------------
# World / position helpers
# ---------------------------------------------------------------------------

func _get_world() -> Node:
	if is_instance_valid(_world) and _world.is_inside_tree():
		return _world
	_world = null
	if is_inside_tree():
		_world = get_tree().get_first_node_in_group("world")
	return _world


func _get_cable_manager() -> Node:
	if is_instance_valid(_cable_manager) and _cable_manager.is_inside_tree():
		return _cable_manager
	_cable_manager = null
	if is_inside_tree():
		_cable_manager = get_tree().get_first_node_in_group("cable_manager")
	return _cable_manager


func _compute_dock(slot: int, ring: int) -> Vector3:
	var clamped_slot := clampi(slot, 0, 5)
	var base := Vector3(7.5 + float(clamped_slot) * 1.3, 0.0, 17.4)
	var w := _get_world()
	if w != null and w.has_method("get_robot_dock"):
		var res: Variant = w.call("get_robot_dock", clamped_slot)
		if res is Vector3:
			base = Vector3((res as Vector3).x, 0.0, (res as Vector3).z)
	return base + Vector3(0.0, 0.0, -0.85 * float(maxi(0, ring)))


func _dock_for_robot(robot: Dictionary) -> Vector3:
	return _compute_dock(int(robot["dock_slot"]), int(robot["dock_ring"]))


func _get_rack_front(rack_id: String) -> Vector3:
	var w := _get_world()
	var world_id := w.get_instance_id() if w != null else 0
	if world_id != _rack_front_world_id:
		_rack_front_cache.clear()
		_rack_front_world_id = world_id
	if _rack_front_cache.has(rack_id):
		return _rack_front_cache[rack_id]
	var pos := Vector3.ZERO
	var ok := false
	if w != null and w.has_method("get_rack_front_position"):
		var res: Variant = w.call("get_rack_front_position", rack_id)
		if res is Vector3:
			pos = res
			ok = true
	if not ok:
		pos = _fallback_rack_front(rack_id)
	pos.y = 0.0
	_rack_front_cache[rack_id] = pos
	return pos


func _fallback_rack_front(rack_id: String) -> Vector3:
	var row := ConfigDB.get_row_of_rack(rack_id)
	var row_ids := ConfigDB.get_row_ids()
	var row_idx := row_ids.find(row)
	if row_idx < 0:
		row_idx = 0
	var col := row_idx % 4
	var band := int(row_idx / 4) % 5
	var col_x := float(FALLBACK_COLUMN_X[clampi(col, 0, FALLBACK_COLUMN_X.size() - 1)])
	var band_z := float(FALLBACK_BAND_Z[clampi(band, 0, FALLBACK_BAND_Z.size() - 1)])
	var def := ConfigDB.get_rack_def(rack_id)
	var n := ConfigDB.get_rack_ids_in_row(row).size()
	var sub_idx := int(def.get("index_in_row", 0))
	var offset := 0.0
	if n >= 4:
		offset = float(OFFSETS_4[clampi(sub_idx, 0, 3)])
	elif n == 3:
		offset = float(OFFSETS_3[clampi(sub_idx, 0, 2)])
	return Vector3(col_x + offset, 0.0, band_z + 1.3)


func _pile_sample() -> Vector3:
	var w := _get_world()
	if w != null and w.has_method("get_pile_sample_point"):
		var res: Variant = w.call("get_pile_sample_point", _rng)
		if res is Vector3:
			return Vector3((res as Vector3).x, 0.0, (res as Vector3).z)
	var r := sqrt(_rng.randf())
	var theta := _rng.randf() * TAU
	return Vector3(6.2 * r * cos(theta), 0.0, 11.0 + 2.3 * r * sin(theta))


func _kind_from_id(robot_id: String) -> String:
	for kind in KINDS:
		if robot_id.begins_with(kind + "_"):
			return kind
	return ""


func _index_from_id(robot_id: String) -> int:
	var parts := robot_id.split("_")
	if parts.size() >= 2:
		return maxi(1, int(parts[parts.size() - 1]))
	return 1


# ---------------------------------------------------------------------------
# Visual sync
# ---------------------------------------------------------------------------

func _update_visual(robot: Dictionary, dt: float, force_carry: bool = false) -> void:
	var robot_id := str(robot["id"])
	var vis_v: Variant = _visuals.get(robot_id)
	if vis_v == null or not is_instance_valid(vis_v):
		return
	var vis := vis_v as Node3D
	vis.position = robot["pos"] as Vector3
	vis.rotation = Vector3(0.0, float(robot["yaw"]), 0.0)
	var carry := int(robot["carrying_cable"])
	if force_carry or carry != int(robot["visual_carry"]):
		robot["visual_carry"] = carry
		var color: Color = robot["accent"]
		if carry >= 0:
			var cable: CableData = GameState.cables.get(carry)
			if cable != null:
				color = ConfigDB.get_color_for_row(cable.row)
		if vis.has_method("set_carrying"):
			vis.call("set_carrying", carry, color)
	if vis.has_method("tick"):
		var state := str(robot["state"])
		var moving := state == "to_heap" or state == "to_rack" or state == "returning"
		var working := state == "picking" or state == "plugging" or state == "cleaning" or state == "cooling" or state == "maintenance"
		vis.call("tick", dt, moving, working)
