class_name CableRopeSim
extends RefCounted
## Small local Verlet rope used for nearby/held free cables.
## mode 0 = free (first point pinned), mode 1 = held (last/plug point pinned).

var points: PackedVector3Array = PackedVector3Array()
var prev: PackedVector3Array = PackedVector3Array()
var seg_len: float = 0.4
var anchor_point: Vector3 = Vector3.ZERO
var mode: int = 0
var owner_peer: int = 0
var color: Color = Color.WHITE
var row: String = ""
var marking: String = "A"
var target_rack_id: String = ""
var cable_id: int = 0

var gravity: float = 10.5
var damping: float = 0.985
var iterations: int = 4


func setup(initial_points: PackedVector3Array, p_cable: CableData, p_color: Color, p_mode: int, p_owner: int) -> void:
	points = initial_points.duplicate()
	prev = points.duplicate()
	var total: float = 0.0
	for i in range(points.size() - 1):
		total += points[i].distance_to(points[i + 1])
	seg_len = clampf(total / float(maxi(1, points.size() - 1)), 0.12, 1.5)
	anchor_point = points[0] if points.size() > 0 else Vector3.ZERO
	mode = p_mode
	owner_peer = p_owner
	color = p_color
	row = p_cable.row
	marking = p_cable.marking
	target_rack_id = p_cable.target_rack_id
	cable_id = p_cable.id


func set_held(p_owner: int) -> void:
	mode = 1
	owner_peer = p_owner


func set_free(p_owner: int) -> void:
	mode = 0
	owner_peer = p_owner


func simulate(dt: float, pin_target: Vector3, heap_center: Vector3, heap_size: Vector3) -> void:
	var n: int = points.size()
	if n < 2:
		return
	var g := Vector3(0.0, -gravity, 0.0) * dt * dt
	var pin_idx: int = (n - 1) if mode == 1 else 0
	var pin_pos: Vector3 = pin_target if mode == 1 else anchor_point
	for i in range(n):
		if i == pin_idx:
			prev[i] = pin_pos
			points[i] = pin_pos
			continue
		var p: Vector3 = points[i]
		var v: Vector3 = (p - prev[i]) * damping
		prev[i] = p
		points[i] = p + v + g
	for _it in range(iterations):
		for i in range(n - 1):
			var a: Vector3 = points[i]
			var b: Vector3 = points[i + 1]
			var d: Vector3 = b - a
			var l: float = d.length()
			if l < 0.0001:
				d = Vector3(0.001, 0.0, 0.0)
				l = 0.001
			var diff: float = (l - seg_len) / l
			if i == pin_idx:
				points[i + 1] = b - d * diff
			elif i + 1 == pin_idx:
				points[i] = a + d * diff
			else:
				points[i] = a + d * diff * 0.5
				points[i + 1] = b - d * diff * 0.5
		if mode == 1:
			points[pin_idx] = pin_pos
		_collide(pin_idx, heap_center, heap_size)
	if mode == 1:
		points[pin_idx] = pin_pos
		_settle_held(pin_idx, pin_pos, heap_center, heap_size)
	else:
		_rest_on_heap(heap_center, heap_size)


func _support_at(x: float, z: float, heap_center: Vector3, heap_size: Vector3) -> float:
	var rx: float = maxf(0.1, heap_size.x * 0.5)
	var rz: float = maxf(0.1, heap_size.z * 0.5)
	var support: float = heap_center.y + 0.045
	var dx: float = (x - heap_center.x) / rx
	var dz: float = (z - heap_center.z) / rz
	var q: float = dx * dx + dz * dz
	if q < 1.0:
		support = maxf(support, heap_center.y + 0.03 + heap_size.y * 0.82 * pow(1.0 - q, 0.6) + 0.04)
	return support


## Keeps held ropes from launching above the hand: clamp into a corridor
## between the heap/floor and roughly hand height, and bleed injected energy.
func _settle_held(pin_idx: int, pin_pos: Vector3, heap_center: Vector3, heap_size: Vector3) -> void:
	for i in range(points.size()):
		if i == pin_idx:
			continue
		var p: Vector3 = points[i]
		var support: float = _support_at(p.x, p.z, heap_center, heap_size)
		var upper: float = maxf(pin_pos.y + 0.22, support + 0.10)
		if p.y < support:
			p.y = support
			prev[i].y = p.y
		elif p.y > upper:
			p.y = upper
			prev[i].y = p.y
			prev[i].x = lerpf(prev[i].x, p.x, 0.5)
			prev[i].z = lerpf(prev[i].z, p.z, 0.5)
		p.x = clampf(p.x, -25.7, 25.7)
		p.z = clampf(p.z, -19.7, 19.7)
		points[i] = p


## Free ropes rest on the heap surface instead of fighting it with constraints:
## clamp them into a thin layer above the mound and damp horizontal drift.
func _rest_on_heap(heap_center: Vector3, heap_size: Vector3) -> void:
	for i in range(points.size()):
		if i == 0:
			points[0] = anchor_point
			prev[0] = anchor_point
			continue
		var p: Vector3 = points[i]
		var support: float = _support_at(p.x, p.z, heap_center, heap_size)
		p.y = clampf(p.y, support, support + 0.10)
		prev[i].x = lerpf(prev[i].x, p.x, 0.55)
		prev[i].z = lerpf(prev[i].z, p.z, 0.55)
		prev[i].y = p.y
		points[i] = p


func _collide(pin_idx: int, heap_center: Vector3, heap_size: Vector3) -> void:
	for i in range(points.size()):
		if i == pin_idx and mode == 1:
			continue
		var p: Vector3 = points[i]
		var support: float = _support_at(p.x, p.z, heap_center, heap_size)
		if p.y < support:
			p.y = support
			prev[i].y = p.y
			prev[i].x = lerpf(prev[i].x, p.x, 0.35)
			prev[i].z = lerpf(prev[i].z, p.z, 0.35)
		p.x = clampf(p.x, -25.7, 25.7)
		p.z = clampf(p.z, -19.7, 19.7)
		p.y = minf(p.y, 10.5)
		points[i] = p
