class_name SnapshotCodec
extends RefCounted
## Compact wire format for host -> client game snapshots.
##
## Input:  the dictionary from GameState.export_state() plus robot states,
##         the in-progress flag and the peer transform cache.
## Wire:   "CCS1" magic + 4-byte FNV-1a checksum + deflated bytes of a compact
##         quantized structure. The checksum lets the receiver reject corrupt
##         or truncated packets before touching the decompressor.
## Output: decode_snapshot() expands the state back into the exact shape that
##         GameState.apply_remote_state() expects, so gameplay modules never
##         have to know about the wire format.

const MAGIC_0 := 0x43 # C
const MAGIC_1 := 0x43 # C
const MAGIC_2 := 0x53 # S
const MAGIC_3 := 0x31 # 1
const WIRE_VERSION := 1
const MAX_DECOMPRESSED := 4 * 1024 * 1024
const SCALE_ENV := 1000.0
const SCALE_INSERTION := 1000.0
const SCALE_MONEY := 100.0
const SCALE_POS := 100.0
const SCALE_YAW := 1000.0


## Encodes a host snapshot. Returns an empty byte array when the state is empty.
static func encode_snapshot(state: Dictionary, robots: Array = [], in_progress: bool = false, transforms: Dictionary = {}) -> PackedByteArray:
	if state.is_empty():
		return PackedByteArray()
	var compact := _compact_state(state, robots, in_progress, transforms)
	return _encode_compact(compact)


## Decodes snapshot bytes. Never throws; inspect "ok" and "error".
## Returns: {ok, error, data, robots, in_progress, transforms, wire_size, raw_size}
static func decode_snapshot(bytes: PackedByteArray) -> Dictionary:
	var out := {
		"ok": false,
		"error": "",
		"data": {},
		"robots": [],
		"in_progress": false,
		"transforms": {},
		"wire_size": bytes.size(),
		"raw_size": 0,
	}
	if bytes.size() < 13:
		out["error"] = "too_short"
		return out
	if bytes[0] != MAGIC_0 or bytes[1] != MAGIC_1 or bytes[2] != MAGIC_2 or bytes[3] != MAGIC_3:
		out["error"] = "bad_magic"
		return out
	var expected_sum := int(bytes[4]) | (int(bytes[5]) << 8) | (int(bytes[6]) << 16) | (int(bytes[7]) << 24)
	var comp := bytes.slice(8)
	if _checksum(comp) != expected_sum:
		out["error"] = "bad_checksum"
		return out
	var raw := comp.decompress_dynamic(MAX_DECOMPRESSED, FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():
		out["error"] = "decompress_failed"
		return out
	out["raw_size"] = raw.size()
	var parsed: Variant = bytes_to_var(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		out["error"] = "bad_payload"
		return out
	var compact: Dictionary = parsed
	if int(compact.get("v", 0)) != WIRE_VERSION:
		out["error"] = "bad_version"
		return out
	var expanded := _expand_state(compact)
	if not bool(expanded.get("ok", false)):
		out["error"] = str(expanded.get("error", "bad_state"))
		return out
	out["ok"] = true
	out["data"] = expanded["state"]
	out["robots"] = _sanitize_robots(compact.get("rb", []))
	out["in_progress"] = bool(compact.get("ip", false))
	out["transforms"] = _expand_transforms(compact.get("tr", []))
	return out


## Public helper so tests/UI can inspect the compressed size of a state.
static func encode_state_only(state: Dictionary) -> PackedByteArray:
	return encode_snapshot(state, [], false, {})


static func _encode_compact(compact: Dictionary) -> PackedByteArray:
	var raw := var_to_bytes(compact)
	var comp := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	if comp.is_empty():
		return PackedByteArray()
	var out := PackedByteArray()
	out.append(MAGIC_0)
	out.append(MAGIC_1)
	out.append(MAGIC_2)
	out.append(MAGIC_3)
	var csum := _checksum(comp)
	out.append(csum & 0xFF)
	out.append((csum >> 8) & 0xFF)
	out.append((csum >> 16) & 0xFF)
	out.append((csum >> 24) & 0xFF)
	out.append_array(comp)
	return out


## Small FNV-1a 32-bit checksum (no engine error logging on corrupt input).
static func _checksum(data: PackedByteArray) -> int:
	var h: int = 0x811C9DC5
	for i in range(data.size()):
		h = (h ^ int(data[i])) & 0xFFFFFFFF
		h = (h * 0x01000193) & 0xFFFFFFFF
	return h


# ---------------------------------------------------------------------------
# State -> compact
# ---------------------------------------------------------------------------

static func _compact_state(state: Dictionary, robots: Array, in_progress: bool, transforms: Dictionary) -> Dictionary:
	var compact := {
		"v": WIRE_VERSION,
		"sd": int(state.get("seed", 424242)),
		"m": int(round(maxf(0.0, float(state.get("money", 0.0))) * SCALE_MONEY)),
		"up": _compact_upgrades(state.get("upgrades", {})),
		"st": _compact_stats(state.get("stats", {})),
		"rc": _compact_completed_rows(state.get("row_completed", {})),
		"ho": 1 if bool(state.get("hall_online", false)) else 0,
		"rk": _compact_racks(state.get("racks", {})),
		"cb": _compact_cables(state.get("cables", {})),
		"rb": _sanitize_robots(robots),
		"ip": 1 if in_progress else 0,
		"tr": _compact_transforms(transforms),
	}
	return compact


static func _compact_upgrades(upgrades_v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if typeof(upgrades_v) != TYPE_DICTIONARY:
		return out
	for k in (upgrades_v as Dictionary).keys():
		var level := int((upgrades_v as Dictionary)[k])
		if level > 0:
			out[str(k)] = level
	return out


static func _compact_stats(stats_v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if typeof(stats_v) != TYPE_DICTIONARY:
		return out
	for k in (stats_v as Dictionary).keys():
		var val: Variant = (stats_v as Dictionary)[k]
		if typeof(val) == TYPE_FLOAT:
			out[str(k)] = snappedf(float(val), 0.01)
		elif typeof(val) == TYPE_INT or typeof(val) == TYPE_BOOL:
			out[str(k)] = val
		elif typeof(val) == TYPE_STRING:
			out[str(k)] = val
	return out


static func _compact_completed_rows(rows_v: Variant) -> Array:
	var rows: Array = []
	if typeof(rows_v) != TYPE_DICTIONARY:
		return rows
	for k in (rows_v as Dictionary).keys():
		if bool((rows_v as Dictionary)[k]):
			rows.append(str(k))
	rows.sort()
	return rows


static func _compact_racks(racks_v: Variant) -> Array:
	var out: Array = []
	if typeof(racks_v) != TYPE_DICTIONARY:
		return out
	var racks_dict: Dictionary = racks_v
	var rack_ids: Array = racks_dict.keys()
	rack_ids.sort()
	for rack_id_v in rack_ids:
		var rack_id := str(rack_id_v)
		var rs_v: Variant = racks_dict.get(rack_id_v, {})
		if typeof(rs_v) != TYPE_DICTIONARY:
			continue
		var rs: Dictionary = rs_v
		var ports_flat := PackedInt32Array()
		var ports_v: Variant = rs.get("ports", [])
		if typeof(ports_v) == TYPE_ARRAY:
			for port_v in (ports_v as Array):
				if typeof(port_v) != TYPE_DICTIONARY:
					continue
				var pd: Dictionary = port_v
				ports_flat.append(1 if bool(pd.get("occupied", false)) else 0)
				ports_flat.append(_quantize01(float(pd.get("quality", 1.0)), SCALE_INSERTION))
				ports_flat.append(int(pd.get("cable_id", -1)))
				ports_flat.append(_quantize01(float(pd.get("insertion", 0.0)), SCALE_INSERTION))
		out.append([
			rack_id,
			_quantize01(float(rs.get("dust", 0.0)), SCALE_ENV),
			_quantize01(float(rs.get("heat", 0.0)), SCALE_ENV),
			1 if bool(rs.get("completed", false)) else 0,
			ports_flat,
		])
	return out


static func _compact_cables(cables_v: Variant) -> PackedInt32Array:
	var out := PackedInt32Array()
	if typeof(cables_v) != TYPE_DICTIONARY:
		return out
	var cables_dict: Dictionary = cables_v
	var ids: Array = []
	for k in cables_dict.keys():
		ids.append(int(k))
	ids.sort()
	for cid_v in ids:
		var cs_v: Variant = cables_dict.get(cid_v, null)
		if cs_v == null:
			# JSON-loaded dictionaries may have string keys; try both.
			cs_v = cables_dict.get(str(cid_v), null)
		if typeof(cs_v) != TYPE_DICTIONARY:
			continue
		var cs: Dictionary = cs_v
		out.append(int(cid_v))
		out.append(int(cs.get("state", 0)))
		out.append(_quantize01(float(cs.get("insertion", 0.0)), SCALE_INSERTION))
		out.append(int(cs.get("owner_peer", 0)))
	return out


static func _sanitize_robots(robots_v: Variant) -> Array:
	var out: Array = []
	if typeof(robots_v) != TYPE_ARRAY:
		return out
	for r_v in (robots_v as Array):
		if typeof(r_v) == TYPE_DICTIONARY:
			out.append((r_v as Dictionary).duplicate(true))
	return out


static func _compact_transforms(transforms_v: Variant) -> Array:
	var out: Array = []
	if typeof(transforms_v) != TYPE_DICTIONARY:
		return out
	var tdict: Dictionary = transforms_v
	var ids: Array = []
	for k in tdict.keys():
		ids.append(int(k))
	ids.sort()
	for pid_v in ids:
		var entry_v: Variant = tdict.get(pid_v, tdict.get(str(pid_v), null))
		if typeof(entry_v) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_v
		var pos_v: Variant = entry.get("p", entry.get("pos", null))
		if typeof(pos_v) != TYPE_VECTOR3:
			continue
		var pos: Vector3 = pos_v
		var yaw := float(entry.get("y", entry.get("yaw", 0.0)))
		if not _finite3(pos.x, pos.y, pos.z) or not is_finite(yaw):
			continue
		out.append([
			int(pid_v),
			int(round(pos.x * SCALE_POS)),
			int(round(pos.y * SCALE_POS)),
			int(round(pos.z * SCALE_POS)),
			int(round(yaw * SCALE_YAW)),
		])
	return out


static func _quantize01(value: float, scale: float) -> int:
	if not is_finite(value):
		return 0
	return int(round(clampf(value, 0.0, 1.0) * scale))


static func _finite3(a: float, b: float, c: float) -> bool:
	return is_finite(a) and is_finite(b) and is_finite(c)


# ---------------------------------------------------------------------------
# Compact -> state (GameState.apply_remote_state shape)
# ---------------------------------------------------------------------------

static func _expand_state(compact: Dictionary) -> Dictionary:
	var racks_v: Variant = compact.get("rk", [])
	var cables_v: Variant = compact.get("cb", null)
	if typeof(racks_v) != TYPE_ARRAY or typeof(cables_v) != TYPE_PACKED_INT32_ARRAY:
		return {"ok": false, "error": "bad_containers"}
	var racks_out: Dictionary = {}
	var port_lookup: Dictionary = {}
	for rack_v in (racks_v as Array):
		if typeof(rack_v) != TYPE_ARRAY:
			continue
		var e: Array = rack_v
		if e.size() < 5:
			continue
		var rack_id := str(e[0])
		if rack_id.is_empty():
			continue
		var pa_v: Variant = e[4]
		if typeof(pa_v) != TYPE_PACKED_INT32_ARRAY:
			continue
		var pa: PackedInt32Array = pa_v
		var port_count := int(pa.size() / 4)
		var ports_out: Array = []
		for i in range(port_count):
			var base := i * 4
			var occupied := pa[base] != 0
			var quality := clampf(float(pa[base + 1]) / SCALE_INSERTION, 0.0, 1.0)
			var cable_id := int(pa[base + 2])
			var insertion := clampf(float(pa[base + 3]) / SCALE_INSERTION, 0.0, 1.0)
			ports_out.append({
				"occupied": occupied,
				"quality": quality,
				"cable_id": cable_id,
				"insertion": insertion,
			})
			if occupied and cable_id > 0:
				port_lookup[cable_id] = "%s-P%02d" % [rack_id, i + 1]
		racks_out[rack_id] = {
			"dust": clampf(float(e[1]) / SCALE_ENV, 0.0, 1.0),
			"heat": clampf(float(e[2]) / SCALE_ENV, 0.0, 1.0),
			"completed": int(e[3]) != 0,
			"ports": ports_out,
		}
	if racks_out.is_empty():
		return {"ok": false, "error": "no_racks"}

	var cb: PackedInt32Array = cables_v
	if cb.size() % 4 != 0 or cb.is_empty():
		return {"ok": false, "error": "bad_cables"}
	var cables_out: Dictionary = {}
	for i in range(int(cb.size() / 4)):
		var base := i * 4
		var cid := int(cb[base])
		if cid <= 0:
			continue
		cables_out[cid] = {
			"state": int(cb[base + 1]),
			"insertion": clampf(float(cb[base + 2]) / SCALE_INSERTION, 0.0, 1.0),
			"port_id": str(port_lookup.get(cid, "")),
			"owner_peer": int(cb[base + 3]),
		}
	if cables_out.is_empty():
		return {"ok": false, "error": "no_cables"}

	var row_completed: Dictionary = {}
	for row_id in ConfigDB.get_row_ids():
		row_completed[str(row_id)] = false
	var rc_v: Variant = compact.get("rc", [])
	if typeof(rc_v) == TYPE_ARRAY:
		for row_v in (rc_v as Array):
			row_completed[str(row_v)] = true

	var upgrades: Dictionary = {}
	var up_v: Variant = compact.get("up", {})
	if typeof(up_v) == TYPE_DICTIONARY:
		for k in (up_v as Dictionary).keys():
			var level := int((up_v as Dictionary)[k])
			if level > 0:
				upgrades[str(k)] = level

	var stats: Dictionary = {}
	var st_v: Variant = compact.get("st", {})
	if typeof(st_v) == TYPE_DICTIONARY:
		for k in (st_v as Dictionary).keys():
			stats[str(k)] = (st_v as Dictionary)[k]

	var state := {
		"version": 1,
		"seed": int(compact.get("sd", 424242)),
		"money": float(int(compact.get("m", 0))) / SCALE_MONEY,
		"mbps": 0.0,
		"income_per_sec": 0.0,
		"sorted_count": 0,
		"upgrades": upgrades,
		"stats": stats,
		"row_completed": row_completed,
		"hall_online": bool(int(compact.get("ho", 0)) != 0),
		"racks": racks_out,
		"cables": cables_out,
	}
	return {"ok": true, "error": "", "state": state}


static func _expand_transforms(tr_v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if typeof(tr_v) != TYPE_ARRAY:
		return out
	for entry_v in (tr_v as Array):
		if typeof(entry_v) != TYPE_ARRAY:
			continue
		var e: Array = entry_v
		if e.size() < 5:
			continue
		var pid := int(e[0])
		if pid == 0:
			continue
		var pos := Vector3(float(e[1]) / SCALE_POS, float(e[2]) / SCALE_POS, float(e[3]) / SCALE_POS)
		var yaw := float(e[4]) / SCALE_YAW
		if not _finite3(pos.x, pos.y, pos.z) or not is_finite(yaw):
			continue
		out[pid] = {"p": pos, "y": yaw}
	return out
