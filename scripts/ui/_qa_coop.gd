extends Node
## QA co-op test (Rolle 6): drives the real main scene + UI in two processes.
## Host:   godot --headless --fixed-fps 60 --path . res://scenes/ui/_qa_coop.tscn -- --role=host --port=7790 --name=HostQA
## Client: godot --headless --fixed-fps 60 --path . res://scenes/ui/_qa_coop.tscn -- --role=client --port=7790 --name=ClientQA

var _role: String = "host"
var _port: int = 7790
var _name: String = "QA"
var _fails: int = 0
var _checks: int = 0
var _backup: Dictionary = {}
var _main: Node
var _ui: CanvasLayer
var _hud: Control
var _player: Node
var _cm: Node
var _eco: Node
var _netc: Node
var _chats: Array = []
var _tag: String = "[QA-COOP]"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--role="):
			_role = s.substr(7)
		elif s.begins_with("--port="):
			_port = int(s.substr(7))
		elif s.begins_with("--name="):
			_name = s.substr(7)
	_tag = "[QA-COOP-%s]" % _role.to_upper()
	if _role == "host":
		_backup_user_files()
	await _run()
	if _role == "host":
		_restore_user_files()
	print("%s RESULT checks=%d fails=%d" % [_tag, _checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("%s ok: %s" % [_tag, msg])
	else:
		_fails += 1
		print("%s FAIL: %s" % [_tag, msg])


func _wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _wait_until(pred: Callable, timeout_sec: float, step: float = 0.1) -> bool:
	var elapsed := 0.0
	while elapsed < timeout_sec:
		if bool(pred.call()):
			return true
		await _wait(step)
		elapsed += step
	return bool(pred.call())


func _backup_user_files() -> void:
	for p in ["user://save.json", "user://settings.json"]:
		if FileAccess.file_exists(p):
			_backup[p] = FileAccess.get_file_as_bytes(p)
		else:
			_backup[p] = null


func _restore_user_files() -> void:
	for p in _backup.keys():
		var data: Variant = _backup[p]
		if data == null:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		else:
			var f := FileAccess.open(p, FileAccess.WRITE)
			if f != null:
				f.store_buffer(data as PackedByteArray)
				f.close()


func _cables_for(rack_id: String) -> Array:
	var ids: Array = []
	for cid_v in GameState.cables.keys():
		var c: CableData = GameState.cables[cid_v]
		if c.target_rack_id == rack_id:
			ids.append(c.id)
	ids.sort()
	return ids


func _robot_assignment(robot_id: String) -> String:
	for r_v in _eco.call("get_robots"):
		var r: Dictionary = r_v
		if str(r.get("id", "")) == robot_id:
			return str(r.get("assignment", ""))
	return ""


func _run() -> void:
	GameState.set_setting("language", "de")
	GameState.set_setting("colorblind", false)
	var packed := load("res://scenes/main.tscn") as PackedScene
	_main = packed.instantiate()
	add_child(_main)
	await _wait_frames(20)
	_ui = _main.get_node_or_null("UI") as CanvasLayer
	_hud = _ui.get("_hud") as Control
	_player = get_tree().get_first_node_in_group("local_player")
	_cm = get_tree().get_first_node_in_group("cable_manager")
	_eco = get_tree().get_first_node_in_group("economy")
	_netc = get_tree().get_first_node_in_group("net_controller")
	Events.chat_message.connect(func(pid: int, sname: String, text: String) -> void:
		_chats.append({"pid": pid, "name": sname, "text": text})
	)
	if _role == "host":
		await _run_host()
	else:
		await _run_client()


func _run_host() -> void:
	# Open the host form through the UI and create the lobby.
	_ui.call("_on_menu_page_button", "host_form")
	await _wait_frames(5)
	(_ui.get("_host_name_edit") as LineEdit).text = _name
	(_ui.get("_host_port_edit") as LineEdit).text = str(_port)
	(_ui.get("_host_max_opt") as OptionButton).select(2)  # 4 players
	_ui.call("_on_host_open_pressed")
	await _wait_frames(10)
	_check(Net.state == Net.ConnState.HOSTING, "host state HOSTING")
	_check(str(_ui.get("_menu_page")) == "lobby", "host UI shows lobby page")
	_check(Net.players.size() == 1, "host roster starts with 1 player")

	var joined := await _wait_until(func() -> bool: return Net.players.size() >= 2, 20.0)
	_check(joined, "client joined the lobby (players=%d)" % Net.players.size())
	await _wait_frames(10)
	var lobby_box: Node = _ui.get("_lobby_players_box")
	_check(lobby_box.get_child_count() >= 2, "lobby list shows players (%d rows)" % lobby_box.get_child_count())
	_check(bool((_ui.get("_lobby_start_btn") as Button).visible), "host sees start button")

	# Start the shift.
	_ui.call("_on_lobby_start_pressed")
	await _wait_frames(20)
	_check(GameState.game_active, "host session active after start")
	_check(bool(_ui.get("_game_visible")), "host UI switched to HUD")
	_check(_hud.visible, "host HUD visible")
	var remote_ok := await _wait_until(func() -> bool: return _netc.call("get_remote_players").size() >= 1, 5.0)
	_check(remote_ok, "host spawned remote player for client")
	var remote_node: Node3D = _netc.call("get_remote_player", Net.get_other_peer_ids()[0]) if not Net.get_other_peer_ids().is_empty() else null
	var remote_start := remote_node.global_position if remote_node != null else Vector3.ZERO

	# Host plugs the first cable into AA.
	var aa := _cables_for("AA")
	_cm.call("player_grab", int(aa[0]), _player)
	await _wait_frames(4)
	var plug_res: Dictionary = _cm.call("player_try_plug", _player, "AA")
	await _wait_frames(10)
	_check(bool(plug_res.get("ok", false)) and GameState.sorted_count == 1, "host plugged cable into AA")

	# Host buys a helper robot (shared money).
	GameState.add_money(1000.0)
	var bought: bool = GameState.try_buy_upgrade("helper_robot")
	await _wait_frames(10)
	_check(bought and GameState.get_upgrade_level("helper_robot") == 1, "host bought helper_robot")
	await _wait(1.0)
	_check(_eco.call("get_robots").size() >= 1, "helper robot exists on host")

	# Wait for client-driven actions to arrive via host-authoritative snapshots.
	var client_plugged := await _wait_until(func() -> bool: return GameState.sorted_count >= 2, 12.0)
	_check(client_plugged, "client plug reached host (sorted=%d)" % GameState.sorted_count)
	var client_bought := await _wait_until(func() -> bool: return GameState.get_upgrade_level("flashlight") == 1, 8.0)
	_check(client_bought, "client purchase (flashlight) applied on host")
	var client_assigned := await _wait_until(func() -> bool: return _robot_assignment("helper_1") == "ROW:K", 8.0)
	_check(client_assigned, "client robot assignment applied on host (%s)" % _robot_assignment("helper_1"))
	var client_chat := await _wait_until(func() -> bool:
		for c in _chats:
			if str(c.get("text", "")) == "Hallo vom Client":
				return true
		return false
	, 8.0)
	_check(client_chat, "host received client chat message")

	# Host sends a chat message for the client, then waits until the client has
	# moved and the transform relay visibly moved the remote player.
	Net.send_chat("Hallo vom Host")
	var remote_moved_ok := await _wait_until(func() -> bool:
		return remote_node != null and remote_node.global_position.distance_to(remote_start) > 1.5
	, 8.0)
	if remote_node != null:
		var moved := remote_node.global_position.distance_to(remote_start)
		_check(remote_moved_ok, "host remote player follows client movement (moved %.2f m)" % moved)
	else:
		_check(false, "host remote player node available")
	await _wait(0.3)

	# Host leaves to main menu -> client should see reconnect attempts then return to menu.
	_ui.call("_return_to_menu")
	await _wait_frames(15)
	_check(bool(_ui.get("_menu_layer").visible) and not GameState.game_active, "host returned to main menu")
	await _wait(11.0)


func _run_client() -> void:
	_ui.call("_on_menu_page_button", "join_form")
	await _wait_frames(5)
	(_ui.get("_join_name_edit") as LineEdit).text = _name
	(_ui.get("_join_address_edit") as LineEdit).text = "127.0.0.1"
	(_ui.get("_join_port_edit") as LineEdit).text = str(_port)
	_ui.call("_on_join_connect_pressed")
	await _wait_frames(5)
	var in_lobby := await _wait_until(func() -> bool: return str(_ui.get("_menu_page")) == "lobby" and Net.is_client() and Net.players.has(Net.local_peer_id()), 15.0)
	_check(in_lobby, "client reached lobby (state=%d players=%d)" % [Net.state, Net.players.size()])
	_check(Net.players.size() >= 2, "client roster has host + client")
	await _wait_frames(10)
	_check(not bool((_ui.get("_lobby_start_btn") as Button).visible), "client does not see start button")
	var lobby_box: Node = _ui.get("_lobby_players_box")
	_check(lobby_box.get_child_count() >= 2, "client lobby list shows players")

	var started := await _wait_until(func() -> bool: return bool(_ui.get("_game_visible")) and GameState.game_active, 20.0)
	_check(started, "client entered game after host start")
	_check(_hud.visible, "client HUD visible")
	var remote_ok := await _wait_until(func() -> bool: return _netc.call("get_remote_players").size() >= 1, 5.0)
	_check(remote_ok, "client spawned remote player for host")

	# Wait for host's first plug + helper purchase to arrive via snapshot.
	var host_state := await _wait_until(func() -> bool: return GameState.sorted_count >= 1 and GameState.get_upgrade_level("helper_robot") == 1, 12.0)
	_check(host_state, "client received host state (sorted=%d helper=%d)" % [GameState.sorted_count, GameState.get_upgrade_level("helper_robot")])

	# Client grabs + plugs a cable into AB (host-authoritative).
	var ab := _cables_for("AB")
	var ab_id: int = int(ab[0])
	var grabbed: bool = bool(_cm.call("player_grab", ab_id, _player))
	await _wait(0.6)
	_check(grabbed, "client grab request accepted locally")
	_check((GameState.cables[ab_id] as CableData).state == GameTypes.CableState.HELD and (GameState.cables[ab_id] as CableData).owner_peer == Net.local_peer_id(), "host granted cable ownership to client")
	var plug_res: Dictionary = _cm.call("player_try_plug", _player, "AB")
	await _wait(0.8)
	_check((GameState.cables[ab_id] as CableData).state == GameTypes.CableState.PLUGGED, "client plug replicated from host")
	_check(GameState.sorted_count >= 2, "shared sorted_count >= 2 on client (%d)" % GameState.sorted_count)

	# Client buys flashlight through shared money.
	var bought: bool = GameState.try_buy_upgrade("flashlight")
	await _wait(0.8)
	_check(bought and GameState.get_upgrade_level("flashlight") == 1, "client purchase applied via host")

	# Client assigns helper robot.
	var assign_ok: bool = bool(_eco.call("request_assign_robot", "helper_1", "ROW:K"))
	await _wait(0.8)
	_check(assign_ok and _robot_assignment("helper_1") == "ROW:K", "client robot assignment replicated (%s)" % _robot_assignment("helper_1"))

	# Chat both ways.
	Net.send_chat("Hallo vom Client")
	var got_host_chat := await _wait_until(func() -> bool:
		for c in _chats:
			if str(c.get("text", "")) == "Hallo vom Host":
				return true
		return false
	, 8.0)
	_check(got_host_chat, "client received host chat message")

	# Move local player so host can verify transform relay.
	var start_pos: Vector3 = _player.global_position
	_player.global_position = start_pos + Vector3(2.2, 0.0, 0.0)
	await _wait(1.0)
	_check(_player.global_position.distance_to(start_pos) > 1.0, "client local player moved for relay test")
	# Stay connected long enough for the host to observe the movement and leave.
	await _wait(1.2)

	# Host leaves -> client auto-reconnect attempts (UI watchdog) -> returns to menu with notice.
	var overlay_seen := await _wait_until(func() -> bool: return bool(_ui.get("_reconnect_shown")), 6.0)
	_check(overlay_seen, "client showed reconnect overlay after host left")
	var back_in_menu := await _wait_until(func() -> bool: return bool(_ui.get("_menu_layer").visible) and not GameState.game_active, 25.0)
	_check(back_in_menu, "client returned to main menu after reconnect attempts (state=%d reconnecting=%s)" % [Net.state, str(Net.reconnecting)])
	_check(str(_ui.get("_menu_notice_key")) == "toast_connection_lost", "client shows connection-lost notice (%s)" % str(_ui.get("_menu_notice_key")))
	await _wait_frames(10)
