class_name LaunchRequest
extends RefCounted

## Mode of launch: "" (default/fallback), "new", or "continue"
static var mode: String = ""

## Target character id when mode is "continue"
static var character_id: String = ""


static func use_layered_player(candidate: bool, previous: bool) -> bool:
	var args := OS.get_cmdline_user_args()
	return candidate or args.has("--character-128") or (not previous and not args.has("--character-legacy"))


static func reset() -> void:
	mode = ""
	character_id = ""
