class_name PortData
extends RefCounted
## One socket on a subrack. quality is the current connection health (0..1).

var id: String = ""                # e.g. "AA-P01"
var rack_id: String = ""
var index: int = 0
var occupied: bool = false
var quality: float = 1.0
var cable_id: int = -1
var insertion: float = 0.0


func _init(p_id: String = "", p_rack_id: String = "", p_index: int = 0) -> void:
	id = p_id
	rack_id = p_rack_id
	index = p_index


func is_loose() -> bool:
	return occupied and quality < 0.99


func clear() -> void:
	occupied = false
	quality = 1.0
	cable_id = -1
	insertion = 0.0
