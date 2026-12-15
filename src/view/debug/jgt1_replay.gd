extends RefCounted

const CHUNK := "floor1_x6_y2"
const SIZE := Vector2i(1280, 720)
const TILE_PX := 32
const DIRECTIONS := {
	"south": Vector2.DOWN, "north": Vector2.UP, "east": Vector2.RIGHT, "west": Vector2.LEFT,
}
const BASELINE_DIRECTIONS := {"south": "down", "north": "up", "east": "right", "west": "left"}
const CONTACT_POSITION := Vector2(10.25, 16.5)
const ENEMY_DISTANCE := 1.25
const WALK_START := 2
const WALK_END := 26
const SWING_START := 30
const LAST_TICK := 53

var tick_hz: int
var walk_speed: float
var strike_time: float
var attack_time: float
var recovery_time: float
var contact_tick: int
var recovery_tick: int
var settled_tick: int
var warning_ticks: int


func _init(registry: DataRegistry) -> void:
	tick_hz = int(registry.get_balance("sim.tick_hz"))
	walk_speed = float(registry.get_balance("player.move_speed_tiles_per_s"))
	strike_time = float(registry.get_balance("combat.player_swing.strike_s"))
	attack_time = float(registry.get_balance("combat.player_swing.attack_s"))
	recovery_time = float(registry.get_balance("combat.player_swing.recovery_s"))
	contact_tick = SWING_START + ceili(strike_time * tick_hz)
	recovery_tick = SWING_START + ceili(attack_time * tick_hz)
	settled_tick = SWING_START + ceili((attack_time + recovery_time) * tick_hz)
	warning_ticks = roundi(float(registry.get_entry("enemies", "ash_stalker")["windup_s"]) * tick_hz)


func sample(facing: String, tick: int) -> Dictionary:
	var direction: Vector2 = DIRECTIONS[facing]
	var walked := clampi(tick - WALK_START + 1, 0, WALK_END - WALK_START)
	var remaining := WALK_END - WALK_START - walked
	var player := CONTACT_POSITION - direction * (float(remaining) * walk_speed / tick_hz)
	var action := "idle"
	var frame := int(floor(float(tick) / tick_hz / 0.24)) % 5
	if tick >= WALK_START and tick < WALK_END:
		action = "walk"
		frame = int(floor(fposmod(float(walked) * walk_speed / tick_hz, 3.2) / 0.4)) % 8
	elif tick >= SWING_START and tick < recovery_tick:
		action = "attack"
		frame = mini(floori(float(tick - SWING_START) / tick_hz / (attack_time / 6.0)), 5)
	elif tick >= recovery_tick and tick < settled_tick:
		action = "recovery"
		var elapsed := float(tick - SWING_START) / tick_hz - attack_time
		frame = mini(floori(elapsed / (recovery_time / 3.0)), 2)
	var warning_start := 14 if tick < contact_tick - 2 else contact_tick - 2
	var warning_age := tick - warning_start
	return {
		"player": player,
		"enemy": CONTACT_POSITION + direction * ENEMY_DISTANCE,
		"direction": direction,
		"action": action,
		"frame": frame,
		"warning": warning_age >= 0 and warning_age < warning_ticks,
		"warning_progress": clampf(float(warning_age) / warning_ticks, 0.0, 1.0),
	}


func stills() -> Dictionary:
	return {
		"idle": 27,
		"walk": 16,
		"contact": contact_tick,
		"recovery": recovery_tick + 1,
		"settled": settled_tick,
	}
