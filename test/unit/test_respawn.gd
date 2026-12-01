extends GutTest

# Open hall 32x3. Enemy spawn at (3,1); player starts far away.
const MAP := "################################\n#..............................#\n################################\n"
const LEGEND := {
	"#": {"type": "wall", "walkable": false},
	".": {"type": "floor", "walkable": true},
}
const RESPAWN_S := 2.0
const DT := 1.0 / 30.0

var _registry: DataRegistry = null
var _sim: WorldSim = null
var _player: Entity = null
var _enemy: Entity = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")
	var zone := Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [30, 1],
		"spawns": [{"id": "grunt", "enemy": "ash_stalker", "tile": [3, 1], "respawn_s": RESPAWN_S}],
	})
	assert_true(zone.is_valid(), str(zone.errors))
	_sim = WorldSim.new(zone, _registry)
	_player = _sim.spawn("player", Vector2i(30, 1), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	_enemy = _sim.spawn_zone_enemies()[0]


func _kill_enemy() -> void:
	_sim.apply_damage(_player.id, _enemy, 100000.0)
	assert_true(_enemy.dead)


func _run(seconds: float) -> void:
	var n := int(round(seconds / DT))
	for i in n:
		_sim.step(DT)


func test_respawn_delay_comes_from_spawn_data() -> void:
	assert_eq(_enemy.respawn_s, RESPAWN_S)
	assert_false(_enemy.is_boss)


func test_killed_enemy_respawns_at_spawn_point_after_respawn_s() -> void:
	_enemy.pos = Vector2(10.5, 1.5)
	_kill_enemy()
	_sim.drain_events()
	_run(RESPAWN_S - 0.5)
	assert_true(_enemy.dead, "still dead before respawn_s elapsed")
	_run(1.0)
	assert_false(_enemy.dead, "alive after respawn_s elapsed")
	assert_eq(_enemy.pos, _enemy.spawn_pos)
	assert_eq(_enemy.tile(), Vector2i(3, 1))
	assert_gt(_enemy.hp, 0.0)
	assert_eq(_enemy.state, "idle")
	var respawned := 0
	for ev: Dictionary in _sim.drain_events():
		if ev.get("type") == "enemy_respawned":
			respawned += 1
			assert_eq(ev["entity"], _enemy.id)
	assert_eq(respawned, 1)


func test_enemy_can_die_and_respawn_again() -> void:
	_kill_enemy()
	_run(RESPAWN_S + 0.5)
	assert_false(_enemy.dead)
	_kill_enemy()
	_run(RESPAWN_S + 0.5)
	assert_false(_enemy.dead)
