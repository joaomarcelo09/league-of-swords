extends GutTest

const MAP := "################################\n#..............................#\n################################\n"
const LEGEND := {
	"#": {"type": "wall", "walkable": false},
	".": {"type": "floor", "walkable": true},
}
const BOSS_ID := "test_warden"
const DT := 1.0 / 30.0

var _registry: DataRegistry = null
var _zone: Zone = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")
	_zone = Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [30, 1],
		"spawns": [
			{"id": "grunt", "enemy": "ash_stalker", "tile": [3, 1], "respawn_s": 1.0},
			{"id": BOSS_ID, "enemy": "thornback_warden", "tile": [8, 1], "boss": true, "respawn_s": 1.0},
		],
	})
	assert_true(_zone.is_valid(), str(_zone.errors))


func _run(sim: WorldSim, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		sim.step(DT)


func test_boss_never_respawns_even_with_respawn_s() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player(Vector2i(30, 1))
	var spawned := session.spawn_enemies()
	var boss: Entity = null
	var grunt: Entity = null
	for e: Entity in spawned:
		if e.is_boss:
			boss = e
		else:
			grunt = e
	assert_not_null(boss)
	assert_not_null(grunt)
	session.world.apply_damage(player.id, boss, 100000.0)
	session.world.apply_damage(player.id, grunt, 100000.0)
	_run(session.world, 10.0)
	assert_true(boss.dead, "boss stays dead")
	assert_false(grunt.dead, "normal enemy respawned in the same run")


func test_enemy_flagged_boss_never_respawns() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var player := sim.spawn("player", Vector2i(30, 1), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	var grunt: Entity = sim.spawn_zone_enemies()[0]
	grunt.is_boss = true
	sim.apply_damage(player.id, grunt, 100000.0)
	_run(sim, 10.0)
	assert_true(grunt.dead)


func test_session_links_bosses_defeated_to_world_state() -> void:
	var ws := WorldState.new()
	var session := GameSession.new(_zone, _registry, null, null, null, "", ws)
	var player := session.spawn_player(Vector2i(30, 1))
	var boss: Entity = null
	for e: Entity in session.spawn_enemies():
		if e.is_boss:
			boss = e
	session.world.apply_damage(player.id, boss, 100000.0)
	assert_true(ws.bosses_defeated.has(BOSS_ID), "kill recorded straight into WorldState")


func test_defeated_boss_from_world_state_is_not_spawned() -> void:
	var ws := WorldState.new()
	ws.bosses_defeated.append(BOSS_ID)
	var session := GameSession.new(_zone, _registry, null, null, null, "", ws)
	session.spawn_player(Vector2i(30, 1))
	for e: Entity in session.spawn_enemies():
		assert_false(e.is_boss)
	assert_true(session.world.is_boss_defeated(BOSS_ID))


func test_view_no_longer_wires_bosses_by_hand() -> void:
	var src := FileAccess.get_file_as_string("res://src/view/main.gd")
	assert_eq(src.find("set_bosses_defeated"), -1)
