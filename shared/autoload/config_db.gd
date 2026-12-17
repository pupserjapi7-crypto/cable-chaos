extends Node
## Autoload: ConfigDB
## Loads the data-driven configuration and guarantees valid structure.
## All gameplay values (racks, colors, markings, prices, disturbance rates)
## come from config/*.json. Also registers the runtime InputMap.

const RACK_CONFIG_PATH := "res://config/rack_config.json"
const COLOR_CONFIG_PATH := "res://config/color_config.json"
const BALANCE_CONFIG_PATH := "res://config/balance.json"

var rack_config: Dictionary = {}
var color_config: Dictionary = {}
var balance: Dictionary = {}

var rows: Array = []
var row_map: Dictionary = {}
var rack_defs: Array = []
var rack_def_map: Dictionary = {}
var rack_ids_by_row: Dictionary = {}
var upgrades: Array = []
var upgrade_map: Dictionary = {}
var row_colors: Dictionary = {}
var row_names_de: Dictionary = {}
var row_names_en: Dictionary = {}
var marking_defs: Dictionary = {}

var total_racks: int = 0
var total_ports: int = 0


func _ready() -> void:
	_ensure_input_map()
	reload()


func reload() -> void:
	rack_config = _load_json(RACK_CONFIG_PATH)
	color_config = _load_json(COLOR_CONFIG_PATH)
	balance = _load_json(BALANCE_CONFIG_PATH)
	_build_rack_defs()
	_build_color_defs()
	_build_upgrade_defs()


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("ConfigDB: missing config file %s" % path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ConfigDB: cannot open %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ConfigDB: invalid JSON in %s" % path)
		return {}
	return parsed as Dictionary


func _build_rack_defs() -> void:
	rows = []
	row_map = {}
	rack_defs = []
	rack_def_map = {}
	rack_ids_by_row = {}
	total_racks = 0
	total_ports = 0
	var default_ports := int(rack_config.get("default_ports", 8))
	for row_v in rack_config.get("rows", []):
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var row_d: Dictionary = row_v
		var row_id := str(row_d.get("id", "")).to_upper()
		if row_id.is_empty():
			continue
		var sub_list: Array = row_d.get("subracks", [])
		var port_count := int(row_d.get("ports", default_ports))
		if port_count < 6 or port_count > 12:
			push_warning("ConfigDB: ports for row %s (%d) outside 6..12, clamping" % [row_id, port_count])
			port_count = clampi(port_count, 6, 12)
		if sub_list.size() < 3 or sub_list.size() > 4:
			push_warning("ConfigDB: row %s must have 3 or 4 subracks (has %d)" % [row_id, sub_list.size()])
		var row_entry := {"id": row_id, "subracks": [], "ports": port_count}
		var ids: Array = []
		for sub_v in sub_list:
			var sub := str(sub_v).to_upper()
			var rack_id := row_id + sub
			var port_ids: Array = []
			for i in range(port_count):
				port_ids.append("%s-P%02d" % [rack_id, i + 1])
			var def_d := {
				"id": rack_id,
				"row": row_id,
				"sub": sub,
				"marking": sub,
				"ports": port_count,
				"port_ids": port_ids,
				"index_in_row": row_entry["subracks"].size(),
			}
			row_entry["subracks"].append(rack_id)
			ids.append(rack_id)
			rack_defs.append(def_d)
			rack_def_map[rack_id] = def_d
			total_racks += 1
			total_ports += port_count
		rows.append(row_entry)
		row_map[row_id] = row_entry
		rack_ids_by_row[row_id] = ids


func _build_color_defs() -> void:
	row_colors = {}
	row_names_de = {}
	row_names_en = {}
	marking_defs = {}
	for row_id_v in color_config.get("rows", {}).keys():
		var row_id := str(row_id_v).to_upper()
		var info: Dictionary = color_config["rows"][row_id_v]
		var hue := float(info.get("hue", 0.0))
		var sat := float(info.get("sat", 0.8))
		var val := float(info.get("val", 1.0))
		row_colors[row_id] = Color.from_hsv(fposmod(hue, 360.0) / 360.0, sat, val, 1.0)
		row_names_de[row_id] = str(info.get("name_de", row_id))
		row_names_en[row_id] = str(info.get("name_en", row_id))
	for sub_v in color_config.get("markings", {}).keys():
		var sub := str(sub_v).to_upper()
		marking_defs[sub] = color_config["markings"][sub_v]


func _build_upgrade_defs() -> void:
	upgrades = []
	upgrade_map = {}
	for u_v in balance.get("upgrades", []):
		if typeof(u_v) != TYPE_DICTIONARY:
			continue
		var u: Dictionary = u_v
		var id := str(u.get("id", ""))
		if id.is_empty():
			continue
		upgrades.append(u)
		upgrade_map[id] = u


# ---------------------------------------------------------------------------
# Lookup helpers
# ---------------------------------------------------------------------------

func get_balance_value(path: String, default_value: Variant = null) -> Variant:
	var current: Variant = balance
	for part in path.split("."):
		if typeof(current) == TYPE_DICTIONARY and (current as Dictionary).has(part):
			current = (current as Dictionary)[part]
		else:
			return default_value
	return current


func get_row(row_id: String) -> Dictionary:
	return row_map.get(row_id.to_upper(), {})


func get_row_ids() -> Array:
	var ids: Array = []
	for r in rows:
		ids.append(r.get("id", ""))
	return ids


func get_rack_def(rack_id: String) -> Dictionary:
	return rack_def_map.get(rack_id.to_upper(), {})


func has_rack(rack_id: String) -> bool:
	return rack_def_map.has(rack_id.to_upper())


func get_rack_ids_in_row(row_id: String) -> Array:
	return rack_ids_by_row.get(row_id.to_upper(), [])


func get_subracks(row_id: String) -> Array:
	var row := get_row(row_id)
	return row.get("subracks", [])


func get_row_of_rack(rack_id: String) -> String:
	var d := get_rack_def(rack_id)
	return str(d.get("row", ""))


func get_sub_of_rack(rack_id: String) -> String:
	var d := get_rack_def(rack_id)
	return str(d.get("sub", ""))


func get_hue_for_row(row_id: String) -> float:
	var r := str(row_id).to_upper()
	var entry: Dictionary = color_config.get("rows", {}).get(r, {})
	return float(entry.get("hue", 0.0))


func get_sat_for_row(row_id: String) -> float:
	var r := str(row_id).to_upper()
	var entry: Dictionary = color_config.get("rows", {}).get(r, {})
	return float(entry.get("sat", 0.8))


func get_val_for_row(row_id: String) -> float:
	var r := str(row_id).to_upper()
	var entry: Dictionary = color_config.get("rows", {}).get(r, {})
	return float(entry.get("val", 1.0))


func get_color_for_row(row_id: String) -> Color:
	var r := str(row_id).to_upper()
	if row_colors.has(r):
		return row_colors[r]
	return Color.from_hsv(fposmod(get_hue_for_row(r), 360.0) / 360.0, get_sat_for_row(r), get_val_for_row(r))


func get_color_for_rack(rack_id: String) -> Color:
	return get_color_for_row(get_row_of_rack(rack_id))


func get_color_for_rack_def(rack_def: Dictionary) -> Color:
	return get_color_for_row(str(rack_def.get("row", "A")))


func get_row_color_name(row_id: String, lang: String = "de") -> String:
	var r := str(row_id).to_upper()
	if lang == "en":
		return str(row_names_en.get(r, r))
	return str(row_names_de.get(r, r))


func get_marking_def(sub: String) -> Dictionary:
	return marking_defs.get(str(sub).to_upper(), {"label_de": "Einfarbig", "label_en": "Solid", "stripes": 0, "dots": 0, "symbol": "—"})


func get_marking_label(sub: String, lang: String = "de") -> String:
	var d := get_marking_def(sub)
	return str(d.get("label_en", "")) if lang == "en" else str(d.get("label_de", ""))


func get_marking_symbol(sub: String) -> String:
	return str(get_marking_def(sub).get("symbol", ""))


func get_upgrade(upgrade_id: String) -> Dictionary:
	return upgrade_map.get(upgrade_id, {})


func get_upgrade_ids() -> Array:
	var ids: Array = []
	for u in upgrades:
		ids.append(str(u.get("id", "")))
	return ids


func get_upgrades_in_category(category: String) -> Array:
	var result: Array = []
	for u in upgrades:
		if str(u.get("category", "")) == category:
			result.append(u)
	return result


func get_balance_float(path: String, default_value: float = 0.0) -> float:
	var v: Variant = get_balance_value(path, default_value)
	return float(v) if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT else default_value


func is_colorblind_label_enabled() -> bool:
	return bool(color_config.get("colorblind", {}).get("plug_label", true))


# ---------------------------------------------------------------------------
# Runtime InputMap (kept in code so key bindings cannot drift from the code)
# ---------------------------------------------------------------------------

func _ensure_input_map() -> void:
	_add_key_action("move_forward", [KEY_W, KEY_UP])
	_add_key_action("move_back", [KEY_S, KEY_DOWN])
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("jump", [KEY_SPACE])
	_add_key_action("sprint", [KEY_SHIFT])
	_add_key_action("interact", [], [MOUSE_BUTTON_LEFT])
	_add_key_action("clean", [], [MOUSE_BUTTON_RIGHT])
	_add_key_action("vent", [KEY_V])
	_add_key_action("scan", [KEY_Q])
	_add_key_action("drop", [KEY_G])
	_add_key_action("cycle_held_next", [], [MOUSE_BUTTON_WHEEL_DOWN])
	_add_key_action("cycle_held_prev", [], [MOUSE_BUTTON_WHEEL_UP])
	_add_key_action("ping", [], [MOUSE_BUTTON_MIDDLE])
	_add_key_action("flashlight", [KEY_F])
	_add_key_action("map", [KEY_M, KEY_TAB])
	_add_key_action("shop", [KEY_B])
	_add_key_action("pause", [KEY_ESCAPE])
	_add_key_action("chat", [KEY_ENTER, KEY_KP_ENTER])
	_add_key_action("emote_1", [KEY_1])
	_add_key_action("emote_2", [KEY_2])
	_add_key_action("emote_3", [KEY_3])
	_add_key_action("emote_4", [KEY_4])

	# Optional gamepad bindings (left stick moves, right stick looks in Player).
	_add_joy_axis_action("move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_joy_axis_action("move_right", JOY_AXIS_LEFT_X, 1.0)
	_add_joy_axis_action("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add_joy_axis_action("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_add_joy_button_action("jump", JOY_BUTTON_A)
	_add_joy_button_action("drop", JOY_BUTTON_B)
	_add_joy_button_action("interact", JOY_BUTTON_X)
	_add_joy_button_action("clean", JOY_BUTTON_Y)
	_add_joy_button_action("sprint", JOY_BUTTON_LEFT_STICK)
	_add_joy_button_action("scan", JOY_BUTTON_LEFT_SHOULDER)
	_add_joy_button_action("vent", JOY_BUTTON_RIGHT_SHOULDER)
	_add_joy_button_action("map", JOY_BUTTON_BACK)
	_add_joy_button_action("pause", JOY_BUTTON_START)


func _reset_action(action: String) -> void:
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action, 0.2)


func _add_key_action(action: String, keys: Array = [], mouse_buttons: Array = []) -> void:
	_reset_action(action)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = int(key)
		InputMap.action_add_event(action, ev)
	for mb in mouse_buttons:
		var mev := InputEventMouseButton.new()
		mev.button_index = int(mb)
		InputMap.action_add_event(action, mev)


func _add_joy_button_action(action: String, button_index: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button_index
	InputMap.action_add_event(action, ev)


func _add_joy_axis_action(action: String, axis: int, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)
