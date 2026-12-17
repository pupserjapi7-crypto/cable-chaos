extends Node
## Autoload: Net
## ENet host/join wrapper (up to 6 players), player roster, chat, emotes,
## pings and generic RPC channels. Host-authoritative game systems listen to
## Events.net_action_received on the host and use broadcast_event/snapshot.
## Offline (solo) counts as host authority.

enum ConnState { OFFLINE, HOSTING, CONNECTING, CLIENT }

const DEFAULT_PORT := 7777
const DEFAULT_ADDRESS := "127.0.0.1"
const MAX_PLAYERS := 6
const DEFAULT_NAME := "Techie"
const PLAYER_COLORS: Array[String] = ["#4FF0C8", "#FFB23F", "#FF5B9D", "#59C7FF", "#B9F26B", "#B58CFF"]
const MAX_CHAT_LEN := 160
const RECONNECT_ATTEMPTS := 3
const RECONNECT_DELAY := 1.5

var state: int = ConnState.OFFLINE
var players: Dictionary = {}          # peer_id -> {id, name, color_index, host}
var local_name: String = DEFAULT_NAME
var port: int = DEFAULT_PORT
var address: String = DEFAULT_ADDRESS
var max_players: int = MAX_PLAYERS
var last_error: String = ""
var reconnecting: bool = false
var reconnect_attempt: int = 0

var _peer: ENetMultiplayerPeer = null
var _last_address: String = DEFAULT_ADDRESS
var _last_port: int = DEFAULT_PORT
var _last_name: String = DEFAULT_NAME
var _reconnect_left: int = 0
var _reconnect_timer: float = 0.0
var _had_session: bool = false
var _allow_reconnect: bool = false
var _kicked_reason: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	if _reconnect_timer > 0.0:
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0 and _reconnect_left > 0 and state == ConnState.OFFLINE:
			_reconnect_left -= 1
			reconnect_attempt += 1
			reconnecting = true
			_allow_reconnect = true
			_start_client(_last_address, _last_port, _last_name)
			Events.connection_changed.emit(state)


# ---------------------------------------------------------------------------
# State helpers
# ---------------------------------------------------------------------------

func is_online() -> bool:
	return state != ConnState.OFFLINE


func is_host() -> bool:
	return state == ConnState.OFFLINE or state == ConnState.HOSTING


func is_client() -> bool:
	return state == ConnState.CLIENT


func is_connecting() -> bool:
	return state == ConnState.CONNECTING


func local_peer_id() -> int:
	if not is_online():
		return 1
	return multiplayer.get_unique_id()


func get_player(peer_id: int) -> Dictionary:
	return players.get(peer_id, {})


func get_player_name(peer_id: int) -> String:
	var p: Dictionary = players.get(peer_id, {})
	if p.is_empty():
		return "Spieler %d" % peer_id
	return str(p.get("name", "Spieler %d" % peer_id))


func get_player_color(peer_id: int) -> Color:
	var p: Dictionary = players.get(peer_id, {})
	var idx := int(p.get("color_index", absi(peer_id) % PLAYER_COLORS.size())) % PLAYER_COLORS.size()
	return Color(PLAYER_COLORS[idx])


func get_players_sorted() -> Array:
	var ids: Array = players.keys()
	ids.sort()
	var result: Array = []
	for id_v in ids:
		result.append(players[id_v])
	return result


func get_other_peer_ids() -> Array:
	var result: Array = []
	var me := local_peer_id()
	for id_v in players.keys():
		if int(id_v) != me:
			result.append(int(id_v))
	result.sort()
	return result


func _sanitize_name(p_name: String) -> String:
	var n := p_name.strip_edges()
	n = n.replace("\n", " ").replace("\r", " ").replace("\t", " ")
	if n.length() > 18:
		n = n.substr(0, 18)
	if n.is_empty():
		n = DEFAULT_NAME
	return n


func _find_free_color_index() -> int:
	var used: Array = []
	for p in players.values():
		used.append(int((p as Dictionary).get("color_index", -1)))
	for i in range(PLAYER_COLORS.size()):
		if not used.has(i):
			return i
	return players.size() % PLAYER_COLORS.size()


# ---------------------------------------------------------------------------
# Host / join / leave
# ---------------------------------------------------------------------------

## Starts a host. Returns OK (0) or an Error code. Offline/solo never calls this.
func host_game(p_port: int = DEFAULT_PORT, player_name: String = DEFAULT_NAME, p_max_players: int = MAX_PLAYERS) -> int:
	leave_game()
	var sname := _sanitize_name(player_name)
	p_port = clampi(p_port, 1024, 65535)
	p_max_players = clampi(p_max_players, 2, MAX_PLAYERS)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(p_port, p_max_players - 1)
	if err != OK:
		last_error = "host_failed_%d" % err
		_peer = null
		state = ConnState.OFFLINE
		Events.connection_changed.emit(state)
		return err
	multiplayer.multiplayer_peer = _peer
	multiplayer.server_relay = false
	state = ConnState.HOSTING
	port = p_port
	max_players = p_max_players
	local_name = sname
	players = {
		1: {"id": 1, "name": sname, "color_index": 0, "host": true},
	}
	_had_session = false
	reconnecting = false
	_allow_reconnect = false
	_kicked_reason = ""
	Events.connection_changed.emit(state)
	Events.player_list_changed.emit()
	Events.player_joined.emit(1, players[1])
	return OK


## Starts connecting to a host. Result arrives through Events.connection_changed.
func join_game(p_address: String = DEFAULT_ADDRESS, p_port: int = DEFAULT_PORT, player_name: String = DEFAULT_NAME) -> int:
	leave_game()
	var sname := _sanitize_name(player_name)
	p_port = clampi(p_port, 1024, 65535)
	var addr := p_address.strip_edges()
	if addr.is_empty():
		addr = DEFAULT_ADDRESS
	_last_address = addr
	_last_port = p_port
	_last_name = sname
	_allow_reconnect = true
	_reconnect_left = RECONNECT_ATTEMPTS
	reconnect_attempt = 0
	reconnecting = false
	return _start_client(addr, p_port, sname)


func _start_client(addr: String, p_port: int, sname: String) -> int:
	peer_cleanup()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(addr, p_port)
	if err != OK:
		last_error = "join_failed_%d" % err
		_peer = null
		state = ConnState.OFFLINE
		reconnecting = false
		Events.connection_changed.emit(state)
		return err
	multiplayer.multiplayer_peer = _peer
	multiplayer.server_relay = false
	state = ConnState.CONNECTING
	address = addr
	port = p_port
	local_name = sname
	players = {}
	last_error = ""
	Events.connection_changed.emit(state)
	return OK


## Explicit leave (menu or quit). Also cancels reconnect attempts.
func leave_game() -> void:
	_allow_reconnect = false
	reconnecting = false
	_reconnect_left = 0
	_reconnect_timer = 0.0
	_had_session = false
	_kicked_reason = ""
	peer_cleanup()
	var had_players := not players.is_empty()
	var old_ids: Array = players.keys()
	players = {}
	state = ConnState.OFFLINE
	if had_players:
		for id_v in old_ids:
			if int(id_v) != 1:
				Events.player_left.emit(int(id_v))
	Events.player_list_changed.emit()
	Events.connection_changed.emit(state)


## Manual reconnect attempt after a drop. Returns OK when started.
func reconnect_last() -> int:
	if _last_address.is_empty():
		return ERR_UNCONFIGURED
	_reconnect_left = RECONNECT_ATTEMPTS
	reconnect_attempt = 0
	reconnecting = true
	_allow_reconnect = true
	var err := _start_client(_last_address, _last_port, _last_name)
	Events.connection_changed.emit(state)
	return err


func peer_cleanup() -> void:
	if _peer != null:
		if multiplayer.multiplayer_peer == _peer:
			multiplayer.multiplayer_peer = null
		_peer.close()
		_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


# ---------------------------------------------------------------------------
# Multiplayer API callbacks
# ---------------------------------------------------------------------------

func _on_peer_connected(_id: int) -> void:
	# Client waits for the host to broadcast the roster. Nothing to do here.
	pass


func _on_peer_disconnected(id: int) -> void:
	if state == ConnState.HOSTING:
		if players.has(id):
			players.erase(id)
			Events.player_left.emit(id)
			Events.player_list_changed.emit()
			_broadcast_roster()


func _on_connected_to_server() -> void:
	state = ConnState.CLIENT
	last_error = ""
	reconnecting = false
	# Ask the host to register us. The roster answer completes the join.
	_rpc_register_player.rpc_id(1, {"name": local_name})


func _on_connection_failed() -> void:
	last_error = "connection_failed"
	peer_cleanup()
	state = ConnState.OFFLINE
	players = {}
	if reconnecting and _reconnect_left > 0:
		_reconnect_timer = RECONNECT_DELAY
		Events.connection_changed.emit(state)
		return
	reconnecting = false
	Events.player_list_changed.emit()
	Events.connection_changed.emit(state)


func _on_server_disconnected() -> void:
	var was_reconnecting := reconnecting
	last_error = "server_disconnected"
	peer_cleanup()
	var old_ids: Array = players.keys()
	players = {}
	state = ConnState.OFFLINE
	for id_v in old_ids:
		if int(id_v) != 1:
			Events.player_left.emit(int(id_v))
	Events.player_list_changed.emit()
	if _allow_reconnect and _had_session and _reconnect_left > 0 and _kicked_reason.is_empty():
		reconnecting = true
		_reconnect_timer = RECONNECT_DELAY
	else:
		if not was_reconnecting:
			reconnecting = false
		_allow_reconnect = false
	Events.connection_changed.emit(state)


# ---------------------------------------------------------------------------
# Lobby RPCs
# ---------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_register_player(info: Dictionary) -> void:
	if state != ConnState.HOSTING:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id <= 1:
		return
	if players.has(peer_id):
		return
	if players.size() >= max_players:
		_kicked_reason = "full"
		_rpc_reject.rpc_id(peer_id, "full")
		_kick_peer_later(peer_id)
		return
	var sname := _sanitize_name(str(info.get("name", "Techie")))
	var entry := {"id": peer_id, "name": sname, "color_index": _find_free_color_index(), "host": false}
	players[peer_id] = entry
	Events.player_joined.emit(peer_id, entry)
	Events.player_list_changed.emit()
	_broadcast_roster()


func _kick_peer_later(peer_id: int) -> void:
	await get_tree().create_timer(0.25).timeout
	if _peer != null and state == ConnState.HOSTING and _peer.get_peer(peer_id) != null:
		_peer.disconnect_peer(peer_id)


func _broadcast_roster() -> void:
	if state != ConnState.HOSTING or _peer == null:
		return
	if players.size() <= 1:
		return
	var roster: Dictionary = {}
	for id_v in players.keys():
		roster[id_v] = (players[id_v] as Dictionary).duplicate(true)
	_rpc_sync_roster.rpc(roster)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_roster(roster: Dictionary) -> void:
	if state != ConnState.OFFLINE and state != ConnState.CONNECTING:
		var old_ids: Array = players.keys()
		players = {}
		for id_v in roster.keys():
			var pid := int(id_v)
			var info: Dictionary = roster[id_v]
			info["id"] = pid
			players[pid] = info
		# Emit join/leave for changes visible to this client.
		for pid_v in players.keys():
			if not old_ids.has(pid_v) and int(pid_v) != local_peer_id():
				Events.player_joined.emit(int(pid_v), players[pid_v])
		for old_id_v in old_ids:
			if not players.has(old_id_v):
				Events.player_left.emit(int(old_id_v))
		_had_session = true
		reconnecting = false
		reconnect_attempt = 0
		_reconnect_left = RECONNECT_ATTEMPTS
		Events.player_list_changed.emit()
		Events.connection_changed.emit(state)


@rpc("authority", "call_remote", "reliable")
func _rpc_reject(reason: String) -> void:
	last_error = reason
	_kicked_reason = reason
	_allow_reconnect = false
	reconnecting = false
	Events.toast.emit("toast_join_rejected_" + reason, {}, "warn")


# ---------------------------------------------------------------------------
# Chat / emote / ping
# ---------------------------------------------------------------------------

func send_chat(text: String) -> void:
	var msg := text.strip_edges()
	if msg.is_empty():
		return
	if msg.length() > MAX_CHAT_LEN:
		msg = msg.substr(0, MAX_CHAT_LEN)
	if state == ConnState.OFFLINE:
		Events.chat_message.emit(1, local_name, msg)
		return
	if state == ConnState.HOSTING:
		_emit_chat(1, msg)
		if _peer != null and players.size() > 1:
			_rpc_chat.rpc(1, local_name, msg)
	elif state == ConnState.CLIENT:
		_rpc_chat_request.rpc_id(1, msg)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_chat_request(text: String) -> void:
	if state != ConnState.HOSTING:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if not players.has(peer_id):
		return
	var msg := text.strip_edges().substr(0, MAX_CHAT_LEN)
	if msg.is_empty():
		return
	var sender_name := get_player_name(peer_id)
	_emit_chat(peer_id, msg)
	if _peer != null and players.size() > 1:
		_rpc_chat.rpc(peer_id, sender_name, msg)


func _emit_chat(peer_id: int, msg: String) -> void:
	var sender_name := get_player_name(peer_id)
	Events.chat_message.emit(peer_id, sender_name, msg)
	Events.sfx_requested.emit(GameTypes.SFX_CHAT, Vector3.ZERO)


@rpc("authority", "call_remote", "reliable")
func _rpc_chat(peer_id: int, sender_name: String, text: String) -> void:
	Events.chat_message.emit(peer_id, sender_name, text)
	Events.sfx_requested.emit(GameTypes.SFX_CHAT, Vector3.ZERO)


func send_emote(emote_id: String) -> void:
	if state == ConnState.OFFLINE:
		Events.emote_received.emit(1, emote_id)
		return
	if state == ConnState.HOSTING:
		Events.emote_received.emit(1, emote_id)
		Events.sfx_requested.emit(GameTypes.SFX_EMOTE, Vector3.ZERO)
		if _peer != null and players.size() > 1:
			_rpc_emote.rpc(1, emote_id)
	elif state == ConnState.CLIENT:
		_rpc_emote_request.rpc_id(1, emote_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_emote_request(emote_id: String) -> void:
	if state != ConnState.HOSTING:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if not players.has(peer_id):
		return
	Events.emote_received.emit(peer_id, emote_id)
	if _peer != null and players.size() > 1:
		_rpc_emote.rpc(peer_id, emote_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_emote(peer_id: int, emote_id: String) -> void:
	Events.emote_received.emit(peer_id, emote_id)
	Events.sfx_requested.emit(GameTypes.SFX_EMOTE, Vector3.ZERO)


func send_ping(world_pos: Vector3) -> void:
	if state == ConnState.OFFLINE:
		Events.map_pinged.emit(world_pos, 1)
		return
	if state == ConnState.HOSTING:
		Events.map_pinged.emit(world_pos, 1)
		if _peer != null and players.size() > 1:
			_rpc_ping.rpc(1, world_pos)
	elif state == ConnState.CLIENT:
		_rpc_ping_request.rpc_id(1, world_pos)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ping_request(world_pos: Vector3) -> void:
	if state != ConnState.HOSTING:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if not players.has(peer_id):
		return
	Events.map_pinged.emit(world_pos, peer_id)
	if _peer != null and players.size() > 1:
		_rpc_ping.rpc(peer_id, world_pos)


@rpc("authority", "call_remote", "reliable")
func _rpc_ping(peer_id: int, world_pos: Vector3) -> void:
	Events.map_pinged.emit(world_pos, peer_id)


# ---------------------------------------------------------------------------
# Generic host-authoritative channels
# ---------------------------------------------------------------------------

## Sends an action to the host (or emits it locally in solo). Host systems
## listen to Events.net_action_received and validate/apply it.
func send_action(action: String, payload: Dictionary = {}) -> void:
	if state == ConnState.CLIENT:
		_rpc_action.rpc_id(1, action, payload)
	else:
		Events.net_action_received.emit(local_peer_id(), action, payload)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_action(action: String, payload: Dictionary) -> void:
	if state != ConnState.HOSTING:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var sender := multiplayer.get_remote_sender_id()
	if not players.has(sender):
		return
	Events.net_action_received.emit(peer_id, action, payload)


## Host only: broadcast an event to every client. The host applies the event
## locally itself (this function does not emit local signals).
func broadcast_event(event_name: String, payload: Dictionary = {}, reliable: bool = true) -> void:
	if state != ConnState.HOSTING or _peer == null:
		return
	if players.size() <= 1:
		return
	if reliable:
		_rpc_event.rpc(event_name, payload)
	else:
		_rpc_event_unreliable.rpc(event_name, payload)


@rpc("authority", "call_remote", "reliable")
func _rpc_event(event_name: String, payload: Dictionary) -> void:
	Events.net_event_received.emit(event_name, payload)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_event_unreliable(event_name: String, payload: Dictionary) -> void:
	Events.net_event_received.emit(event_name, payload)


## Host only: compressed snapshot bytes to every client.
func broadcast_snapshot(snapshot: PackedByteArray) -> void:
	if state != ConnState.HOSTING or _peer == null:
		return
	if players.size() <= 1:
		return
	_rpc_snapshot.rpc(snapshot)


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(snapshot: PackedByteArray) -> void:
	Events.net_snapshot_received.emit(snapshot)


## Client only: ask the host for a full state + nearby cables snapshot.
func request_full_state() -> void:
	if state == ConnState.CLIENT:
		_rpc_request_full_state.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_full_state() -> void:
	if state != ConnState.HOSTING:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if players.has(peer_id):
		Events.net_action_received.emit(peer_id, "request_full_state", {})


## Host only: send a reliable targeted message to one peer.
func send_to_peer(peer_id: int, event_name: String, payload: Dictionary = {}) -> void:
	if state != ConnState.HOSTING or _peer == null:
		return
	if peer_id == 1 or not players.has(peer_id):
		return
	if players.size() <= 1:
		return
	_rpc_event.rpc_id(peer_id, event_name, payload)
