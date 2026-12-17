class_name CablePileBuilder
extends RefCounted
## Procedural polyline generator for the cable pile, dropped cables and tidy
## plugged paths. Pure math, no nodes, deterministic for a given RNG state.

const PILE_POINTS := 14
const PILE_SEGMENTS := 13
const PATH_POINTS := 11
const PATH_SEGMENTS := 10
const UP := Vector3.UP


static func heap_surface_y(x: float, z: float, center: Vector3, size: Vector3) -> float:
	var rx: float = maxf(0.1, size.x * 0.5)
	var rz: float = maxf(0.1, size.z * 0.5)
	var dx: float = (x - center.x) / rx
	var dz: float = (z - center.z) / rz
	var q: float = dx * dx + dz * dz
	if q >= 1.0:
		return center.y + 0.03
	return center.y + 0.03 + size.y * 0.84 * pow(1.0 - q, 0.6)


static func _clamp_inside_heap(x: float, z: float, center: Vector3, size: Vector3) -> Vector2:
	var rx: float = maxf(0.1, size.x * 0.5 * 0.97)
	var rz: float = maxf(0.1, size.z * 0.5 * 0.97)
	var dx: float = (x - center.x) / rx
	var dz: float = (z - center.z) / rz
	var q: float = sqrt(dx * dx + dz * dz)
	if q > 1.0 and q > 0.0001:
		return Vector2(center.x + dx / q * rx, center.z + dz / q * rz)
	return Vector2(x, z)


static func generate_pile_polyline(anchor: Vector3, rng: RandomNumberGenerator, center: Vector3, size: Vector3) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var theta0: float = rng.randf() * TAU
	var dir := Vector2(cos(theta0), sin(theta0))
	var perp := Vector2(-dir.y, dir.x)
	var total_len: float = rng.randf_range(3.0, 5.0)
	var amp: float = rng.randf_range(0.34, 0.92)
	var wave_freq: float = rng.randf_range(0.85, 1.7)
	var phase: float = rng.randf() * TAU
	var curl: float = rng.randf_range(0.75, 1.7) * (1.0 if rng.randf() < 0.5 else -1.0)
	var bump_phase: float = rng.randf() * TAU
	var loop_rad: float = rng.randf_range(0.18, 0.50)
	for i in range(PILE_POINTS):
		var t: float = float(i) / float(PILE_POINTS - 1)
		var s: float = (t - 0.5) * total_len
		var env: float = sin(t * PI)
		var lateral: float = sin(t * wave_freq * TAU + phase) * amp + sin(t * curl * TAU + theta0) * amp * 0.42
		var loop_ang: float = t * curl * TAU * 0.85 + theta0 + phase * 0.35
		var x: float = anchor.x + dir.x * s + perp.x * lateral + cos(loop_ang) * loop_rad * env
		var z: float = anchor.z + dir.y * s + perp.y * lateral + sin(loop_ang) * loop_rad * env
		var p2 := _clamp_inside_heap(x, z, center, size)
		x = p2.x
		z = p2.y
		var dx: float = (x - center.x) / maxf(0.1, size.x * 0.5)
		var dz: float = (z - center.z) / maxf(0.1, size.z * 0.5)
		var q: float = clampf(dx * dx + dz * dz, 0.0, 1.0)
		var surface: float = heap_surface_y(x, z, center, size)
		var lift: float = (0.025 + 0.26 * (0.5 + 0.5 * sin(t * 3.0 * TAU + bump_phase)) + 0.10 * env) * (1.0 - 0.35 * q)
		var y: float = surface + 0.03 + lift
		y = clampf(y, center.y + 0.055, center.y + maxf(0.12, size.y * 0.98))
		pts.append(Vector3(x, y, z))
	return pts


static func generate_landed_polyline(base: Vector3, rng: RandomNumberGenerator, center: Vector3, size: Vector3) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var total_len: float = rng.randf_range(1.5, 2.4)
	var ang: float = rng.randf() * TAU
	var dir := Vector2(cos(ang), sin(ang))
	var perp := Vector2(-dir.y, dir.x)
	var amp: float = rng.randf_range(0.10, 0.22)
	var phase: float = rng.randf() * TAU
	for i in range(PILE_POINTS):
		var t: float = float(i) / float(PILE_POINTS - 1)
		var s: float = (t - 0.5) * total_len
		var lateral: float = sin(t * 1.6 * TAU + phase) * amp * sin(t * PI)
		var x: float = base.x + dir.x * s + perp.x * lateral
		var z: float = base.z + dir.y * s + perp.y * lateral
		var dx: float = (x - center.x) / maxf(0.1, size.x * 0.5)
		var dz: float = (z - center.z) / maxf(0.1, size.z * 0.5)
		var q: float = dx * dx + dz * dz
		var surface: float = center.y + 0.035
		if q < 1.0:
			surface = heap_surface_y(x, z, center, size) + 0.035
		var y: float = surface + 0.025 * sin(t * PI)
		pts.append(Vector3(x, y, z))
	return pts


## Clean glowing curve: port mouth -> up and back to tray -> along the tray.
static func build_clean_path(port_origin: Vector3, normal: Vector3, tray_anchor: Vector3, row_center_x: float, lane_seed: int, is_loose: bool, insertion: float) -> PackedVector3Array:
	var out := Vector3(normal.x, 0.0, normal.z)
	if out.length_squared() < 0.04:
		out = Vector3(0.0, 0.0, 1.0)
	out = out.normalized()
	var loose_extra: float = 0.0
	if is_loose:
		loose_extra = clampf(1.0 - insertion, 0.0, 1.0) * 0.22
	var lane_z: float = (float(lane_seed % 7) - 3.0) * 0.024
	var lane_x: float = (float((lane_seed / 7) % 5) - 2.0) * 0.028
	var rise: float = maxf(0.30, tray_anchor.y - 0.10 - port_origin.y)
	var pts := PackedVector3Array()
	pts.append(port_origin + out * (0.05 + loose_extra))
	pts.append(port_origin + out * (0.24 + loose_extra * 0.85) + UP * 0.03)
	pts.append(port_origin + out * (0.31 + loose_extra * 0.5) + UP * minf(0.22, rise * 0.25))
	pts.append(port_origin + out * (0.27 + loose_extra * 0.15) + UP * (rise * 0.62))
	pts.append(Vector3(port_origin.x + out.x * 0.05 + lane_x, tray_anchor.y - 0.02, tray_anchor.z + 0.03 + lane_z))
	pts.append(Vector3(port_origin.x + lane_x, tray_anchor.y + 0.075, tray_anchor.z + lane_z))
	var x_start: float = port_origin.x + lane_x
	var dx_center: float = row_center_x - tray_anchor.x
	var dirsign: float = 1.0
	var span: float = 0.85
	if absf(dx_center) > 0.18:
		dirsign = signf(dx_center)
		span = clampf(absf(dx_center) * 0.72, 0.55, 2.3)
	else:
		dirsign = 1.0 if (lane_seed % 2 == 0) else -1.0
	var end_x: float = x_start + dirsign * span
	pts.append(Vector3(lerpf(x_start, end_x, 0.28), tray_anchor.y + 0.068, tray_anchor.z + 0.015 + lane_z))
	pts.append(Vector3(lerpf(x_start, end_x, 0.56), tray_anchor.y + 0.076, tray_anchor.z + 0.022 + lane_z))
	pts.append(Vector3(lerpf(x_start, end_x, 0.82), tray_anchor.y + 0.070, tray_anchor.z + 0.0 + lane_z))
	pts.append(Vector3(end_x, tray_anchor.y + 0.084, tray_anchor.z - 0.06 + lane_z))
	pts.append(Vector3(end_x - dirsign * 0.22, tray_anchor.y + 0.074, tray_anchor.z - 0.125 + lane_z))
	return pts
