extends Node3D
## Development test harness for Rolle 3 (player + remote player).
## Run: godot --headless --path . res://scenes/player/_player_test.tscn

var _world: StubWorld
var _cm: StubCM
var _economy: StubEconomy
var _player: PlayerController
var _remote: RemotePlayer
var _failures: Array[String] = []
var _passed: int = 0


class StubWorld extends Node3D:
	var rack_result: Dictionary = {}
	var scanner_target: String = ""
	var scanner_calls: Array = []
	var spawn_origin: Vector3 = Vector3(1.5, 0.1, 2.0)

	func _ready() -> void:
		add_to_group("world")

	func get_spawn_transform(peer_id: int = 1) -> Transform3D:
		var p := spawn_origin
		if peer_id == 2:
			p = Vector3(-1.5, 0.1, 2.0)
		return Transform3D(Basis.IDENTITY, p)

	func get_rack_interaction(_origin: Vector3, _dir: Vector3, _max_dist: float = 5.0) -> Dictionary:
		if rack_result.is_empty():
			return {"hit": false, "kind": "none", "rack_id": "", "port_id": "", "loose_cable_id": -1, "distance": 0.0, "position": Vector3.ZERO, "normal": Vector3.UP}
		return rack_result

	func set_scanner_target(rack_id: String, active: bool = true) -> void:
		scanner_target = rack_id if active else ""
		scanner_calls.append([rack_id, active])


class StubCM extends Node3D:
	var pick_result: Dictionary = {}
	var carried_by_holder: Dictionary = {}
	var active_by_holder: Dictionary = {}
	var grab_calls: int = 0
	var plug_calls: int = 0
	var press_calls: int = 0
	var drop_calls: int = 0
	var cycle_calls: int = 0

	func _ready() -> void:
		add_to_group("cable_manager")

	func _arr(hid: int) -> Array:
		if not carried_by_holder.has(hid):
			carried_by_holder[hid] = []
		return carried_by_holder[hid]

	func reset() -> void:
		carried_by_holder.clear()
		active_by_holder.clear()
		pick_result = {}
		grab_calls = 0
		plug_calls = 0
		press_calls = 0
		drop_calls = 0
		cycle_calls = 0

	func pick_cable(_origin: Vector3, _dir: Vector3, _max_distance: float) -> Dictionary:
		if pick_result.is_empty():
			return {"hit": false, "cable_id": -1, "position": Vector3.ZERO, "distance": 0.0}
		return pick_result

	func get_held_cables(holder: Node3D) -> Array:
		return _arr(holder.get_instance_id()).duplicate()

	func get_active_cable(holder: Node3D) -> int:
		return int(active_by_holder.get(holder.get_instance_id(), -1))

	func set_active(holder: Node3D, cable_id: int) -> void:
		active_by_holder[holder.get_instance_id()] = cable_id

	func player_grab(cable_id: int, holder: Node3D) -> bool:
		grab_calls += 1
		var hid := holder.get_instance_id()
		var arr := _arr(hid)
		var cap := int(GameState.get_derived_stats().get("carry_capacity", 1))
		if arr.size() >= cap:
			return false
		if arr.has(cable_id):
			return false
		if not GameState.hold_cable(cable_id, Net.local_peer_id()):
			return false
		arr.append(cable_id)
		active_by_holder[hid] = cable_id
		return true

	func player_cycle_held(holder: Node3D, dir: int = 1) -> int:
		cycle_calls += 1
		var hid := holder.get_instance_id()
		var arr := _arr(hid)
		if arr.size() < 2:
			return int(active_by_holder.get(hid, -1))
		var active := int(active_by_holder.get(hid, arr[0]))
		var idx := arr.find(active)
		var next_idx := posmod(idx + (1 if dir >= 0 else -1), arr.size())
		active_by_holder[hid] = arr[next_idx]
		return int(arr[next_idx])

	func player_drop_held(holder: Node3D, drop_all: bool = false) -> void:
		drop_calls += 1
		var hid := holder.get_instance_id()
		var arr := _arr(hid)
		if arr.is_empty():
			return
		var active := int(active_by_holder.get(hid, arr[arr.size() - 1]))
		var to_drop: Array = arr.duplicate() if drop_all else [active]
		for id_v in to_drop:
			GameState.drop_cable(int(id_v), Net.local_peer_id())
			arr.erase(int(id_v))
		active_by_holder[hid] = int(arr[arr.size() - 1]) if not arr.is_empty() else -1

	func player_try_plug(holder: Node3D, rack_id: String, port_id: String = "") -> Dictionary:
		plug_calls += 1
		var hid := holder.get_instance_id()
		var arr := _arr(hid)
		if arr.is_empty():
			return {"ok": false, "reason": "empty"}
		var selected := -1
		for id_v in arr:
			var c: CableData = GameState.cables.get(int(id_v))
			if c != null and c.target_rack_id == rack_id:
				selected = int(id_v)
				break
		if selected < 0:
			selected = int(active_by_holder.get(hid, arr[arr.size() - 1]))
		active_by_holder[hid] = selected
		var res := GameState.plug_cable(selected, rack_id, port_id)
		if bool(res.get("ok", false)):
			arr.erase(selected)
			active_by_holder[hid] = int(arr[arr.size() - 1]) if not arr.is_empty() else -1
		return res

	func player_press_loose(cable_id: int, _holder: Node3D = null) -> bool:
		press_calls += 1
		return GameState.press_cable(cable_id)


class StubEconomy extends Node:
	var clean_calls: int = 0
	var vent_calls: int = 0
	var clean_total: float = 0.0
	var vent_total: float = 0.0
	var last_peer: int = -1

	func _ready() -> void:
		add_to_group("economy")

	func apply_manual_clean(rack_id: String, amount: float, peer_id: int = 1) -> float:
		clean_calls += 1
		clean_total += amount
		last_peer = peer_id
		var rack: RackData = GameState.racks.get(rack_id)
		if rack != null:
			rack.dust = clampf(rack.dust - amount, 0.0, 1.0)
		return amount

	func apply_manual_vent(rack_id: String, amount: float, peer_id: int = 1) -> float:
		vent_calls += 1
		vent_total += amount
		last_peer = peer_id
		var rack: RackData = GameState.racks.get(rack_id)
		if rack != null:
			rack.heat = clampf(rack.heat - amount, 0.0, 1.0)
		return amount


func _ready() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS  ", label)
	else:
		_failures.append(label)
		print("  FAIL  ", label)


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _phys(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame


## Cable picking is throttled to 12 Hz (fresh on click); force it for target assertions.
func _target_refresh() -> void:
	_player._force_cable_pick = true
	await _frames(2)


func _first_free_cable_for(rack_id: String, skip: Array = []) -> int:
	var ids: Array = GameState.cables.keys()
	ids.sort()
	for id_v in ids:
		var id := int(id_v)
		if skip.has(id):
			continue
		var c: CableData = GameState.cables[id]
		if c.target_rack_id == rack_id and c.state == GameTypes.CableState.TANGLED and c.owner_peer == 0:
			return id
	return -1


func _set_rack(rack_id: String, port_id: String = "", distance: float = 1.4, kind: String = "rack", loose_id: int = -1) -> void:
	_world.rack_result = {
		"hit": true, "kind": kind, "rack_id": rack_id, "port_id": port_id,
		"loose_cable_id": loose_id, "distance": distance,
		"position": Vector3(0.0, 1.3, 1.0), "normal": Vector3(0, 0, 1),
	}


func _clear_rack() -> void:
	_world.rack_result = {}


func _set_pick(cable_id: int, distance: float = 1.0) -> void:
	if cable_id < 0:
		_cm.pick_result = {}
		return
	_cm.pick_result = {"hit": true, "cable_id": cable_id, "distance": distance, "position": Vector3(0, 0.3, 0.5)}


func _run() -> void:
	print("=== PLAYER TESTS ===")
	# Build test environment (stubs first so Player finds them in _ready).
	_world = StubWorld.new()
	_world.name = "StubWorld"
	add_child(_world)
	_cm = StubCM.new()
	_cm.name = "StubCableManager"
	add_child(_cm)
	_economy = StubEconomy.new()
	_economy.name = "StubEconomy"
	add_child(_economy)

	var floor_body := StaticBody3D.new()
	floor_body.name = "Floor"
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(70.0, 2.0, 60.0)
	floor_shape.shape = floor_box
	floor_shape.position = Vector3(0.0, -1.0, 10.0)
	floor_body.add_child(floor_shape)
	add_child(floor_body)

	GameState.reset_state()
	GameState.game_active = true

	var player_scene: PackedScene = load("res://scenes/player/player.tscn")
	_player = player_scene.instantiate()
	add_child(_player)
	await _frames(2)
	await _phys(10)

	# --- Spawn / groups / basic setup ---
	_check(_player.is_in_group("local_player"), "player is in group local_player")
	_check(_player.collision_layer == 2 and _player.collision_mask == 1, "collision layer 2 / mask 1")
	_check(Vector2(_player.global_position.x - 1.5, _player.global_position.z - 2.0).length() < 0.1, "spawned at world spawn transform")
	_check(absf(_player.global_position.y) < 0.06, "stands on floor (y ~ 0), got %.3f" % _player.global_position.y)
	var cam := _player.get_node_or_null("Head/Camera3D") as Camera3D
	_check(cam != null and absf(cam.fov - 78.0) < 0.1, "camera exists with FOV 78")
	var head := _player.get_node_or_null("Head") as Node3D
	_check(head != null and absf(head.position.y - 1.62) < 0.02, "camera height ~1.62")
	_check(not _player.controls_enabled, "controls disabled by default")

	# --- Controls enable / disable (movement, look) ---
	_player.set_controls_enabled(true)
	_check(_player.controls_enabled, "set_controls_enabled(true)")
	await _frames(1)

	# Mouse look helper + invert.
	var yaw0 := _player.rotation.y
	_player.apply_look(Vector2(120, 0))
	_check(_player.rotation.y < yaw0 - 0.05, "mouse look right turns yaw (negative)")
	var pitch0 := head.rotation.x
	_player.apply_look(Vector2(0, -80))
	_check(head.rotation.x > pitch0 + 0.05, "mouse look up raises pitch")
	GameState.set_setting("invert_y", true, false)
	var pitch1 := head.rotation.x
	_player.apply_look(Vector2(0, -80))
	_check(head.rotation.x < pitch1 - 0.02, "invert_y flips vertical look")
	GameState.set_setting("invert_y", false, false)
	_player.teleport_to_spawn()
	await _phys(8)
	_check(absf(_player.rotation.y) < 0.01 and absf(head.rotation.x) < 0.01, "teleport_to_spawn resets yaw/pitch")

	# Movement forward with Input action.
	var start_pos := _player.global_position
	Input.action_press("move_forward")
	await _phys(45)
	Input.action_release("move_forward")
	await _phys(12)
	_check(start_pos.z - _player.global_position.z > 0.7, "WASD forward moves toward -Z (moved %.2f m)" % (start_pos.z - _player.global_position.z))
	_check(Vector2(_player.velocity.x, _player.velocity.z).length() < 0.4, "smooth stop after releasing move")

	# Jump.
	var y_before_jump := _player.global_position.y
	Input.action_press("jump")
	await _phys(2)
	Input.action_release("jump")
	var max_y := y_before_jump
	for i in range(24):
		await get_tree().physics_frame
		max_y = maxf(max_y, _player.global_position.y)
	_check(max_y > y_before_jump + 0.25, "jump lifts player (max height +%.2f)" % (max_y - y_before_jump))
	await _phys(30)
	_check(absf(_player.global_position.y) < 0.06, "lands back on floor")

	# Sprint speed > walk speed.
	_player.teleport_to_spawn()
	await _phys(5)
	start_pos = _player.global_position
	Input.action_press("move_forward")
	Input.action_press("sprint")
	await _phys(30)
	var sprint_speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await _phys(10)
	_check(sprint_speed > 6.5, "sprint speed > walk speed (%.2f m/s)" % sprint_speed)

	# Disabled controls: no movement, gravity still applied.
	_player.teleport_to_spawn()
	await _phys(5)
	_player.set_controls_enabled(false)
	start_pos = _player.global_position
	Input.action_press("move_forward")
	await _phys(20)
	Input.action_release("move_forward")
	_check(_player.global_position.distance_to(start_pos) < 0.05, "disabled controls ignore movement input")
	_check(not _player.controls_enabled, "controls stay disabled")
	_player.set_controls_enabled(true)
	await _frames(2)

	# --- Targeting ---
	GameState.reset_state()
	GameState.game_active = true
	_cm.reset()
	_player.teleport_to_spawn()
	await _frames(3)

	_set_rack("AB", "AB-P01", 1.4)
	_set_pick(-1)
	await _frames(2)
	var info := _player.get_target_info()
	_check(bool(info.get("hit", false)) and str(info.get("kind", "")) == "rack", "target_info detects rack")
	_check(str(info.get("rack_id", "")) == "AB" and str(info.get("port_id", "")) == "AB-P01", "target_info rack_id/port_id")
	_check(int(info.get("loose_cable_id", -2)) == -1 and int(info.get("hit_cable_id", -2)) == -1, "target_info default sentinels")

	_set_rack("AB", "AB-P01", 9.0)
	await _frames(2)
	info = _player.get_target_info()
	_check(not bool(info.get("hit", true)) and str(info.get("kind", "")) == "none", "rack out of reach ignored")

	_clear_rack()
	_set_pick(1, 1.0)
	await _target_refresh()
	info = _player.get_target_info()
	_check(bool(info.get("hit", false)) and str(info.get("kind", "")) == "cable" and int(info.get("hit_cable_id", -1)) == 1, "target_info detects loose pile cable")

	# Loose priority + press.
	_clear_rack()
	_set_pick(-1)
	assert(GameState.hold_cable(1, 1))
	assert(bool(GameState.plug_cable(1, "AA").get("ok", false)))
	assert(GameState.loosen_cable(1))
	_check(GameState.cables[1].state == GameTypes.CableState.LOOSE, "cable 1 is loose for test")
	_set_rack("AA", "AA-P01", 1.3, "loose", 1)
	await _frames(2)
	info = _player.get_target_info()
	_check(str(info.get("kind", "")) == "loose" and int(info.get("loose_cable_id", -1)) == 1, "target_info detects loose cable on rack")
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(_cm.press_calls == 1, "interact on loose cable calls player_press_loose")
	_check(GameState.cables[1].state == GameTypes.CableState.PLUGGED and absf(GameState.cables[1].insertion - 1.0) < 0.001, "loose cable pressed back in via GameState")
	await _frames(2)

	# --- Grab / wrong rack / plug ---
	GameState.reset_state()
	GameState.game_active = true
	_cm.reset()
	_player.teleport_to_spawn()
	await _frames(3)
	_clear_rack()
	_set_pick(1, 1.0)
	await _target_refresh()
	info = _player.get_target_info()
	_check(str(info.get("kind", "")) == "cable" and int(info.get("hit_cable_id", -1)) == 1, "cable 1 in target before grab")
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(_cm.grab_calls == 1, "interact on cable calls player_grab")
	_check(GameState.cables[1].state == GameTypes.CableState.HELD and GameState.cables[1].owner_peer == 1, "cable 1 HELD by local peer")
	_check(_player.get_active_cable_id() == 1 and _player.get_carried_cables() == [1], "inventory reports [1], active 1")
	var info_active := _player.get_active_cable_info()
	_check(int(info_active.get("id", -1)) == 1 and str(info_active.get("target", "")) == "AA" and info_active.has("color"), "active cable info for HUD")

	_set_pick(-1)
	_set_rack("AB", "AB-P01", 1.2)
	await _frames(2)
	var rejections_before := int(GameState.stats.get("rejections", 0))
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(_cm.plug_calls == 1, "aiming at rack while carrying calls player_try_plug")
	_check(int(GameState.stats.get("rejections", 0)) == rejections_before + 1, "wrong rack rejected (rejection counted)")
	_check(GameState.cables[1].state == GameTypes.CableState.HELD and _player.get_carried_cables() == [1], "rejected cable stays carried, no crash")

	_set_rack("AA", "AA-P01", 1.2)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(GameState.cables[1].state == GameTypes.CableState.PLUGGED and GameState.cables[1].port_id == "AA-P01", "right rack plugs cable 1 into AA-P01")
	_check(_player.get_carried_cables().is_empty() and _player.get_active_cable_id() == -1, "inventory empty after plug")
	_check(GameState.mbps > 0.0, "mbps increased after plug")
	await _frames(1)

	# --- Multi-carry, cycle, drop, capacity ---
	GameState.upgrades["carry_harness"] = 1  # +1 carry -> capacity 2
	_check(int(GameState.get_derived_stats().get("carry_capacity", 0)) == 2, "carry harness raises capacity to 2")
	var cab_a := _first_free_cable_for("AB")
	var cab_b := _first_free_cable_for("AB", [cab_a])
	var cab_c := _first_free_cable_for("AB", [cab_a, cab_b])
	_check(cab_a > 0 and cab_b > 0 and cab_c > 0, "found 3 free cables for AB")
	_clear_rack()
	_set_pick(cab_a)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_set_pick(cab_b)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(_player.get_carried_cables() == [cab_a, cab_b], "can carry 2 cables")
	_check(_player.get_active_cable_id() == cab_b, "newest cable active")
	_set_pick(cab_c)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(_player.get_carried_cables() == [cab_a, cab_b], "third grab refused at capacity")
	_check(GameState.cables[cab_c].state == GameTypes.CableState.TANGLED, "refused third cable stays TANGLED")
	_player._cycle_held(1, GameState.get_derived_stats())
	_check(_player.get_active_cable_id() == cab_a, "cycle next selects first carried cable")
	_player._cycle_held(-1, GameState.get_derived_stats())
	_check(_player.get_active_cable_id() == cab_b, "cycle prev returns to second cable")

	# Drop active only.
	_player._handle_drop_pressed(GameState.get_derived_stats())
	_check(GameState.cables[cab_b].state == GameTypes.CableState.TANGLED, "drop releases active cable only")
	_check(_player.get_carried_cables() == [cab_a], "one cable left after single drop")
	# Drop all (Shift+drop).
	Input.action_press("sprint")
	_player._handle_drop_pressed(GameState.get_derived_stats())
	Input.action_release("sprint")
	_check(_player.get_carried_cables().is_empty() and GameState.cables[cab_a].state == GameTypes.CableState.TANGLED, "Shift+drop releases all carried cables")

	# Matching cable selected among multiple.
	GameState.upgrades["carry_harness"] = 2  # capacity 3
	await _frames(1)
	var cab_ac := _first_free_cable_for("AC")
	var cab_aa := _first_free_cable_for("AA")
	_clear_rack()
	_set_pick(cab_ac)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_set_pick(cab_aa)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(_player.get_carried_cables() == [cab_ac, cab_aa], "carrying AC and AA cables")
	_set_pick(-1)
	_set_rack("AC", "AC-P01", 1.2)
	await _frames(2)
	_player._handle_interact_pressed(GameState.get_derived_stats())
	_check(GameState.cables[cab_ac].state == GameTypes.CableState.PLUGGED, "matching carried AC cable is plugged at AC rack")
	_check(_player.get_carried_cables() == [cab_aa], "other carried cable remains")

	# --- Scanner ---
	GameState.reset_state()
	GameState.game_active = true
	_cm.reset()
	_player.teleport_to_spawn()
	await _frames(3)
	GameState.upgrades["scanner"] = 1
	await _frames(2)
	_check(_player.is_scanner_active(), "scanner auto-activates after unlock")
	_set_pick(1)
	await _target_refresh()
	_check(_player.get_scanner_target_id() == "AA", "scanner shows aimed cable target rack (AA)")
	_check(_world.scanner_target == "AA", "world.set_scanner_target('AA') called")
	_set_pick(-1)
	_clear_rack()
	await _target_refresh()
	_check(_player.get_scanner_target_id() == "", "scanner target cleared with nothing aimed")
	# Carried cable overrides aim.
	assert(_cm.player_grab(1, _player))
	_set_pick(9)  # some other cable
	await _target_refresh()
	_check(_player.get_scanner_target_id() == "AA", "carried cable target has priority for scanner")
	_player._try_toggle_scanner(GameState.get_derived_stats())
	await _frames(2)
	_check(not _player.is_scanner_active() and _player.get_scanner_target_id() == "", "Q toggle deactivates scanner")
	_check(_world.scanner_target == "", "world highlight cleared when scanner off")
	_player._try_toggle_scanner(GameState.get_derived_stats())
	await _frames(2)
	_check(_player.is_scanner_active() and _player.get_scanner_target_id() == "AA", "Q toggle reactivates scanner")
	# Without scanner -> always off/empty.
	GameState.upgrades.erase("scanner")
	await _frames(2)
	_check(not _player.is_scanner_active() and _player.get_scanner_target_id() == "", "without scanner unlocked: inactive + empty target")
	_check(_world.scanner_target == "", "world highlight cleared when scanner locked")

	# --- Tools ---
	GameState.reset_state()
	GameState.game_active = true
	_cm.reset()
	_economy.clean_calls = 0
	_economy.vent_calls = 0
	_economy.clean_total = 0.0
	_economy.vent_total = 0.0
	_player.teleport_to_spawn()
	await _frames(3)
	_set_pick(-1)
	_set_rack("AA", "AA-P01", 1.3)
	await _frames(2)
	var derived := GameState.get_derived_stats()
	Input.action_press("clean")
	for i in range(3):
		_player._tick_tools(0.05, derived)
	Input.action_release("clean")
	_player._tick_tools(0.05, derived)
	_check(_economy.clean_calls == 1, "RMB clean sends one 0.1s chunk after 0.15s hold (calls=%d)" % _economy.clean_calls)
	_check(absf(_economy.clean_total - float(derived.get("clean_rate", 0.25)) * 0.1) < 0.0001, "clean amount = clean_rate * chunk")
	_check(_economy.last_peer == 1, "host tool call passes local peer id")
	# Rate must not burst when spamming _tick_tools with tiny deltas.
	_economy.clean_calls = 0
	_economy.clean_total = 0.0
	Input.action_press("clean")
	for i in range(40):
		_player._tick_tools(0.01, derived)
	Input.action_release("clean")
	_check(_economy.clean_calls <= 4 and _economy.clean_calls >= 2, "clean throttled near 10 Hz (calls=%d in 0.4s)" % _economy.clean_calls)
	_check(_economy.clean_total <= float(derived.get("clean_rate", 0.25)) * 0.1 * float(_economy.clean_calls) + 0.0001, "clean never exceeds clean_rate*chunk")

	Input.action_press("vent")
	for i in range(3):
		_player._tick_tools(0.05, derived)
	Input.action_release("vent")
	_player._tick_tools(0.05, derived)
	_check(_economy.vent_calls == 1, "V vent sends one 0.1s chunk after 0.15s hold")
	_check(absf(_economy.vent_total - float(derived.get("vent_rate", 0.25)) * 0.1) < 0.0001, "vent amount = vent_rate * chunk")

	# Tool with no rack target does nothing.
	_economy.clean_calls = 0
	_economy.vent_calls = 0
	_clear_rack()
	await _frames(2)
	Input.action_press("clean")
	Input.action_press("vent")
	for i in range(4):
		_player._tick_tools(0.05, derived)
	Input.action_release("clean")
	Input.action_release("vent")
	_check(_economy.clean_calls == 0 and _economy.vent_calls == 0, "tools do nothing without rack target")
	# Target switch resets partial accumulator.
	_set_rack("AA", "AA-P01", 1.3)
	await _frames(2)
	_economy.clean_calls = 0
	Input.action_press("clean")
	_player._tick_tools(0.05, derived)
	_set_rack("AB", "AB-P01", 1.3)
	await _frames(2)
	_player._tick_tools(0.05, derived)
	Input.action_release("clean")
	_check(_economy.clean_calls == 0, "partial chunk discarded on target change / release")

	# --- Flashlight ---
	var light := _player.get_node_or_null("Head/Camera3D/Flashlight") as SpotLight3D
	_check(light != null, "flashlight node exists")
	_set_pick(-1)
	_set_rack("AA", "AA-P01", 1.3)
	await _frames(2)
	_player._toggle_flashlight(GameState.get_derived_stats())
	await _frames(1)
	_check(light != null and not light.visible, "flashlight locked before upgrade")
	GameState.upgrades["flashlight"] = 1
	await _frames(2)
	_player._toggle_flashlight(GameState.get_derived_stats())
	await _frames(1)
	_check(light != null and light.visible and light.light_energy > 0.5, "flashlight unlock + F toggle turns light on")
	_player._toggle_flashlight(GameState.get_derived_stats())
	await _frames(1)
	_check(light != null and not light.visible, "flashlight toggles off again")
	GameState.upgrades.erase("flashlight")
	await _frames(2)

	# --- Emotes / ping / UI events ---
	var emote_seen := []
	var emote_cb := func(pid: int, eid: String) -> void: emote_seen.append([pid, eid])
	Events.emote_received.connect(emote_cb)
	_player._do_emote(0)
	Events.emote_received.disconnect(emote_cb)
	_check(emote_seen.size() == 1 and emote_seen[0][1] == "wave", "emote 1 sends 'wave'")
	_check(str(_player.get_emote_state().get("emote_id", "")) == "wave" and float(_player.get_emote_state().get("time_left", 0.0)) > 0.0, "get_emote_state reports active emote")

	var ping_seen := []
	var ping_cb := func(pos: Vector3, pid: int) -> void: ping_seen.append([pos, pid])
	Events.map_pinged.connect(ping_cb)
	_player._do_ping()
	Events.map_pinged.disconnect(ping_cb)
	_check(ping_seen.size() == 1 and absf((ping_seen[0][0] as Vector3).y) < 0.001, "ping emits floor point y=0")
	var ping_pos: Vector3 = ping_seen[0][0]
	_check(ping_pos.x >= -25.5 and ping_pos.x <= 25.5 and ping_pos.z >= -19.5 and ping_pos.z <= 19.5, "ping clamped inside hall")

	var events_seen := []
	var map_cb := func() -> void: events_seen.append("map")
	var shop_cb := func() -> void: events_seen.append("shop")
	var pause_cb := func() -> void: events_seen.append("pause")
	Events.open_map_requested.connect(map_cb)
	Events.open_shop_requested.connect(shop_cb)
	Events.open_pause_requested.connect(pause_cb)
	for action_name in ["map", "shop", "pause"]:
		Input.action_press(action_name)
		await _frames(1)
		await _frames(1)
		Input.action_release(action_name)
		await _frames(1)
	Events.open_map_requested.disconnect(map_cb)
	Events.open_shop_requested.disconnect(shop_cb)
	Events.open_pause_requested.disconnect(pause_cb)
	_check(events_seen.has("map"), "map action emits open_map_requested")
	_check(events_seen.has("shop"), "shop action emits open_shop_requested")
	_check(events_seen.has("pause"), "pause action emits open_pause_requested")

	# Disabled controls: UI actions do not fire.
	_player.set_controls_enabled(false)
	events_seen.clear()
	Events.open_map_requested.connect(map_cb)
	Input.action_press("map")
	await _frames(2)
	Input.action_release("map")
	Events.open_map_requested.disconnect(map_cb)
	_check(not events_seen.has("map"), "disabled controls do not emit UI requests")
	_player.set_controls_enabled(true)
	await _frames(2)

	# Stale carry after state reset should reconcile without errors.
	GameState.reset_state()
	GameState.game_active = true
	await _frames(3)
	_check(_player.get_carried_cables().is_empty() or not _cm.carried_by_holder.get(_player.get_instance_id(), []).is_empty(), "inventory display does not crash after reset")

	# --- RemotePlayer ---
	print("=== REMOTE PLAYER TESTS ===")
	GameState.set_setting("language", "de", false)
	var remote_scene: PackedScene = load("res://scenes/player/remote_player.tscn")
	_remote = remote_scene.instantiate()
	add_child(_remote)
	await _frames(2)
	_remote.setup(2, {"name": "Mika", "host": false})
	_check(_remote.peer_id == 2 and int(_remote.get_meta("peer_id", -1)) == 2, "remote setup stores peer id/meta")
	_check(_remote.is_in_group("remote_player"), "remote is in group remote_player")
	_check(_remote._name_label != null and _remote._name_label.text == "Mika", "nameplate shows name")
	_check(_remote._name_label != null and _remote._name_label.billboard == BaseMaterial3D.BILLBOARD_ENABLED, "nameplate billboard enabled")
	var mesh_count := _remote.find_children("*", "MeshInstance3D", true, false).size()
	_check(mesh_count >= 20, "remote procedural model has meshes (%d)" % mesh_count)
	_check(_remote._name_label.modulate.get_luminance() > 0.2, "nameplate uses player color")

	# Interpolation (deterministic direct ticks).
	_remote.set_net_target(Vector3(4.0, 0.0, 6.0), 0.9)
	for i in range(12):
		_remote._update_interpolation(0.08)
	_check(_remote.global_position.distance_to(Vector3(4.0, 0.0, 6.0)) < 0.15, "remote interpolates toward target pos")
	_check(absf(angle_difference(_remote.rotation.y, 0.9)) < 0.12, "remote interpolates toward target yaw")
	var pos_before_snap := _remote.global_position
	_remote.set_net_target(Vector3(-10.0, 0.0, -8.0), -1.2)
	_check(_remote.global_position.distance_to(Vector3(-10.0, 0.0, -8.0)) < 0.01, "remote snaps on large teleport")
	_check(pos_before_snap.distance_to(_remote.global_position) > 10.0, "snap actually moved remote")

	# Emote bubble.
	_remote.set_emote("wave")
	_check(_remote._bubble_root.visible and _remote._bubble_label.text == "Hallo!", "set_emote('wave') shows bubble 'Hallo!'")
	_remote._process(0.1)
	_remote._process(0.1)
	_check(_remote._bubble_root.scale.x > 0.7, "emote bubble pops up in scale")
	_check(absf(_remote._arm_r.rotation.z) > 1.5, "wave emote raises right arm")
	_remote.set_emote("dance")
	_remote._process(0.1)
	_check(_remote._bubble_label.text == "Tanzen!" and absf(_remote._arm_l.rotation.z) > 1.5, "dance emote raises both arms")
	_remote._process(3.2)
	_check(not _remote._bubble_root.visible and not _remote.is_showing_emote(), "emote bubble hides after duration")
	_remote.set_emote("coffee")
	_check(_remote._bubble_label.text == "Kaffee!", "coffee emote text")
	_remote.set_emote("")

	# Held cable visual.
	_remote.set_held_cable(1)
	_check(_remote._held_root.visible and _remote._held_mat.emission_energy_multiplier > 0.5, "set_held_cable shows glowing cable coil")
	_remote.set_held_cable(-1)
	_check(not _remote._held_root.visible, "set_held_cable(-1) hides cable coil")
	_remote.set_held_cable(99999)
	_check(not _remote._held_root.visible, "invalid cable id hides coil without error")

	# Walk animation.
	_remote.set_net_target(Vector3(0.0, 0.0, 0.0), 0.0)
	_remote._anim_speed = 4.0
	_remote._process(0.1)
	_remote._process(0.1)
	_check(absf(_remote._leg_l.rotation.x) > 0.02 or absf(_remote._leg_r.rotation.x) > 0.02, "walking swings legs")

	# Done.
	print("=== RESULT: %d passed, %d failed ===" % [_passed, _failures.size()])
	if not _failures.is_empty():
		print("FAILURES: ", _failures)
		get_tree().quit(1)
	else:
		print("[PLAYER TEST] ALL PASSED")
		get_tree().quit(0)
