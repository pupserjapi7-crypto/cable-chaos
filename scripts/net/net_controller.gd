class_name NetController
extends Node
## Host-authoritative multiplayer coordinator for Cable Chaos.
##
## Responsibilities:
##  - single action router for Events.net_action_received (host only)
##  - compressed periodic + event-driven snapshots (SnapshotCodec)
##  - session start / late-join / reconnect flow
##  - remote player spawning, transform relay and emote forwarding
##  - client-side feedback diffing (SFX + completion notifications), no
##    duplicate gameplay mutations.
##
## Works offline without any network activity. Missing sibling modules are
## handled through has_method() fallbacks so isolated tests stay possible.

# Local copies of Net.ConnState values (avoids depending on enum access style).
const NET_OFFLINE := 0
const NET_HOSTING := 1
const NET_CONNECTING := 2
const NET_CLIENT := 3

const REMOTE_PLAYER_SCENE := "res://scenes/player/remote_player.tscn"
const SNAPSHOT_INTERVAL_SEC := 0.125          # ~8 Hz periodic snapshots
const MIN_SNAPSHOT_INTERVAL_MS := 35         # coalesce event-driven snapshots
const TRANSFORM_SEND_INTERVAL_SEC := 1.0 / 15.0
const TRANSFORM_BROADCAST_INTERVAL_SEC := 1.0 / 15.0
const MAX_CLEAN_AMOUNT := 0.6
const MAX_VENT_AMOUNT := 0.6
const REQUEST_RETRY_MS := 2500
const SPAWN_FALLBACK_POS := Vector3(0.0, 0.1, 17.2)

var _players_root: Node3D = null
var _remote_players: Dictionary = {}        # peer_id:int -> Node3D
var _remote_scene: PackedScene = null
var _remote_scene_warned: bool = false
var _fallback_script_ok: bool = true
var _local_player: Node3D = null

# Host state
var _peer_transforms: Dictionary = {}       # peer_id:int -> {"p": Vector3, "y": float}
var _snapshot_dirty: bool = false
var _last_snapshot_ms: int = -1000000
var _last_snapshot_size: int = 0
var _transform_broadcast_timer: float = 0.0

# Client state
var _client_requested_state: bool = false
var _client_request_sent_ms: int = -1000000
var _client_last_snapshot_ms: int = -1000000
var _client_has_applied_state: bool = false
var _client_game_started_emitted: bool = false
var _client_session_expected: bool = false
var _transform_send_timer: float = 0.0

# Diagnostics (warn once to keep the console clean)
var _warn_decode: bool = false
var _warn_encode: bool = false
var _warn_apply: bool = false
var _warn_remote_scene: bool = false
var _unknown_actions: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_in_group("net_controller"):
		add_to_group("net_controller")
	_players_root = get_node_or_null("Players") as Node3D
	if _players_root == null:
		_players_root = Node3D.new()
		_players_root.name = "Players"
		add_child(_players_root)
	_connect_events()
	call_deferred("_initial_sync")


func _initial_sync() -> void:
	_reconcile_remote_players()
	_maybe_request_full_state()


func _connect_events() -> void:
	# Network channels (Net autoload).
	Events.net_action_received.connect(_on_net_action_received)
	Events.net_event_received.connect(_on_net_event_received)
	Events.net_snapshot_received.connect(_on_net_snapshot_received)
	Events.connection_changed.connect(_on_connection_changed)
	Events.player_joined.connect(_on_player_joined)
	Events.player_left.connect(_on_player_left)
	Events.player_list_changed.connect(_on_player_list_changed)
	Events.emote_received.connect(_on_emote_received)
	# Session / dirty watchers.
	Events.game_started.connect(_on_game_started)
	Events.game_loaded.connect(_on_state_dirty_event)
	Events.cable_grabbed.connect(func(_a, _b): _on_state_dirty_event())
	Events.cable_dropped.connect(func(_a, _b): _on_state_dirty_event())
	Events.cable_plugged.connect(func(_a, _b, _c): _on_state_dirty_event())
	Events.cable_loosened.connect(func(_a, _b, _c): _on_state_dirty_event())
	Events.cable_pressed.connect(func(_a, _b): _on_state_dirty_event())
	Events.cable_unplugged.connect(func(_a, _b): _on_state_dirty_event())
	Events.upgrade_purchased.connect(func(_a, _b): _on_state_dirty_event())
	Events.rack_completed.connect(func(_a): _on_state_dirty_event())
	Events.row_completed.connect(func(_a, _b): _on_state_dirty_event())
	Events.hall_online.connect(func(_a): _on_state_dirty_event())
	Events.rack_cleaned.connect(func(_a, _b): _on_state_dirty_event())
	Events.rack_vented.connect(func(_a, _b): _on_state_dirty_event())
	Events.robot_changed.connect(func(_a, _b): _on_state_dirty_event())
	Events.robot_assignment_changed.connect(func(_a, _b): _on_state_dirty_event())


# ---------------------------------------------------------------------------
# Module lookup (has_method-safe; modules may be added later or absent in tests)
# ---------------------------------------------------------------------------

func _cable_manager() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("cable_manager")


func _economy() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("economy")


func _world() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("world")


func _find_local_player() -> Node3D:
	if _local_player != null and is_instance_valid(_local_player):
		return _local_player
	_local_player = null
	if is_inside_tree():
		var n := get_tree().get_first_node_in_group("local_player")
		if n is Node3D:
			_local_player = n as Node3D
	return _local_player


func _refresh_local_player() -> void:
	if _local_player == null or not is_instance_valid(_local_player):
		_find_local_player()


# ---------------------------------------------------------------------------
# Public helpers (UI / QA / sibling modules)
# ---------------------------------------------------------------------------

func get_remote_player(peer_id: int) -> Node3D:
	var node_v: Variant = _remote_players.get(peer_id, null)
	if node_v is Node3D and is_instance_valid(node_v):
		return node_v as Node3D
	return null


func get_remote_players() -> Dictionary:
	return _remote_players.duplicate()


func get_last_snapshot_size() -> int:
	return _last_snapshot_size


func is_session_active() -> bool:
	return GameState.game_active


# ---------------------------------------------------------------------------
# Main loop: timers for snapshots and transforms
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	var st := Net.state
	if st == NET_HOSTING:
		if Net.players.size() <= 1:
			return
		_refresh_local_player()
		# Transform relay at ~15 Hz (unreliable).
		_transform_broadcast_timer -= delta
		if _transform_broadcast_timer <= 0.0:
			_transform_broadcast_timer = TRANSFORM_BROADCAST_INTERVAL_SEC
			if _broadcast_transforms(true):
				pass
		# State snapshots only while a session is running.
		if not GameState.game_active:
			return
		var now := Time.get_ticks_msec()
		if _snapshot_dirty:
			if now - _last_snapshot_ms >= MIN_SNAPSHOT_INTERVAL_MS:
				_send_snapshot()
		elif now - _last_snapshot_ms >= int(SNAPSHOT_INTERVAL_SEC * 1000.0):
			_send_snapshot()
	elif st == NET_CLIENT:
		_refresh_local_player()
		_transform_send_timer -= delta
		if _transform_send_timer <= 0.0:
			_transform_send_timer = TRANSFORM_SEND_INTERVAL_SEC
			_send_local_transform()
		# Retry the initial full-state request if no snapshot arrived yet.
		if not _client_has_applied_state and _client_requested_state:
			if Time.get_ticks_msec() - _client_request_sent_ms >= REQUEST_RETRY_MS:
				if Net.players.has(Net.local_peer_id()):
					_client_request_sent_ms = Time.get_ticks_msec()
					Net.request_full_state()


# ---------------------------------------------------------------------------
# Host broadcast helpers
# ---------------------------------------------------------------------------
# NOTE: shared/autoload/net.gd currently calls ENetMultiplayerPeer.get_peers()
# in broadcast_event()/broadcast_snapshot(), which does not exist in Godot 4.7.
# The shared file is read-only for this role, so NetController calls the RPC
# methods on the Net autoload directly. This uses the exact same RPC channels
# and annotations on the clients (_rpc_event / _rpc_event_unreliable /
# _rpc_snapshot).

func _broadcast_event(event_name: String, payload: Dictionary = {}, reliable: bool = true) -> void:
	if Net.state != NET_HOSTING or Net.players.size() <= 1:
		return
	if reliable:
		Net.rpc("_rpc_event", event_name, payload)
	else:
		Net.rpc("_rpc_event_unreliable", event_name, payload)


func _broadcast_snapshot(bytes: PackedByteArray) -> void:
	if Net.state != NET_HOSTING or Net.players.size() <= 1 or bytes.is_empty():
		return
	Net.rpc("_rpc_snapshot", bytes)


# ---------------------------------------------------------------------------
# Host: session and dirty tracking
# ---------------------------------------------------------------------------

func _on_state_dirty_event() -> void:
	if Net.state == NET_HOSTING:
		_mark_dirty()


func _mark_dirty() -> void:
	_snapshot_dirty = true


func _on_game_started(_is_multiplayer: bool) -> void:
	if Net.state != NET_HOSTING:
		return
	_mark_dirty()
	if Net.players.size() > 1:
		_update_local_transform_cache()
		_broadcast_event("session_started", {"in_progress": true}, true)
		_transform_broadcast_timer = TRANSFORM_BROADCAST_INTERVAL_SEC
		_broadcast_transforms(false)
		_send_snapshot()


func _send_snapshot() -> void:
	if Net.state != NET_HOSTING:
		return
	if Net.players.size() <= 1:
		return
	_update_local_transform_cache()
	_prune_transform_cache()
	var state := GameState.export_state()
	if state.is_empty():
		return
	var robots: Array = []
	var eco := _economy()
	if eco != null and eco.has_method("export_robot_state"):
		var robots_v: Variant = eco.export_robot_state()
		if typeof(robots_v) == TYPE_ARRAY:
			robots = robots_v
	var transforms_snapshot := _peer_transforms.duplicate(true)
	var bytes := SnapshotCodec.encode_snapshot(state, robots, GameState.game_active, transforms_snapshot)
	if bytes.is_empty():
		if not _warn_encode:
			_warn_encode = true
			push_warning("NetController: snapshot encoding failed")
		return
	_broadcast_snapshot(bytes)
	_last_snapshot_ms = Time.get_ticks_msec()
	_last_snapshot_size = bytes.size()
	_snapshot_dirty = false


# ---------------------------------------------------------------------------
# Host: action router (the only listener for Events.net_action_received)
# ---------------------------------------------------------------------------

func _on_net_action_received(peer_id: int, action: String, payload: Dictionary) -> void:
	if Net.state != NET_HOSTING:
		return
	if not Net.players.has(peer_id):
		return
	match action:
		"buy_upgrade":
			_handle_buy_upgrade(peer_id, payload)
		"grab_cable":
			_handle_grab_cable(peer_id, payload)
		"drop_cable":
			_handle_drop_cable(peer_id, payload)
		"plug_cable":
			_handle_plug_cable(peer_id, payload)
		"press_cable":
			_handle_press_cable(peer_id, payload)
		"clean_rack":
			_handle_clean_rack(peer_id, payload)
		"vent_rack":
			_handle_vent_rack(peer_id, payload)
		"assign_robot":
			_handle_assign_robot(peer_id, payload)
		"player_transform":
			_handle_player_transform(peer_id, payload)
		"request_full_state":
			_handle_request_full_state(peer_id, payload)
		_:
			if not _unknown_actions.has(action):
				_unknown_actions[action] = 1
				# Unknown actions are ignored; remember them to warn only once.
				push_warning("NetController: ignoring unknown action '%s'" % action)


func _handle_buy_upgrade(_peer_id: int, payload: Dictionary) -> void:
	var upgrade_id := str(payload.get("id", ""))
	if upgrade_id.is_empty() or not ConfigDB.upgrade_map.has(upgrade_id):
		return
	if not GameState.can_buy_upgrade(upgrade_id):
		return
	if GameState.try_buy_upgrade_authoritative(upgrade_id):
		_mark_dirty()


func _handle_grab_cable(peer_id: int, payload: Dictionary) -> void:
	var cable_id := _payload_int(payload, "cable_id", -1)
	if cable_id <= 0 or not GameState.cables.has(cable_id):
		return
	var cable: CableData = GameState.cables[cable_id]
	if cable.state != GameTypes.CableState.TANGLED:
		return
	if cable.owner_peer != 0 and cable.owner_peer != peer_id:
		return
	var ok := false
	var cm := _cable_manager()
	if cm != null and cm.has_method("host_grab"):
		ok = bool(cm.host_grab(cable_id, peer_id, _holder_for_peer(peer_id)))
	else:
		ok = GameState.hold_cable(cable_id, peer_id)
	if ok:
		_mark_dirty()


func _handle_drop_cable(peer_id: int, payload: Dictionary) -> void:
	var cable_id := _payload_int(payload, "cable_id", -1)
	if cable_id <= 0 or not GameState.cables.has(cable_id):
		return
	var cable: CableData = GameState.cables[cable_id]
	if cable.owner_peer != peer_id or cable.state != GameTypes.CableState.HELD:
		return
	var ok := false
	var cm := _cable_manager()
	if cm != null and cm.has_method("host_drop"):
		ok = bool(cm.host_drop(cable_id, peer_id))
	else:
		ok = GameState.drop_cable(cable_id, peer_id)
	if ok:
		_mark_dirty()


func _handle_plug_cable(peer_id: int, payload: Dictionary) -> void:
	var cable_id := _payload_int(payload, "cable_id", -1)
	var rack_id := _clean_rack_id(str(payload.get("rack_id", "")))
	var port_id := _clean_port_id(str(payload.get("port_id", "")))
	if cable_id <= 0 or rack_id.is_empty():
		return
	var cable: CableData = GameState.cables.get(cable_id, null)
	if cable == null:
		_broadcast_rejection(cable_id, rack_id, "unknown_cable", peer_id)
		return
	if not ConfigDB.rack_def_map.has(rack_id):
		_broadcast_rejection(cable_id, rack_id, "unknown_rack", peer_id)
		return
	if cable.owner_peer != peer_id and cable.owner_peer > 0:
		_broadcast_rejection(cable_id, rack_id, "not_owner", peer_id)
		return
	if cable.state != GameTypes.CableState.HELD or cable.owner_peer != peer_id:
		_broadcast_rejection(cable_id, rack_id, "not_held", peer_id)
		return

	var cm := _cable_manager()
	var res_v: Variant = null
	if cm != null and cm.has_method("host_plug"):
		res_v = cm.host_plug(cable_id, rack_id, port_id)
	else:
		res_v = GameState.plug_cable(cable_id, rack_id, port_id)

	if typeof(res_v) == TYPE_DICTIONARY:
		var res: Dictionary = res_v
		if bool(res.get("ok", false)):
			_mark_dirty()
		else:
			_broadcast_rejection(cable_id, rack_id, str(res.get("reason", "rejected")), peer_id)
			_mark_dirty()
	elif typeof(res_v) == TYPE_BOOL:
		if bool(res_v):
			_mark_dirty()
		else:
			_broadcast_rejection(cable_id, rack_id, "rejected", peer_id)
	else:
		_broadcast_rejection(cable_id, rack_id, "rejected", peer_id)


func _handle_press_cable(_peer_id: int, payload: Dictionary) -> void:
	var cable_id := _payload_int(payload, "cable_id", -1)
	if cable_id <= 0 or not GameState.cables.has(cable_id):
		return
	var cable: CableData = GameState.cables[cable_id]
	if cable.state != GameTypes.CableState.LOOSE:
		return
	var ok := false
	var cm := _cable_manager()
	if cm != null and cm.has_method("host_press_loose"):
		ok = bool(cm.host_press_loose(cable_id))
	else:
		ok = GameState.press_cable(cable_id)
	if ok:
		_mark_dirty()


func _handle_clean_rack(peer_id: int, payload: Dictionary) -> void:
	var rack_id := _clean_rack_id(str(payload.get("rack_id", "")))
	if not GameState.racks.has(rack_id):
		return
	var amount := clampf(_payload_float(payload, "amount", 0.0), 0.0, MAX_CLEAN_AMOUNT)
	if amount <= 0.0:
		return
	var eco := _economy()
	if eco == null:
		return
	if eco.has_method("apply_manual_clean"):
		eco.apply_manual_clean(rack_id, amount, peer_id)
		_mark_dirty()
	elif eco.has_method("apply_tool_tick"):
		eco.apply_tool_tick("clean", rack_id, amount, peer_id)
		_mark_dirty()


func _handle_vent_rack(peer_id: int, payload: Dictionary) -> void:
	var rack_id := _clean_rack_id(str(payload.get("rack_id", "")))
	if not GameState.racks.has(rack_id):
		return
	var amount := clampf(_payload_float(payload, "amount", 0.0), 0.0, MAX_VENT_AMOUNT)
	if amount <= 0.0:
		return
	var eco := _economy()
	if eco == null:
		return
	if eco.has_method("apply_manual_vent"):
		eco.apply_manual_vent(rack_id, amount, peer_id)
		_mark_dirty()
	elif eco.has_method("apply_tool_tick"):
		eco.apply_tool_tick("vent", rack_id, amount, peer_id)
		_mark_dirty()


func _handle_assign_robot(_peer_id: int, payload: Dictionary) -> void:
	var robot_id := _clean_token(str(payload.get("robot_id", "")), 24).to_lower()
	var assignment := _clean_assignment(str(payload.get("assignment", "")))
	if robot_id.is_empty() or assignment.is_empty():
		return
	var eco := _economy()
	if eco == null:
		return
	var ok := false
	if eco.has_method("host_assign_robot"):
		ok = bool(eco.host_assign_robot(robot_id, assignment))
	elif eco.has_method("assign_robot"):
		ok = bool(eco.assign_robot(robot_id, assignment))
	if ok:
		_mark_dirty()


func _handle_player_transform(peer_id: int, payload: Dictionary) -> void:
	var pos_v: Variant = payload.get("pos", null)
	if typeof(pos_v) != TYPE_VECTOR3:
		return
	var pos: Vector3 = pos_v
	if not _finite3(pos.x, pos.y, pos.z):
		return
	pos.x = clampf(pos.x, -30.0, 30.0)
	pos.y = clampf(pos.y, -2.0, 15.0)
	pos.z = clampf(pos.z, -25.0, 25.0)
	var yaw := _to_float(payload.get("yaw", 0.0), 0.0)
	if not is_finite(yaw):
		yaw = 0.0
	_peer_transforms[peer_id] = {"p": pos, "y": yaw}
	var node := get_remote_player(peer_id)
	if node != null and node.has_method("set_net_target"):
		node.set_net_target(pos, yaw)


func _handle_request_full_state(peer_id: int, _payload: Dictionary) -> void:
	# A late joiner (or reconnecting client) wants the complete state now.
	_update_local_transform_cache()
	_prune_transform_cache()
	if GameState.game_active:
		Net.send_to_peer(peer_id, "session_started", {"in_progress": true})
	# Make sure all clients get the freshest state; the requester is included.
	_send_snapshot()


func _holder_for_peer(peer_id: int) -> Node3D:
	if peer_id == Net.local_peer_id():
		return _find_local_player()
	return get_remote_player(peer_id)


func _broadcast_rejection(cable_id: int, rack_id: String, reason: String, peer_id: int) -> void:
	if Net.players.size() <= 1:
		return
	_broadcast_event("cable_rejected", {
		"cable_id": cable_id,
		"rack_id": rack_id,
		"reason": reason,
		"peer_id": peer_id,
	}, true)


# ---------------------------------------------------------------------------
# Host: transforms
# ---------------------------------------------------------------------------

func _update_local_transform_cache() -> void:
	var player := _find_local_player()
	if player == null or not is_instance_valid(player):
		return
	var pos := player.global_position
	if not _finite3(pos.x, pos.y, pos.z):
		return
	var yaw := _player_yaw(player)
	if not is_finite(yaw):
		yaw = 0.0
	_peer_transforms[Net.local_peer_id()] = {"p": pos, "y": yaw}


func _prune_transform_cache() -> void:
	for pid_v in _peer_transforms.keys():
		if not Net.players.has(int(pid_v)):
			_peer_transforms.erase(pid_v)


func _broadcast_transforms(update_self: bool) -> bool:
	if Net.state != NET_HOSTING or Net.players.size() <= 1:
		return false
	if update_self:
		_update_local_transform_cache()
	_prune_transform_cache()
	if _peer_transforms.is_empty():
		return false
	_broadcast_event("player_transforms", {"transforms": _peer_transforms.duplicate(true)}, false)
	return true


func _send_local_transform() -> void:
	if Net.state != NET_CLIENT:
		return
	if not Net.players.has(Net.local_peer_id()):
		return
	var player := _find_local_player()
	if player == null or not is_instance_valid(player):
		return
	var pos := player.global_position
	if not _finite3(pos.x, pos.y, pos.z):
		return
	var yaw := _player_yaw(player)
	if not is_finite(yaw):
		yaw = 0.0
	Net.send_action("player_transform", {"pos": pos, "yaw": yaw})


func _player_yaw(player: Node3D) -> float:
	if player.has_method("get_yaw"):
		var y_v: Variant = player.call("get_yaw")
		if typeof(y_v) == TYPE_FLOAT or typeof(y_v) == TYPE_INT:
			return float(y_v)
	return player.rotation.y


# ---------------------------------------------------------------------------
# Client: incoming events & snapshots
# ---------------------------------------------------------------------------

func _on_connection_changed(_state: int) -> void:
	var st := Net.state
	if st == NET_OFFLINE:
		_cleanup_all_remote_players()
		_peer_transforms.clear()
		_snapshot_dirty = false
		_client_requested_state = false
		_client_last_snapshot_ms = -1000000
		_client_session_expected = false
		_client_has_applied_state = false
		if not Net.reconnecting:
			_client_game_started_emitted = false
	elif st == NET_HOSTING:
		_cleanup_all_remote_players()
		_peer_transforms.clear()
		_snapshot_dirty = false
		_last_snapshot_ms = -1000000
		_transform_broadcast_timer = 0.0
		_client_requested_state = false
		_client_has_applied_state = false
		_client_game_started_emitted = false
		_client_session_expected = false
		_reconcile_remote_players()
	elif st == NET_CLIENT:
		_reconcile_remote_players()
		_maybe_request_full_state()
	elif st == NET_CONNECTING:
		_cleanup_all_remote_players()
		_peer_transforms.clear()


func _maybe_request_full_state() -> void:
	if Net.state != NET_CLIENT:
		return
	if _client_requested_state:
		return
	var me := Net.local_peer_id()
	if not Net.players.has(me):
		return
	_client_requested_state = true
	_client_request_sent_ms = Time.get_ticks_msec()
	Net.request_full_state()


func _on_net_event_received(event_name: String, payload: Dictionary) -> void:
	if Net.state != NET_CLIENT:
		return
	match event_name:
		"session_started":
			_on_client_session_started(payload)
		"cable_rejected":
			_on_client_cable_rejected(payload)
		"player_transforms":
			_apply_transforms(payload.get("transforms", {}))
		_:
			pass


func _on_client_session_started(_payload: Dictionary) -> void:
	_client_session_expected = true
	# Only request when we have not asked yet. The host always follows with a
	# snapshot, so the flag prevents a request loop.
	if not _client_requested_state:
		_maybe_request_full_state()


func _on_client_cable_rejected(payload: Dictionary) -> void:
	var target_peer := _payload_int(payload, "peer_id", 0)
	if target_peer != 0 and target_peer != Net.local_peer_id():
		return
	var cable_id := _payload_int(payload, "cable_id", -1)
	var rack_id := str(payload.get("rack_id", ""))
	var reason := str(payload.get("reason", "rejected"))
	Events.cable_rejected.emit(cable_id, rack_id, reason)
	Events.sfx_requested.emit(GameTypes.SFX_REJECT, Vector3.ZERO)


func _on_net_snapshot_received(bytes: PackedByteArray) -> void:
	if Net.state != NET_CLIENT:
		return
	var decoded := SnapshotCodec.decode_snapshot(bytes)
	if not bool(decoded.get("ok", false)):
		if not _warn_decode:
			_warn_decode = true
			push_warning("NetController: ignoring invalid snapshot (%s)" % str(decoded.get("error", "unknown")))
		return
	var state_v: Variant = decoded.get("data", {})
	if typeof(state_v) != TYPE_DICTIONARY:
		return
	var state: Dictionary = state_v

	var was_active := GameState.game_active
	var first_apply := not _client_has_applied_state
	var capture_feedback := (not first_apply) and was_active
	var prev: Dictionary = _capture_client_diff() if capture_feedback else {}

	if not GameState.apply_remote_state(state):
		if not _warn_apply:
			_warn_apply = true
			push_warning("NetController: apply_remote_state rejected a snapshot")
		return

	var in_progress := bool(decoded.get("in_progress", false))
	GameState.game_active = in_progress

	# Robots are visual on clients; the host simulates them.
	var eco := _economy()
	var robots_v: Variant = decoded.get("robots", [])
	if eco != null and eco.has_method("apply_robot_state") and typeof(robots_v) == TYPE_ARRAY:
		eco.apply_robot_state(robots_v)

	# Transforms carried inside the snapshot help late joiners and reconnects.
	_apply_transforms(decoded.get("transforms", {}))

	_client_last_snapshot_ms = Time.get_ticks_msec()
	_client_has_applied_state = true

	if in_progress:
		if not _client_game_started_emitted:
			_client_game_started_emitted = true
			Events.game_started.emit(true)
		if capture_feedback and not prev.is_empty():
			_emit_client_feedback(prev)


func _capture_client_diff() -> Dictionary:
	var states := PackedByteArray()
	var local_held: Dictionary = {}
	var me := Net.local_peer_id()
	for cid_v in GameState.cables.keys():
		var c: CableData = GameState.cables[cid_v]
		var cid := c.id
		if cid < 0:
			continue
		if cid >= states.size():
			states.resize(cid + 1)
		states[cid] = c.state
		if c.state == GameTypes.CableState.HELD and c.owner_peer == me:
			local_held[cid] = true
	var rack_done: Dictionary = {}
	for rid_v in GameState.racks.keys():
		var rack: RackData = GameState.racks[rid_v]
		if rack.completed:
			rack_done[str(rid_v)] = true
	var row_done: Dictionary = {}
	for row_v in GameState.row_completed.keys():
		if bool(GameState.row_completed[row_v]):
			row_done[str(row_v)] = true
	return {
		"cable_states": states,
		"local_held": local_held,
		"rack_done": rack_done,
		"row_done": row_done,
		"hall": GameState.hall_online,
		"upgrades": GameState.upgrades.duplicate(true),
	}


func _emit_client_feedback(prev: Dictionary) -> void:
	var states: PackedByteArray = prev.get("cable_states", PackedByteArray())
	var local_held: Dictionary = prev.get("local_held", {})
	var me := Net.local_peer_id()

	var any_plugged := false
	var any_pressed := false
	var any_loosened := false
	var any_dropped := false
	var any_grab_local := false
	var any_local_drop := false

	for cid_v in GameState.cables.keys():
		var c: CableData = GameState.cables[cid_v]
		var cid := c.id
		var new_state := c.state
		var old_state := 0
		if cid >= 0 and cid < states.size():
			old_state = int(states[cid])
		if old_state != new_state:
			match new_state:
				GameTypes.CableState.PLUGGED:
					if old_state == GameTypes.CableState.LOOSE:
						any_pressed = true
					else:
						any_plugged = true
				GameTypes.CableState.LOOSE:
					if old_state == GameTypes.CableState.PLUGGED:
						any_loosened = true
				GameTypes.CableState.TANGLED:
					if old_state == GameTypes.CableState.PLUGGED or old_state == GameTypes.CableState.LOOSE:
						any_dropped = true
				GameTypes.CableState.HELD:
					if c.owner_peer == me:
						any_grab_local = true
		if local_held.has(cid) and new_state == GameTypes.CableState.TANGLED:
			any_local_drop = true

	var any_upgrade := false
	var prev_upgrades: Dictionary = prev.get("upgrades", {})
	for uid_v in GameState.upgrades.keys():
		var uid := str(uid_v)
		var new_lvl := int(GameState.upgrades[uid_v])
		var old_lvl := int(prev_upgrades.get(uid, 0))
		if new_lvl > old_lvl:
			any_upgrade = true
			break

	var prev_racks: Dictionary = prev.get("rack_done", {})
	var new_racks: Array = []
	for rid_v in GameState.racks.keys():
		var rid := str(rid_v)
		var rack: RackData = GameState.racks[rid_v]
		if rack.completed and not prev_racks.has(rid):
			new_racks.append(rid)

	var prev_rows: Dictionary = prev.get("row_done", {})
	var new_rows: Array = []
	for row_v in GameState.row_completed.keys():
		var row := str(row_v)
		if bool(GameState.row_completed[row_v]) and not prev_rows.has(row):
			new_rows.append(row)
	var row_ids := ConfigDB.get_row_ids()
	var row_reward_base := ConfigDB.get_balance_float("economy.row_completion_reward_base", 200.0)
	var row_reward_step := ConfigDB.get_balance_float("economy.row_completion_reward_step", 50.0)

	var new_hall := GameState.hall_online and not bool(prev.get("hall", false))
	var hall_reward := ConfigDB.get_balance_float("economy.hall_completion_reward", 5000.0)

	# One SFX per category per snapshot keeps robot bursts pleasant.
	if any_grab_local:
		Events.sfx_requested.emit(GameTypes.SFX_GRAB, Vector3.ZERO)
	if any_plugged:
		Events.sfx_requested.emit(GameTypes.SFX_PLUG, Vector3.ZERO)
	if any_pressed:
		Events.sfx_requested.emit(GameTypes.SFX_PRESS, Vector3.ZERO)
	if any_loosened:
		Events.sfx_requested.emit(GameTypes.SFX_LOOSE, Vector3.ZERO)
	if any_dropped or any_local_drop:
		Events.sfx_requested.emit(GameTypes.SFX_DROP, Vector3.ZERO)
	if any_upgrade:
		Events.sfx_requested.emit(GameTypes.SFX_UPGRADE, Vector3.ZERO)
	for rid_v in new_racks:
		Events.rack_completed.emit(str(rid_v))
	for row_v in new_rows:
		var row := str(row_v)
		var idx := row_ids.find(row)
		var reward := row_reward_base + float(maxi(0, idx)) * row_reward_step
		Events.row_completed.emit(row, reward)
	if new_hall:
		Events.hall_online.emit(hall_reward)
	if not new_racks.is_empty():
		Events.sfx_requested.emit(GameTypes.SFX_COMPLETE, Vector3.ZERO)
	if not new_rows.is_empty():
		Events.sfx_requested.emit(GameTypes.SFX_ROW_COMPLETE, Vector3.ZERO)
	if new_hall:
		Events.sfx_requested.emit(GameTypes.SFX_HALL_ONLINE, Vector3.ZERO)


func _apply_transforms(transforms_v: Variant) -> void:
	if typeof(transforms_v) != TYPE_DICTIONARY:
		return
	var tdict: Dictionary = transforms_v
	var me := Net.local_peer_id()
	for pid_v in tdict.keys():
		var pid := int(pid_v)
		if pid == me:
			continue
		var entry_v: Variant = tdict[pid_v]
		if typeof(entry_v) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_v
		var pos_v: Variant = entry.get("p", entry.get("pos", null))
		if typeof(pos_v) != TYPE_VECTOR3:
			continue
		var pos: Vector3 = pos_v
		if not _finite3(pos.x, pos.y, pos.z):
			continue
		var yaw := _to_float(entry.get("y", entry.get("yaw", 0.0)), 0.0)
		if not is_finite(yaw):
			yaw = 0.0
		var node := get_remote_player(pid)
		if node != null and node.has_method("set_net_target"):
			node.set_net_target(pos, yaw)


# ---------------------------------------------------------------------------
# Remote player lifecycle
# ---------------------------------------------------------------------------

func _on_player_joined(_peer_id: int, _info: Dictionary) -> void:
	_reconcile_remote_players()


func _on_player_left(peer_id: int) -> void:
	# A leaving client must not leave cables stuck in HELD state forever.
	if Net.state == NET_HOSTING:
		_release_peer_cables(peer_id)
	_remove_remote_player(peer_id)
	_peer_transforms.erase(peer_id)


func _release_peer_cables(peer_id: int) -> void:
	var released := false
	var cm := _cable_manager()
	for cable_v in GameState.cables.values():
		var cable: CableData = cable_v
		if cable.state != GameTypes.CableState.HELD or cable.owner_peer != peer_id:
			continue
		var ok := false
		if cm != null and cm.has_method("host_drop"):
			ok = bool(cm.host_drop(cable.id, peer_id))
		if not ok:
			ok = GameState.drop_cable(cable.id, peer_id)
		if ok:
			released = true
	if released:
		_mark_dirty()


func _on_player_list_changed() -> void:
	_reconcile_remote_players()
	_maybe_request_full_state()


func _on_emote_received(peer_id: int, emote_id: String) -> void:
	if peer_id == Net.local_peer_id():
		return
	var node := get_remote_player(peer_id)
	if node != null and node.has_method("set_emote"):
		node.set_emote(emote_id)


func _reconcile_remote_players() -> void:
	if _players_root == null:
		return
	if not Net.is_online():
		_cleanup_all_remote_players()
		return
	var me := Net.local_peer_id()
	var desired: Dictionary = {}
	for pid_v in Net.players.keys():
		var pid := int(pid_v)
		if pid != me:
			desired[pid] = Net.players[pid_v]
	# Remove peers that are gone or no longer desired.
	for pid_v in _remote_players.keys():
		var pid := int(pid_v)
		if not desired.has(pid):
			_remove_remote_player(pid)
	# Spawn missing peers / refresh changed info.
	for pid_v in desired.keys():
		var pid := int(pid_v)
		var info: Dictionary = desired[pid_v]
		var existing := get_remote_player(pid)
		if existing == null:
			_spawn_remote_player(pid, info)
		else:
			var sig := _player_info_signature(info)
			if str(existing.get_meta("net_info_sig", "")) != sig:
				if existing.has_method("setup"):
					existing.call("setup", pid, info)
				existing.set_meta("net_info_sig", sig)
	# Host transform cache only keeps online peers.
	if Net.state == NET_HOSTING:
		_prune_transform_cache()
	else:
		for pid_v in _peer_transforms.keys():
			if not desired.has(int(pid_v)):
				_peer_transforms.erase(pid_v)


func _player_info_signature(info: Dictionary) -> String:
	return "%s|%s" % [str(info.get("name", "")), str(info.get("color_index", ""))]


func _spawn_remote_player(peer_id: int, info: Dictionary) -> void:
	if _players_root == null:
		return
	var node: Node3D = _instantiate_remote_scene()
	if node == null:
		return
	node.name = "Remote_%d" % peer_id
	node.set_meta("peer_id", peer_id)
	node.set_meta("net_info_sig", _player_info_signature(info))
	if not node.is_in_group("remote_player"):
		node.add_to_group("remote_player")
	_players_root.add_child(node)
	if node.has_method("setup"):
		node.call("setup", peer_id, info)
	var spawn_pos := _spawn_position_for(peer_id)
	node.global_position = spawn_pos
	if node.has_method("set_net_target"):
		node.call("set_net_target", spawn_pos, 0.0)
	_remote_players[peer_id] = node
	Events.player_spawned.emit(peer_id, info)


func _instantiate_remote_scene() -> Node3D:
	if _remote_scene == null and ResourceLoader.exists(REMOTE_PLAYER_SCENE, "PackedScene"):
		_remote_scene = load(REMOTE_PLAYER_SCENE) as PackedScene
	if _remote_scene != null:
		var inst_v: Variant = _remote_scene.instantiate()
		if inst_v is Node3D:
			return inst_v as Node3D
		if inst_v is Node:
			(inst_v as Node).queue_free()
		if not _warn_remote_scene:
			_warn_remote_scene = true
			push_warning("NetController: remote_player.tscn root is not Node3D; using fallback")
	if _fallback_script_ok:
		return NetFallbackRemotePlayer.new()
	return null


func _remove_remote_player(peer_id: int) -> void:
	var node_v: Variant = _remote_players.get(peer_id, null)
	var had := _remote_players.has(peer_id)
	_remote_players.erase(peer_id)
	_peer_transforms.erase(peer_id)
	if node_v is Node and is_instance_valid(node_v):
		var node: Node = node_v as Node
		# Remove from the tree immediately so the "Remote_<id>" name and the
		# Players child count are freed before a quick rejoin can reuse them.
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()
	if had:
		Events.player_despawned.emit(peer_id)


func _cleanup_all_remote_players() -> void:
	for pid_v in _remote_players.keys():
		_remove_remote_player(int(pid_v))
	_remote_players.clear()


func _spawn_position_for(peer_id: int) -> Vector3:
	var world := _world()
	if world != null and world.has_method("get_spawn_transform"):
		var t_v: Variant = world.call("get_spawn_transform", peer_id)
		if typeof(t_v) == TYPE_TRANSFORM3D:
			var origin: Vector3 = (t_v as Transform3D).origin
			if _finite3(origin.x, origin.y, origin.z):
				return origin
	return SPAWN_FALLBACK_POS


# ---------------------------------------------------------------------------
# Sanitising helpers
# ---------------------------------------------------------------------------

func _payload_int(payload: Dictionary, key: String, default_value: int = 0) -> int:
	var v: Variant = payload.get(key, default_value)
	if typeof(v) == TYPE_INT:
		return int(v)
	if typeof(v) == TYPE_FLOAT:
		return int(v)
	if typeof(v) == TYPE_STRING and (v as String).is_valid_int():
		return int(v)
	return default_value


func _payload_float(payload: Dictionary, key: String, default_value: float = 0.0) -> float:
	return _to_float(payload.get(key, default_value), default_value)


func _to_float(v: Variant, default_value: float = 0.0) -> float:
	if typeof(v) == TYPE_FLOAT:
		return float(v)
	if typeof(v) == TYPE_INT:
		return float(v)
	return default_value


func _clean_rack_id(raw: String) -> String:
	var s := _clean_token(raw, 4).to_upper()
	if s.is_empty() or not ConfigDB.rack_def_map.has(s):
		return ""
	return s


func _clean_port_id(raw: String) -> String:
	var s := _clean_token(raw, 12).to_upper()
	return s


func _clean_token(raw: String, max_len: int) -> String:
	var s := raw.strip_edges()
	if s.length() > max_len:
		s = s.substr(0, max_len)
	return s


func _clean_assignment(raw: String) -> String:
	var s := _clean_token(raw, 16).to_upper()
	if s == "ALL":
		return "ALL"
	if s.begins_with("ROW:"):
		var row_id := s.substr(4)
		if row_id.length() == 1 and ConfigDB.row_map.has(row_id):
			return "ROW:" + row_id
		return ""
	if s.begins_with("RACK:"):
		var rack_id := s.substr(5)
		if ConfigDB.rack_def_map.has(rack_id):
			return "RACK:" + rack_id
		return ""
	return ""


func _finite3(a: float, b: float, c: float) -> bool:
	return is_finite(a) and is_finite(b) and is_finite(c)
