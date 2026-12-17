class_name GameTypes
extends RefCounted
## Shared enums and constants for Cable Chaos.
## Keep this file free of gameplay logic so every module can depend on it.

enum CableState { TANGLED, HELD, PLUGGED, LOOSE }
enum RobotKind { HELPER, CLEANER, MAINTENANCE, COOLER }

const CABLE_STATE_NAMES: Dictionary = {
	CableState.TANGLED: "TANGLED",
	CableState.HELD: "HELD",
	CableState.PLUGGED: "PLUGGED",
	CableState.LOOSE: "LOOSE",
}

const UPGRADE_CATEGORIES: Array[String] = ["speed", "automation", "tools", "player", "comfort"]

const SFX_GRAB := "grab"
const SFX_DROP := "drop"
const SFX_PLUG := "plug"
const SFX_REJECT := "reject"
const SFX_LOOSE := "loosen"
const SFX_PRESS := "press"
const SFX_CLEAN := "clean"
const SFX_VENT := "vent"
const SFX_UPGRADE := "upgrade"
const SFX_COMPLETE := "complete"
const SFX_ROW_COMPLETE := "row_complete"
const SFX_HALL_ONLINE := "hall_online"
const SFX_CLICK := "click"
const SFX_ERROR := "error"
const SFX_EMOTE := "emote"
const SFX_CHAT := "chat"


static func cable_state_name(state: int) -> String:
	return CABLE_STATE_NAMES.get(state, "UNKNOWN")


static func robot_kind_name(kind: int) -> String:
	match kind:
		RobotKind.HELPER:
			return "helper"
		RobotKind.CLEANER:
			return "cleaner"
		RobotKind.MAINTENANCE:
			return "maintenance"
		RobotKind.COOLER:
			return "cooler"
	return "unknown"
