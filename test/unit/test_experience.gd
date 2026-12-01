extends GutTest

## Milestone 3, spec items 4-5: data/experience.json defines the level curve
## (levels 1-5) and the XP of every floor 1 enemy; killing an enemy awards its
## XP, crossing a threshold raises the level and exactly the listed stats and
## emits a level_up event, the level caps at 5, and the simulation records the
## kill count itself (the view no longer counts by hand).

const DATA_DIR := "res://data"
const ZONE_MAP_PATH := "res://data/zones/floor1/test_small.map"
const ZONE_JSON_PATH := "res://data/zones/floor1/test_small.json"
const FLOOR1_ZONES_DIR := "res://data/zones/floor1"

## Door-zone harness (structure copied from test_world_travel_flow.gd).
const CHUNK_SIZE := 32
const ZONE_SIZE := 32
const TOWN_CHUNK := "c_0"
const DUNGEON_STEM := "test_dungeon"
const DOOR_TILE := Vector2i(10, 10)
const DOOR_SPAWN := Vector2i(5, 5)
const DOOR_RETURN := Vector2i(5, 6)
const DOOR_RETURN_TO := Vector2i(9, 10)

const STAT_FIELDS: Array[String] = [
	"max_hp",
	"atk",
	"defense",
	"attack_range",
	"attack_interval",
	"weapon_damage",
]

var _registry: DataRegistry = null
var _zone: Zone = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(ZONE_MAP_PATH, ZONE_JSON_PATH)


# --- helpers -------------------------------------------------------------------------

## Parses a JSON file straight from disk (independent of DataRegistry).
func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	assert_not_null(file, "Failed to open: %s" % path)
	if file == null:
		return {}
	var json := JSON.new()
	var parse_err := json.parse(file.get_as_text())
	file.close()
	assert_eq(parse_err, OK, "JSON must parse: %s" % path)
	assert_true(json.data is Dictionary, "top-level JSON must be an object: %s" % path)
	if not (json.data is Dictionary):
		return {}
	var data: Dictionary = json.data
	return data


## data/experience.json exactly as written on disk.
func _raw_experience() -> Dictionary:
	return _read_json("res://data/experience.json")


## Enemy ids that actually spawn on floor 1: the chunk files plus the classic
## floor1.json (which holds the boss spawn).
func _floor1_enemy_ids() -> Array[String]:
	var ids: Array[String] = []
	var dir := DirAccess.open(FLOOR1_ZONES_DIR)
	assert_not_null(dir, "floor1 zone directory must open")
	if dir == null:
		return ids
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		var is_zone := file_name == "floor1.json" or (file_name.begins_with("chunk_") and file_name.ends_with(".json"))
		if is_zone:
			var data := _read_json(FLOOR1_ZONES_DIR.path_join(file_name))
			var spawns_val: Variant = data.get("spawns", [])
			if spawns_val is Array:
				for spawn_val in spawns_val:
					if not (spawn_val is Dictionary):
						continue
					var enemy_id := str((spawn_val as Dictionary).get("enemy", ""))
					if not enemy_id.is_empty() and not ids.has(enemy_id):
						ids.append(enemy_id)
		file_name = dir.get_next()
	dir.list_dir_end()
	ids.sort()
	return ids


func _stat_value(stats: Stats, field: String) -> float:
	match field:
		"max_hp":
			return stats.max_hp
		"atk":
			return stats.atk
		"defense":
			return stats.defense
		"attack_range":
			return stats.attack_range
		"attack_interval":
			return stats.attack_interval
		"weapon_damage":
			return stats.weapon_damage
	return 0.0


## Stats raised by every level-up from `from_level` (exclusive) to `to_level`
## (inclusive), per the raw data file.
func _expected_gain(to_level: int, from_level: int = 1) -> Dictionary:
	var raw := _raw_experience().get("progression", {}) as Dictionary
	var levels := raw.get("levels", {}) as Dictionary
	var total: Dictionary = {}
	for l in range(from_level + 1, to_level + 1):
		var entry := levels.get(str(l), {}) as Dictionary
		var gains := entry.get("stat_gains", {}) as Dictionary
		for field_val: Variant in gains.keys():
			var field := str(field_val)
			total[field] = float(total.get(field, 0.0)) + float(gains[field_val])
	return total


func _level_up_events(events: Array[Dictionary]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for ev: Dictionary in events:
		if str(ev.get("type", "")) == "level_up":
			found.append(ev)
	return found


# --- data -------------------------------------------------------------------------

func test_experience_data_defines_curve_and_every_floor1_enemy() -> void:
	# The registry must load the new file without errors.
	var errors := _registry.validate()
	assert_eq(errors.size(), 0, "res://data must validate cleanly: %s" % str(errors))

	# The curve: levels 1..5, cumulative thresholds, level 1 free.
	var progression := _raw_experience().get("progression", {}) as Dictionary
	assert_eq(int(progression.get("max_level", 0)), 5, "the player caps at level 5")
	var levels := progression.get("levels", {}) as Dictionary
	for l in range(1, 6):
		assert_true(levels.has(str(l)), "levels must define level %d" % l)
	var curve := Experience.new(_registry)
	assert_eq(curve.xp_required(1), 0, "level 1 must require no XP")
	for l in range(2, 6):
		var required := curve.xp_required(l)
		assert_gt(required, curve.xp_required(l - 1), "threshold for level %d must grow" % l)

	# Every enemy that spawns on floor 1 (chunks + the boss in floor1.json)
	# has a positive XP value.
	var floor1_ids := _floor1_enemy_ids()
	assert_has(floor1_ids, "ash_stalker", "ash_stalker spawns on floor 1")
	assert_has(floor1_ids, "bog_slime", "bog_slime spawns on floor 1")
	assert_has(floor1_ids, "cinder_bat", "cinder_bat spawns on floor 1")
	assert_has(floor1_ids, "thornback_warden", "the boss spawns on floor 1")
	var enemy_xp := progression.get("enemy_xp", {}) as Dictionary
	for enemy_id: String in floor1_ids:
		assert_true(_registry.has_entry("enemies", enemy_id), "spawned id '%s' must exist in enemies.json" % enemy_id)
		var xp_val: Variant = enemy_xp.get(enemy_id)
		assert_true(xp_val is int or xp_val is float, "enemy '%s' must have an XP value" % enemy_id)
		assert_gt(int(xp_val), 0, "enemy '%s' must be worth positive XP" % enemy_id)
		assert_eq(curve.enemy_xp(enemy_id), int(xp_val), "Experience reads the data value for '%s'" % enemy_id)


# --- kills award XP ----------------------------------------------------------------

func test_kill_awards_the_enemy_xp_value_and_counts_the_kill() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var base := Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, base.duplicate())
	var enemy := sim.spawn_enemy("ash_stalker", Vector2i(2, 1))

	var expected: int = int(((_raw_experience().get("progression", {}) as Dictionary).get("enemy_xp", {}) as Dictionary).get("ash_stalker", 0))
	assert_gt(expected, 0, "ash_stalker must be worth XP in the data")

	sim.apply_damage(player.id, enemy, 9999.0)

	assert_true(enemy.dead, "the enemy must die")
	assert_eq(sim.experience.xp, expected, "a kill awards the enemy's XP value")
	assert_eq(sim.experience.level, 1, "one ash_stalker stays below the first threshold")
	assert_eq(sim.killed_enemies, 1, "the simulation records the kill")
	assert_eq(_level_up_events(sim.drain_events()).size(), 0, "no level_up below the threshold")


func test_only_player_kills_award_xp_and_only_enemies_count() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var base := Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, base.duplicate())
	var enemy_a := sim.spawn_enemy("ash_stalker", Vector2i(2, 1))
	var enemy_b := sim.spawn_enemy("ash_stalker", Vector2i(3, 1))

	# An enemy killing another enemy is a kill, but no player earned XP.
	sim.apply_damage(enemy_b.id, enemy_a, 9999.0)
	assert_eq(sim.killed_enemies, 1, "any dead enemy counts as a kill")
	assert_eq(sim.experience.xp, 0, "no XP without a player killer")

	# An enemy without a type id counts as a kill but is worth no XP.
	var untyped := sim.spawn("enemy", Vector2i(4, 1), 2.0, 10.0, base)
	sim.apply_damage(player.id, untyped, 9999.0)
	assert_eq(sim.killed_enemies, 2, "an untyped enemy still counts")
	assert_eq(sim.experience.xp, 0, "an enemy with no XP value awards nothing")

	# The player's own death is not a kill and awards nothing.
	sim.apply_damage(enemy_b.id, player, 9999.0)
	assert_eq(sim.killed_enemies, 2, "the player's death is not a counted kill")
	assert_eq(sim.experience.xp, 0, "the player's death awards no XP")
	assert_eq(sim.experience.level, 1)


# --- level-ups ---------------------------------------------------------------------

func test_crossing_a_threshold_raises_level_and_exactly_the_listed_stats() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var base := Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, base.duplicate())

	var progression := _raw_experience().get("progression", {}) as Dictionary
	var xp_each: int = int((progression.get("enemy_xp", {}) as Dictionary).get("ash_stalker", 0))
	var curve := Experience.new(_registry)
	var required := curve.xp_required(2)
	var kills := int(ceil(float(required) / float(xp_each)))
	assert_gt(kills, 1, "the test must cross the threshold with several kills")

	var all_events: Array[Dictionary] = []
	for i in range(kills):
		var enemy := sim.spawn_enemy("ash_stalker", Vector2i(2, 1))
		sim.apply_damage(player.id, enemy, 9999.0)
		all_events.append_array(sim.drain_events())

	var total_xp: int = kills * xp_each
	assert_eq(sim.experience.xp, total_xp, "every kill's XP accumulates")
	assert_eq(sim.experience.level, 2, "crossing the threshold raises the level")
	assert_eq(sim.killed_enemies, kills, "every kill is recorded")

	# Exactly the stats listed for level 2, by exactly the listed amounts.
	var gains := _expected_gain(2)
	assert_false(gains.is_empty(), "level 2 must list stat gains in the data")
	for field: String in STAT_FIELDS:
		var expected := _stat_value(base, field)
		if gains.has(field):
			expected += float(gains[field])
		assert_almost_eq(
			_stat_value(player.stats, field),
			expected,
			1e-6,
			"stat '%s' after level 2 (listed: %s)" % [field, str(gains.has(field))]
		)
	assert_almost_eq(player.hp, 100.0, 1e-6, "a level-up raises stats, current HP is untouched")

	# Exactly one level_up event, carrying the level, XP and applied gains.
	var ups := _level_up_events(all_events)
	assert_eq(ups.size(), 1, "one level_up event for one level gained")
	assert_eq(int(ups[0].get("entity", -1)), player.id, "the event names the player entity")
	assert_eq(int(ups[0].get("level", 0)), 2, "the event carries the new level")
	assert_eq(int(ups[0].get("xp", 0)), total_xp, "the event carries the accumulated XP")
	assert_eq(ups[0].get("gains", {}), gains, "the event carries exactly the applied gains")


func test_boss_kill_can_raise_several_levels_with_one_event_each() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var base := Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, base.duplicate())

	var progression := _raw_experience().get("progression", {}) as Dictionary
	var boss_xp: int = int((progression.get("enemy_xp", {}) as Dictionary).get("thornback_warden", 0))
	assert_gt(boss_xp, 0, "the boss must be worth XP in the data")

	var boss := sim.spawn_enemy("thornback_warden", Vector2i(2, 1))
	sim.apply_damage(player.id, boss, 99999.0)

	var ups := _level_up_events(sim.drain_events())
	assert_gte(ups.size(), 2, "one boss kill crosses several thresholds")
	var reached: Array[int] = []
	for up: Dictionary in ups:
		reached.append(int(up.get("level", 0)))
	assert_eq(reached[0], 2, "the first level_up is level 2")
	for i in range(1, reached.size()):
		assert_gt(reached[i], reached[i - 1], "levels ascend")
	var exp_after := Experience.new(_registry)
	exp_after.award_xp(boss_xp)
	assert_eq(sim.experience.level, exp_after.level, "the sim's level matches the curve for %d XP" % boss_xp)

	# Stats carry every crossed level's gains.
	var gains := _expected_gain(sim.experience.level)
	for field: String in STAT_FIELDS:
		var expected := _stat_value(base, field)
		if gains.has(field):
			expected += float(gains[field])
		assert_almost_eq(_stat_value(player.stats, field), expected, 1e-6, "stat '%s' after the boss kill" % field)


func test_level_5_caps_xp_and_level_up_events_stop() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var base := Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, base.duplicate())

	var progression := _raw_experience().get("progression", {}) as Dictionary
	var boss_xp: int = int((progression.get("enemy_xp", {}) as Dictionary).get("thornback_warden", 0))
	var max_level: int = int(progression.get("max_level", 1))
	assert_eq(max_level, 5, "the data caps at level 5")

	var total_ups := 0
	var kills := 0
	# Warden kills (120 XP each) climb the curve; the cap is reached inside
	# this loop and later kills must not level past it.
	while sim.experience.level < max_level:
		var boss := sim.spawn_enemy("thornback_warden", Vector2i(2, 1))
		sim.apply_damage(player.id, boss, 99999.0)
		total_ups += _level_up_events(sim.drain_events()).size()
		kills += 1
		assert_lt(kills, 10, "the cap must be reachable, the loop must end")
	assert_eq(sim.experience.level, max_level, "the player reached the cap")

	var xp_at_cap: int = sim.experience.xp
	var capped_stats := player.stats.duplicate()

	# More kills at the cap: XP accumulates, no level, no event, no stat raise.
	for i in range(2):
		var boss := sim.spawn_enemy("thornback_warden", Vector2i(2, 1))
		sim.apply_damage(player.id, boss, 99999.0)
		total_ups += _level_up_events(sim.drain_events()).size()

	assert_eq(sim.experience.level, max_level, "the level stays capped")
	assert_eq(sim.experience.xp, xp_at_cap + 2 * boss_xp, "XP keeps accumulating at the cap")
	assert_eq(total_ups, max_level - 1, "exactly one level_up per level 2..5, none past the cap")
	for field: String in STAT_FIELDS:
		assert_almost_eq(_stat_value(player.stats, field), _stat_value(capped_stats, field), 1e-6, "stat '%s' is frozen at the cap" % field)
	assert_eq(sim.killed_enemies, kills + 2, "kills at the cap still count")

	# The curve itself defines nothing past the cap.
	assert_eq(Experience.new(_registry).xp_required(max_level + 1), -1, "no threshold past the cap")


func test_experience_without_registry_data_is_inert() -> void:
	# A registry without the experience table (or no registry at all) must not
	# level anyone up or crash.
	var bare := DataRegistry.new()
	var bare_exp := Experience.new(bare)
	assert_eq(bare_exp.max_level(), 1, "no data means no levels past 1")
	assert_eq(bare_exp.enemy_xp("ash_stalker"), 0, "no data means no XP")
	assert_eq(bare_exp.award_xp(1000).size(), 0, "no data means no level-ups")
	var null_exp := Experience.new(null)
	assert_eq(null_exp.max_level(), 1)
	assert_eq(null_exp.award_xp(100).size(), 0)


func test_level_entry_missing_xp_required_is_undefined_not_free() -> void:
	var reg := DataRegistry.new()
	reg._tables["experience"] = {"progression": {"max_level": 3, "levels": {"2": {"stat_gains": {"atk": 1}}}}}
	var exp_missing := Experience.new(reg)
	assert_eq(exp_missing.xp_required(2), -1, "a missing xp_required is undefined")
	assert_eq(exp_missing.award_xp(10).size(), 0, "a missing threshold never grants an instant level-up")


# --- progression carries across a door zone -----------------------------------------

func _floor_zone() -> Zone:
	var rows: Array[String] = []
	for _y in range(ZONE_SIZE):
		rows.append(".".repeat(ZONE_SIZE))
	return Zone.load_from_strings("\n".join(rows), {
		"legend": {".": {"type": "floor", "walkable": true}},
		"entry": [1, 1],
	}, "chunk.map", "chunk.json")


func _load_chunk_zone(_chunk_id: String) -> Zone:
	return _floor_zone()


func _load_travel_zone(stem: String) -> Zone:
	if stem == DUNGEON_STEM:
		return _floor_zone()
	return null


func _make_map() -> WorldMap:
	var map := WorldMap.load_from_dict({
		"chunk_size": [CHUNK_SIZE, CHUNK_SIZE],
		"load_radius": 1,
		"chunks": [
			{"id": TOWN_CHUNK, "grid": [0, 0], "zone": "test_floor", "kind": "plains"},
		],
		"transitions": [
			{
				"id": "dungeon_door",
				"kind": "door",
				"from": {"chunk": TOWN_CHUNK, "tile": [DOOR_TILE.x, DOOR_TILE.y]},
				"to": {"zone": DUNGEON_STEM, "tile": [DOOR_SPAWN.x, DOOR_SPAWN.y]},
				"return": {
					"tile": [DOOR_RETURN.x, DOOR_RETURN.y],
					"chunk": TOWN_CHUNK,
					"to_tile": [DOOR_RETURN_TO.x, DOOR_RETURN_TO.y],
				},
			},
		],
	})
	assert_true(map.is_valid(), "test world must be valid: %s" % str(map.errors))
	return map


func _make_session() -> GameSession:
	var chunked := ChunkedWorld.new(_make_map(), Callable(self, "_load_chunk_zone"), TOWN_CHUNK)
	assert_true(chunked.is_valid(), "chunked world must load: %s" % str(chunked.errors))
	var chunked_zone := ChunkedZone.new(chunked)
	var session := GameSession.new(chunked_zone, _registry, null, null, null, "floor1")
	session.zone_loader = Callable(self, "_load_travel_zone")
	session.spawn_player(Vector2i(1, 1))
	assert_not_null(session.player, "the player must spawn in the town chunk")
	return session


func test_xp_level_and_kills_carry_across_a_door_zone() -> void:
	var session := _make_session()
	var progression := _raw_experience().get("progression", {}) as Dictionary
	var stalker_xp: int = int((progression.get("enemy_xp", {}) as Dictionary).get("ash_stalker", 0))
	var bat_xp: int = int((progression.get("enemy_xp", {}) as Dictionary).get("cinder_bat", 0))

	# Kill on the chunked floor.
	var floor_enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 4))
	session.world.apply_damage(session.player.id, floor_enemy, 9999.0)
	var floor_experience: Experience = session.world.experience
	assert_eq(floor_experience.xp, stalker_xp, "the floor kill awarded XP")
	assert_eq(session.world.killed_enemies, 1)

	# Enter the door's zone.
	session.update_chunks(DOOR_TILE)
	session.player.pos = WorldSim.tile_center(DOOR_TILE)
	var enter := session.check_world_travel(session.player.id)
	assert_true(bool(enter.get("ok", false)), "the door must open: %s" % str(enter))
	assert_eq(str(enter.get("mode", "")), "zone", "the session switched into the door zone")
	assert_eq(session.world.experience.xp, stalker_xp, "XP carries into the door zone")
	assert_eq(session.world.experience.level, 1, "the level carries into the door zone")
	assert_eq(session.world.killed_enemies, 1, "the kill count carries into the door zone")
	assert_eq(session.world.experience, floor_experience, "the progression object is shared, not rebuilt")

	# Kill inside the door zone, then return through the door's link.
	var zone_enemy := session.world.spawn_enemy("cinder_bat", Vector2i(6, 6))
	session.world.apply_damage(session.player.id, zone_enemy, 9999.0)
	assert_eq(session.world.experience.xp, stalker_xp + bat_xp, "the zone kill awarded its XP")

	session.player.pos = WorldSim.tile_center(DOOR_RETURN)
	var leave := session.check_world_travel(session.player.id)
	assert_true(bool(leave.get("ok", false)), "the return link must open: %s" % str(leave))
	assert_eq(session.world.experience.xp, stalker_xp + bat_xp, "XP carries back to the floor")
	assert_eq(session.world.killed_enemies, 2, "the kill count carries back to the floor")
