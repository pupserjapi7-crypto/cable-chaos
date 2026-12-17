extends Node
## QA 6-player co-op test: one host + five headless clients in separate processes.
## The first four clients join the lobby, the host starts the shift, then the
## fifth client joins late. Covers roster, spawn slots, host-authoritative
## actions, shared upgrade/robot assignment, chat and transform relay.
##
## Host:    godot --headless --path . res://scenes/ui/_qa_coop6.tscn -- --role=host --port=7796 --name=Host6
## Client:  godot --headless --path . res://scenes/ui/_qa_coop6.tscn -- --role=client --port=7796 --name=Client1 --idx=1
## Start Client1..Client4, then start Client5 once the host has started the
## shift (about 8 seconds after the first clients).

const CLIENT_RACKS: Array[String] = ["", "AB", "AC", "AD", "BA", "BB"]
const CLIENT_NAMES: Array[String] = ["", "Client1", "Client2", "Client3", "Client4", "Client5"]

var _role: String = "host"
var _port: int = 7796
var _name: String = "Host6"
var _idx: int = 0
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
var _tag: String = "[QA-COOP6]"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--role="):
			_role = s.substr(7)
		elif s.begins_with("--port="):
			_port = int(s.substr(7))
		elif s.begins_with("--name="):
			_name = s.substr(7)
		elif s.begins_with("--idx="):
			_idx = int(s.substr(6))
	if _role == "client":
		_idx = clampi(_idx, 1, 5)
	_tag = "[QA-COOP6-%s]" % _name.to_upper()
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


func _has_chat(text: String) -> bool:
	for c_v in _chats:
		var c: Dictionary = c_v
		if str(c.get("text", "")) == text:
			return true
	return false


func _min_player_distance() -> float:
	var positions: Array[Vector3] = []
	if _player != null and _player is Node3D:
		positions.append((_player as Node3D).global_position)
	var remotes: Dictionary = _netc.call("get_remote_players")
	for node_v in remotes.values():
		if node_v is Node3D and is_instance_valid(node_v):
			positions.append((node_v as Node3D).global_position)
	if positions.size() != 6:
		return -1.0
	var min_d := 999.0
	for i in range(positions.size()):
		for j in range(i + 1, positions.size()):
			min_d = minf(min_d, positions[i].distance_to(positions[j]))
	return min_d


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
	Events.chat_message.connect(func(_pid: int, _sname: String, text: String) -> void:
		_chats.append({"text": text})
	)
	if _role == "host":
		await _run_host()
	else:
		await _run_client()


func _run_host() -> void:
	_ui.call("_on_menu_page_button", "host_form")
	await _wait_frames(5)
	(_ui.get("_host_name_edit") as LineEdit).text = _name
	(_ui.get("_host_port_edit") as LineEdit).text = str(_port)
	(_ui.get("_host_max_opt") as OptionButton).select(4)  # 6 players
	_ui.call("_on_host_open_pressed")
	await _wait_frames(10)
	_check(Net.state == Net.ConnState.HOSTING, "host state HOSTING")
	_check(Net.max_players == 6, "host allows 6 players (max=%d)" % Net.max_players)
	_check(str(_ui.get("_menu_page")) == "lobby", "host UI shows lobby page")
	_check(Net.players.size() == 1, "host roster starts with 1 player")

	# Four clients join the lobby; the fifth joins after the shift starts.
	var four_joined := await _wait_until(func() -> bool: return Net.players.size() >= 5, 25.0)
	_check(four_joined, "4 clients joined the lobby (players=%d)" % Net.players.size())
	var roster_at_start := Net.players.size()
	await _wait_frames(10)
	var lobby_box: Node = _ui.get("_lobby_players_box")
	_check(roster_at_start == 5 and lobby_box.get_child_count() == 6, "lobby shows 5 players + 1 open slot (%d rows)" % lobby_box.get_child_count())

	_ui.call("_on_lobby_start_pressed")
	await _wait_frames(20)
	_check(GameState.game_active and bool(_ui.get("_game_visible")) and _hud.visible, "host session active and HUD visible after start")

	# Host plugs the first cable into AA.
	var aa := _cables_for("AA")
	_cm.call("player_grab", int(aa[0]), _player)
	await _wait_frames(4)
	var plug_res: Dictionary = _cm.call("player_try_plug", _player, "AA")
	await _wait_frames(10)
	_check(bool(plug_res.get("ok", false)) and GameState.sorted_count == 1, "host plugged cable into AA")

	# The 6th player joins after the shift has started.
	var late_joined := await _wait_until(func() -> bool:
		return GameState.game_active and Net.players.size() == 6 and _netc.call("get_remote_players").size() == 5
	, 40.0)
	_check(late_joined, "6 players online with 5 remote players (players=%d remotes=%d)" % [Net.players.size(), _netc.call("get_remote_players").size()])
	_check(late_joined and roster_at_start == 5, "6th player joined after host started the shift (late join)")
	var distinct_ok := await _wait_until(func() -> bool: return _min_player_distance() > 0.5, 10.0)
	var min_d := _min_player_distance()
	_check(distinct_ok, "host sees 6 players on distinct spawn slots (min %.2f m)" % min_d)

	# All 5 clients plug their own cable.
	var racks_to_check: Array[String] = ["AB", "AC", "AD", "BA", "BB"]
	var all_plugged := await _wait_until(func() -> bool:
		if GameState.sorted_count < 6:
			return false
		for rid in racks_to_check:
			var r: RackData = GameState.racks.get(rid)
			if r == null or r.get_plugged_count() < 1:
				return false
		return true
	, 35.0)
	_check(all_plugged, "all 5 client plugs reached host (sorted=%d, racks=%s)" % [GameState.sorted_count, str(racks_to_check)])

	# Shared upgrade + robot assignment requested by Client1.
	GameState.add_money(1000.0)
	var bought: bool = GameState.try_buy_upgrade("helper_robot")
	await _wait_frames(10)
	_check(bought and GameState.get_upgrade_level("helper_robot") == 1, "host bought helper_robot")
	await _wait(1.0)
	var robots: Array = _eco.call("get_robots")
	_check(robots.size() >= 1, "helper robot exists on host")
	var assigned := await _wait_until(func() -> bool: return _robot_assignment("helper_1") == "ROW:K", 20.0)
	_check(assigned, "Client1 robot assignment applied on host (%s)" % _robot_assignment("helper_1"))

	# Chat from all clients.
	var all_chats := await _wait_until(func() -> bool:
		for i in range(1, 6):
			if not _has_chat("Hallo von %s" % CLIENT_NAMES[i]):
				return false
		return true
	, 25.0)
	_check(all_chats, "host received chat from all 5 clients")

	# Record spawn positions, then ask clients to move to verify transform relay.
	var before: Dictionary = {}
	var remotes: Dictionary = _netc.call("get_remote_players")
	for pid_v in remotes.keys():
		var node := _netc.call("get_remote_player", int(pid_v)) as Node3D
		if node != null:
			before[int(pid_v)] = node.global_position
	Net.send_chat("Hallo von Host6")
	var all_moved := await _wait_until(func() -> bool:
		for pid_v in before.keys():
			var node := _netc.call("get_remote_player", int(pid_v)) as Node3D
			if node == null or node.global_position.distance_to(before[pid_v]) <= 1.0:
				return false
		return true
	, 20.0)
	_check(all_moved, "host sees all 5 clients move (transform relay)")

	# Wait for completion acknowledgements so no client is cut off mid-test.
	var all_done := await _wait_until(func() -> bool:
		for i in range(1, 6):
			if not _has_chat("Fertig %s" % CLIENT_NAMES[i]):
				return false
		return true
	, 25.0)
	_check(all_done, "all 5 clients reported completion")
	await _wait(0.8)


func _run_client() -> void:
	var rack_id: String = CLIENT_RACKS[_idx]
	_ui.call("_on_menu_page_button", "join_form")
	await _wait_frames(5)
	(_ui.get("_join_name_edit") as LineEdit).text = _name
	(_ui.get("_join_address_edit") as LineEdit).text = "127.0.0.1"
	(_ui.get("_join_port_edit") as LineEdit).text = str(_port)
	_ui.call("_on_join_connect_pressed")
	await _wait_frames(5)
	var entered := await _wait_until(func() -> bool: return bool(_ui.get("_game_visible")) and GameState.game_active, 45.0)
	_check(entered, "client entered running session (state=%d players=%d)" % [Net.state, Net.players.size()])

	var roster_ok := await _wait_until(func() -> bool: return Net.players.size() == 6 and _netc.call("get_remote_players").size() == 5, 25.0)
	_check(roster_ok, "client sees 6 players and 5 remote players (players=%d remotes=%d)" % [Net.players.size(), _netc.call("get_remote_players").size()])
	var distinct_ok := await _wait_until(func() -> bool: return _min_player_distance() > 0.5, 10.0)
	var min_d := _min_player_distance()
	_check(distinct_ok, "client sees 6 distinct spawn slots (min %.2f m)" % min_d)

	Net.send_chat("Hallo von %s" % _name)

	# Grab + plug the client's own cable; the host decides and replicates.
	var ids := _cables_for(rack_id)
	var cable_id := int(ids[0])
	var grabbed: bool = bool(_cm.call("player_grab", cable_id, _player))
	var granted := await _wait_until(func() -> bool:
		var c: CableData = GameState.cables.get(cable_id)
		return c != null and c.state == GameTypes.CableState.HELD and c.owner_peer == Net.local_peer_id()
	, 15.0)
	_check(grabbed and granted, "host granted cable %d to %s" % [cable_id, _name])
	var plug_res: Dictionary = _cm.call("player_try_plug", _player, rack_id)
	var plugged := await _wait_until(func() -> bool:
		var c: CableData = GameState.cables.get(cable_id)
		return c != null and c.state == GameTypes.CableState.PLUGGED
	, 15.0)
	_check(bool(plug_res.get("ok", false)) and plugged, "client plugged cable into %s" % rack_id)
	var all_six := await _wait_until(func() -> bool: return GameState.sorted_count >= 6, 30.0)
	_check(all_six, "shared sorted_count reached 6 (%d)" % GameState.sorted_count)

	# Shared upgrade and robot assignment (Client1 triggers the assignment).
	var upgrade_seen := await _wait_until(func() -> bool: return GameState.get_upgrade_level("helper_robot") >= 1, 30.0)
	_check(upgrade_seen, "helper_robot purchase replicated to client")
	if _idx == 1:
		await _wait(0.6)
		_eco.call("request_assign_robot", "helper_1", "ROW:K")
	var assigned := await _wait_until(func() -> bool: return _robot_assignment("helper_1") == "ROW:K", 25.0)
	_check(assigned, "robot assignment ROW:K replicated to client (%s)" % _robot_assignment("helper_1"))

	var got_host_chat := await _wait_until(func() -> bool: return _has_chat("Hallo von Host6"), 30.0)
	_check(got_host_chat, "client received host chat")

	# Move the local player so the host can verify the transform relay.
	var start_pos: Vector3 = _player.global_position
	_player.global_position = start_pos + Vector3(2.2, 0.0, 0.0)
	await _wait(0.8)
	var moved_dist: float = _player.global_position.distance_to(start_pos)
	_check(moved_dist > 1.0, "local player moved for transform relay (%.2f m)" % moved_dist)
	Net.send_chat("Fertig %s" % _name)
	await _wait(1.2)
