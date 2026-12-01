extends GutTest

# Open hall 32x3. Boss spawn at (8,1), grunt spawn at (3,1); player far away.
const MAP := "################################\n#..............................#\n################################\n"
const LEGEND := {
	"#": {"type": "wall", "walkable": false},
	".": {"type": "floor", "walkable": true},
}
const BOSS_ID := "test_warden"
const GRUNT_ID := "grunt"
const RESPAWN_S := 2.0
const DT := 1.0 / 30.0
const TEST_ROOT := "user://test_respawn_save"
const SLOT := "slot"

# Chunk streaming fixture (3 chunks of 4x4 in a row).
const CHUNK_SIZE := 4
const OPEN_MAP := "....\n....\n....\n...."
const CHUNK_LEGEND := {".": {"type": "floor", "walkable": true}}

var _registry: DataRegistry = null
var _item_db: ItemDB = null
var _store: SaveStore = null
var _zone: Zone = null
var _chunk_zones: Dictionary = {}


func before_each() -> void:
	_clean_dir(TEST_ROOT)
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")
	_item_db = ItemDB.new(_registry)
	_store = SaveStore.new(TEST_ROOT, _item_db)
	_zone = Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [30, 1],
		"spawns": [
			{"id": GRUNT_ID, "enemy": "ash_stalker", "tile": [3, 1], "respawn_s": RESPAWN_S},
			{"id": BOSS_ID, "enemy": "thornback_warden", "tile": [8, 1], "boss": true, "respawn_s": 1.0},
		],
	})
	assert_true(_zone.is_valid(), str(_zone.errors))


func after_each() -> void:
	_clean_dir(TEST_ROOT)


func after_all() -> void:
	_clean_dir(TEST_ROOT)


func _clean_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	if dir != null:
		dir.list_dir_begin()
		var file_name := dir.get_next()
		while not file_name.is_empty():
			var full_sub := path.path_join(file_name)
			if dir.current_is_dir():
				if file_name != "." and file_name != "..":
					_clean_dir(full_sub)
			else:
				DirAccess.remove_absolute(full_sub)
			file_name = dir.get_next()
		dir.list_dir_end()
	DirAccess.remove_absolute(path)


func _new_world_state() -> WorldState:
	var ws := WorldState.new()
	ws.inventory = Inventory.new(_item_db)
	return ws


## Writes the world state to disk and reads it back, like a save and reload.
func _save_and_reload(ws: WorldState) -> WorldState:
	var saved := _store.save_world(SLOT, ws)
	assert_true(saved.get("ok", false), str(saved.get("error", "")))
	var loaded := _store.load_world(SLOT)
	assert_true(loaded.get("ok", false), str(loaded.get("error", "")))
	return loaded.get("value")


func _start(ws: WorldState) -> Dictionary:
	var session := GameSession.new(_zone, _registry, null, null, null, "", ws)
	var player := session.spawn_player(Vector2i(30, 1))
	var boss: Entity = null
	var grunt: Entity = null
	for e: Entity in session.spawn_enemies():
		if e.is_boss:
			boss = e
		else:
			grunt = e
	return {"session": session, "player": player, "boss": boss, "grunt": grunt}


func _run(sim: WorldSim, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		sim.step(DT)


func test_defeated_boss_is_not_back_after_save_and_reload() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	var session: GameSession = first["session"]
	session.world.apply_damage((first["player"] as Entity).id, first["boss"], 100000.0)
	_run(session.world, 5.0)

	var reloaded := _save_and_reload(ws)
	assert_true(reloaded.bosses_defeated.has(BOSS_ID))
	var second := _start(reloaded)
	assert_null(second["boss"], "a defeated boss is not spawned after reload")
	assert_not_null(second["grunt"], "normal enemies still spawn")
	assert_true((second["session"] as GameSession).world.is_boss_defeated(BOSS_ID))
	_run((second["session"] as GameSession).world, 10.0)
	for e: Entity in (second["session"] as GameSession).world.entities.values():
		assert_false(e.is_boss, "the boss never comes back later either")


func test_killed_enemy_stays_dead_after_reload_then_respawns_after_remaining_delay() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	var world1: WorldSim = (first["session"] as GameSession).world
	world1.apply_damage((first["player"] as Entity).id, first["grunt"], 100000.0)
	_run(world1, 0.5)
	assert_true((first["grunt"] as Entity).dead)

	var reloaded := _save_and_reload(ws)
	var second := _start(reloaded)
	var world2: WorldSim = (second["session"] as GameSession).world
	var grunt: Entity = second["grunt"]
	assert_true(grunt.dead, "no free refresh: dead right after reload")
	assert_lte(grunt.hp, 0.0)

	_run(world2, 1.0)
	assert_true(grunt.dead, "0.5s elapsed before the save counts: 1.5s total, still dead")
	_run(world2, 0.6)
	assert_false(grunt.dead, "respawns after the remaining delay, not a restarted one")
	assert_eq(grunt.pos, grunt.spawn_pos)
	assert_gt(grunt.hp, 0.0)
	assert_false(reloaded.respawn_timers.has("floor1:%s" % GRUNT_ID), "the timer is consumed on respawn")


func test_reload_after_timer_ran_out_does_not_respawn_instantly_in_sight_of_player() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	var world1: WorldSim = (first["session"] as GameSession).world
	world1.apply_damage((first["player"] as Entity).id, first["grunt"], 100000.0)
	# The player stands inside the sight radius (away from the boss), so the due timer waits at zero.
	(first["player"] as Entity).pos = Vector2(1.5, 1.5)
	_run(world1, RESPAWN_S + 1.0)
	assert_true((first["grunt"] as Entity).dead)

	var reloaded := _save_and_reload(ws)
	var second := _start(reloaded)
	var world2: WorldSim = (second["session"] as GameSession).world
	var grunt: Entity = second["grunt"]
	assert_true(grunt.dead)
	(second["player"] as Entity).pos = Vector2(1.5, 1.5)
	_run(world2, 1.0)
	assert_true(grunt.dead, "still waiting while the player watches the spawn point")
	(second["player"] as Entity).pos = Vector2(30.5, 1.5)
	_run(world2, 0.2)
	assert_false(grunt.dead)


func test_dead_player_does_not_block_respawn() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	var world1: WorldSim = (first["session"] as GameSession).world
	var player: Entity = first["player"]
	world1.apply_damage(player.id, first["grunt"], 100000.0)
	player.pos = Vector2(3.5, 1.5)
	player.dead = true
	_run(world1, RESPAWN_S + 0.5)
	assert_false((first["grunt"] as Entity).dead, "a dead player does not watch the spawn point")


func test_live_enemy_is_unchanged_by_save_and_reload() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	var world1: WorldSim = (first["session"] as GameSession).world
	_run(world1, 1.0)
	var before: Entity = first["grunt"]
	assert_false(before.dead)
	assert_true(ws.respawn_timers.is_empty(), "nothing pending while every enemy lives")

	var reloaded := _save_and_reload(ws)
	assert_true(reloaded.respawn_timers.is_empty())
	var second := _start(reloaded)
	var world2: WorldSim = (second["session"] as GameSession).world
	var after: Entity = second["grunt"]
	assert_false(after.dead)
	assert_eq(after.hp, before.hp)
	assert_eq(after.pos, before.spawn_pos)
	assert_eq(after.state, "idle")
	for ev: Dictionary in world2.drain_events():
		assert_ne(ev.get("type"), "enemy_respawned", "a reload is not a respawn")


func test_pending_timer_round_trips_in_world_state() -> void:
	var ws := _new_world_state()
	ws.respawn_timers["floor1_x0_y0:grunt"] = 12.5
	var reloaded := _save_and_reload(ws)
	assert_eq(reloaded.respawn_timers, {"floor1_x0_y0:grunt": 12.5})
	assert_true(reloaded.equals(ws))


func test_old_save_without_respawn_timers_still_loads() -> void:
	var ws := _new_world_state()
	var dict := ws.to_dict()
	dict.erase("respawn_timers")
	var loaded := WorldState.from_dict(dict, _item_db)
	assert_not_null(loaded, WorldState.last_error)
	assert_true(loaded.respawn_timers.is_empty())

	dict["respawn_timers"] = "garbage"
	assert_true(WorldState.from_dict(dict, _item_db).respawn_timers.is_empty())

	dict["respawn_timers"] = {"ok": 3, "neg": -4.0, "bad": "x", "inf": INF}
	var cleaned := WorldState.from_dict(dict, _item_db).respawn_timers
	assert_eq(cleaned, {"ok": 3.0, "neg": 0.0})


func test_session_shares_timers_with_world_state() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	(first["session"] as GameSession).world.apply_damage((first["player"] as Entity).id, first["grunt"], 100000.0)
	assert_eq(ws.respawn_timers.size(), 1, "the kill is recorded straight into WorldState")
	assert_almost_eq(float(ws.respawn_timers.values()[0]), RESPAWN_S, 1e-6)
	assert_eq(ws.respawn_timers.keys()[0], "floor1:%s" % GRUNT_ID)


func test_timer_survives_a_door_zone_world_switch() -> void:
	var ws := _new_world_state()
	var first := _start(ws)
	var session: GameSession = first["session"]
	session.world.apply_damage((first["player"] as Entity).id, first["grunt"], 100000.0)
	_run(session.world, 0.5)

	# A zone switch builds a new WorldSim; the pending timer must carry over.
	session._spawn_in_zone(_zone, Vector2i(30, 1), "floor1")
	var grunt: Entity = null
	for e: Entity in session.world.spawn_zone_enemies():
		if not e.is_boss:
			grunt = e
	assert_not_null(grunt)
	assert_true(grunt.dead, "the new world does not refresh the dead enemy")
	_run(session.world, 1.6)
	assert_false(grunt.dead, "remaining delay, not a restarted one")


func _load_chunk_zone(chunk_id: String) -> Zone:
	var chunk_zone: Zone = _chunk_zones.get(chunk_id, null)
	return chunk_zone


func test_chunk_unload_and_reload_does_not_refresh_dead_enemy() -> void:
	_chunk_zones.clear()
	_chunk_zones["a"] = Zone.load_from_strings(OPEN_MAP, {
		"legend": CHUNK_LEGEND, "entry": [0, 0],
		"spawns": [{"id": "bat", "enemy": "cinder_bat", "tile": [1, 0], "respawn_s": RESPAWN_S}],
	}, "chunk.map", "chunk.json")
	_chunk_zones["b"] = Zone.load_from_strings(OPEN_MAP, {"legend": CHUNK_LEGEND, "entry": [0, 0]}, "chunk.map", "chunk.json")
	_chunk_zones["c"] = Zone.load_from_strings(OPEN_MAP, {"legend": CHUNK_LEGEND, "entry": [0, 0]}, "chunk.map", "chunk.json")
	var map := WorldMap.load_from_dict({
		"chunk_size": [CHUNK_SIZE, CHUNK_SIZE],
		"load_radius": 1,
		"chunks": [
			{"id": "a", "grid": [0, 0], "zone": "a", "kind": "plains"},
			{"id": "b", "grid": [1, 0], "zone": "b", "kind": "plains"},
			{"id": "c", "grid": [2, 0], "zone": "c", "kind": "plains"},
		],
	})
	assert_true(map.is_valid(), str(map.errors))
	var world := ChunkedWorld.new(map, Callable(self, "_load_chunk_zone"), "a")
	var sim := WorldSim.new(ChunkedZone.new(world), _registry)
	var player := sim.spawn("player", Vector2i(0, 0), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	sim.spawn_zone_enemies()
	var bat := _first_enemy(sim)
	assert_not_null(bat)
	sim.apply_damage(player.id, bat, 100000.0)

	sim.update_chunks(Vector2i(9, 0))
	assert_null(_first_enemy(sim), "chunk a is unloaded")
	sim.update_chunks(Vector2i(1, 0))
	var again := _first_enemy(sim)
	assert_not_null(again)
	assert_true(again.dead, "reloading the chunk does not give a free refresh")
	player.pos = Vector2(30.5, 30.5)
	_run(sim, RESPAWN_S + 0.5)
	assert_false(again.dead, "it respawns once its timer has run out")


func _first_enemy(sim: WorldSim) -> Entity:
	for e: Entity in sim.entities.values():
		if e.kind == "enemy":
			return e
	return null
