class_name WorldNavGrid
extends RefCounted
## 0.5 m navigation grid with 8-neighbour A* and line-of-sight smoothing.
## Grid covers x [-25, 25], z [-19, 19]. y is always 0.

const CELL := 0.5
const MIN_X := -25.0
const MAX_X := 25.0
const MIN_Z := -19.0
const MAX_Z := 19.0
const RACK_MARGIN := 0.55
const WALL_MARGIN := 0.6
const SQRT2 := 1.41421356237

var cols: int = 101
var rows: int = 77
var _blocked: PackedByteArray = PackedByteArray()
var _rects: Array = []      # {cx, cz, hx, hz, margin}
var _circles: Array = []    # {cx, cz, radius}


func build() -> void:
	cols = int(round((MAX_X - MIN_X) / CELL)) + 1
	rows = int(round((MAX_Z - MIN_Z) / CELL)) + 1
	_rects.clear()
	_circles.clear()
	# Racks (expanded by robot clearance).
	for d in ConfigDB.rack_defs:
		var t := rack_transform_for(str(d.get("id", "")))
		_rects.append({"cx": t.x, "cz": t.y, "hx": RACK_SIZE_HALF_X, "hz": RACK_SIZE_HALF_Z, "margin": RACK_MARGIN})
	# Heap exclusion rectangle.
	_rects.append({"cx": 0.0, "cz": 11.0, "hx": 6.8, "hz": 2.9, "margin": RACK_MARGIN})
	# Console desk, shop kiosk, tech cabinets.
	_rects.append({"cx": -10.0, "cz": 19.05, "hx": 3.0, "hz": 0.85, "margin": RACK_MARGIN})
	_rects.append({"cx": -4.9, "cz": 18.7, "hx": 0.5, "hz": 0.35, "margin": RACK_MARGIN})
	_rects.append({"cx": 11.0, "cz": 19.35, "hx": 3.6, "hz": 0.40, "margin": RACK_MARGIN})
	# Service pillars.
	_circles.append({"cx": -23.8, "cz": -13.5, "radius": 1.15})
	_circles.append({"cx": 23.8, "cz": -13.5, "radius": 1.15})
	_circles.append({"cx": -23.8, "cz": 3.5, "radius": 1.15})
	_circles.append({"cx": 23.8, "cz": 3.5, "radius": 1.15})
	_blocked.resize(cols * rows)
	_blocked.fill(0)
	for iz in range(rows):
		var z := MIN_Z + float(iz) * CELL
		for ix in range(cols):
			var x := MIN_X + float(ix) * CELL
			if _point_blocked_raw(x, z):
				_blocked[iz * cols + ix] = 1


const RACK_SIZE_HALF_X := 0.575
const RACK_SIZE_HALF_Z := 0.475


static func rack_transform_for(rack_id: String) -> Vector2:
	# Local mirror of WorldLayout.rack_center_xz to avoid class init cycles.
	var d := ConfigDB.get_rack_def(rack_id)
	if d.is_empty():
		return Vector2.ZERO
	var row := str(d.get("row", "A"))
	var row_ids := ConfigDB.get_row_ids()
	var r_idx := maxi(0, row_ids.find(row))
	var col := r_idx % 4
	var band := int(r_idx / 4) % 5
	var col_x: Array[float] = [-17.7, -5.9, 5.9, 17.7]
	var band_z: Array[float] = [-14.0, -9.0, -4.0, 1.0, 6.0]
	var ids: Array = ConfigDB.get_rack_ids_in_row(row)
	var idx := ids.find(str(d.get("id", rack_id)))
	var count := ids.size()
	var pitch := 1.31
	var off := 0.0
	if count > 1 and idx >= 0:
		off = -float(count - 1) * pitch * 0.5 + float(idx) * pitch
	return Vector2(col_x[col] + off, band_z[band])


func _point_blocked_raw(x: float, z: float) -> bool:
	if x < MIN_X - 0.01 or x > MAX_X + 0.01 or z < MIN_Z - 0.01 or z > MAX_Z + 0.01:
		return true
	if absf(x) > 26.0 - WALL_MARGIN or absf(z) > 20.0 - WALL_MARGIN:
		return true
	for r in _rects:
		var rd: Dictionary = r
		if absf(x - float(rd["cx"])) <= float(rd["hx"]) + float(rd["margin"]) and absf(z - float(rd["cz"])) <= float(rd["hz"]) + float(rd["margin"]):
			return true
	for c in _circles:
		var cd: Dictionary = c
		var dx := x - float(cd["cx"])
		var dz := z - float(cd["cz"])
		if dx * dx + dz * dz < float(cd["radius"]) * float(cd["radius"]):
			return true
	return false


func is_walkable(x: float, z: float) -> bool:
	if _blocked.is_empty():
		build()
	if x < MIN_X - CELL * 0.5 or x > MAX_X + CELL * 0.5 or z < MIN_Z - CELL * 0.5 or z > MAX_Z + CELL * 0.5:
		return false
	if absf(x) > 26.0 - WALL_MARGIN or absf(z) > 20.0 - WALL_MARGIN:
		return false
	var ix := clampi(int(floor((x - (MIN_X - CELL * 0.5)) / CELL)), 0, cols - 1)
	var iz := clampi(int(floor((z - (MIN_Z - CELL * 0.5)) / CELL)), 0, rows - 1)
	return _blocked[iz * cols + ix] == 0


func _cell_free(ix: int, iz: int) -> bool:
	if ix < 0 or iz < 0 or ix >= cols or iz >= rows:
		return false
	return _blocked[iz * cols + ix] == 0


func _cell_to_world(ix: int, iz: int) -> Vector3:
	return Vector3(MIN_X + float(ix) * CELL, 0.0, MIN_Z + float(iz) * CELL)


func _world_to_cell(pos: Vector3) -> Vector2i:
	var ix := clampi(int(round((pos.x - MIN_X) / CELL)), 0, cols - 1)
	var iz := clampi(int(round((pos.z - MIN_Z) / CELL)), 0, rows - 1)
	return Vector2i(ix, iz)


func _nearest_free(cell: Vector2i, max_ring: int = 36) -> Vector2i:
	if _cell_free(cell.x, cell.y):
		return cell
	for r in range(1, max_ring + 1):
		var best := Vector2i(-1, -1)
		var best_d := INF
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				var nx := cell.x + dx
				var ny := cell.y + dz
				if _cell_free(nx, ny):
					var d := float(dx * dx + dz * dz)
					if d < best_d:
						best_d = d
						best = Vector2i(nx, ny)
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if _blocked.is_empty():
		build()
	var out := PackedVector3Array()
	var start := _nearest_free(_world_to_cell(from))
	var goal := _nearest_free(_world_to_cell(to))
	if start.x < 0 or goal.x < 0:
		return out
	if start == goal:
		var p := _cell_to_world(start.x, start.y)
		out.append(p)
		return out
	var n := cols * rows
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(INF)
	var f := PackedFloat32Array()
	f.resize(n)
	f.fill(INF)
	var came := PackedInt32Array()
	came.resize(n)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(n)
	closed.fill(0)
	var start_i := start.y * cols + start.x
	var goal_i := goal.y * cols + goal.x
	g[start_i] = 0.0
	f[start_i] = _heur(start.x, start.y, goal.x, goal.y)
	var heap_i: Array[int] = [start_i]
	var heap_f: Array[float] = [f[start_i]]
	var found := false
	var dirs := [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]
	while not heap_i.is_empty():
		var cur_i := _heap_pop(heap_i, heap_f)
		if closed[cur_i] == 1:
			continue
		closed[cur_i] = 1
		if cur_i == goal_i:
			found = true
			break
		var cx := cur_i % cols
		var cz := int(cur_i / cols)
		for d in dirs:
			var dx: int = d[0]
			var dz: int = d[1]
			var nx := cx + dx
			var nz := cz + dz
			if not _cell_free(nx, nz):
				continue
			if dx != 0 and dz != 0:
				if not _cell_free(cx + dx, cz) or not _cell_free(cx, cz + dz):
					continue
			var ni := nz * cols + nx
			if closed[ni] == 1:
				continue
			var step := 1.0 if (dx == 0 or dz == 0) else SQRT2
			var tentative := g[cur_i] + step
			if tentative + 0.0001 < g[ni]:
				g[ni] = tentative
				came[ni] = cur_i
				f[ni] = tentative + _heur(nx, nz, goal.x, goal.y)
				_heap_push(heap_i, heap_f, ni, f[ni])
	if not found:
		return out
	# Reconstruct cells.
	var rev: Array[Vector2i] = []
	var walk := goal_i
	var guard := 0
	while walk != -1 and guard < n:
		rev.append(Vector2i(walk % cols, int(walk / cols)))
		if walk == start_i:
			break
		walk = came[walk]
		guard += 1
	rev.reverse()
	# Line-of-sight smoothing.
	var smooth: Array[Vector2i] = []
	var i := 0
	var last := rev.size() - 1
	smooth.append(rev[0])
	while i < last:
		var j := last
		while j > i + 1 and not _line_clear(rev[i], rev[j]):
			j -= 1
		smooth.append(rev[j])
		i = j
	for c in smooth:
		out.append(_cell_to_world(c.x, c.y))
	return out


func _heur(x: int, z: int, gx: int, gz: int) -> float:
	var dx := absi(x - gx)
	var dz := absi(z - gz)
	return float(maxi(dx, dz)) + (SQRT2 - 1.0) * float(mini(dx, dz))


func _line_clear(a: Vector2i, b: Vector2i) -> bool:
	var pa := _cell_to_world(a.x, a.y)
	var pb := _cell_to_world(b.x, b.y)
	var dist := pa.distance_to(pb)
	var steps := maxi(1, int(ceil(dist / 0.12)))
	for s in range(steps + 1):
		var p := pa.lerp(pb, float(s) / float(steps))
		var ix := clampi(int(round((p.x - MIN_X) / CELL)), 0, cols - 1)
		var iz := clampi(int(round((p.z - MIN_Z) / CELL)), 0, rows - 1)
		if not _cell_free(ix, iz):
			return false
	return true


func _heap_push(hi: Array[int], hf: Array[float], idx: int, fval: float) -> void:
	hi.append(idx)
	hf.append(fval)
	var i := hi.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if hf[p] <= hf[i]:
			break
		var ti := hi[p]; hi[p] = hi[i]; hi[i] = ti
		var tf := hf[p]; hf[p] = hf[i]; hf[i] = tf
		i = p


func _heap_pop(hi: Array[int], hf: Array[float]) -> int:
	var top := hi[0]
	var last_i := hi.size() - 1
	if last_i == 0:
		hi.pop_back()
		hf.pop_back()
		return top
	hi[0] = hi[last_i]
	hf[0] = hf[last_i]
	hi.pop_back()
	hf.pop_back()
	var n := hi.size()
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var smallest := i
		if l < n and hf[l] < hf[smallest]:
			smallest = l
		if r < n and hf[r] < hf[smallest]:
			smallest = r
		if smallest == i:
			break
		var ti := hi[i]; hi[i] = hi[smallest]; hi[smallest] = ti
		var tf := hf[i]; hf[i] = hf[smallest]; hf[smallest] = tf
		i = smallest
	return top
