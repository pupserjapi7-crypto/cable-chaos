class_name CableData
extends RefCounted
## One physical cable. The id is stable for the whole session and across saves.

var id: int = 0
var color_hue: float = 0.0
var marking: String = "A"          # A = solid, B = one stripe, C = two stripes, D = five dots
var target_rack_id: String = ""    # e.g. "KB"
var row: String = "A"
var sub: String = "A"
var state: int = GameTypes.CableState.TANGLED
var insertion: float = 0.0         # 0.0 = fully out, 1.0 = fully seated
var owner_peer: int = 0            # 0 = free, >0 player peer, <0 robot id
var port_id: String = ""           # e.g. "AA-P01" while plugged or loose


func _init(p_id: int = 0, p_rack_id: String = "", p_hue: float = 0.0, p_marking: String = "A", p_row: String = "A", p_sub: String = "A") -> void:
	id = p_id
	target_rack_id = p_rack_id
	color_hue = p_hue
	marking = p_marking
	row = p_row
	sub = p_sub


func is_attached() -> bool:
	return state == GameTypes.CableState.PLUGGED or state == GameTypes.CableState.LOOSE


func is_free_to_grab() -> bool:
	return state == GameTypes.CableState.TANGLED and owner_peer == 0


func to_summary() -> Dictionary:
	return {
		"id": id,
		"row": row,
		"sub": sub,
		"hue": color_hue,
		"marking": marking,
		"target": target_rack_id,
		"state": state,
		"insertion": insertion,
		"owner": owner_peer,
		"port": port_id,
	}
