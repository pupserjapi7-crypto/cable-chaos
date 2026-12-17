extends Node
## Autoload: GameState
## Single source of truth for shared session data: money, mbps, upgrades,
## racks, cables, ports, progress, upgrades and settings.
## Simulation loops live in Economy (host authoritative) and call the mutation
## helpers here. Every mutation emits the matching Events signal.

const SAVE_VERSION := 1
const SETTINGS_PATH := "user://settings.json"

# --- Core contract fields ---
var money: float = 0.0
var mbps: float = 0.0
var income_per_sec: float = 0.0
var upgrades: Dictionary = {}            # upgrade_id -> level
var sorted_count: int = 0                # currently occupied ports
var racks: Dictionary = {}               # rack_id -> RackData
var cables: Dictionary = {}              # cable_id -> CableData

# --- Progress / session ---
var row_progress: Dictionary = {}        # row -> {row, plugged, total, ratio, completed_racks, total_racks, complete}
var rack_progress: Dictionary = {}       # rack_id -> {rack_id, plugged, total, ratio, complete}
var row_completed: Dictionary = {}       # row -> bool (latched)
var rows_completed_count: int = 0
var hall_online: bool = false
var game_active: bool = false
var session_seed: int = 0
var totals: Dictionary = {"rows": 0, "racks": 0, "ports": 0, "cables": 0}
var stats: Dictionary = {}
var settings: Dictionary = {}

const DEFAULT_SETTINGS: Dictionary = {
	"language": "de",
	"colorblind": false,
	"mouse_sensitivity": 0.22,
	"invert_y": false,
	"volume_master": 0.85,
	"volume_music": 0.55,
	"volume_sfx": 0.85,
	"graphics_quality": 2,
	"fullscreen": false,
	"music_enabled": true,
	"show_fps": false,
}


func _ready() -> void:
	load_settings()
	reset_state()


# ---------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------

func get_setting(key: String, default_value: Variant = null) -> Variant:
	if settings.has(key):
		return settings[key]
	if DEFAULT_SETTINGS.has(key):
		return DEFAULT_SETTINGS[key]
	return default_value


func set_setting(key: String, value: Variant, emit_change: bool = true) -> void:
	settings[key] = value
	if emit_change:
		Events.settings_changed.emit()


func load_settings() -> void:
	settings = DEFAULT_SETTINGS.duplicate(true)
	if FileAccess.file_exists(SETTINGS_PATH):
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				for k in (parsed as Dictionary).keys():
					settings[str(k)] = (parsed as Dictionary)[k]


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(settings, "\t"))


# ---------------------------------------------------------------------------
# Session / reset
# ---------------------------------------------------------------------------

func reset_state(p_seed: int = 0) -> void:
	session_seed = p_seed if p_seed != 0 else int(ConfigDB.rack_config.get("seed", 424242))
	money = ConfigDB.get_balance_float("economy.starting_money", 0.0)
	mbps = 0.0
	income_per_sec = 0.0
	sorted_count = 0
	upgrades = {}
	racks = {}
	cables = {}
	row_progress = {}
	rack_progress = {}
	row_completed = {}
	rows_completed_count = 0
	hall_online = false
	stats = {
		"money_earned": 0.0,
		"play_time": 0.0,
		"cables_plugged": 0,
		"rows_completed": 0,
		"rejections": 0,
		"loose_events": 0,
		"cleaned_amount": 0.0,
		"vented_amount": 0.0,
		"robots_delivered": 0,
	}
	var next_cable_id := 1
	for row_id in ConfigDB.get_row_ids():
		row_completed[row_id] = false
		for rack_v in ConfigDB.get_rack_ids_in_row(row_id):
			var rack_id := str(rack_v)
			var def_d := ConfigDB.get_rack_def(rack_id)
			var row := str(def_d.get("row", row_id))
			var sub := str(def_d.get("sub", "A"))
			var hue := ConfigDB.get_hue_for_row(row)
			var marking := str(def_d.get("marking", sub))
			var rack := RackData.new(rack_id, row, sub, hue, marking)
			var port_ids: Array = def_d.get("port_ids", [])
			for i in range(port_ids.size()):
				var port := PortData.new(str(port_ids[i]), rack_id, i)
				rack.ports.append(port)
				var cable := CableData.new(next_cable_id, rack_id, hue, marking, row, sub)
				cables[next_cable_id] = cable
				next_cable_id += 1
			racks[rack_id] = rack
	totals = {
		"rows": ConfigDB.get_row_ids().size(),
		"racks": ConfigDB.rack_defs.size(),
		"ports": ConfigDB.total_ports,
		"cables": cables.size(),
	}
	recompute_progress()
	recalculate_speed(false)
	Events.game_reset.emit()


func start_new_game(p_seed: int = 0) -> void:
	reset_state(p_seed)
	game_active = true
	Events.money_changed.emit(money)
	Events.mbps_changed.emit(mbps, income_per_sec)
	Events.stats_changed.emit()
	Events.game_started.emit(Net.is_online())


func stop_game() -> void:
	game_active = false


func is_authority() -> bool:
	return Net.is_host()


# ---------------------------------------------------------------------------
# Upgrades / stats
# ---------------------------------------------------------------------------

func get_upgrade_level(upgrade_id: String) -> int:
	return int(upgrades.get(upgrade_id, 0))


func get_upgrade_cost(upgrade_id: String) -> float:
	var u := ConfigDB.get_upgrade(upgrade_id)
	if u.is_empty():
		return -1.0
	var level := get_upgrade_level(upgrade_id)
	var max_level := int(u.get("max_level", 1))
	if level >= max_level:
		return -1.0
	var base_cost := float(u.get("base_cost", 0.0))
	var mult := float(u.get("cost_multiplier", 1.0))
	return ceil(base_cost * pow(mult, float(level)))


func can_buy_upgrade(upgrade_id: String) -> bool:
	var cost := get_upgrade_cost(upgrade_id)
	return cost >= 0.0 and money + 0.0001 >= cost


## UI entry point. On a client this sends a request to the host and returns
## true when the request was sent. On host/solo it buys immediately.
func try_buy_upgrade(upgrade_id: String) -> bool:
	var cost := get_upgrade_cost(upgrade_id)
	if cost < 0.0:
		Events.sfx_requested.emit(GameTypes.SFX_ERROR, Vector3.ZERO)
		return false
	if money + 0.0001 < cost:
		Events.sfx_requested.emit(GameTypes.SFX_ERROR, Vector3.ZERO)
		Events.toast.emit("toast_not_enough_money", {}, "warn")
		return false
	if not Net.is_host():
		Net.send_action("buy_upgrade", {"id": upgrade_id})
		return true
	return try_buy_upgrade_authoritative(upgrade_id)


func try_buy_upgrade_authoritative(upgrade_id: String) -> bool:
	var cost := get_upgrade_cost(upgrade_id)
	if cost < 0.0:
		return false
	if money + 0.0001 < cost:
		Events.toast.emit("toast_not_enough_money", {}, "warn")
		return false
	var level := get_upgrade_level(upgrade_id) + 1
	upgrades[upgrade_id] = level
	money = maxf(0.0, money - cost)
	Events.money_changed.emit(money)
	Events.upgrade_purchased.emit(upgrade_id, level)
	Events.sfx_requested.emit(GameTypes.SFX_UPGRADE, Vector3.ZERO)
	recalculate_speed(true)
	Events.stats_changed.emit()
	return true


## Sum of all purchased upgrade effects for the given stat key, plus its base.
func get_stat(key: String) -> float:
	var base_stats: Dictionary = ConfigDB.balance.get("stats_base", {})
	var total := float(base_stats.get(key, 0.0))
	for upgrade_id_v in upgrades.keys():
		var level := int(upgrades[upgrade_id_v])
		if level <= 0:
			continue
		var u := ConfigDB.get_upgrade(str(upgrade_id_v))
		if u.is_empty():
			continue
		if str(u.get("effect", "")) == key:
			total += float(u.get("value_per_level", 0.0)) * float(level)
	return total


func get_robot_count(kind: String) -> int:
	match kind:
		"helper":
			return int(round(get_stat("robot_helper")))
		"cleaner":
			return int(round(get_stat("robot_cleaner")))
		"maintenance":
			return int(round(get_stat("robot_maintenance")))
		"cooler":
			return int(round(get_stat("auto_cooling")))
	return 0


## Convenience bundle for Player and robots.
func get_derived_stats() -> Dictionary:
	var manual: Dictionary = ConfigDB.balance.get("manual", {})
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var walk_add := get_stat("walk_speed_add")
	var carry := int(round(float(manual.get("carry_base", 1.0)) + get_stat("carry_add")))
	return {
		"walk_speed": float(manual.get("walk_speed", 5.2)) + walk_add,
		"sprint_speed": float(manual.get("sprint_speed", 7.4)) + walk_add * 1.15,
		"jump_velocity": float(manual.get("jump_velocity", 5.2)),
		"gravity": float(manual.get("gravity", 13.5)),
		"camera_height": float(manual.get("camera_height", 1.62)),
		"carry_capacity": maxi(1, carry),
		"interact_range": float(manual.get("reach_base", 3.2)) + get_stat("reach_add"),
		"clean_rate": float(dist.get("clean_per_sec", 0.25)) * (1.0 + get_stat("clean_power_add")),
		"vent_rate": float(dist.get("vent_per_sec", 0.25)) * (1.0 + get_stat("vent_power_add")),
		"loose_resist_mult": 1.0 / (1.0 + get_stat("loose_resist_add")),
		"robot_speed_mult": 1.0 + get_stat("robot_speed_add"),
		"cooling_power_mult": 1.0 + get_stat("cooling_power_add"),
		"scanner": get_stat("scanner") >= 1.0,
		"flashlight": get_stat("flashlight") >= 1.0,
		"music": get_stat("music_system") >= 1.0,
		"decor_level": int(round(get_stat("decor_level"))),
	}


# ---------------------------------------------------------------------------
# Speed / income
# ---------------------------------------------------------------------------

## Recomputes mbps and income_per_sec from the current racks and upgrades.
## Value of a cable = base * (1 + rack_growth * index_in_rack + row_growth * index_in_row).
## That makes every further cable in the same rack/row worth strictly more.
func recalculate_speed(emit_signal: bool = true) -> float:
	var eco: Dictionary = ConfigDB.balance.get("economy", {})
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var base_value := (float(eco.get("base_cable_mbps", 1.0)) + get_stat("base_value_add")) * (1.0 + get_stat("base_value_mult_add"))
	var rack_growth := float(eco.get("rack_sequence_growth", 0.16)) + get_stat("rack_growth_add")
	var row_growth := float(eco.get("row_sequence_growth", 0.012)) + get_stat("row_growth_add")
	var rack_bonus := float(eco.get("rack_complete_bonus", 0.15)) + get_stat("rack_bonus_add")
	var row_bonus := float(eco.get("row_complete_bonus", 0.12)) + get_stat("row_bonus_add")
	var five_row_bonus := float(eco.get("five_row_bonus", 0.06)) + get_stat("five_row_bonus_add")
	var dust_penalty := float(dist.get("dust_max_penalty", 0.35))
	var heat_penalty := float(dist.get("heat_max_penalty", 0.45))
	var loose_base_factor := float(dist.get("loose_speed_factor", 0.45))

	var total := 0.0
	for row_id in ConfigDB.get_row_ids():
		var row_sum := 0.0
		var row_seen := 0
		for rack_id_v in ConfigDB.get_rack_ids_in_row(row_id):
			var rack: RackData = racks.get(str(rack_id_v))
			if rack == null:
				continue
			var rack_sum := 0.0
			var rack_seen := 0
			var environment_mult := (1.0 - dust_penalty * clampf(rack.dust, 0.0, 1.0)) * (1.0 - heat_penalty * clampf(rack.heat, 0.0, 1.0))
			for port in rack.ports:
				if not port.occupied:
					continue
				var ins := clampf(port.insertion, 0.0, 1.0)
				if port.quality < 0.99:
					ins = minf(ins, clampf(port.quality, 0.0, 1.0))
				var value := base_value * (1.0 + rack_growth * float(rack_seen) + row_growth * float(row_seen))
				value *= environment_mult
				if port.quality < 0.99:
					value *= loose_base_factor + (1.0 - loose_base_factor) * ins
				rack_sum += value
				rack_seen += 1
				row_seen += 1
			if rack.completed:
				rack_sum *= (1.0 + rack_bonus)
			row_sum += rack_sum
		if bool(row_completed.get(row_id, false)):
			row_sum *= (1.0 + row_bonus)
		total += row_sum

	var full_groups := int(floor(float(rows_completed_count) / 5.0))
	total *= (1.0 + five_row_bonus * float(full_groups))
	mbps = total * (1.0 + get_stat("mbps_mult_add"))
	income_per_sec = mbps * (1.0 + get_stat("income_mult_add")) * float(eco.get("income_per_mbps", 1.0))
	if emit_signal:
		Events.mbps_changed.emit(mbps, income_per_sec)
	return mbps


func add_money(amount: float) -> void:
	if amount == 0.0:
		return
	money = maxf(0.0, money + amount)
	if amount > 0.0:
		stats["money_earned"] = float(stats.get("money_earned", 0.0)) + amount
	Events.money_changed.emit(money)


# ---------------------------------------------------------------------------
# Progress / completion
# ---------------------------------------------------------------------------

func recompute_progress() -> void:
	sorted_count = 0
	rows_completed_count = 0
	rack_progress = {}
	for row_id in ConfigDB.get_row_ids():
		var rack_ids: Array = ConfigDB.get_rack_ids_in_row(row_id)
		var done_racks := 0
		var row_plugged := 0
		var row_total := 0
		for rack_id_v in rack_ids:
			var rack_id := str(rack_id_v)
			var rack: RackData = racks.get(rack_id)
			if rack == null:
				continue
			var plugged := rack.get_plugged_count()
			var cap := rack.ports.size()
			row_plugged += plugged
			row_total += cap
			sorted_count += plugged
			if rack.completed:
				done_racks += 1
			rack_progress[rack_id] = {
				"rack_id": rack_id,
				"plugged": plugged,
				"total": cap,
				"ratio": float(plugged) / float(maxi(1, cap)),
				"complete": rack.completed,
			}
		var row_done := bool(row_completed.get(row_id, false))
		if row_done:
			rows_completed_count += 1
		row_progress[row_id] = {
			"row": row_id,
			"plugged": row_plugged,
			"total": row_total,
			"ratio": float(row_plugged) / float(maxi(1, row_total)),
			"completed_racks": done_racks,
			"total_racks": rack_ids.size(),
			"complete": row_done,
		}


## Latches completed racks, rows and the online hall. Emits Events and pays
## one-time completion rewards. Returns a summary of what completed.
func _update_completion(emit_signals: bool = true) -> Dictionary:
	var result := {
		"racks": [],
		"rows": [],
		"hall_online": false,
		"reward": 0.0,
		"row_reward": 0.0,
		"hall_reward": 0.0,
	}
	var row_ids := ConfigDB.get_row_ids()
	var eco: Dictionary = ConfigDB.balance.get("economy", {})
	for row_id_v in row_ids:
		var row_id := str(row_id_v)
		var rack_ids: Array = ConfigDB.get_rack_ids_in_row(row_id)
		var all_complete := rack_ids.size() > 0
		for rack_id_v in rack_ids:
			var rack_id := str(rack_id_v)
			var rack: RackData = racks.get(rack_id)
			if rack == null:
				all_complete = false
				continue
			if not rack.completed and rack.is_full():
				rack.completed = true
				result["racks"].append(rack_id)
				if emit_signals:
					Events.rack_completed.emit(rack_id)
					Events.sfx_requested.emit(GameTypes.SFX_COMPLETE, Vector3.ZERO)
			if not rack.completed:
				all_complete = false
		if all_complete and not bool(row_completed.get(row_id, false)):
			row_completed[row_id] = true
			var idx := row_ids.find(row_id)
			var reward := float(eco.get("row_completion_reward_base", 200.0)) + float(maxi(0, idx)) * float(eco.get("row_completion_reward_step", 50.0))
			result["rows"].append(row_id)
			result["row_reward"] = float(result["row_reward"]) + reward
			result["reward"] = float(result["reward"]) + reward
			stats["rows_completed"] = int(stats.get("rows_completed", 0)) + 1
			if emit_signals:
				Events.row_completed.emit(row_id, reward)
				Events.sfx_requested.emit(GameTypes.SFX_ROW_COMPLETE, Vector3.ZERO)
	if not hall_online:
		var all_rows := row_ids.size() > 0
		for row_id_v in row_ids:
			if not bool(row_completed.get(str(row_id_v), false)):
				all_rows = false
				break
		if all_rows:
			hall_online = true
			var hall_reward := float(eco.get("hall_completion_reward", 5000.0))
			result["hall_online"] = true
			result["hall_reward"] = hall_reward
			result["reward"] = float(result["reward"]) + hall_reward
			if emit_signals:
				Events.hall_online.emit(hall_reward)
				Events.sfx_requested.emit(GameTypes.SFX_HALL_ONLINE, Vector3.ZERO)
	if emit_signals and float(result["reward"]) > 0.0:
		add_money(float(result["reward"]))
	return result


func get_hall_progress() -> float:
	return float(sorted_count) / float(maxi(1, int(totals.get("ports", ConfigDB.total_ports))))


# ---------------------------------------------------------------------------
# Cable / port mutations
# ---------------------------------------------------------------------------

func can_accept_cable(cable_id: int, rack_id: String) -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "reason": "unknown_cable"}
	var cable: CableData = cables[cable_id]
	var rid := rack_id.to_upper()
	if not racks.has(rid):
		return {"ok": false, "reason": "unknown_rack"}
	if cable.target_rack_id != rid:
		return {"ok": false, "reason": "wrong_rack"}
	var rack: RackData = racks[rid]
	if not rack.has_free_port():
		return {"ok": false, "reason": "rack_full"}
	return {"ok": true, "reason": ""}


func reject_plug(cable_id: int, rack_id: String, reason: String) -> void:
	stats["rejections"] = int(stats.get("rejections", 0)) + 1
	Events.cable_rejected.emit(cable_id, rack_id, reason)
	Events.sfx_requested.emit(GameTypes.SFX_REJECT, Vector3.ZERO)
	Events.stats_changed.emit()


## Holds a TANGLED cable. Returns false if another player/robot owns it.
func hold_cable(cable_id: int, peer_id: int) -> bool:
	if not cables.has(cable_id):
		return false
	var cable: CableData = cables[cable_id]
	if cable.state != GameTypes.CableState.TANGLED:
		return false
	if cable.owner_peer != 0 and cable.owner_peer != peer_id:
		return false
	cable.state = GameTypes.CableState.HELD
	cable.owner_peer = peer_id
	cable.insertion = 0.0
	Events.cable_grabbed.emit(cable_id, peer_id)
	Events.sfx_requested.emit(GameTypes.SFX_GRAB, Vector3.ZERO)
	return true


func drop_cable(cable_id: int, peer_id: int = 0) -> bool:
	if not cables.has(cable_id):
		return false
	var cable: CableData = cables[cable_id]
	if cable.state != GameTypes.CableState.HELD:
		return false
	cable.state = GameTypes.CableState.TANGLED
	cable.owner_peer = 0
	cable.insertion = 0.0
	Events.cable_dropped.emit(cable_id, peer_id)
	Events.sfx_requested.emit(GameTypes.SFX_DROP, Vector3.ZERO)
	return true


## Tries to seat a cable in a rack. Wrong color/marking or a full rack is
## rejected (Events.cable_rejected + SFX). Empty port_id picks the first free port.
func plug_cable(cable_id: int, rack_id: String, port_id: String = "") -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "reason": "unknown_cable"}
	var cable: CableData = cables[cable_id]
	var rid := rack_id.to_upper()
	if not racks.has(rid):
		reject_plug(cable_id, rid, "unknown_rack")
		return {"ok": false, "reason": "unknown_rack"}
	var rack: RackData = racks[rid]
	if cable.target_rack_id != rid or cable.color_hue != ConfigDB.get_hue_for_row(rack.row) or cable.marking != rack.marking:
		reject_plug(cable_id, rid, "wrong_rack")
		return {"ok": false, "reason": "wrong_rack"}

	var port: PortData = null
	if not port_id.is_empty():
		port = rack.find_port(port_id)
		if port == null:
			reject_plug(cable_id, rid, "unknown_port")
			return {"ok": false, "reason": "unknown_port"}
		if port.occupied and port.cable_id != cable_id:
			reject_plug(cable_id, rid, "port_occupied")
			return {"ok": false, "reason": "port_occupied"}
	else:
		for p in rack.ports:
			if not p.occupied:
				port = p
				break
		if port == null:
			reject_plug(cable_id, rid, "rack_full")
			return {"ok": false, "reason": "rack_full"}

	# Free the previous socket if this cable was attached before.
	if cable.is_attached() and not cable.port_id.is_empty() and cable.port_id != port.id:
		var old_rack: RackData = racks.get(cable.target_rack_id)
		if old_rack != null:
			var old_port := old_rack.find_port(cable.port_id)
			if old_port != null and old_port.cable_id == cable_id:
				old_port.clear()

	port.occupied = true
	port.cable_id = cable_id
	port.quality = 1.0
	port.insertion = 1.0
	cable.state = GameTypes.CableState.PLUGGED
	cable.insertion = 1.0
	cable.port_id = port.id
	cable.owner_peer = 0
	stats["cables_plugged"] = int(stats.get("cables_plugged", 0)) + 1

	recompute_progress()
	var completion := _update_completion(true)
	recompute_progress()
	recalculate_speed(true)
	Events.cable_plugged.emit(cable_id, rid, port.id)
	# The plug click is emitted by CableManager when the insertion animation
	# reaches 1.0 (Rastklick). Clients get it from the snapshot diff.
	Events.stats_changed.emit()
	return {
		"ok": true,
		"reason": "",
		"rack_id": rid,
		"port_id": port.id,
		"rack_completed": completion["racks"].has(rid),
		"row_completed": not (completion["rows"] as Array).is_empty(),
		"rows": completion["rows"],
		"row_reward": completion["row_reward"],
		"hall_online": completion["hall_online"],
		"reward": completion["reward"],
	}


## Host simulation: a plugged cable slips partly out.
func loosen_cable(cable_id: int, new_insertion: float = -1.0) -> bool:
	if not cables.has(cable_id):
		return false
	var cable: CableData = cables[cable_id]
	if not cable.is_attached():
		return false
	var rack: RackData = racks.get(cable.target_rack_id)
	if rack == null:
		return false
	var port := rack.find_port(cable.port_id)
	if port == null or not port.occupied or port.cable_id != cable_id:
		return false
	var dist: Dictionary = ConfigDB.balance.get("disturbances", {})
	var ins := new_insertion
	if ins < 0.0:
		ins = float(dist.get("loose_insertion", 0.55))
	ins = clampf(ins, 0.03, 0.95)
	cable.state = GameTypes.CableState.LOOSE
	cable.insertion = ins
	port.quality = ins
	port.insertion = ins
	stats["loose_events"] = int(stats.get("loose_events", 0)) + 1
	recalculate_speed(true)
	Events.cable_loosened.emit(cable_id, cable.target_rack_id, ins)
	Events.sfx_requested.emit(GameTypes.SFX_LOOSE, Vector3.ZERO)
	Events.stats_changed.emit()
	return true


## Host simulation: a loose cable slips further. At <= 0.02 it falls out.
func update_loose_insertion(cable_id: int, new_insertion: float) -> bool:
	if not cables.has(cable_id):
		return false
	var cable: CableData = cables[cable_id]
	if cable.state != GameTypes.CableState.LOOSE:
		return false
	if new_insertion <= 0.02:
		unplug_cable(cable_id)
		return true
	var rack: RackData = racks.get(cable.target_rack_id)
	if rack == null:
		return false
	var port := rack.find_port(cable.port_id)
	if port == null or not port.occupied:
		return false
	var ins := clampf(new_insertion, 0.025, 0.95)
	var changed := absf(ins - cable.insertion) > 0.001
	cable.insertion = ins
	port.quality = ins
	port.insertion = ins
	if changed:
		recalculate_speed(true)
	return true


## Presses a loose cable back in. Returns true on success.
func press_cable(cable_id: int) -> bool:
	if not cables.has(cable_id):
		return false
	var cable: CableData = cables[cable_id]
	if cable.state != GameTypes.CableState.LOOSE:
		return false
	var rack: RackData = racks.get(cable.target_rack_id)
	var port: PortData = rack.find_port(cable.port_id) if rack != null else null
	if port == null or not port.occupied:
		return false
	cable.state = GameTypes.CableState.PLUGGED
	cable.insertion = 1.0
	port.quality = 1.0
	port.insertion = 1.0
	recalculate_speed(true)
	Events.cable_pressed.emit(cable_id, cable.target_rack_id)
	Events.sfx_requested.emit(GameTypes.SFX_PRESS, Vector3.ZERO)
	return true


## Removes a cable from its port (loose cable fell out, or player pulled it).
func unplug_cable(cable_id: int) -> bool:
	if not cables.has(cable_id):
		return false
	var cable: CableData = cables[cable_id]
	if not cable.is_attached():
		return false
	var rack_id := cable.target_rack_id
	var rack: RackData = racks.get(rack_id)
	if rack != null and not cable.port_id.is_empty():
		var port := rack.find_port(cable.port_id)
		if port != null and port.cable_id == cable_id:
			port.clear()
	cable.state = GameTypes.CableState.TANGLED
	cable.insertion = 0.0
	cable.port_id = ""
	cable.owner_peer = 0
	recompute_progress()
	recalculate_speed(true)
	Events.cable_unplugged.emit(cable_id, rack_id)
	Events.sfx_requested.emit(GameTypes.SFX_DROP, Vector3.ZERO)
	Events.stats_changed.emit()
	return true


# ---------------------------------------------------------------------------
# Disturbance setters (called by host simulation, snapshots, manual tools)
# ---------------------------------------------------------------------------

func set_rack_dust(rack_id: String, value: float) -> void:
	var rack: RackData = racks.get(rack_id)
	if rack != null:
		rack.dust = clampf(value, 0.0, 1.0)


func set_rack_heat(rack_id: String, value: float) -> void:
	var rack: RackData = racks.get(rack_id)
	if rack != null:
		rack.heat = clampf(value, 0.0, 1.0)


func add_rack_dust(rack_id: String, delta: float) -> float:
	var rack: RackData = racks.get(rack_id)
	if rack == null:
		return 0.0
	rack.dust = clampf(rack.dust + delta, 0.0, 1.0)
	return rack.dust


func add_rack_heat(rack_id: String, delta: float) -> float:
	var rack: RackData = racks.get(rack_id)
	if rack == null:
		return 0.0
	rack.heat = clampf(rack.heat + delta, 0.0, 1.0)
	return rack.heat


func get_rack_hygiene(rack_id: String) -> float:
	var rack: RackData = racks.get(rack_id)
	return rack.get_hygiene() if rack != null else 1.0


# ---------------------------------------------------------------------------
# Export / import (save games, host snapshots, reconnect)
# ---------------------------------------------------------------------------

func export_state() -> Dictionary:
	var racks_out: Dictionary = {}
	for rack_id_v in racks.keys():
		var rack: RackData = racks[rack_id_v]
		var ports_out: Array = []
		for port in rack.ports:
			ports_out.append({
				"occupied": port.occupied,
				"quality": snappedf(port.quality, 0.001),
				"cable_id": port.cable_id,
				"insertion": snappedf(port.insertion, 0.001),
			})
		racks_out[str(rack_id_v)] = {
			"dust": snappedf(rack.dust, 0.0001),
			"heat": snappedf(rack.heat, 0.0001),
			"completed": rack.completed,
			"ports": ports_out,
		}
	var cables_out: Dictionary = {}
	for cable_id_v in cables.keys():
		var cable: CableData = cables[cable_id_v]
		cables_out[cable.id] = {
			"state": cable.state,
			"insertion": snappedf(cable.insertion, 0.001),
			"port_id": cable.port_id,
			"owner_peer": cable.owner_peer,
		}
	return {
		"version": SAVE_VERSION,
		"seed": session_seed,
		"money": money,
		"mbps": mbps,
		"income_per_sec": income_per_sec,
		"sorted_count": sorted_count,
		"upgrades": upgrades.duplicate(true),
		"stats": stats.duplicate(true),
		"row_completed": row_completed.duplicate(true),
		"hall_online": hall_online,
		"racks": racks_out,
		"cables": cables_out,
	}


## Restores a save game or host snapshot. Rebuilds the static definitions
## first, so it is safe to call on a fresh client too.
func import_state(data: Dictionary, emit_signals: bool = true) -> bool:
	if data.is_empty():
		return false
	reset_state(int(data.get("seed", 424242)))
	money = float(data.get("money", 0.0))
	upgrades = {}
	var saved_upgrades: Dictionary = data.get("upgrades", {})
	for k in saved_upgrades.keys():
		var id := str(k)
		if ConfigDB.upgrade_map.has(id):
			upgrades[id] = int(saved_upgrades[k])
	var saved_stats: Dictionary = data.get("stats", {})
	for k in saved_stats.keys():
		stats[str(k)] = saved_stats[k]

	var saved_racks: Dictionary = data.get("racks", {})
	for rack_id_v in racks.keys():
		var rack_id := str(rack_id_v)
		var rack: RackData = racks[rack_id_v]
		if not saved_racks.has(rack_id):
			continue
		var rs: Dictionary = saved_racks[rack_id]
		rack.dust = clampf(float(rs.get("dust", 0.0)), 0.0, 1.0)
		rack.heat = clampf(float(rs.get("heat", 0.0)), 0.0, 1.0)
		rack.completed = bool(rs.get("completed", false))
		var ports_saved: Array = rs.get("ports", [])
		for i in range(mini(rack.ports.size(), ports_saved.size())):
			var ps: Dictionary = ports_saved[i]
			var port: PortData = rack.ports[i]
			port.occupied = bool(ps.get("occupied", false))
			port.quality = clampf(float(ps.get("quality", 1.0)), 0.0, 1.0)
			port.cable_id = int(ps.get("cable_id", -1))
			port.insertion = clampf(float(ps.get("insertion", 1.0 if port.occupied else 0.0)), 0.0, 1.0)

	var saved_cables: Dictionary = data.get("cables", {})
	for cid_key in saved_cables.keys():
		var cid := int(cid_key)
		if not cables.has(cid):
			continue
		var cs: Dictionary = saved_cables[cid_key]
		var cable: CableData = cables[cid]
		cable.state = int(cs.get("state", GameTypes.CableState.TANGLED))
		cable.insertion = clampf(float(cs.get("insertion", 0.0)), 0.0, 1.0)
		cable.port_id = str(cs.get("port_id", ""))
		cable.owner_peer = int(cs.get("owner_peer", 0))

	var saved_rows: Dictionary = data.get("row_completed", {})
	for row_id in row_completed.keys():
		row_completed[row_id] = bool(saved_rows.get(row_id, false))
	hall_online = bool(data.get("hall_online", false))
	# Defensive: repair any cable/port mismatch after manual JSON edits.
	_repair_consistency()
	recompute_progress()
	recalculate_speed(false)
	if emit_signals:
		Events.game_loaded.emit()
		Events.money_changed.emit(money)
		Events.mbps_changed.emit(mbps, income_per_sec)
		Events.stats_changed.emit()
	return true


## Applies a host snapshot to an existing client state without rebuilding the
## static rack/cable definitions (so visuals and ropes stay alive). Emits
## Events.net_state_applied at the end. Returns true on success.
func apply_remote_state(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	session_seed = int(data.get("seed", session_seed))
	money = float(data.get("money", money))
	var saved_upgrades: Dictionary = data.get("upgrades", {})
	var new_upgrades: Dictionary = {}
	for k in saved_upgrades.keys():
		var id := str(k)
		if ConfigDB.upgrade_map.has(id):
			new_upgrades[id] = int(saved_upgrades[k])
	upgrades = new_upgrades
	var saved_stats: Dictionary = data.get("stats", {})
	for k in saved_stats.keys():
		stats[str(k)] = saved_stats[k]
	var saved_racks: Dictionary = data.get("racks", {})
	for rack_id_v in racks.keys():
		var rack_id := str(rack_id_v)
		var rack: RackData = racks[rack_id_v]
		if not saved_racks.has(rack_id):
			continue
		var rs: Dictionary = saved_racks[rack_id]
		rack.dust = clampf(float(rs.get("dust", rack.dust)), 0.0, 1.0)
		rack.heat = clampf(float(rs.get("heat", rack.heat)), 0.0, 1.0)
		rack.completed = bool(rs.get("completed", rack.completed))
		var ports_saved: Array = rs.get("ports", [])
		for i in range(mini(rack.ports.size(), ports_saved.size())):
			var ps: Dictionary = ports_saved[i]
			var port: PortData = rack.ports[i]
			port.occupied = bool(ps.get("occupied", port.occupied))
			port.quality = clampf(float(ps.get("quality", port.quality)), 0.0, 1.0)
			port.cable_id = int(ps.get("cable_id", port.cable_id))
			port.insertion = clampf(float(ps.get("insertion", port.insertion)), 0.0, 1.0)
	var saved_cables: Dictionary = data.get("cables", {})
	for cid_key in saved_cables.keys():
		var cid := int(cid_key)
		if not cables.has(cid):
			continue
		var cs: Dictionary = saved_cables[cid_key]
		var cable: CableData = cables[cid]
		cable.state = int(cs.get("state", cable.state))
		cable.insertion = clampf(float(cs.get("insertion", cable.insertion)), 0.0, 1.0)
		cable.port_id = str(cs.get("port_id", cable.port_id))
		cable.owner_peer = int(cs.get("owner_peer", cable.owner_peer))
	var saved_rows: Dictionary = data.get("row_completed", {})
	for row_id in row_completed.keys():
		row_completed[row_id] = bool(saved_rows.get(row_id, false))
	hall_online = bool(data.get("hall_online", hall_online))
	_repair_consistency()
	recompute_progress()
	recalculate_speed(false)
	Events.money_changed.emit(money)
	Events.mbps_changed.emit(mbps, income_per_sec)
	Events.stats_changed.emit()
	Events.net_state_applied.emit()
	return true


func _repair_consistency() -> void:
	# Attach cables that claim a port, and clear ports that point at missing cables.
	for rack_id_v in racks.keys():
		var rack: RackData = racks[rack_id_v]
		for port in rack.ports:
			if port.occupied and not cables.has(port.cable_id):
				port.clear()
				continue
			if port.occupied:
				var c: CableData = cables[port.cable_id]
				if not c.is_attached() or c.target_rack_id != rack.id:
					port.clear()
				else:
					c.port_id = port.id
			elif port.cable_id != -1:
				port.clear()
	for cid_v in cables.keys():
		var c: CableData = cables[cid_v]
		if c.is_attached():
			var rack: RackData = racks.get(c.target_rack_id)
			var port: PortData = rack.find_port(c.port_id) if rack != null else null
			if port == null or not port.occupied or port.cable_id != c.id:
				# Find a port that points at this cable, else make it tangled.
				var found := false
				if rack != null:
					for p in rack.ports:
						if p.occupied and p.cable_id == c.id:
							c.port_id = p.id
							found = true
							break
				if not found:
					c.state = GameTypes.CableState.TANGLED
					c.insertion = 0.0
					c.port_id = ""
					c.owner_peer = 0
		elif c.state == GameTypes.CableState.HELD:
			pass
		else:
			c.state = GameTypes.CableState.TANGLED
			c.insertion = 0.0
			c.port_id = ""
			c.owner_peer = 0
