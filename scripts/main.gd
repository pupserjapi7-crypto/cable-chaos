extends Node3D
## Cable Chaos - main scene root / integrator.
## Builds World, CableManager, Economy, NetController, local Player, Audio and UI
## in a robust order, then leaves all session/UI flow to UIRoot + GameState + Net.
## Optional QA flags after "--" (for automated smoke tests / screenshots):
##   --qa-auto=solo|host|join   --qa-port=7777   --qa-addr=127.0.0.1
##   --qa-name=QA-Techie        --qa-overlay=menu|shop|map|pause|settings|settings_menu
##   --qa-screenshot=<abs path> --qa-frames=90   --qa-seconds=10

const WORLD_SCENE := "res://scenes/world/data_center.tscn"
const CABLE_MANAGER_SCENE := "res://scenes/physics/cable_manager.tscn"
const ECONOMY_SCENE := "res://scenes/economy/economy.tscn"
const NET_CONTROLLER_SCENE := "res://scenes/net/net_controller.tscn"
const PLAYER_SCENE := "res://scenes/player/player.tscn"
const UI_SCENE := "res://scenes/ui/ui_root.tscn"
const AUDIO_SCRIPT := "res://scripts/ui/audio_manager.gd"

var world: Node3D = null
var cable_manager: Node3D = null
var economy: Node = null
var net_controller: Node = null
var player: CharacterBody3D = null
var ui: CanvasLayer = null
var audio: AudioManager = null

var _qa_args: Dictionary = {}
var _qa_screenshot_taken: bool = false
var _qa_quitting: bool = false


func _ready() -> void:
	_qa_args = _parse_qa_args()
	_build_scene()
	call_deferred("_after_ready")


func _build_scene() -> void:
	# 1. World (synchronous procedural build; must exist before cables/robots/players).
	var w := _spawn_scene(WORLD_SCENE, "World")
	if w == null:
		var fallback_world := Node3D.new()
		fallback_world.name = "World"
		add_child(fallback_world)
		if not fallback_world.is_in_group("world"):
			fallback_world.add_to_group("world")
		world = fallback_world
	else:
		world = w as Node3D

	# 2. Cable physics / visuals (reads GameState, samples the World pile).
	cable_manager = _spawn_scene(CABLE_MANAGER_SCENE, "CableManager") as Node3D

	# 3. Economy + robots (host-authoritative simulation, save/load).
	economy = _spawn_scene(ECONOMY_SCENE, "Economy")
	if economy != null and not economy.is_in_group("economy"):
		economy.add_to_group("economy")

	# 4. Multiplayer controller (ENet RPCs, snapshots, remote players).
	net_controller = _spawn_scene(NET_CONTROLLER_SCENE, "NetController")

	# 5. Local player.
	player = _spawn_scene(PLAYER_SCENE, "Player") as CharacterBody3D
	if player != null:
		if not player.is_in_group("local_player"):
			player.add_to_group("local_player")
		_place_player_at_spawn()
		if player.has_method("set_controls_enabled"):
			player.call("set_controls_enabled", false)

	# 6. Audio (procedural streams, buses, always running).
	if ResourceLoader.exists(AUDIO_SCRIPT):
		var audio_script: Script = load(AUDIO_SCRIPT) as Script
		if audio_script != null:
			var a := audio_script.new() as AudioManager
			if a != null:
				a.name = "Audio"
				add_child(a)
				audio = a

	# 7. UI layer sits on top of everything.
	ui = _spawn_scene(UI_SCENE, "UI") as CanvasLayer


func _spawn_scene(path: String, node_name: String) -> Node:
	if not ResourceLoader.exists(path):
		push_warning("Main: scene not found: %s" % path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		push_warning("Main: failed to load scene: %s" % path)
		return null
	var node := packed.instantiate()
	if node == null:
		push_warning("Main: failed to instantiate scene: %s" % path)
		return null
	node.name = node_name
	add_child(node)
	return node


func _place_player_at_spawn() -> void:
	if player == null or not is_instance_valid(player):
		return
	var xform := Transform3D.IDENTITY
	if world != null and world.has_method("get_spawn_transform"):
		var v: Variant = world.call("get_spawn_transform", Net.local_peer_id())
		if typeof(v) == TYPE_TRANSFORM3D:
			xform = v as Transform3D
	if player is Node3D:
		player.global_position = xform.origin
		player.rotation.y = xform.basis.get_euler().y
		if "velocity" in player:
			player.set("velocity", Vector3.ZERO)


## Public entry used by UIRoot (solo button). Starts a fresh offline session.
func start_solo_session() -> void:
	get_tree().paused = false
	if Net.is_online():
		Net.leave_game()
	GameState.start_new_game()
	if player != null and is_instance_valid(player):
		if player.has_method("teleport_to_spawn"):
			player.call("teleport_to_spawn")
		else:
			_place_player_at_spawn()
	_emit_ui_audio_state()


func _emit_ui_audio_state() -> void:
	# GameState already emitted the official events; this only makes sure a
	# late-instantiated AudioManager picks up the session.
	if audio != null and is_instance_valid(audio) and audio.has_method("_update_music_state"):
		audio.call("_update_music_state")


# ---------------------------------------------------------------------------
# Optional QA hooks (only active when flags are passed after "--")
# ---------------------------------------------------------------------------

func _parse_qa_args() -> Dictionary:
	var out: Dictionary = {}
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var tok := str(args[i])
		if tok.begins_with("--"):
			var body := tok.substr(2)
			if body.find("=") != -1:
				var parts := body.split("=", true, 1)
				out[parts[0]] = parts[1]
			else:
				if i + 1 < args.size() and not str(args[i + 1]).begins_with("--"):
					out[body] = str(args[i + 1])
					i += 1
				else:
					out[body] = "1"
		i += 1
	return out


func _qa_get(key: String, default_value: String = "") -> String:
	return str(_qa_args.get(key, default_value))


func _after_ready() -> void:
	if _qa_args.is_empty():
		return
	var auto := _qa_get("qa-auto", "")
	var overlay := _qa_get("qa-overlay", "")
	var port := int(_qa_get("qa-port", "7777")) if _qa_get("qa-port", "7777").is_valid_int() else 7777
	var addr := _qa_get("qa-addr", "127.0.0.1")
	var qname := _qa_get("qa-name", "QA-Techie")
	var shots := _qa_get("qa-screenshot", "")
	var seconds := float(_qa_get("qa-seconds", "0")) if _qa_get("qa-seconds", "0").is_valid_float() else 0.0

	if auto == "host":
		if overlay == "settings_menu" or overlay == "menu":
			await _qa_take_screenshot(shots, overlay)
			await _qa_wait_or_quit(seconds, shots)
			return
		Net.host_game(port, qname, 6)
		await get_tree().create_timer(0.9, true, false, true).timeout
		if not GameState.game_active:
			GameState.start_new_game()
		print("[QA] host session active=%s port=%d" % [str(GameState.game_active), port])
	elif auto == "join":
		Net.join_game(addr, port, qname)
		await get_tree().create_timer(1.2, true, false, true).timeout
		print("[QA] join requested addr=%s port=%d state=%d" % [addr, port, Net.state])
	elif auto == "solo":
		start_solo_session()
	else:
		await get_tree().process_frame

	if auto != "join":
		await get_tree().create_timer(0.25, true, false, true).timeout
		if overlay == "shop" and ui != null:
			ui.call("_open_shop")
		elif overlay == "map" and ui != null:
			ui.call("_open_map")
		elif overlay == "pause" and ui != null:
			ui.call("_open_pause")
		elif overlay == "settings" and ui != null:
			ui.call("_open_settings", "pause" if GameState.game_active else "menu")
		elif overlay == "settings_menu" and ui != null:
			ui.call("_open_settings", "menu")
		await _qa_take_screenshot(shots, overlay)
	if _qa_get("qa-perf", "") == "1" and auto != "join":
		await _qa_perf_sample(5.0)
	await _qa_wait_or_quit(seconds, shots)


func _qa_perf_sample(duration: float) -> void:
	if DisplayServer.get_name() == "headless":
		print("[QA] perf skipped in headless mode")
		return
	await get_tree().create_timer(0.8, true, false, true).timeout
	var frames := 0
	var start_us := Time.get_ticks_usec()
	var last_us := start_us
	var min_fps := 9999.0
	var frame_ms_max := 0.0
	var frame_ms_sum := 0.0
	while float(Time.get_ticks_usec() - start_us) / 1_000_000.0 < duration:
		await get_tree().process_frame
		var now_us := Time.get_ticks_usec()
		var dt_ms := float(now_us - last_us) / 1000.0
		last_us = now_us
		if frames > 2:
			frame_ms_sum += dt_ms
			frame_ms_max = maxf(frame_ms_max, dt_ms)
			if dt_ms > 0.0:
				min_fps = minf(min_fps, 1000.0 / dt_ms)
		frames += 1
	var elapsed := float(Time.get_ticks_usec() - start_us) / 1_000_000.0
	var avg_fps := float(frames) / maxf(0.001, elapsed)
	var avg_ms := frame_ms_sum / float(maxi(1, frames - 3))
	print("[QA] perf frames=%d elapsed=%.2fs avg_fps=%.1f min_inst_fps=%.1f avg_frame_ms=%.2f max_frame_ms=%.2f draw_calls=%d objects=%d" % [
		frames, elapsed, avg_fps, min_fps, avg_ms, frame_ms_max,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
	])


func _qa_take_screenshot(path: String, overlay: String) -> void:
	if path.is_empty():
		return
	var frames := int(_qa_get("qa-frames", "90")) if _qa_get("qa-frames", "90").is_valid_int() else 90
	for i in range(maxi(1, frames)):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null:
		print("[QA] screenshot failed: no viewport image (headless?)")
		return
	var dir_path := path.get_base_dir()
	if not dir_path.is_empty() and not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)
	var err := img.save_png(path)
	if err == OK:
		_qa_screenshot_taken = true
		print("[QA] screenshot saved: %s overlay=%s size=%dx%d" % [path, overlay, img.get_width(), img.get_height()])
	else:
		print("[QA] screenshot save error %d: %s" % [err, path])


func _qa_wait_or_quit(seconds: float, screenshot_path: String) -> void:
	if seconds > 0.0:
		await get_tree().create_timer(seconds, true, false, true).timeout
		_qa_quit("timer")
	elif not screenshot_path.is_empty():
		await get_tree().create_timer(0.4, true, false, true).timeout
		_qa_quit("screenshot")


func _qa_quit(reason: String) -> void:
	if _qa_quitting:
		return
	_qa_quitting = true
	print("[QA] quit (%s) game_active=%s money=%.2f mbps=%.2f sorted=%d rows_done=%d" % [reason, str(GameState.game_active), GameState.money, GameState.mbps, GameState.sorted_count, GameState.rows_completed_count])
	get_tree().quit()
