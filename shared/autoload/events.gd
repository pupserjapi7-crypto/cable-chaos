extends Node
## Global event hub. Every module talks through these signals; no module
## should reach into another module's private nodes.
## Signal signatures are part of the shared contract (see CONTRACTS.md).

# --- Session / economy ---
signal game_reset()
signal game_started(is_multiplayer: bool)
signal game_loaded()
signal money_changed(money: float)
signal mbps_changed(mbps: float, income_per_sec: float)
signal upgrade_purchased(upgrade_id: String, level: int)
signal stats_changed()
signal toast(key: String, data: Dictionary, tone: String)

# --- Cables ---
signal cable_grabbed(cable_id: int, peer_id: int)
signal cable_dropped(cable_id: int, peer_id: int)
signal cable_plugged(cable_id: int, rack_id: String, port_id: String)
signal cable_rejected(cable_id: int, rack_id: String, reason: String)
signal cable_loosened(cable_id: int, rack_id: String, insertion: float)
signal cable_pressed(cable_id: int, rack_id: String)
signal cable_unplugged(cable_id: int, rack_id: String)

# --- Racks / rows / hall ---
signal rack_completed(rack_id: String)
signal row_completed(row: String, reward: float)
signal hall_online(reward: float)
signal rack_cleaned(rack_id: String, amount: float)
signal rack_vented(rack_id: String, amount: float)
signal dust_puff(rack_id: String, position: Vector3)
signal tool_tick(tool: String, rack_id: String, amount: float, peer_id: int)

# --- Automation ---
signal robot_changed(kind: String, count: int)
signal robot_assignment_changed(robot_id: String, assignment: String)

# --- Feedback / audio ---
signal sfx_requested(sfx_name: String, position: Vector3)

# --- Settings ---
signal settings_changed()

# --- UI navigation requests ---
signal open_shop_requested()
signal open_map_requested()
signal open_pause_requested()

# --- Lobby / network (implemented by Net autoload, consumed by UI and world) ---
signal connection_changed(state: int)
signal player_joined(peer_id: int, info: Dictionary)
signal player_left(peer_id: int)
signal player_list_changed()
signal player_spawned(peer_id: int, info: Dictionary)
signal player_despawned(peer_id: int)
signal chat_message(peer_id: int, sender_name: String, text: String)
signal emote_received(peer_id: int, emote_id: String)
signal map_pinged(position: Vector3, peer_id: int)

# --- Generic host-authoritative networking hooks ---
signal net_action_received(peer_id: int, action: String, payload: Dictionary)
signal net_event_received(event_name: String, payload: Dictionary)
signal net_snapshot_received(snapshot: PackedByteArray)
signal net_state_applied()
