class_name Experience
extends RefCounted

## Character progression (XP and levels), driven by data/experience.json.
## Pure logic: RefCounted only, no Node, no view or input imports.
##
## The data file's "progression" entry holds:
## - "max_level": the level cap (the player stops leveling up there),
## - "levels": per level the cumulative "xp_required" to reach it and the
##   "stat_gains" a level-up raises (exactly the stats listed, by the listed
##   amounts),
## - "enemy_xp": the XP one kill of each enemy type is worth.
##
## "levels.N.xp_required" is the total XP earned needed to BE level N, so
## level 1 requires 0 and crossing a threshold means reaching the next level.

var registry: DataRegistry = null
var level: int = 1
var xp: int = 0


func _init(p_registry: DataRegistry = null, p_level: int = 1, p_xp: int = 0) -> void:
	registry = p_registry
	level = p_level
	xp = p_xp


func _config() -> Dictionary:
	if registry == null:
		return {}
	return registry.get_entry("experience", "progression")


## Highest reachable level; XP past it accumulates without further level-ups.
func max_level() -> int:
	var val: Variant = _config().get("max_level", 1)
	if val is int or val is float:
		return maxi(1, int(val))
	return 1


## Cumulative XP required to reach p_level (0 for level 1; -1 when undefined).
func xp_required(p_level: int) -> int:
	var levels_val: Variant = _config().get("levels", {})
	if not (levels_val is Dictionary):
		return -1
	var entry_val: Variant = (levels_val as Dictionary).get(str(p_level))
	if not (entry_val is Dictionary):
		return -1
	var req_val: Variant = (entry_val as Dictionary).get("xp_required", 0)
	if req_val is int or req_val is float:
		return int(req_val)
	return -1


## Stat gains a level-up to p_level raises (empty when the level lists none).
func stat_gains(p_level: int) -> Dictionary:
	var levels_val: Variant = _config().get("levels", {})
	if not (levels_val is Dictionary):
		return {}
	var entry_val: Variant = (levels_val as Dictionary).get(str(p_level))
	if not (entry_val is Dictionary):
		return {}
	var gains_val: Variant = (entry_val as Dictionary).get("stat_gains", {})
	if gains_val is Dictionary:
		return (gains_val as Dictionary).duplicate(true)
	return {}


## XP awarded for killing one enemy of enemy_type_id (0 when not listed).
func enemy_xp(enemy_type_id: String) -> int:
	var xp_val: Variant = _config().get("enemy_xp", {})
	if not (xp_val is Dictionary):
		return 0
	var val: Variant = (xp_val as Dictionary).get(enemy_type_id)
	if val is int or val is float:
		return int(val)
	return 0


## Adds amount XP and returns every level reached, ascending (empty when none).
func award_xp(amount: int) -> Array[int]:
	if amount <= 0:
		var none: Array[int] = []
		return none
	xp += amount
	var reached: Array[int] = []
	var top := max_level()
	while level < top:
		var required := xp_required(level + 1)
		if required < 0 or xp < required:
			break
		level += 1
		reached.append(level)
	return reached


## Raises exactly the stats listed for p_level onto stats by the listed
## amounts and returns the applied gains. Unknown stat names are reported and
## skipped; current HP is untouched (only the raised max_hp matters later).
func apply_level_gains(stats: Stats, p_level: int) -> Dictionary:
	var applied: Dictionary = {}
	if stats == null:
		return applied
	var gains := stat_gains(p_level)
	for key_val: Variant in gains.keys():
		var stat_name := str(key_val)
		var amount_val: Variant = gains[key_val]
		if not (amount_val is int or amount_val is float):
			push_error("Experience: stat gain '%s' for level %d is not numeric" % [stat_name, p_level])
			continue
		var amount := float(amount_val)
		match stat_name:
			"max_hp":
				stats.max_hp += amount
			"atk":
				stats.atk += amount
			"defense":
				stats.defense += amount
			"attack_range":
				stats.attack_range += amount
			"attack_interval":
				stats.attack_interval += amount
			"weapon_damage":
				stats.weapon_damage += amount
			_:
				push_error("Experience: unknown stat '%s' in level %d gains" % [stat_name, p_level])
				continue
		applied[stat_name] = amount
	return applied
