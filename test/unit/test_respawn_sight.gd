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


func test_sight_radius_is_data_driven() -> void:
	assert_gt(_sim.respawn_sight_radius(), 0.0)


func test_respawn_waits_while_player_inside_radius() -> void:
	# Distance 7 tiles: inside the sight radius (8) but outside aggro (5).
	_player.pos = Vector2(10.5, 1.5)
	assert_lt(_player.pos.distance_to(_enemy.spawn_pos), _sim.respawn_sight_radius())
	_kill_enemy()
	_run(RESPAWN_S + 5.0)
	assert_true(_enemy.dead, "no respawn while the player watches the spawn point")


func test_respawn_happens_once_player_leaves_radius() -> void:
	_player.pos = Vector2(10.5, 1.5)
	_kill_enemy()
	_run(RESPAWN_S + 1.0)
	assert_true(_enemy.dead)
	_player.pos = Vector2(30.5, 1.5)
	_run(0.2)
	assert_false(_enemy.dead, "respawns after the player leaves")
	assert_eq(_enemy.pos, _enemy.spawn_pos)


func test_respawn_not_early_when_player_leaves_before_timer_ends() -> void:
	_player.pos = Vector2(10.5, 1.5)
	_kill_enemy()
	_run(0.5)
	_player.pos = Vector2(30.5, 1.5)
	_run(0.5)
	assert_true(_enemy.dead, "timer still counts from the death")
	_run(RESPAWN_S)
	assert_false(_enemy.dead)
