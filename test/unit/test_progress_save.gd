extends GutTest

## Milestone 3, spec item 6: XP, level and current HP are saved and restored, so
## a reload no longer fully heals the player or stacks level-up gains. Older
## saves (no HP, or hand-written without progress) still load with defaults.

const DATA_DIR := "res://data"
const ZONE_MAP_PATH := "res://data/zones/floor1/test_small.map"
const ZONE_JSON_PATH := "res://data/zones/floor1/test_small.json"

var _registry: DataRegistry = null
var _zone: Zone = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(ZONE_MAP_PATH, ZONE_JSON_PATH)


# --- helpers -------------------------------------------------------------------------

func _base_stats() -> Stats:
	return Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)


func _new_session(character: CharacterState = null) -> GameSession:
	var session := GameSession.new(_zone, _registry)
	session.spawn_player(Vector2i(1, 1), 4.0)
	if character != null:
		session.restore_character(character)
	else:
		session.player.stats = _base_stats()
		session.player.hp = session.player.stats.max_hp
	return session


func _character(stats: Stats) -> CharacterState:
	var cs := CharacterState.new()
	cs.id = "hero_test"
	cs.name = "Hero"
	cs.zone = "floor1"
	cs.stats = stats
	return cs


## Writes the live session into a character state and round-trips it through
## JSON text, exactly like a save file on disk.
func _save_and_reload(session: GameSession) -> CharacterState:
	var cs := _character(_base_stats())
	cs.capture_progress(session.world.experience, session.player)
	var text := JSON.stringify(cs.to_dict())
	var parsed: Variant = JSON.parse_string(text)
	assert_true(parsed is Dictionary, "saved character must parse back")
	var loaded := CharacterState.from_dict(parsed as Dictionary)
	assert_not_null(loaded, "saved character must load: %s" % CharacterState.last_error)
	return loaded


func _kill(session: GameSession, kills: int) -> void:
	for i in range(kills):
		var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(2, 1))
		session.world.apply_damage(session.player.id, enemy, 9999.0)
	session.world.drain_events()


func _old_save_dict() -> Dictionary:
	return {
		"version": 1,
		"id": "hero_old",
		"status": "alive",
		"name": "Old",
		"appearance": {},
		"level": 1,
		"xp": 0,
		"stats": {
			"max_hp": 100.0,
			"atk": 10.0,
			"defense": 5.0,
			"attack_range": 1.5,
			"attack_interval": 1.0,
			"weapon_damage": 8.0
		},
		"zone": "floor1",
		"position": [1.0, 1.0],
	}


# --- XP and level ---------------------------------------------------------------------

func test_xp_and_level_round_trip() -> void:
	var session := _new_session()
	var curve := Experience.new(_registry)
	var kills := int(ceil(float(curve.xp_required(2)) / float(curve.enemy_xp("ash_stalker")))) + 1
	_kill(session, kills)
	var level := session.world.experience.level
	var xp := session.world.experience.xp
	assert_eq(level, 2, "precondition: the player reached level 2")

	var loaded := _save_and_reload(session)
	assert_eq(loaded.level, level, "level is written to the save")
	assert_eq(loaded.xp, xp, "XP is written to the save")

	var reloaded := _new_session(loaded)
	assert_eq(reloaded.world.experience.level, level, "the session continues at the saved level")
	assert_eq(reloaded.world.experience.xp, xp, "the session continues with the saved XP")


func test_reload_does_not_stack_level_gains() -> void:
	var session := _new_session()
	var curve := Experience.new(_registry)
	var per_kill := curve.enemy_xp("ash_stalker")
	_kill(session, int(ceil(float(curve.xp_required(2)) / float(per_kill))))
	var gains2 := curve.stat_gains(2)
	var max_hp_l2: float = 100.0 + float(gains2.get("max_hp", 0.0))
	assert_almost_eq(session.player.stats.max_hp, max_hp_l2, 1e-6, "level 2 raised max HP once")

	var reloaded := _new_session(_save_and_reload(session))
	assert_almost_eq(reloaded.player.stats.max_hp, max_hp_l2, 1e-6, "reload keeps the level 2 stats")

	# Keep killing past the level 2 threshold again: no second level 2 gain.
	_kill(reloaded, 1)
	assert_eq(reloaded.world.experience.level, 2, "still level 2 after one more kill")
	assert_almost_eq(reloaded.player.stats.max_hp, max_hp_l2, 1e-6, "no duplicate level 2 gain after reload")

	# Reaching level 3 applies exactly the level 3 gains on top.
	var need := curve.xp_required(3) - reloaded.world.experience.xp
	_kill(reloaded, int(ceil(float(need) / float(per_kill))))
	assert_eq(reloaded.world.experience.level, 3, "level 3 is reached after reload")
	var expected: float = max_hp_l2 + float(curve.stat_gains(3).get("max_hp", 0.0))
	assert_almost_eq(reloaded.player.stats.max_hp, expected, 1e-6, "only the level 3 gain is added")


func test_capture_updates_the_stale_character_level() -> void:
	var session := _new_session()
	var cs := _character(_base_stats())
	assert_eq(cs.level, 1)
	var curve := Experience.new(_registry)
	_kill(session, int(ceil(float(curve.xp_required(2)) / float(curve.enemy_xp("ash_stalker")))))
	cs.capture_progress(session.world.experience, session.player)
	assert_eq(cs.level, 2, "the character state level follows the simulation")
	assert_eq(cs.xp, session.world.experience.xp)


func test_progress_survives_a_zone_switch_session() -> void:
	var session := _new_session()
	var curve := Experience.new(_registry)
	_kill(session, int(ceil(float(curve.xp_required(2)) / float(curve.enemy_xp("ash_stalker")))))
	session.player.hp = 40.0
	session._spawn_in_zone(_zone, Vector2i(1, 1), "floor1")
	assert_eq(session.world.experience.level, 2, "level is carried across a zone switch")
	assert_almost_eq(session.player.hp, 40.0, 1e-6, "partial HP is carried across a zone switch")


# --- current HP -----------------------------------------------------------------------

func test_partial_hp_round_trips() -> void:
	var session := _new_session()
	session.player.hp = 37.5
	var loaded := _save_and_reload(session)
	assert_almost_eq(loaded.hp, 37.5, 1e-6, "HP is written to the save")

	var reloaded := _new_session(loaded)
	assert_almost_eq(reloaded.player.hp, 37.5, 1e-6, "the reload no longer fully heals")
	assert_false(reloaded.player.dead, "a wounded player is alive")


func test_hp_is_clamped_to_max_hp() -> void:
	var cs := _character(_base_stats())
	cs.hp = 9999.0
	var session := _new_session(cs)
	assert_almost_eq(session.player.hp, 100.0, 1e-6, "HP never exceeds max HP")


func test_old_save_without_hp_loads_as_full_hp() -> void:
	var data := _old_save_dict()
	assert_false(data.has("hp"), "precondition: the old save has no HP value")
	var loaded := CharacterState.from_dict(data)
	assert_not_null(loaded, "an old save must still load: %s" % CharacterState.last_error)
	assert_lt(loaded.hp, 0.0, "a missing HP value stays unrecorded")
	assert_false(loaded.to_dict().has("hp"), "an unrecorded HP is not invented on write")

	var session := _new_session(loaded)
	assert_almost_eq(session.player.hp, 100.0, 1e-6, "a missing HP value loads as full HP")
	assert_almost_eq(session.player.stats.max_hp, 100.0, 1e-6, "the saved stats load as before")


func test_old_save_without_progress_loads_at_level_one() -> void:
	var loaded := CharacterState.from_dict(_old_save_dict())
	var session := _new_session(loaded)
	assert_eq(session.world.experience.level, 1, "level 1 by default")
	assert_eq(session.world.experience.xp, 0, "0 XP by default")
	assert_almost_eq(session.player.stats.atk, 10.0, 1e-6, "saved stats are untouched")


func test_invalid_hp_is_rejected() -> void:
	var data := _old_save_dict()
	data["hp"] = -5.0
	assert_null(CharacterState.from_dict(data), "a negative HP is invalid")
	data["hp"] = "full"
	assert_null(CharacterState.from_dict(data), "a non-numeric HP is invalid")
