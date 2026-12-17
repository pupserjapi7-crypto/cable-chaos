class_name EconomySim
extends Node
## Host-authoritative economy and disturbance simulation for Cable Chaos.
## Solo/offline counts as host. Clients receive state snapshots and only
## render robots; they never simulate income, dust, heat or loose cables.

const SAVE_VERSION := 1
const DEFAULT_SAVE_PATH := "user://save.json"
const RobotManagerScript := preload("res://scripts/economy/robot_manager.gd")

var save_path: String = DEFAULT_SAVE_PATH

var _robot_manager: Node3D = null
var _world: Node = null
var _tick_accum: float = 0.0
var _money_emit_accum: float = 0.0
var _stats_emit_accum: float = 0.0
var _autosave_accum: float = 0.0
var _tick_count: int = 0
var _money_dirty: bool = false
var _pending_robot_assignments: Dictionary = {}
var _host_clock: float = 0.0
var _clean_event_pending: Dictionary = {}
var _puff_pending: Dictionary = {}
var _vent_event_pending: Dictionary = {}
var _last_clean_emit: Dictionary = {}
var _last_puff_emit: Dictionary = {}
var _last_vent_emit: Dictionary = {}
var _rng_seed_base: int = 1337


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("economy")
	_ensure_robot_manager()
	_connect_events()
	_reset_rng()
	_robot_manager.call("sync_from_game_state")


func _connect_events() -> void:
	if not Events.game_reset.is_connected(_on_game_reset):
		Events.game_reset.connect(_on_game_reset)
	if not Events.game_started.is_connected(_on_game_started):
		Events.game_started.connect(_on_game_started)
	if not Events.game_loaded.is_connected(_on_game_loaded):
		Events.game_loaded.connect(_on_game_loaded)
	if not Events.upgrade_purchased.is_connected(_on_upgrade_purchased):
		Events.upgrade_purchased.connect(_on_upgrade_purchased)
	if not Events.net_state_applied.is_connected(_on_net_state_applied):
		Events.net_state_applied.connect(_on_net_state_applied)


func _ensure_robot_manager() -> void:
	_robot_manager = get_node_or_null("RobotManager") as Node3D
	if _robot_manager == null:
		_robot_manager = RobotManagerScript.new()
		_robot_manager.name = "RobotManager"
		add_child(_robot_manager)
	if _robot_manager.has_method("setup_economy"):
		_robot_manager.call("setup_economy", self)


# ---------------------------------------------------------------------------
# Lifecycle callbacks
# ---------------------------------------------------------------------------

func _on_game_reset() -> void:
	_tick_accum = 0.0
	_money_emit_accum = 0.0
	_stats_emit_accum = 0.0
	_autosave_accum = 0.0
	_tick_count = 0
	_money_dirty = false
	_clear_tool_buffers()
	_reset_rng()
	if _robot_manager != null:
		_robot_manager.call("on_session_reset")


func _on_game_started(_is_multiplayer: bool) -> void:
	_tick_accum = 0.0
	_money_emit_accum = 0.0
	_autosave_accum = 0.0
	if _robot_manager != null:
		_robot_manager.call("sync_from_game_state")


func _on_game_loaded() -> void:
	var pending := _pending_robot_assignments.duplicate(true)
	_pending_robot_assignments = {}
	_tick_accum = 0.0
	_money_emit_accum = 0.0
	_stats_emit_accum = 0.0
	_autosave_accum = 0.0
	_tick_count = 0
	_money_dirty = false
	_clear_tool_buffers()
	_reset_rng()
	if _robot_manager != null:
		_robot_manager.call("on_session_loaded", pending)


func _on_upgrade_purchased(_upgrade_id: String, _level: int) -> void:
	if _robot_manager != null:
		_robot_manager.call("sync_from_game_state")


func _on_net_state_applied() -> void:
	if _robot_manager != null:
		_robot_manager.call("sync_from_game_state")


# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_host_clock += delta
	_flush_tool_events()
	if not Net.is_host():
		return
	var frame_dt := clampf(delta, 0.0, 0.25)
	var tick_interval := maxf(0.02, ConfigDB.get_balance_float("disturbances.tick_interval", 0.25))
	if GameState.game_active:
		_tick_accum += frame_dt
		var guard := 0
		while _tick_accum >= tick_interval and guard < 8:
			_tick_accum -= tick_interval
			_simulate_tick(tick_interval)
			guard += 1
		# Throttled money / stats notifications.
		_money_emit_accum += frame_dt
		_stats_emit_accum += frame_dt
		var money_interval := maxf(0.02, ConfigDB.get_balance_float("economy.money_emit_interval_sec", 0.15))
		if _money_dirty and _money_emit_accum >= money_interval:
			_money_emit_accum = 0.0
			_money_dirty = false
			Events.money_changed.emit(GameState.money)
		if _stats_emit_accum >= 1.0:
			_stats_emit_accum = 0.0
			Events.stats_changed.emit()
		# Autosave (host only, active, not paused because process is pausable).
		_autosave_accum += frame_dt
		var save_interval := ConfigDB.get_balance_float("economy.save_interval_sec", 20.0)
		if save_interval > 0.0 and _autosave_accum >= save_interval:
			_autosave_accum = 0.0
			save_game()


## One fixed simulation step. dt is the tick interval.
func _simulate_tick(dt: float) -> void:
	if not Net.is_host() or not GameState.game_active:
		return
	var eco: Dictionary = ConfigDB.balance.get("economy", {})
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var derived: Dictionary = GameState.get_derived_stats()

	# Deterministic RNG: seeded per session + tick counter.
	_rng_seed_base = int(GameState.session_seed) & 0x7FFFFFFF
	var rng := RandomNumberGenerator.new()
	rng.seed = (_rng_seed_base * 7919 + _tick_count * 104729) & 0x7FFFFFFF
	_tick_count += 1

	# Income = Download speed x multipliers (income_per_sec already includes them).
	var earned := maxf(0.0, GameState.income_per_sec) * dt
	if earned > 0.0:
		GameState.money += earned
		GameState.stats["money_earned"] = float(GameState.stats.get("money_earned", 0.0)) + earned
		_money_dirty = true
	GameState.stats["play_time"] = float(GameState.stats.get("play_time", 0.0)) + dt

	var dust_rate := float(dist.get("dust_per_sec", 0.003))
	var dust_active_rate := float(dist.get("dust_active_per_sec", 0.0012))
	var heat_gain_full := float(dist.get("heat_gain_per_sec_full", 0.012))
	var heat_cool_base := float(dist.get("heat_base_cooling_per_sec", 0.0035))
	var passive_cooling := float(dist.get("auto_cooling_passive_per_level", 0.004)) * float(GameState.get_upgrade_level("auto_cooling"))
	var loose_base := float(dist.get("loose_base_chance_per_sec", 0.0005))
	var loose_heat := float(dist.get("loose_heat_factor", 0.0035))
	var loose_dust := float(dist.get("loose_dust_factor", 0.0030))
	var loose_decay := float(dist.get("loose_decay_per_sec", 0.015))
	var loose_resist := maxf(0.05, float(derived.get("loose_resist_mult", 1.0)))

	for rack_id_v in GameState.racks.keys():
		var rack: RackData = GameState.racks[rack_id_v]
		if rack == null:
			continue
		var capacity := maxi(1, rack.ports.size())
		var plugged := rack.get_plugged_count()
		# Dust
		var dust_gain := dust_rate + (dust_active_rate if plugged > 0 else 0.0)
		rack.dust = clampf(rack.dust + dust_gain * dt, 0.0, 1.0)
		# Heat
		var heat_gain := heat_gain_full * (float(plugged) / float(capacity))
		var heat_cooling := heat_cool_base + passive_cooling
		rack.heat = clampf(rack.heat + (heat_gain - heat_cooling) * dt, 0.0, 1.0)
		# Loose cables
		var chance_base := (loose_base + loose_heat * rack.heat + loose_dust * rack.dust) * loose_resist
		for port in rack.ports:
			if not port.occupied:
				continue
			var cable: CableData = GameState.cables.get(port.cable_id)
			if cable == null:
				continue
			if port.quality < 0.99:
				# LOOSE: slips further out. GameState clamps loose insertion to >= 0.025,
				# so we unplug once it reaches that boundary instead of getting stuck.
				var next_ins := cable.insertion - loose_decay * dt
				if next_ins <= 0.026:
					GameState.unplug_cable(cable.id)
				else:
					GameState.update_loose_insertion(cable.id, next_ins)
			elif cable.state == GameTypes.CableState.PLUGGED:
				if rng.randf() < chance_base * dt:
					GameState.loosen_cable(cable.id)

	GameState.recalculate_speed(true)


# ---------------------------------------------------------------------------
# Manual and robot tools
# ---------------------------------------------------------------------------

func _tool_rate(tool: String) -> float:
	var derived := GameState.get_derived_stats()
	if tool == "clean":
		return float(derived.get("clean_rate", 0.25))
	return float(derived.get("vent_rate", 0.25))


func _clamp_manual_amount(tool: String, amount: float) -> float:
	if not is_finite(amount) or amount <= 0.0:
		return 0.0
	var interval := ConfigDB.get_balance_float("disturbances.manual_action_interval", 0.10)
	# At most ~2.5x one legitimate 10 Hz tool chunk per call.
	var cap := maxf(0.05, _tool_rate(tool) * maxf(0.02, interval) * 2.5)
	return minf(amount, cap)


## Host/solo: removes dust from a rack. Returns the actual amount removed.
func apply_manual_clean(rack_id: String, amount: float, peer_id: int = 1) -> float:
	if not Net.is_host():
		return 0.0
	var rack: RackData = GameState.racks.get(rack_id.to_upper())
	if rack == null:
		return 0.0
	var actual := _deduct_dust(rack, _clamp_manual_amount("clean", amount))
	if actual > 0.0:
		GameState.stats["cleaned_amount"] = float(GameState.stats.get("cleaned_amount", 0.0)) + actual
		Events.tool_tick.emit("clean", rack.id, actual, peer_id)
		_queue_tool_events(rack.id, "clean", actual)
		GameState.recalculate_speed(true)
	return actual


## Host/solo: lowers heat of a rack. Returns the actual amount removed.
func apply_manual_vent(rack_id: String, amount: float, peer_id: int = 1) -> float:
	if not Net.is_host():
		return 0.0
	var rack: RackData = GameState.racks.get(rack_id.to_upper())
	if rack == null:
		return 0.0
	var actual := _deduct_heat(rack, _clamp_manual_amount("vent", amount))
	if actual > 0.0:
		GameState.stats["vented_amount"] = float(GameState.stats.get("vented_amount", 0.0)) + actual
		Events.tool_tick.emit("vent", rack.id, actual, peer_id)
		_queue_tool_events(rack.id, "vent", actual)
		GameState.recalculate_speed(true)
	return actual


func apply_tool_tick(tool: String, rack_id: String, amount: float, peer_id: int = 1) -> float:
	if tool == "clean":
		return apply_manual_clean(rack_id, amount, peer_id)
	if tool == "vent":
		return apply_manual_vent(rack_id, amount, peer_id)
	return 0.0


## Host helper for cleaning robots. No manual per-call cap; caller controls dt.
func apply_robot_clean(rack_id: String, amount: float) -> float:
	if not Net.is_host():
		return 0.0
	var rack: RackData = GameState.racks.get(rack_id)
	if rack == null or not is_finite(amount) or amount <= 0.0:
		return 0.0
	var actual := _deduct_dust(rack, minf(amount, 0.5))
	if actual > 0.0:
		GameState.stats["cleaned_amount"] = float(GameState.stats.get("cleaned_amount", 0.0)) + actual
		_queue_tool_events(rack.id, "clean", actual)
		GameState.recalculate_speed(true)
	return actual


## Host helper for cooling robots.
func apply_robot_cool(rack_id: String, amount: float) -> float:
	if not Net.is_host():
		return 0.0
	var rack: RackData = GameState.racks.get(rack_id)
	if rack == null or not is_finite(amount) or amount <= 0.0:
		return 0.0
	var actual := _deduct_heat(rack, minf(amount, 0.5))
	if actual > 0.0:
		GameState.stats["vented_amount"] = float(GameState.stats.get("vented_amount", 0.0)) + actual
		_queue_tool_events(rack.id, "vent", actual)
		GameState.recalculate_speed(true)
	return actual


func _deduct_dust(rack: RackData, amount: float) -> float:
	if amount <= 0.0 or rack.dust <= 0.0:
		return 0.0
	var actual := minf(rack.dust, amount)
	rack.dust = maxf(0.0, rack.dust - actual)
	return actual


func _deduct_heat(rack: RackData, amount: float) -> float:
	if amount <= 0.0 or rack.heat <= 0.0:
		return 0.0
	var actual := minf(rack.heat, amount)
	rack.heat = maxf(0.0, rack.heat - actual)
	return actual


func _queue_tool_events(rack_id: String, tool: String, actual: float) -> void:
	if tool == "clean":
		_clean_event_pending[rack_id] = float(_clean_event_pending.get(rack_id, 0.0)) + actual
		_puff_pending[rack_id] = float(_puff_pending.get(rack_id, 0.0)) + actual
	else:
		_vent_event_pending[rack_id] = float(_vent_event_pending.get(rack_id, 0.0)) + actual


## Emits throttled rack_cleaned / rack_vented / dust_puff events.
func _flush_tool_events() -> void:
	var interval := maxf(0.03, ConfigDB.get_balance_float("disturbances.manual_action_interval", 0.10))
	var puff_interval := interval * 3.0
	for rid_v in _clean_event_pending.keys():
		var rid := str(rid_v)
		var pending := float(_clean_event_pending[rid])
		if pending <= 0.0:
			continue
		if _host_clock - float(_last_clean_emit.get(rid, -1.0e9)) >= interval:
			_last_clean_emit[rid] = _host_clock
			_clean_event_pending[rid] = 0.0
			Events.rack_cleaned.emit(rid, pending)
	for rid_v in _puff_pending.keys():
		var rid := str(rid_v)
		var pending := float(_puff_pending[rid])
		if pending <= 0.0:
			continue
		if _host_clock - float(_last_puff_emit.get(rid, -1.0e9)) >= puff_interval:
			_last_puff_emit[rid] = _host_clock
			_puff_pending[rid] = 0.0
			Events.dust_puff.emit(rid, _rack_sign_position(rid))
	for rid_v in _vent_event_pending.keys():
		var rid := str(rid_v)
		var pending := float(_vent_event_pending[rid])
		if pending <= 0.0:
			continue
		if _host_clock - float(_last_vent_emit.get(rid, -1.0e9)) >= interval:
			_last_vent_emit[rid] = _host_clock
			_vent_event_pending[rid] = 0.0
			Events.rack_vented.emit(rid, pending)


func _clear_tool_buffers() -> void:
	_clean_event_pending.clear()
	_puff_pending.clear()
	_vent_event_pending.clear()
	_last_clean_emit.clear()
	_last_puff_emit.clear()
	_last_vent_emit.clear()


func _rack_sign_position(rack_id: String) -> Vector3:
	var w := _get_world()
	if w != null and w.has_method("get_rack_sign_position"):
		var p: Variant = w.call("get_rack_sign_position", rack_id)
		if p is Vector3:
			return p
	return Vector3.ZERO


func _get_world() -> Node:
	if is_instance_valid(_world) and _world.is_inside_tree():
		return _world
	_world = null
	if is_inside_tree():
		_world = get_tree().get_first_node_in_group("world")
	return _world


func _reset_rng() -> void:
	_rng_seed_base = int(GameState.session_seed) & 0x7FFFFFFF


# ---------------------------------------------------------------------------
# Robot delegation (UI and NetController entry points)
# ---------------------------------------------------------------------------

## UI entry point. Host applies directly; a client asks the host.
func request_assign_robot(robot_id: String, assignment: String) -> bool:
	if _robot_manager == null:
		return false
	if Net.is_host():
		return host_assign_robot(robot_id, assignment)
	var known := false
	for r in get_robots():
		if str(r.get("id", "")) == robot_id:
			known = true
			break
	if not known:
		return false
	Net.send_action("assign_robot", {"robot_id": robot_id, "assignment": assignment})
	return true


## Host-side entry used by NetController and the local UI.
func host_assign_robot(robot_id: String, assignment: String) -> bool:
	if not Net.is_host() or _robot_manager == null:
		return false
	return bool(_robot_manager.call("assign_robot", robot_id, assignment))


func get_robots() -> Array:
	if _robot_manager == null:
		return []
	return _robot_manager.call("get_robots") as Array


func export_robot_state() -> Array:
	if _robot_manager == null:
		return []
	return _robot_manager.call("export_robot_state") as Array


func apply_robot_state(states: Array) -> void:
	if _robot_manager != null:
		_robot_manager.call("apply_robot_state", states)


func get_robot_manager() -> Node3D:
	return _robot_manager


# ---------------------------------------------------------------------------
# Save / load (user://save.json, versioned)
# ---------------------------------------------------------------------------

func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func get_save_info() -> Dictionary:
	if not FileAccess.file_exists(save_path):
		return {}
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = _parse_json_text(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	if typeof(data.get("state", null)) != TYPE_DICTIONARY:
		return {}
	var state: Dictionary = data["state"]
	var stats: Dictionary = state.get("stats", {}) if typeof(state.get("stats", {})) == TYPE_DICTIONARY else {}
	return {
		"version": int(data.get("version", 0)),
		"saved_at": int(data.get("saved_at", 0)),
		"money": float(state.get("money", 0.0)),
		"sorted": int(state.get("sorted_count", 0)),
		"play_time": float(stats.get("play_time", 0.0)),
		"rows_completed": int(stats.get("rows_completed", 0)),
	}


func save_game() -> bool:
	if not Net.is_host():
		return false
	var payload := {
		"version": SAVE_VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"state": GameState.export_state(),
		"robots": {"assignments": _robot_manager.call("get_assignments") if _robot_manager != null else {}},
	}
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("EconomySim: could not write save file (%s)" % save_path)
		return false
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return true


func load_game() -> bool:
	if not Net.is_host():
		return false
	if not FileAccess.file_exists(save_path):
		return false
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		push_warning("EconomySim: could not read save file (%s)" % save_path)
		return false
	var parsed: Variant = _parse_json_text(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("EconomySim: save file is corrupt")
		return false
	var data: Dictionary = parsed
	var version := int(data.get("version", 0))
	if version != SAVE_VERSION:
		push_warning("EconomySim: unsupported save version %d (expected %d)" % [version, SAVE_VERSION])
		return false
	if typeof(data.get("state", null)) != TYPE_DICTIONARY:
		push_warning("EconomySim: save file has no valid state")
		return false
	var assigned: Dictionary = {}
	var robots_data: Variant = data.get("robots", {})
	if typeof(robots_data) == TYPE_DICTIONARY and typeof((robots_data as Dictionary).get("assignments", null)) == TYPE_DICTIONARY:
		assigned = ((robots_data as Dictionary)["assignments"] as Dictionary).duplicate(true)
	_pending_robot_assignments = assigned
	var ok := GameState.import_state(data["state"] as Dictionary, true)
	if not ok:
		_pending_robot_assignments = {}
		return false
	GameState.game_active = true
	Events.money_changed.emit(GameState.money)
	Events.mbps_changed.emit(GameState.mbps, GameState.income_per_sec)
	Events.stats_changed.emit()
	Events.game_started.emit(Net.is_online())
	return true


func delete_save() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


## Silent JSON parser: returns null on invalid input without engine error spam.
func _parse_json_text(text: String) -> Variant:
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		return null
	return json.data
