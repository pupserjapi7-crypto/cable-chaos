class_name PlayerController
extends CharacterBody3D
## Cable Chaos - local first-person player controller.
##
## Owns movement, mouse/gamepad look, analytic targeting (World + CableManager),
## inventory input, manual cleaning/venting, scanner highlight, flashlight,
## emotes, pings and UI-open requests. It never mutates GameState directly:
## all gameplay changes go through CableManager / Economy / Net.
##
## Contract: CONTRACTS.md section 6.

signal target_changed(info: Dictionary)
signal inventory_changed(cables: Array, active_cable_id: int)
signal scanner_target_changed(rack_id: String)

const PLAYER_COLOR_FALLBACK := Color(0.31, 0.94, 0.78)
const FALLBACK_SPAWN_POS := Vector3(0.0, 0.1, 17.2)
const EMOTE_IDS: Array[String] = ["wave", "thumbs_up", "dance", "coffee"]
const EMOTE_DURATION := 2.5
const PITCH_LIMIT := 1.431170  # 82 degrees
const GROUND_ACCEL := 34.0
const AIR_ACCEL := 12.0
const GAMEPAD_LOOK_SPEED := Vector2(2.6, 1.8)
## CableManager.pick_cable is an analytic O(cables) ray test (~3.5 ms with 640
## cables). It refreshes at 12 Hz while idle and always fresh on click/scan;
## the cheap rack raycast still runs every frame.
const CABLE_PICK_INTERVAL := 0.083

## UI/Main toggles this. While false: no movement input, no interactions, no
## mouse capture, no UI-open requests. Gravity still applies.
var controls_enabled: bool = false

var _world: Node = null
var _cable_manager: Node = null
var _economy: Node = null
var _last_scanner_world: Node = null

var _head: Node3D = null
var _camera: Camera3D = null
var _hand_anchor: Marker3D = null
var _flashlight: SpotLight3D = null

var _target_info: Dictionary = {}
var _carried_cables: Array = []
var _active_cable_id: int = -1

var _scanner_on: bool = false
var _scanner_was_unlocked: bool = false
var _scanner_target_id: String = ""

var _flashlight_on: bool = false

var _clean_accum: float = 0.0
var _vent_accum: float = 0.0
var _clean_target: String = ""
var _vent_target: String = ""

var _bob_phase: float = 0.0
var _bob_amount: float = 0.0

var _emote_id: String = ""
var _emote_time_left: float = 0.0

var _cable_pick_cooldown: float = 0.0
var _force_cable_pick: bool = true
var _pick_cache: Dictionary = {}

var _spawn_pending: bool = true
var _spawn_wait_time: float = 0.0
var _prev_game_active: bool = false
var _last_target_signature: String = ""
var _last_inventory_signature: String = ""


func _ready() -> void:
	add_to_group("local_player")
	collision_layer = 2
	collision_mask = 1
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	up_direction = Vector3.UP
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(46.0)
	floor_stop_on_slope = true
	_ensure_scene_nodes()
	_target_info = _make_empty_target()
	_refresh_refs()
	_setup_connections()
	_apply_base_camera_height(GameState.get_derived_stats())
	_update_flashlight_visual(GameState.get_derived_stats())
	_spawn_pending = true
	_spawn_wait_time = 0.0
	_prev_game_active = GameState.game_active


func _exit_tree() -> void:
	if _scanner_target_id != "" and _world != null and is_instance_valid(_world):
		if _world.has_method("set_scanner_target"):
			_world.call("set_scanner_target", "", false)
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# Scene setup
# ---------------------------------------------------------------------------

func _ensure_scene_nodes() -> void:
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node == null:
		shape_node = CollisionShape3D.new()
		shape_node.name = "CollisionShape3D"
		add_child(shape_node)
	if shape_node.shape == null:
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.35
		capsule.height = 1.8
		shape_node.shape = capsule
		shape_node.position = Vector3(0.0, 0.9, 0.0)

	_head = get_node_or_null("Head") as Node3D
	if _head == null:
		_head = Node3D.new()
		_head.name = "Head"
		add_child(_head)
	_head.position = Vector3(0.0, float(GameState.get_derived_stats().get("camera_height", 1.62)), 0.0)
	_head.rotation = Vector3.ZERO

	_camera = _head.get_node_or_null("Camera3D") as Camera3D
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "Camera3D"
		_head.add_child(_camera)
	_camera.fov = 78.0
	_camera.near = 0.05
	_camera.far = 200.0
	_camera.position = Vector3.ZERO
	_camera.rotation = Vector3.ZERO
	_camera.current = true

	_hand_anchor = _camera.get_node_or_null("HandAnchor") as Marker3D
	if _hand_anchor == null:
		_hand_anchor = Marker3D.new()
		_hand_anchor.name = "HandAnchor"
		_camera.add_child(_hand_anchor)
	_hand_anchor.position = Vector3(0.27, -0.23, -0.55)
	_hand_anchor.rotation = Vector3.ZERO

	_flashlight = _camera.get_node_or_null("Flashlight") as SpotLight3D
	if _flashlight == null:
		_flashlight = SpotLight3D.new()
		_flashlight.name = "Flashlight"
		_camera.add_child(_flashlight)
	_flashlight.position = Vector3(0.16, -0.10, 0.05)
	_flashlight.rotation = Vector3.ZERO
	_flashlight.light_color = Color(1.0, 0.86, 0.67, 1.0)
	_flashlight.light_energy = 0.0
	_flashlight.spot_range = 16.0
	_flashlight.spot_angle = 36.0
	_flashlight.spot_angle_attenuation = 0.85
	_flashlight.spot_attenuation = 0.9
	_flashlight.shadow_enabled = false
	_flashlight.visible = false
	set_meta("hand_anchor", _hand_anchor)


func _setup_connections() -> void:
	if not Events.settings_changed.is_connected(_on_settings_changed):
		Events.settings_changed.connect(_on_settings_changed)
	if not Events.game_reset.is_connected(_on_game_reset):
		Events.game_reset.connect(_on_game_reset)
	if not Events.game_started.is_connected(_on_game_started):
		Events.game_started.connect(_on_game_started)
	if not Events.game_loaded.is_connected(_on_game_loaded):
		Events.game_loaded.connect(_on_game_loaded)


# ---------------------------------------------------------------------------
# Public API (contract)
# ---------------------------------------------------------------------------

## Enable/disable local control. The UI calls this when menus/shop/map/chat open.
func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled
	if not enabled:
		_reset_input_state()
		_target_info = _make_empty_target()
		_last_target_signature = ""
		_pick_cache = {}
		_force_cable_pick = true
		_cable_pick_cooldown = 0.0
		_set_scanner_target("")
	_update_mouse_capture()


func is_controls_enabled() -> bool:
	return controls_enabled


## Latest aim result. Keys: hit, kind ("none"|"rack"|"loose"|"cable"), rack_id,
## port_id, loose_cable_id, hit_cable_id, distance, position.
func get_target_info() -> Dictionary:
	return _target_info.duplicate(true)


func get_active_cable_id() -> int:
	return _active_cable_id


func get_carried_cables() -> Array:
	return _carried_cables.duplicate()


## Convenience for the HUD: full info about the active carried cable or {}.
func get_active_cable_info() -> Dictionary:
	if _active_cable_id < 0 or not GameState.cables.has(_active_cable_id):
		return {}
	var cable: CableData = GameState.cables[_active_cable_id]
	var info := cable.to_summary()
	info["color"] = ConfigDB.get_color_for_row(cable.row)
	info["marking_label_de"] = ConfigDB.get_marking_label(cable.marking, "de")
	info["marking_label_en"] = ConfigDB.get_marking_label(cable.marking, "en")
	info["row_color_name_de"] = ConfigDB.get_row_color_name(cable.row, "de")
	info["row_color_name_en"] = ConfigDB.get_row_color_name(cable.row, "en")
	info["marking_symbol"] = ConfigDB.get_marking_symbol(cable.marking)
	return info


func is_scanner_active() -> bool:
	if not _scanner_on:
		return false
	return bool(GameState.get_derived_stats().get("scanner", false))


func get_scanner_target_id() -> String:
	if not is_scanner_active():
		return ""
	return _scanner_target_id


func get_yaw() -> float:
	return wrapf(rotation.y, -PI, PI)


func get_emote_state() -> Dictionary:
	return {"emote_id": _emote_id, "time_left": maxf(0.0, _emote_time_left)}


func get_camera() -> Camera3D:
	return _camera


func get_head() -> Node3D:
	return _head


## World position of the right hand (useful for CableManager/RemotePlayer).
func get_hand_world_position() -> Vector3:
	if _hand_anchor != null and is_instance_valid(_hand_anchor):
		return _hand_anchor.global_position
	if _camera != null and is_instance_valid(_camera):
		return _camera.global_position + (-_camera.global_basis.z) * 0.55 + _camera.global_basis.x * 0.27 - _camera.global_basis.y * 0.23
	return global_position + Vector3(0.0, 1.4, 0.0)


func get_hand_position() -> Vector3:
	return get_hand_world_position()


## Teleports to the world spawn slot for the local peer.
func teleport_to_spawn() -> void:
	_refresh_refs()
	var spawn := Transform3D(Basis.IDENTITY, FALLBACK_SPAWN_POS)
	if _world != null and is_instance_valid(_world) and _world.has_method("get_spawn_transform"):
		var result: Variant = _world.call("get_spawn_transform", Net.local_peer_id())
		if typeof(result) == TYPE_TRANSFORM3D:
			spawn = result
		elif typeof(result) == TYPE_VECTOR3:
			spawn = Transform3D(Basis.IDENTITY, result)
	global_position = spawn.origin
	var euler := spawn.basis.get_euler()
	rotation = Vector3(0.0, euler.y, 0.0)
	velocity = Vector3.ZERO
	if _head != null:
		_head.rotation = Vector3.ZERO
	if _camera != null:
		_camera.position = Vector3.ZERO
	_bob_phase = 0.0
	_bob_amount = 0.0
	_reset_input_state()
	_spawn_pending = false
	_spawn_wait_time = 0.0


## Mouse look helper (relative pixels, e.g. InputEventMouseMotion.relative).
func apply_look(relative: Vector2) -> void:
	var sensitivity := clampf(float(GameState.get_setting("mouse_sensitivity", 0.22)), 0.02, 2.0)
	_apply_look_radians(relative.x * sensitivity * 0.01, relative.y * sensitivity * 0.01)


# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_refresh_refs()

	if _prev_game_active != GameState.game_active:
		_prev_game_active = GameState.game_active
		_update_mouse_capture()

	if _spawn_pending:
		_spawn_wait_time += delta
		_try_initial_spawn()

	var derived := GameState.get_derived_stats()
	_update_camera_setup(derived, delta)
	_update_flashlight_visual(derived)

	_refresh_inventory()
	_update_targeting(derived, delta)
	_refresh_scanner(derived)

	if controls_enabled:
		_apply_gamepad_look(delta)
		_poll_actions(derived)
		_tick_tools(delta, derived)
	else:
		_clean_accum = 0.0
		_vent_accum = 0.0
		_clean_target = ""
		_vent_target = ""

	_update_head_bob(delta)
	_update_emote_timer(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		apply_look(motion.relative)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	var derived := GameState.get_derived_stats()
	var gravity := float(derived.get("gravity", 13.5))

	var move_input := Vector2.ZERO
	if controls_enabled:
		move_input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if move_input.length() > 1.0:
			move_input = move_input.normalized()

	var move_dir := global_transform.basis * Vector3(move_input.x, 0.0, move_input.y)
	move_dir.y = 0.0
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	var sprinting := controls_enabled and bool(Input.is_action_pressed("sprint")) and move_input.length() > 0.15
	var target_speed := float(derived.get("sprint_speed" if sprinting else "walk_speed", 7.4 if sprinting else 5.2))
	var target_velocity := move_dir * target_speed

	var accel := GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	if not controls_enabled:
		accel *= 2.0
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(target_velocity, accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = 0.0
		if controls_enabled and Input.is_action_just_pressed("jump"):
			velocity.y = float(derived.get("jump_velocity", 5.2))
	else:
		velocity.y = maxf(velocity.y - gravity * delta, -32.0)

	move_and_slide()

	# Safety net: if something goes badly wrong, never fall forever.
	if global_position.y < -8.0:
		teleport_to_spawn()


# ---------------------------------------------------------------------------
# Camera / control state
# ---------------------------------------------------------------------------

func _apply_base_camera_height(derived: Dictionary) -> void:
	if _head != null:
		_head.position.y = float(derived.get("camera_height", 1.62))


func _update_camera_setup(derived: Dictionary, _delta: float) -> void:
	if _head != null:
		var wanted := float(derived.get("camera_height", 1.62))
		if absf(_head.position.y - wanted) > 0.01:
			_head.position.y = wanted
	if _camera != null and absf(_camera.fov - 78.0) > 0.01:
		_camera.fov = 78.0


func _update_mouse_capture() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if controls_enabled and GameState.game_active:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _reset_input_state() -> void:
	_clean_accum = 0.0
	_vent_accum = 0.0
	_clean_target = ""
	_vent_target = ""


func _apply_look_radians(dx: float, dy: float) -> void:
	rotation.y = wrapf(rotation.y - dx, -PI, PI)
	if _head != null:
		var inv := -1.0 if bool(GameState.get_setting("invert_y", false)) else 1.0
		_head.rotation.x = clampf(_head.rotation.x - dy * inv, -PITCH_LIMIT, PITCH_LIMIT)


func _apply_gamepad_look(delta: float) -> void:
	if _head == null:
		return
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() < 0.16:
		return
	# Optional dead-zone scaling for a calmer feel.
	var strength := clampf((stick.length() - 0.16) / 0.84, 0.0, 1.0)
	stick = stick.normalized() * strength
	_apply_look_radians(stick.x * GAMEPAD_LOOK_SPEED.x * delta, stick.y * GAMEPAD_LOOK_SPEED.y * delta)


func _update_head_bob(delta: float) -> void:
	if _camera == null:
		return
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var moving := controls_enabled and is_on_floor() and horizontal_speed > 0.4
	var wanted := 0.0
	if moving:
		wanted = clampf(horizontal_speed / 5.2, 0.0, 1.35)
	_bob_amount = lerpf(_bob_amount, wanted, 1.0 - exp(-8.0 * delta))
	if _bob_amount > 0.015:
		_bob_phase += delta * (7.4 + horizontal_speed * 0.85)
		_camera.position.x = cos(_bob_phase) * 0.011 * _bob_amount
		_camera.position.y = sin(_bob_phase * 2.0) * 0.022 * _bob_amount
	else:
		_camera.position.x = lerpf(_camera.position.x, 0.0, 1.0 - exp(-9.0 * delta))
		_camera.position.y = lerpf(_camera.position.y, 0.0, 1.0 - exp(-9.0 * delta))


# ---------------------------------------------------------------------------
# References
# ---------------------------------------------------------------------------

func _refresh_refs() -> void:
	if _world == null or not is_instance_valid(_world):
		var found_world := get_tree().get_first_node_in_group("world") if is_inside_tree() else null
		if found_world != _world:
			_world = found_world
			if _last_scanner_world != _world:
				_last_scanner_world = _world
				if _world != null and _world.has_method("set_scanner_target"):
					_world.call("set_scanner_target", _scanner_target_id, _scanner_target_id != "")
	if _cable_manager == null or not is_instance_valid(_cable_manager):
		_cable_manager = get_tree().get_first_node_in_group("cable_manager") if is_inside_tree() else null
	if _economy == null or not is_instance_valid(_economy):
		_economy = get_tree().get_first_node_in_group("economy") if is_inside_tree() else null
		if _economy == null and is_inside_tree():
			# Fallback when the Economy node was not added to its group yet.
			var scene_root := get_tree().current_scene
			if scene_root != null:
				for child in scene_root.get_children():
					if child.has_method("apply_manual_clean") and child.has_method("apply_manual_vent"):
						_economy = child
						break
				if _economy == null:
					var candidate := scene_root.find_child("Economy", true, false)
					if candidate != null and candidate.has_method("apply_manual_clean"):
						_economy = candidate


func _try_initial_spawn() -> void:
	if _world != null and is_instance_valid(_world) and _world.has_method("get_spawn_transform"):
		teleport_to_spawn()
		return
	# Standalone/dev fallback: if no world exists after a short wait, use MAP fallback.
	if _spawn_wait_time > 1.5:
		teleport_to_spawn()


func _call_cable_manager(method: String, args: Array) -> Variant:
	if _cable_manager == null or not is_instance_valid(_cable_manager):
		_refresh_refs()
	if _cable_manager == null or not is_instance_valid(_cable_manager):
		return null
	if not _cable_manager.has_method(method):
		return null
	return _cable_manager.callv(method, args)


# ---------------------------------------------------------------------------
# Targeting
# ---------------------------------------------------------------------------

func _make_empty_target() -> Dictionary:
	return {
		"hit": false,
		"kind": "none",
		"rack_id": "",
		"port_id": "",
		"loose_cable_id": -1,
		"hit_cable_id": -1,
		"distance": 0.0,
		"position": Vector3.ZERO,
	}


func _update_targeting(derived: Dictionary, delta: float = 0.0, force_cable_pick: bool = false) -> void:
	_cable_pick_cooldown = maxf(0.0, _cable_pick_cooldown - maxf(delta, 0.0))
	var info := _make_empty_target()
	if not controls_enabled or _camera == null or not is_inside_tree():
		_pick_cache = {}
		_force_cable_pick = true
		_cable_pick_cooldown = 0.0
		_set_target_info(info)
		return

	var reach := float(derived.get("interact_range", 3.2))
	var origin := _camera.global_position
	var dir := -_camera.global_basis.z
	if dir.length_squared() < 0.0001:
		dir = -global_transform.basis.z
	dir = dir.normalized()

	var rack_hit := false
	var loose_hit := false
	var rack_id := ""
	var port_id := ""
	var loose_cable_id := -1
	var rack_distance := 0.0
	var rack_position := Vector3.ZERO

	if _world != null and is_instance_valid(_world) and _world.has_method("get_rack_interaction"):
		var raw: Variant = _world.call("get_rack_interaction", origin, dir, reach)
		if typeof(raw) == TYPE_DICTIONARY:
			var rd: Dictionary = raw
			if bool(rd.get("hit", false)):
				var rkind := str(rd.get("kind", "none"))
				var rdist := float(rd.get("distance", reach + 1.0))
				if rdist <= reach + 0.06 and (rkind == "rack" or rkind == "loose"):
					var rid := str(rd.get("rack_id", "")).to_upper()
					if not rid.is_empty():
						rack_hit = true
						rack_id = rid
						port_id = str(rd.get("port_id", ""))
						loose_cable_id = int(rd.get("loose_cable_id", -1))
						rack_distance = rdist
						var rpos: Variant = rd.get("position", Vector3.ZERO)
						rack_position = rpos if typeof(rpos) == TYPE_VECTOR3 else Vector3.ZERO
						if rkind == "loose" and loose_cable_id >= 0:
							loose_hit = true

	var cable_hit := false
	var hit_cable_id := -1
	var cable_distance := 0.0
	var cable_position := Vector3.ZERO

	# Rack interaction plus a carried cable takes priority, so skip the costly
	# cable pick then and refresh it as soon as it matters again.
	var skip_cable_pick := rack_hit and not _carried_cables.is_empty()
	if skip_cable_pick:
		_force_cable_pick = true
	elif _cable_manager != null and is_instance_valid(_cable_manager) and _cable_manager.has_method("pick_cable"):
		if force_cable_pick or _force_cable_pick or _cable_pick_cooldown <= 0.0:
			_pick_cache = _fresh_cable_pick(origin, dir, reach)
			_cable_pick_cooldown = CABLE_PICK_INTERVAL
			_force_cable_pick = false
		if not _pick_cache.is_empty() and bool(_pick_cache.get("hit", false)):
			var cid := int(_pick_cache.get("cable_id", -1))
			var cdist := float(_pick_cache.get("distance", reach + 1.0))
			if cid > 0 and cdist <= reach + 0.20 and GameState.cables.has(cid):
				var cable: CableData = GameState.cables[cid]
				if cable.state == GameTypes.CableState.TANGLED and cable.owner_peer == 0:
					cable_hit = true
					hit_cable_id = cid
					cable_distance = cdist
					var cpos: Variant = _pick_cache.get("position", origin + dir * cdist)
					cable_position = cpos if typeof(cpos) == TYPE_VECTOR3 else origin + dir * cdist

	info["hit_cable_id"] = hit_cable_id if cable_hit else -1

	if loose_hit:
		info["hit"] = true
		info["kind"] = "loose"
		info["rack_id"] = rack_id
		info["port_id"] = port_id
		info["loose_cable_id"] = loose_cable_id
		info["distance"] = rack_distance
		info["position"] = rack_position
	elif rack_hit:
		info["hit"] = true
		info["kind"] = "rack"
		info["rack_id"] = rack_id
		info["port_id"] = port_id
		info["loose_cable_id"] = loose_cable_id
		info["distance"] = rack_distance
		info["position"] = rack_position
	elif cable_hit:
		info["hit"] = true
		info["kind"] = "cable"
		info["distance"] = cable_distance
		info["position"] = cable_position

	_set_target_info(info)


func _fresh_cable_pick(origin: Vector3, dir: Vector3, reach: float) -> Dictionary:
	if _cable_manager == null or not is_instance_valid(_cable_manager):
		return {}
	if not _cable_manager.has_method("pick_cable"):
		return {}
	var raw: Variant = _cable_manager.call("pick_cable", origin, dir, reach)
	if typeof(raw) == TYPE_DICTIONARY:
		return (raw as Dictionary).duplicate()
	return {}


func _set_target_info(info: Dictionary) -> void:
	var signature := "%s|%s|%s|%s|%s|%s|%.2f" % [
		str(info.get("hit", false)),
		str(info.get("kind", "none")),
		str(info.get("rack_id", "")),
		str(info.get("port_id", "")),
		str(info.get("loose_cable_id", -1)),
		str(info.get("hit_cable_id", -1)),
		float(info.get("distance", 0.0)),
	]
	_target_info = info
	if signature != _last_target_signature:
		_last_target_signature = signature
		target_changed.emit(info.duplicate(true))


# ---------------------------------------------------------------------------
# Inventory (read-only mirror from CableManager)
# ---------------------------------------------------------------------------

func _refresh_inventory() -> void:
	var new_carried: Array = []
	var new_active := -1
	var cm_ok := _cable_manager != null and is_instance_valid(_cable_manager)
	if cm_ok and _cable_manager.has_method("get_held_cables") and _cable_manager.has_method("get_active_cable"):
		var raw_list: Variant = _cable_manager.call("get_held_cables", self)
		if typeof(raw_list) == TYPE_ARRAY:
			for item in (raw_list as Array):
				var id := int(item)
				if id > 0 and GameState.cables.has(id):
					new_carried.append(id)
		var raw_active: Variant = _cable_manager.call("get_active_cable", self)
		new_active = int(raw_active) if raw_active != null else -1
	else:
		# Fallback (dev/standalone): derive from the shared state.
		var me := Net.local_peer_id()
		var ids: Array = GameState.cables.keys()
		ids.sort()
		for id_v in ids:
			var id := int(id_v)
			var c: CableData = GameState.cables[id]
			if c.state == GameTypes.CableState.HELD and c.owner_peer == me:
				new_carried.append(id)
		if not new_carried.is_empty():
			new_active = int(new_carried[new_carried.size() - 1])

	if not new_carried.has(new_active):
		new_active = int(new_carried[new_carried.size() - 1]) if not new_carried.is_empty() else -1

	var signature := "%s#%d" % [str(new_carried), new_active]
	if signature != _last_inventory_signature:
		_last_inventory_signature = signature
		_carried_cables = new_carried
		_active_cable_id = new_active
		_force_cable_pick = true
		inventory_changed.emit(_carried_cables.duplicate(), _active_cable_id)
	else:
		_carried_cables = new_carried
		_active_cable_id = new_active


# ---------------------------------------------------------------------------
# Scanner
# ---------------------------------------------------------------------------

func _refresh_scanner(derived: Dictionary) -> void:
	var unlocked := bool(derived.get("scanner", false))
	if unlocked and not _scanner_was_unlocked:
		_scanner_on = true
	if not unlocked:
		_scanner_on = false
	_scanner_was_unlocked = unlocked

	var target := ""
	if unlocked and _scanner_on and controls_enabled:
		var id := _active_cable_id
		if id < 0:
			id = int(_target_info.get("hit_cable_id", -1))
		if id > 0 and GameState.cables.has(id):
			var cable: CableData = GameState.cables[id]
			target = cable.target_rack_id
	_set_scanner_target(target)


func _set_scanner_target(target: String) -> void:
	if target == _scanner_target_id:
		return
	_scanner_target_id = target
	_refresh_refs()
	if _world != null and is_instance_valid(_world) and _world.has_method("set_scanner_target"):
		_world.call("set_scanner_target", target, target != "")
	scanner_target_changed.emit(target)


func _try_toggle_scanner(derived: Dictionary) -> void:
	if not controls_enabled:
		return
	if not bool(derived.get("scanner", false)):
		return
	_scanner_on = not _scanner_on
	_update_targeting(derived, 0.0, true)
	_refresh_scanner(derived)


# ---------------------------------------------------------------------------
# Actions (polled in _process so UI can gate everything with controls_enabled)
# ---------------------------------------------------------------------------

func _poll_actions(derived: Dictionary) -> void:
	if Input.is_action_just_pressed("interact"):
		_handle_interact_pressed(derived)
	if Input.is_action_just_pressed("drop"):
		_handle_drop_pressed(derived)
	if Input.is_action_just_pressed("cycle_held_next"):
		_cycle_held(1, derived)
	if Input.is_action_just_pressed("cycle_held_prev"):
		_cycle_held(-1, derived)

	if Input.is_action_just_pressed("scan"):
		_try_toggle_scanner(derived)
	if Input.is_action_just_pressed("flashlight"):
		_toggle_flashlight(derived)
	if Input.is_action_just_pressed("map"):
		Events.open_map_requested.emit()
	if Input.is_action_just_pressed("shop"):
		Events.open_shop_requested.emit()
	if Input.is_action_just_pressed("pause"):
		Events.open_pause_requested.emit()
	if Input.is_action_just_pressed("ping"):
		_do_ping()

	for i in range(EMOTE_IDS.size()):
		if Input.is_action_just_pressed("emote_%d" % (i + 1)):
			_do_emote(i)


## Interaction priority per contract:
## 1) loose cable in reach -> press, 2) rack + carried cable -> plug, 3) cable -> grab.
func _handle_interact_pressed(derived: Dictionary) -> void:
	if not controls_enabled:
		return
	_refresh_refs()
	_refresh_inventory()
	_update_targeting(derived, 0.0, true)
	var reach := float(derived.get("interact_range", 3.2))
	var kind := str(_target_info.get("kind", "none"))
	var dist := float(_target_info.get("distance", 999.0))
	if bool(_target_info.get("hit", false)) and dist > reach + 0.08:
		return

	if kind == "loose" and dist <= reach + 0.08:
		var loose_id := int(_target_info.get("loose_cable_id", -1))
		if loose_id >= 0:
			_call_cable_manager("player_press_loose", [loose_id, self])
			_after_inventory_change(derived)
			return

	var rack_id := str(_target_info.get("rack_id", ""))
	if not rack_id.is_empty() and not _carried_cables.is_empty():
		var port_id := str(_target_info.get("port_id", ""))
		_call_cable_manager("player_try_plug", [self, rack_id, port_id])
		_after_inventory_change(derived)
		return

	var cid := int(_target_info.get("hit_cable_id", -1))
	if cid >= 0:
		_call_cable_manager("player_grab", [cid, self])
		_after_inventory_change(derived)


func _handle_drop_pressed(derived: Dictionary) -> void:
	if not controls_enabled:
		return
	_refresh_inventory()
	if _carried_cables.is_empty():
		return
	var drop_all := Input.is_action_pressed("sprint")
	_call_cable_manager("player_drop_held", [self, drop_all])
	_after_inventory_change(derived)


func _cycle_held(direction: int, derived: Dictionary) -> void:
	if not controls_enabled:
		return
	_refresh_inventory()
	if _carried_cables.size() < 2:
		return
	var dir := 1 if direction >= 0 else -1
	_call_cable_manager("player_cycle_held", [self, dir])
	_after_inventory_change(derived)


func _after_inventory_change(derived: Dictionary) -> void:
	_refresh_inventory()
	_refresh_scanner(derived)


# ---------------------------------------------------------------------------
# Tools: manual cleaning (RMB) and venting (V)
# ---------------------------------------------------------------------------

func _tick_tools(delta: float, derived: Dictionary) -> void:
	if not controls_enabled:
		_clean_accum = 0.0
		_vent_accum = 0.0
		_clean_target = ""
		_vent_target = ""
		return

	var interval := clampf(ConfigDB.get_balance_float("disturbances.manual_action_interval", 0.10), 0.05, 0.25)
	var rack_id := ""
	if bool(_target_info.get("hit", false)):
		var dist := float(_target_info.get("distance", 999.0))
		var reach := float(derived.get("interact_range", 3.2))
		if dist <= reach + 0.08:
			rack_id = str(_target_info.get("rack_id", ""))

	var clean_holding := Input.is_action_pressed("clean") and not rack_id.is_empty()
	if not clean_holding:
		_clean_accum = 0.0
		_clean_target = ""
	else:
		if _clean_target != rack_id:
			_clean_target = rack_id
			_clean_accum = 0.0
		_clean_accum += clampf(delta, 0.0, 0.25)
		if _clean_accum >= interval:
			_clean_accum = minf(_clean_accum - interval, interval)
			var amount := float(derived.get("clean_rate", 0.25)) * interval
			_send_tool("clean", rack_id, amount)

	var vent_holding := Input.is_action_pressed("vent") and not rack_id.is_empty()
	if not vent_holding:
		_vent_accum = 0.0
		_vent_target = ""
	else:
		if _vent_target != rack_id:
			_vent_target = rack_id
			_vent_accum = 0.0
		_vent_accum += clampf(delta, 0.0, 0.25)
		if _vent_accum >= interval:
			_vent_accum = minf(_vent_accum - interval, interval)
			var amount_v := float(derived.get("vent_rate", 0.25)) * interval
			_send_tool("vent", rack_id, amount_v)


func _send_tool(tool_name: String, rack_id: String, amount: float) -> void:
	if rack_id.is_empty() or amount <= 0.0:
		return
	_refresh_refs()
	var my_peer := Net.local_peer_id()
	if Net.is_host():
		if tool_name == "clean":
			if _economy != null and _economy.has_method("apply_manual_clean"):
				_economy.call("apply_manual_clean", rack_id, amount, my_peer)
		else:
			if _economy != null and _economy.has_method("apply_manual_vent"):
				_economy.call("apply_manual_vent", rack_id, amount, my_peer)
	else:
		var action := "clean_rack" if tool_name == "clean" else "vent_rack"
		Net.send_action(action, {"rack_id": rack_id, "amount": amount})


# ---------------------------------------------------------------------------
# Flashlight / emotes / ping
# ---------------------------------------------------------------------------

func _update_flashlight_visual(derived: Dictionary) -> void:
	var unlocked := bool(derived.get("flashlight", false))
	if not unlocked:
		_flashlight_on = false
	if _flashlight != null:
		_flashlight.visible = _flashlight_on and unlocked
		_flashlight.light_energy = 2.7 if (_flashlight_on and unlocked) else 0.0


func _toggle_flashlight(derived: Dictionary) -> void:
	if not controls_enabled:
		return
	if not bool(derived.get("flashlight", false)):
		return
	_flashlight_on = not _flashlight_on
	_update_flashlight_visual(derived)


func _do_emote(index: int) -> void:
	if index < 0 or index >= EMOTE_IDS.size():
		return
	_emote_id = EMOTE_IDS[index]
	_emote_time_left = EMOTE_DURATION
	Net.send_emote(_emote_id)


func _update_emote_timer(delta: float) -> void:
	if _emote_time_left > 0.0:
		_emote_time_left = maxf(0.0, _emote_time_left - delta)


func _do_ping() -> void:
	var point := _compute_floor_ping_point()
	Net.send_ping(point)


func _compute_floor_ping_point() -> Vector3:
	var point := Vector3.ZERO
	if _camera != null:
		var origin := _camera.global_position
		var dir := -_camera.global_basis.z
		if dir.y < -0.02:
			var t := -origin.y / dir.y
			if t > 0.0 and t < 60.0:
				point = origin + dir * t
			else:
				point = _floor_point_in_front()
		else:
			point = _floor_point_in_front()
	else:
		point = _floor_point_in_front()
	point.y = 0.0
	point.x = clampf(point.x, -25.5, 25.5)
	point.z = clampf(point.z, -19.5, 19.5)
	return point


func _floor_point_in_front() -> Vector3:
	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	return Vector3(global_position.x, 0.0, global_position.z) + forward * 3.0


# ---------------------------------------------------------------------------
# Event handlers
# ---------------------------------------------------------------------------

func _on_settings_changed() -> void:
	_update_mouse_capture()


func _on_game_reset() -> void:
	_target_info = _make_empty_target()
	_last_target_signature = ""
	_reset_input_state()
	_pick_cache = {}
	_force_cable_pick = true
	_cable_pick_cooldown = 0.0
	_flashlight_on = false
	_set_scanner_target("")
	_spawn_pending = true
	_spawn_wait_time = 0.0


func _on_game_started(_is_multiplayer: bool) -> void:
	_spawn_pending = true
	_spawn_wait_time = 0.0
	_update_mouse_capture()


func _on_game_loaded() -> void:
	_spawn_pending = true
	_spawn_wait_time = 0.0
	_update_mouse_capture()
