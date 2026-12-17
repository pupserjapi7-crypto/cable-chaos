class_name WorldLayout
extends RefCounted
## Pure math helpers for the hall layout defined in MAP_SPEC.md.
## No nodes, no rendering - safe for headless tests and all modules.

const HALL_MIN := Vector3(-26.0, 0.0, -20.0)
const HALL_MAX := Vector3(26.0, 11.0, 20.0)
const COLUMN_X: Array[float] = [-17.7, -5.9, 5.9, 17.7]
const BAND_Z: Array[float] = [-14.0, -9.0, -4.0, 1.0, 6.0]
const RACK_SIZE := Vector3(1.15, 2.20, 0.95)
const TRAY_Y := 3.35
const MAIN_HEAP_CENTER := Vector3(0.0, 0.0, 11.0)
const MAIN_HEAP_SIZE := Vector3(12.4, 1.0, 4.6)
const SPAWN_POINT := Vector3(0.0, 0.1, 17.2)
const SHOP_TERMINAL_POS := Vector3(-4.9, 1.2, 18.3)
const CONSOLE_POS := Vector3(-10.0, 1.2, 18.6)
const RACK_FRONT_Z := 0.475
const PORT_Z := 0.505
const SPAWN_X: Array[float] = [-2.0, -1.2, -0.4, 0.4, 1.2, 2.0]
const RACK_PITCH := 1.31
const ROW_SIGN_SIZE := Vector2(1.90, 1.15)
const ROW_SIGN_Y := 4.90
const ROW_SIGN_Z_OFFSET := 1.35
const CEILING_LETTER_Y := 8.60
const HEAP_EXCLUSION_CENTER := Vector2(0.0, 11.0)
const HEAP_EXCLUSION_HALF := Vector2(6.8, 2.9)
const DOCK_BASE_X := 7.5
const DOCK_STEP := 1.3
const DOCK_Z := 17.4


static func row_ids() -> Array:
	return ConfigDB.get_row_ids()


static func row_index(row: String) -> int:
	return maxi(0, ConfigDB.get_row_ids().find(row.to_upper()))


static func row_column(row: String) -> int:
	return row_index(row) % 4


static func row_band(row: String) -> int:
	return int(row_index(row) / 4) % 5


static func row_center(row: String) -> Vector3:
	var r := row.to_upper()
	if not ConfigDB.row_map.has(r):
		push_warning("WorldLayout: unknown row %s" % row)
		return Vector3.ZERO
	return Vector3(COLUMN_X[row_column(r)], 0.0, BAND_Z[row_band(r)])


static func row_transform(row: String) -> Transform3D:
	return Transform3D(Basis.IDENTITY, row_center(row))


static func row_sign_position(row: String) -> Vector3:
	var c := row_center(row)
	return Vector3(c.x, ROW_SIGN_Y, c.z + ROW_SIGN_Z_OFFSET)


static func subrack_offsets(count: int) -> Array:
	if count <= 1:
		return [0.0]
	var result: Array = []
	var start := -float(count - 1) * RACK_PITCH * 0.5
	for i in range(count):
		result.append(start + float(i) * RACK_PITCH)
	return result


static func cluster_width(count: int) -> float:
	if count <= 1:
		return RACK_SIZE.x
	return float(count - 1) * RACK_PITCH + RACK_SIZE.x


static func rack_transform(rack_id: String) -> Transform3D:
	var d := ConfigDB.get_rack_def(rack_id)
	if d.is_empty():
		push_warning("WorldLayout: unknown rack %s" % rack_id)
		return Transform3D.IDENTITY
	var row := str(d.get("row", "A"))
	var row_ids_in_row: Array = ConfigDB.get_rack_ids_in_row(row)
	var count := row_ids_in_row.size()
	var idx := row_ids_in_row.find(str(d.get("id", rack_id)))
	var center := row_center(row)
	var offsets := subrack_offsets(count)
	var x := center.x + (float(offsets[idx]) if idx >= 0 and idx < offsets.size() else 0.0)
	return Transform3D(Basis.IDENTITY, Vector3(x, 0.0, center.z))


static func rack_center_xz(rack_id: String) -> Vector2:
	var t := rack_transform(rack_id)
	return Vector2(t.origin.x, t.origin.z)


static func rack_front_position(rack_id: String) -> Vector3:
	var t := rack_transform(rack_id)
	return Vector3(t.origin.x, 0.0, t.origin.z + RACK_FRONT_Z + 1.25)


static func rack_sign_position(rack_id: String) -> Vector3:
	var t := rack_transform(rack_id)
	return Vector3(t.origin.x, 2.00, t.origin.z + 0.49)


static func rack_tray_anchor(rack_id: String) -> Vector3:
	var t := rack_transform(rack_id)
	return Vector3(t.origin.x, TRAY_Y, t.origin.z - 0.12)


static func port_local_position(index: int) -> Vector3:
	var col := index % 2
	var row := int(index / 2)
	return Vector3(-0.24 if col == 0 else 0.24, 1.16 + float(row) * 0.125, PORT_Z)


static func port_transform(rack_id: String, port: Variant) -> Transform3D:
	var d := ConfigDB.get_rack_def(rack_id)
	if d.is_empty():
		push_warning("WorldLayout: port transform for unknown rack %s" % rack_id)
		return Transform3D.IDENTITY
	var port_ids: Array = d.get("port_ids", [])
	var idx := -1
	if typeof(port) == TYPE_INT or typeof(port) == TYPE_FLOAT:
		idx = int(port)
	elif typeof(port) == TYPE_STRING:
		idx = port_ids.find(str(port))
	if idx < 0 or idx >= port_ids.size():
		push_warning("WorldLayout: unknown port %s on rack %s" % [str(port), rack_id])
		return Transform3D.IDENTITY
	var rt := rack_transform(rack_id)
	return Transform3D(rt.basis, rt.origin + port_local_position(idx))


static func port_positions(rack_id: String) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var d := ConfigDB.get_rack_def(rack_id)
	if d.is_empty():
		push_warning("WorldLayout: port positions for unknown rack %s" % rack_id)
		return result
	var rt := rack_transform(rack_id)
	for i in range(int(d.get("ports", 0))):
		result.append(rt.origin + port_local_position(i))
	return result


static func tray_center(row: String) -> Vector3:
	var c := row_center(row)
	return Vector3(c.x, TRAY_Y, c.z - 0.12)


static func tray_length(row: String) -> float:
	var count := ConfigDB.get_rack_ids_in_row(row).size()
	return cluster_width(count) + 1.10


static func spawn_transform(peer_id: int = 1) -> Transform3D:
	var idx := posmod(peer_id - 1, 6)
	return Transform3D(Basis.IDENTITY, Vector3(SPAWN_X[idx], 0.1, 17.2))


static func pile_sample_point(rng: RandomNumberGenerator) -> Vector3:
	var r := sqrt(rng.randf())
	var theta := rng.randf() * TAU
	var x := 6.2 * r * cos(theta)
	var z := 11.0 + 2.3 * r * sin(theta)
	var y := 0.04 + 0.86 * pow(maxf(0.0, 1.0 - r * r), 0.6) * rng.randf()
	return Vector3(x, y, z)


static func robot_dock(slot: int) -> Vector3:
	return Vector3(DOCK_BASE_X + float(clampi(slot, 0, 5)) * DOCK_STEP, 0.0, DOCK_Z)
