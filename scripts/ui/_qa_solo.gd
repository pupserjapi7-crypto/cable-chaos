extends Node
## QA smoke test (Rolle 6): drives the real main scene + UI in solo mode.
## Run: godot --headless --fixed-fps 60 --path . res://scenes/ui/_qa_solo.tscn

var _fails: int = 0
var _checks: int = 0
var _backup: Dictionary = {}
var _main: Node
var _ui: CanvasLayer
var _hud: Control
var _player: Node
var _cm: Node
var _eco: Node


func _ready() -> void:
	_backup_user_files()
	await _run()
	_restore_user_files()
	print("[QA-SOLO] RESULT checks=%d fails=%d" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("[QA-SOLO] ok: ", msg)
	else:
		_fails += 1
		print("[QA-SOLO] FAIL: ", msg)


func _wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _press_action(ui: CanvasLayer, action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	ui.call("_input", ev)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	ui.call("_input", up)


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


func _run() -> void:
	# Fresh settings for deterministic language/colorblind checks.
	GameState.set_setting("language", "de")
	GameState.set_setting("colorblind", false)
	GameState.set_setting("music_enabled", true)
	var packed := load("res://scenes/main.tscn") as PackedScene
	_main = packed.instantiate()
	add_child(_main)
	await _wait_frames(20)
	_ui = _main.get_node_or_null("UI") as CanvasLayer
	_hud = _ui.get("_hud") as Control
	_player = get_tree().get_first_node_in_group("local_player")
	_cm = get_tree().get_first_node_in_group("cable_manager")
	_eco = get_tree().get_first_node_in_group("economy")
	_check(_ui != null, "UI root exists")
	_check(_hud != null, "HUD exists")
	_check(_player != null, "local player exists")
	_check(_cm != null, "cable manager exists")
	_check(_eco != null, "economy exists")
	_check(_ui.get("_menu_layer").visible, "main menu visible at start")
	_check(not GameState.game_active, "game inactive at start")
	var audio := _main.get_node_or_null("Audio")
	_check(audio != null, "audio manager exists")
	if audio != null:
		var streams: Dictionary = audio.get("_streams")
		_check(streams.size() >= 17, "procedural audio streams generated (%d)" % streams.size())

	# --- Start solo through the menu button handler ---
	_ui.call("_on_solo_pressed")
	await _wait_frames(15)
	_check(GameState.game_active, "solo session active")
	_check(bool(_ui.get("_game_visible")), "UI switched to game")
	_check(_hud.visible, "HUD visible")
	_check(not _ui.get("_menu_layer").visible, "menu hidden in game")
	_check(bool(_player.get("controls_enabled")), "player controls enabled in game")

	# --- Grab / reject / plug ---
	var aa := _cables_for("AA")
	_check(aa.size() == 8, "rack AA has 8 cables")
	var cid0: int = int(aa[0])
	var grabbed: bool = bool(_cm.call("player_grab", cid0, _player))
	await _wait_frames(20)
	_check(grabbed, "player_grab accepted")
	_check((GameState.cables[cid0] as CableData).state == GameTypes.CableState.HELD, "cable HELD after grab")
	_check(_player.call("get_carried_cables").has(cid0), "player inventory contains grabbed cable")
	_check(bool(_hud.get("_carry_filled_box").visible), "HUD carry card shows filled state")
	_check(not bool(_hud.get("_carry_target_id").visible), "target rack hidden without scanner")
	_check(not bool(_player.call("is_scanner_active")), "scanner inactive before upgrade")

	var rej_before := int(GameState.stats.get("rejections", 0))
	var wrong_res: Dictionary = _cm.call("player_try_plug", _player, "AB")
	await _wait_frames(10)
	_check(int(GameState.stats.get("rejections", 0)) > rej_before, "wrong rack rejected")
	_check((GameState.cables[cid0] as CableData).state == GameTypes.CableState.HELD, "rejected cable stays in hand")
	var ok_res: Dictionary = _cm.call("player_try_plug", _player, "AA")
	await _wait_frames(10)
	_check(bool(ok_res.get("ok", false)), "correct rack accepted")
	_check((GameState.cables[cid0] as CableData).state == GameTypes.CableState.PLUGGED, "cable PLUGGED after plug")
	_check(GameState.sorted_count == 1, "sorted_count == 1")
	_check(GameState.mbps > 0.0, "mbps > 0 after first cable")
	_check(_player.call("get_carried_cables").is_empty(), "inventory empty after plug")

	# Fill the rest of rack AA.
	for i in range(1, aa.size()):
		var cid: int = int(aa[i])
		_cm.call("player_grab", cid, _player)
		await _wait_frames(2)
		_cm.call("player_try_plug", _player, "AA")
		await _wait_frames(3)
	await _wait_frames(15)
	var rack_aa: RackData = GameState.racks["AA"]
	_check(rack_aa.completed, "rack AA completed after 8 cables")
	_check(GameState.sorted_count == 8, "sorted_count == 8")
	_check(GameState.mbps > 10.0, "mbps grew with full rack (%.2f)" % GameState.mbps)
	await _wait(1.2)
	_check(GameState.money > 0.0, "income accrues money (%.2f)" % GameState.money)

	# --- Loose cable + press ---
	var mbps_before_loose := GameState.mbps
	GameState.loosen_cable(cid0)
	await _wait_frames(15)
	_check((GameState.cables[cid0] as CableData).state == GameTypes.CableState.LOOSE, "cable becomes LOOSE")
	var loose_mbps := GameState.mbps
	_check(loose_mbps < mbps_before_loose, "loose cable lowers mbps")
	_cm.call("player_press_loose", cid0, _player)
	await _wait_frames(10)
	_check((GameState.cables[cid0] as CableData).state == GameTypes.CableState.PLUGGED, "loose cable pressed back in")
	_check(GameState.mbps > loose_mbps + 0.15, "mbps recovers after pressing (%.3f -> %.3f)" % [loose_mbps, GameState.mbps])

	# --- Dust / heat + manual tools ---
	GameState.set_rack_dust("AA", 0.9)
	GameState.set_rack_heat("AA", 0.9)
	GameState.recalculate_speed(true)
	var dirty_mbps := GameState.mbps
	_check(dirty_mbps < mbps_before_loose, "dust + heat lower mbps")
	var cleaned := 0.0
	var vented := 0.0
	for i in range(12):
		cleaned += float(_eco.call("apply_manual_clean", "AA", 0.0625, 1))
		vented += float(_eco.call("apply_manual_vent", "AA", 0.0625, 1))
	await _wait_frames(10)
	_check(cleaned > 0.0 and rack_aa.dust < 0.5, "manual cleaning lowers dust (%.2f -> %.2f)" % [cleaned, rack_aa.dust])
	_check(vented > 0.0 and rack_aa.heat < 0.5, "manual venting lowers heat (%.2f -> %.2f)" % [vented, rack_aa.heat])
	_check(GameState.mbps > dirty_mbps, "mbps recovers after cleaning/venting")

	# --- Shop purchases ---
	GameState.add_money(6000.0)
	_ui.call("_open_shop")
	await _wait_frames(12)
	_check(str(_ui.get("_overlay")) == "shop", "shop overlay opens")
	var shop: Control = _ui.get("_shop_panel")
	_check(shop.visible, "shop panel visible")
	shop.call("_on_buy_pressed", "faster_nic")
	await _wait_frames(6)
	_check(GameState.get_upgrade_level("faster_nic") == 1, "bought faster_nic via shop")
	shop.call("_on_tab_pressed", "automation")
	await _wait_frames(6)
	shop.call("_on_buy_pressed", "helper_robot")
	await _wait_frames(4)
	shop.call("_on_buy_pressed", "cleaner_robot")
	await _wait_frames(4)
	shop.call("_on_buy_pressed", "auto_cooling")
	await _wait_frames(4)
	shop.call("_on_tab_pressed", "tools")
	await _wait_frames(6)
	shop.call("_on_buy_pressed", "scanner")
	await _wait_frames(4)
	shop.call("_on_buy_pressed", "flashlight")
	await _wait_frames(4)
	shop.call("_on_buy_pressed", "air_duster")
	await _wait_frames(4)
	shop.call("_on_tab_pressed", "comfort")
	await _wait_frames(6)
	shop.call("_on_buy_pressed", "hall_sound")
	await _wait_frames(4)
	_check(GameState.get_upgrade_level("helper_robot") == 1, "bought helper_robot")
	_check(GameState.get_upgrade_level("scanner") == 1, "bought scanner")
	_check(GameState.get_upgrade_level("hall_sound") == 1, "bought hall_sound")
	await _wait(1.0)
	var robots: Array = _eco.call("get_robots")
	_check(robots.size() >= 3, "robots spawned after purchases (%d)" % robots.size())
	var assigned_ok: bool = bool(_eco.call("request_assign_robot", "helper_1", "ROW:K"))
	await _wait_frames(10)
	_check(assigned_ok, "robot assignment request accepted")
	var found_assign := false
	for r_v in _eco.call("get_robots"):
		var r: Dictionary = r_v
		if str(r.get("id", "")) == "helper_1" and str(r.get("assignment", "")) == "ROW:K":
			found_assign = true
	_check(found_assign, "helper_1 assigned to ROW:K")
	shop.call("close")
	await _wait_frames(10)
	_check(str(_ui.get("_overlay")) == "", "shop closes back to HUD")

	# --- Scanner reveal + colorblind label ---
	var kb := _cables_for("KB")
	_check(kb.size() == 10, "rack KB has 10 cables")
	var kb_id: int = int(kb[0])
	_cm.call("player_grab", kb_id, _player)
	await _wait_frames(25)
	_check(bool(_player.call("is_scanner_active")), "scanner auto-activates after unlock")
	_check(str(_player.call("get_scanner_target_id")) == "KB", "scanner target is KB")
	_check(bool(_hud.get("_carry_target_id").visible), "HUD shows target rack with scanner")
	_check(str((_hud.get("_carry_target_id") as Label).text) == "KB", "HUD target label reads KB")
	var swatch: Control = _hud.get("_carry_swatch")
	_check(not bool(swatch.get("show_letter")), "no letter label on swatch without colorblind mode")
	GameState.set_setting("colorblind", true)
	await _wait_frames(20)
	_check(bool(swatch.get("show_letter")), "colorblind mode adds letter label on swatch")
	_check(bool(_hud.get("_carry_cblind_label").visible), "colorblind hint visible in HUD")
	GameState.set_setting("colorblind", false)
	await _wait_frames(10)
	_cm.call("player_drop_held", _player, true)
	await _wait_frames(10)
	_check((GameState.cables[kb_id] as CableData).state == GameTypes.CableState.TANGLED, "dropped cable returns to TANGLED")

	# --- Map (opened and closed via the M key action) ---
	_press_action(_ui, "map")
	await _wait_frames(12)
	_check(str(_ui.get("_overlay")) == "map", "map overlay opens via key action")
	var map_panel: Control = _ui.get("_map_panel")
	_check(map_panel.visible, "map panel visible")
	var rows_box: Node = map_panel.get("_rows_box")
	_check(rows_box.get_child_count() == 20, "map lists 20 rows (%d)" % rows_box.get_child_count())
	Net.send_ping(Vector3(1.0, 0.0, 3.0))
	await _wait_frames(6)
	var map_view: Variant = map_panel.get("_map")
	_check(map_view != null and (map_view.get("pings") as Array).size() >= 1, "map ping marker appears")
	_press_action(_ui, "map")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "", "map closes via key action")

	# --- Shop hotkey toggle + chat hotkey ---
	_press_action(_ui, "shop")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "shop", "shop opens via B action")
	_press_action(_ui, "shop")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "", "shop closes via B action")
	_press_action(_ui, "chat")
	await _wait_frames(6)
	_check(bool(_hud.call("is_chat_active")), "chat opens via Enter action")
	_check(not bool(_player.get("controls_enabled")), "controls disabled while chat is open")
	_press_action(_ui, "ui_cancel")
	await _wait_frames(6)
	_check(not bool(_hud.call("is_chat_active")), "chat closes via Esc action")
	_check(bool(_player.get("controls_enabled")), "controls re-enabled after chat closes")

	# --- Pause (opened via Esc action), save, settings from pause ---
	_press_action(_ui, "pause")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "pause", "pause overlay opens via Esc action")
	_check(get_tree().paused, "solo pause pauses the scene tree")
	_ui.call("_on_pause_save_pressed")
	await _wait_frames(8)
	_check(bool(_eco.call("has_save")), "save file written from pause menu")
	_ui.call("_on_pause_settings_pressed")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "settings", "settings opens from pause")
	var settings_panel: Control = _ui.get("_settings_panel")
	_check(settings_panel.visible, "settings panel visible")
	settings_panel.call("_on_lang_selected", 1)
	await _wait_frames(8)
	_check(str(GameState.get_setting("language", "de")) == "en", "settings language option switches to English")
	settings_panel.call("_on_lang_selected", 0)
	await _wait_frames(8)
	_check(str(GameState.get_setting("language", "de")) == "de", "settings language option switches back to German")
	settings_panel.call("_on_colorblind_toggled", true)
	await _wait_frames(4)
	_check(bool(GameState.get_setting("colorblind", false)), "settings colorblind toggle writes setting")
	settings_panel.call("_on_colorblind_toggled", false)
	await _wait_frames(4)
	settings_panel.call("close")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "pause", "settings returns to pause")
	_check(get_tree().paused, "still paused after closing settings")
	_ui.call("_on_pause_continue_pressed")
	await _wait_frames(8)
	_check(str(_ui.get("_overlay")) == "", "pause resumes to HUD")
	_check(not get_tree().paused, "scene tree unpaused")

	# --- Save / load roundtrip through main menu ---
	var saved_sorted := GameState.sorted_count
	var saved_money := GameState.money
	var saved_faster := GameState.get_upgrade_level("faster_nic")
	_ui.call("_return_to_menu")
	await _wait_frames(15)
	_check(not GameState.game_active, "returned to menu stops session")
	_check(bool(_ui.get("_menu_layer").visible), "menu visible after return")
	_check(GameState.sorted_count == 0, "state reset after return")
	_check(bool((_ui.get("_continue_btn") as Button).visible), "continue button visible with save")
	_ui.call("_on_continue_pressed")
	await _wait_frames(25)
	_check(GameState.game_active, "continue loads active session")
	_check(bool(_ui.get("_game_visible")), "continue enters game UI")
	_check(GameState.sorted_count == saved_sorted, "loaded sorted_count matches save (%d)" % GameState.sorted_count)
	_check(GameState.get_upgrade_level("faster_nic") == saved_faster, "loaded upgrades match save")
	_check(GameState.money >= saved_money - 1.0, "loaded money matches save")

	# --- Language switch DE/EN ---
	GameState.set_setting("language", "en")
	await _wait_frames(20)
	var prog_title: Label = _hud.get("_hud_progress_title")
	_check(prog_title.text == "BRINGING THE HALL ONLINE" or prog_title.text == "HALL ONLINE", "HUD switches to English (%s)" % prog_title.text)
	_ui.call("_open_shop")
	await _wait_frames(10)
	_check((shop.get("_title_label") as Label).text == "Cable Exchange", "shop title localized to English")
	shop.call("close")
	await _wait_frames(8)
	GameState.set_setting("language", "de")
	await _wait_frames(20)
	_check(prog_title.text == "HALLE WIRD ONLINE GESCHALTET" or prog_title.text == "HALLE ONLINE", "HUD switches back to German (%s)" % prog_title.text)

	# --- Robots actually work (helper delivers a cable; travel + pickup + plug takes ~10-14 s) ---
	var sorted_before_robot := GameState.sorted_count
	var delivered := 0
	for i in range(40):
		await _wait(0.5)
		delivered = int(GameState.stats.get("robots_delivered", 0))
		if GameState.sorted_count > sorted_before_robot or delivered > 0:
			break
	_check(GameState.sorted_count > sorted_before_robot or delivered > 0, "helper robot delivers cables (sorted %d -> %d, delivered=%d)" % [sorted_before_robot, GameState.sorted_count, delivered])

	# --- Return to menu cleanly ---
	_ui.call("_return_to_menu")
	await _wait_frames(15)
	_check(bool(_ui.get("_menu_layer").visible) and not GameState.game_active, "final return to menu clean")
