class_name RackData
extends RefCounted
## One subrack (e.g. "KB") with its ports and live disturbance values.

var id: String = ""
var row: String = "A"              # A..T
var sub: String = "A"              # A..D (A = solid, B = 1 stripe, C = 2 stripes, D = dots)
var color_hue: float = 0.0
var marking: String = "A"
var ports: Array[PortData] = []
var dust: float = 0.0              # 0..1
var heat: float = 0.0              # 0..1
var completed: bool = false        # latched once all ports were occupied


func _init(p_id: String = "", p_row: String = "", p_sub: String = "", p_hue: float = 0.0, p_marking: String = "A") -> void:
	id = p_id
	row = p_row
	sub = p_sub
	marking = p_marking
	color_hue = p_hue


func get_capacity() -> int:
	return ports.size()


func get_plugged_count() -> int:
	var count := 0
	for port in ports:
		if port.occupied:
			count += 1
	return count


func get_loose_ports() -> Array[PortData]:
	var loose: Array[PortData] = []
	for port in ports:
		if port.is_loose():
			loose.append(port)
	return loose


func get_hygiene() -> float:
	return clampf(1.0 - dust, 0.0, 1.0)


func get_free_ports() -> Array[PortData]:
	var free: Array[PortData] = []
	for port in ports:
		if not port.occupied:
			free.append(port)
	return free


func find_port(port_id: String) -> PortData:
	for port in ports:
		if port.id == port_id:
			return port
	return null


func has_free_port() -> bool:
	for port in ports:
		if not port.occupied:
			return true
	return false


func is_full() -> bool:
	if ports.is_empty():
		return false
	for port in ports:
		if not port.occupied:
			return false
	return true
