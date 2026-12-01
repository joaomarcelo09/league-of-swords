class_name CharacterState
extends RefCounted

const SAVE_VERSION: int = 1

const STATS_KEYS: Array[String] = [
	"max_hp",
	"atk",
	"defense",
	"attack_range",
	"attack_interval",
	"weapon_damage"
]

static var last_error: String = ""

var version: int = SAVE_VERSION
var id: String = ""
var status: String = "alive"
var name: String = ""
var appearance: Dictionary = {}
var level: int = 1
var xp: int = 0
var stats: Stats = null
# Current HP. Negative means "not recorded" (older saves) and loads as full HP.
var hp: float = -1.0
var zone: String = ""
var position: Array = [0.0, 0.0]
# Chunk id the character is in, or "" for a classic single-zone save.
# When set, `position` holds chunk-local tile coordinates and `zone` stays
# the floor/world id.
var chunk: String = ""


func to_dict() -> Dictionary:
	var stats_dict: Dictionary = {}
	if stats != null:
		stats_dict = stats.to_dict()

	var pos_arr: Array = [0.0, 0.0]
	if position.size() >= 2:
		pos_arr = [float(position[0]), float(position[1])]

	var out := {
		"version": version,
		"id": id,
		"status": status,
		"name": name,
		"appearance": appearance.duplicate(true),
		"level": level,
		"xp": xp,
		"stats": stats_dict,
		"zone": zone,
		"position": pos_arr,
		"chunk": chunk,
	}
	# Optional: only written once an HP value is known, so older readers and
	# fixtures without it keep working.
	if hp >= 0.0:
		out["hp"] = hp
	return out


## Copies the live progress (level, XP, stats, current HP) into this state.
## Called wherever the character is written, so the save and the cemetery
## never show a stale level.
func capture_progress(experience: Experience, player: Entity) -> void:
	if experience != null:
		level = experience.level
		xp = experience.xp
	if player != null:
		if player.stats != null:
			stats = player.stats.duplicate()
		if not player.dead and player.hp > 0.0:
			hp = player.hp


## Restores the saved progress into a freshly spawned session player: stats
## (which already include every level-up gain up to the saved level), the
## experience counters (so the gains are not applied a second time) and the
## current HP (full when the save has none).
func restore_progress(experience: Experience, player: Entity) -> void:
	if experience != null:
		experience.level = maxi(1, level)
		experience.xp = maxi(0, xp)
	if player == null:
		return
	if stats != null:
		player.stats = stats.duplicate()
	var max_hp := player.stats.max_hp if player.stats != null else player.hp
	if hp > 0.0:
		player.hp = minf(hp, max_hp)
	else:
		player.hp = max_hp
	player.dead = player.hp <= 0.0


static func from_dict(dict: Dictionary, arg1: Variant = null, arg2: Variant = null) -> CharacterState:
	last_error = ""
	var out_error: Array = []
	if arg1 is Array:
		out_error = arg1
	elif arg2 is Array:
		out_error = arg2

	if dict == null or not (dict is Dictionary):
		return _fail("Invalid input: expected Dictionary", out_error)

	if not dict.has("version"):
		return _fail("Missing 'version' field", out_error)
	var ver_val: Variant = dict["version"]
	if not (ver_val is int or (ver_val is float and is_finite(ver_val) and floor(ver_val) == ver_val)):
		return _fail("Invalid 'version' type (expected int)", out_error)
	if int(ver_val) != SAVE_VERSION:
		return _fail("Unsupported version %s (expected %d)" % [str(ver_val), SAVE_VERSION], out_error)

	if not dict.has("id"):
		return _fail("Missing 'id' field", out_error)
	if not (dict["id"] is String) or str(dict["id"]).strip_edges().is_empty():
		return _fail("Invalid 'id' field (must be non-empty String)", out_error)

	if not dict.has("status"):
		return _fail("Missing 'status' field", out_error)
	if not (dict["status"] is String) or not (str(dict["status"]) in ["alive", "dead"]):
		return _fail("Invalid 'status' field '%s' (must be 'alive' or 'dead')" % str(dict.get("status")), out_error)

	if not dict.has("name"):
		return _fail("Missing 'name' field", out_error)
	if not (dict["name"] is String):
		return _fail("Invalid 'name' field (expected String)", out_error)

	if not dict.has("appearance"):
		return _fail("Missing 'appearance' field", out_error)
	if not (dict["appearance"] is Dictionary):
		return _fail("Invalid 'appearance' field (expected Dictionary)", out_error)

	if not dict.has("level"):
		return _fail("Missing 'level' field", out_error)
	var lvl_val: Variant = dict["level"]
	if not (lvl_val is int or (lvl_val is float and is_finite(lvl_val) and floor(lvl_val) == lvl_val)):
		return _fail("Invalid 'level' type (expected int)", out_error)
	if int(lvl_val) < 1:
		return _fail("Invalid 'level' value %d (must be >= 1)" % int(lvl_val), out_error)

	if not dict.has("xp"):
		return _fail("Missing 'xp' field", out_error)
	var xp_val: Variant = dict["xp"]
	if not (xp_val is int or (xp_val is float and is_finite(xp_val) and floor(xp_val) == xp_val)):
		return _fail("Invalid 'xp' type (expected int)", out_error)
	if int(xp_val) < 0:
		return _fail("Invalid 'xp' value %d (must be >= 0)" % int(xp_val), out_error)

	if not dict.has("stats"):
		return _fail("Missing 'stats' field", out_error)
	if not (dict["stats"] is Dictionary):
		return _fail("Invalid 'stats' field (expected Dictionary)", out_error)

	var stats_dict: Dictionary = dict["stats"]
	for key in STATS_KEYS:
		if not stats_dict.has(key):
			return _fail("Stats missing required field '%s'" % key, out_error)
		var val: Variant = stats_dict[key]
		if not ((val is int or val is float) and not (val is bool)):
			return _fail("Stats field '%s' must be numeric (got %s)" % [key, typeof(val)], out_error)
		var num_val := float(val)
		if not is_finite(num_val):
			return _fail("Stats field '%s' must be a finite number" % key, out_error)
		if key == "max_hp" or key == "attack_interval":
			if num_val <= 0.0:
				return _fail("Stats field '%s' must be > 0 (got %s)" % [key, str(val)], out_error)
		else:
			if num_val < 0.0:
				return _fail("Stats field '%s' must be >= 0 (got %s)" % [key, str(val)], out_error)

	if not dict.has("zone"):
		return _fail("Missing 'zone' field", out_error)
	if not (dict["zone"] is String):
		return _fail("Invalid 'zone' field (expected String)", out_error)

	# Optional for backward compatibility: saves written before chunking have
	# no 'chunk' field and survive as classic single-zone saves.
	var chunk_value := ""
	if dict.has("chunk"):
		if not (dict["chunk"] is String):
			return _fail("Invalid 'chunk' field (expected String)", out_error)
		chunk_value = str(dict["chunk"])

	if not dict.has("position"):
		return _fail("Missing 'position' field", out_error)
	if not (dict["position"] is Array) or dict["position"].size() != 2:
		return _fail("Invalid 'position' field (expected Array of 2 coordinates)", out_error)
	var px: Variant = dict["position"][0]
	var py: Variant = dict["position"][1]
	if not (((px is int or px is float) and not (px is bool)) and is_finite(float(px)) and ((py is int or py is float) and not (py is bool)) and is_finite(float(py))):
		return _fail("Invalid 'position' coordinates (must be finite numbers)", out_error)

	# Optional for backward compatibility: saves written before HP was recorded
	# have no 'hp' field and load as full HP (hp stays negative).
	var hp_value := -1.0
	if dict.has("hp"):
		var hp_val: Variant = dict["hp"]
		if not ((hp_val is int or hp_val is float) and not (hp_val is bool)) or not is_finite(float(hp_val)):
			return _fail("Invalid 'hp' field (expected finite number)", out_error)
		if float(hp_val) < 0.0:
			return _fail("Invalid 'hp' value %s (must be >= 0)" % str(hp_val), out_error)
		hp_value = float(hp_val)

	var cs := CharacterState.new()
	cs.version = int(ver_val)
	cs.id = str(dict["id"])
	cs.status = str(dict["status"])
	cs.name = str(dict["name"])
	cs.appearance = (dict["appearance"] as Dictionary).duplicate(true)
	cs.level = int(lvl_val)
	cs.xp = int(xp_val)
	cs.stats = Stats.from_dict(stats_dict)
	cs.hp = hp_value
	cs.zone = str(dict["zone"])
	cs.position = [float(px), float(py)]
	cs.chunk = chunk_value

	return cs


func equals(other: CharacterState) -> bool:
	if other == null:
		return false
	if version != other.version or id != other.id or status != other.status or name != other.name:
		return false
	if appearance != other.appearance or level != other.level or xp != other.xp or not is_equal_approx(hp, other.hp) or zone != other.zone or chunk != other.chunk:
		return false
	if position != other.position:
		return false
	if (stats == null) != (other.stats == null):
		return false
	if stats != null and stats.to_dict() != other.stats.to_dict():
		return false
	return true


static func _fail(msg: String, out_error: Array = []) -> CharacterState:
	last_error = msg
	if out_error != null and out_error is Array:
		out_error.append(msg)
	return null
