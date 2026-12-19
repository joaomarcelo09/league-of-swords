extends GutTest

var _registry: DataRegistry = null
var _zone: Zone = null


class CustomUnhandledCommand extends Commands.Command:
	func _init(p_entity_id: int = 0) -> void:
		entity_id = p_entity_id
		type = "custom_unhandled"


class SpyZone extends Zone:
	var base_zone: Zone = null
	var find_path_calls: int = 0
	var unreachable_target: bool = false

	func _init(p_base: Zone) -> void:
		base_zone = p_base
		width = p_base.width
		height = p_base.height
		entry = p_base.entry

	func is_valid() -> bool:
		return base_zone.is_valid()

	func is_in_bounds(t: Vector2i) -> bool:
		return base_zone.is_in_bounds(t)

	func is_walkable(t: Vector2i) -> bool:
		return base_zone.is_walkable(t)

	func find_path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
		find_path_calls += 1
		if unreachable_target:
			var empty_path: Array[Vector2i] = []
			return empty_path
		return base_zone.find_path(a, b)

	func nearest_reachable(from: Vector2i, target: Vector2i) -> Vector2i:
		if unreachable_target:
			return Vector2i(-1, -1)
		return base_zone.nearest_reachable(from, target)


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")
	_zone = Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")


func test_stats_creation_and_from_dict() -> void:
	var dict: Dictionary = {
		"max_hp": 120.0,
		"atk": 15.0,
		"defense": 3.0,
		"attack_range": 1.5,
		"attack_interval": 0.8,
		"weapon_damage": 7.0,
	}
	var s := Stats.from_dict(dict)
	assert_eq(s.max_hp, 120.0)
	assert_eq(s.atk, 15.0)
	assert_eq(s.defense, 3.0)
	assert_eq(s.attack_range, 1.5)
	assert_eq(s.attack_interval, 0.8)
	assert_eq(s.weapon_damage, 7.0)

	var dup := s.duplicate()
	assert_eq(dup.max_hp, 120.0)
	assert_eq(dup.weapon_damage, 7.0)


func test_target_out_of_range_approaches_and_hits_on_expected_arrival() -> void:
	# Acceptance criterion 1:
	# Target out of range: attacker approaches, then hits; first hit tick matches expected arrival.
	var sim := WorldSim.new(_zone, _registry)
	var attacker_stats := Stats.new(100.0, 10.0, 2.0, 1.0, 1.0, 5.0)
	var target_stats := Stats.new(500.0, 0.0, 0.0, 1.0, 1.0, 0.0)

	var attacker_speed := 4.0
	var attacker := sim.spawn("enemy", Vector2i(1, 1), attacker_speed, 100.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(4, 1), 0.0, 500.0, target_stats)

	var tick_length := sim.tick_length
	var start_pos := attacker.pos # (1.5, 1.5)
	var target_pos := target.pos # (4.5, 1.5)
	var total_dist := start_pos.distance_to(target_pos) # 3.0
	var dist_to_travel := total_dist - attacker_stats.attack_range # 2.0
	var expected_ticks := int(ceil(dist_to_travel / (attacker_speed * tick_length))) # 15 ticks

	sim.submit(Commands.attack_target(attacker.id, target.id))

	# Advance until 1 tick before expected arrival
	for tick in range(expected_ticks - 1):
		sim.step(tick_length)
		assert_eq(sim.drain_events().size(), 0, "No damage events before arrival at tick %d" % (tick + 1))

	# Step the arrival tick
	sim.step(tick_length)
	assert_eq(sim.tick_count, expected_ticks)
	var arrival_events := sim.drain_events()
	assert_eq(arrival_events.size(), 1, "Should emit first hit immediately upon arrival")

	var ev: Dictionary = arrival_events[0]
	assert_eq(ev.get("type"), "damage")
	assert_eq(ev.get("tick"), expected_ticks, "First hit tick should match expected arrival tick")
	assert_eq(ev.get("source"), attacker.id)
	assert_eq(ev.get("target"), target.id)
	var expected_arrival_dmg := Combat.compute_damage(attacker_stats, target_stats, _registry)
	assert_eq(ev.get("amount"), expected_arrival_dmg)

	assert_almost_eq(attacker.pos.x, 3.5, 0.001)
	assert_almost_eq(attacker.pos.y, 1.5, 0.001)


func test_damage_formula_and_floor() -> void:
	# Acceptance criterion 2:
	# Damage equals the formula from balance.json (test with two different stat sets; min damage floor).
	# Formula: max(min_damage, (atk + weapon_damage) * atk_scale - defense * def_scale)
	var atk_scale: float = float(_registry.get_balance("combat.atk_scale"))
	var def_scale: float = float(_registry.get_balance("combat.def_scale"))
	var min_damage: float = float(_registry.get_balance("combat.min_damage"))

	var stats_atk1 := Stats.new(100.0, 12.0, 0.0, 1.5, 1.0, 8.0) # (12 + 8) = 20
	var stats_def1 := Stats.new(100.0, 0.0, 4.0, 1.5, 1.0, 0.0) # 4 * 1 = 4 -> dmg 16
	var expected_dmg1 := maxf(min_damage, (stats_atk1.atk + stats_atk1.weapon_damage) * atk_scale - stats_def1.defense * def_scale)
	var dmg1 := Combat.compute_damage(stats_atk1, stats_def1, _registry)
	assert_eq(dmg1, expected_dmg1, "Stat set 1 damage: (12 + 8) * atk_scale - 4 * def_scale")

	var stats_atk2 := Stats.new(100.0, 25.0, 0.0, 1.5, 1.0, 15.0) # (25 + 15) = 40
	var stats_def2 := Stats.new(100.0, 0.0, 15.0, 1.5, 1.0, 0.0) # 15 * 1 = 15 -> dmg 25
	var expected_dmg2 := maxf(min_damage, (stats_atk2.atk + stats_atk2.weapon_damage) * atk_scale - stats_def2.defense * def_scale)
	var dmg2 := Combat.compute_damage(stats_atk2, stats_def2, _registry)
	assert_eq(dmg2, expected_dmg2, "Stat set 2 damage: (25 + 15) * atk_scale - 15 * def_scale")

	# Min damage floor
	var stats_weak_atk := Stats.new(100.0, 1.0, 0.0, 1.5, 1.0, 0.0) # 1
	var stats_high_def := Stats.new(100.0, 0.0, 50.0, 1.5, 1.0, 0.0) # 50
	var dmg_floor := Combat.compute_damage(stats_weak_atk, stats_high_def, _registry)
	assert_eq(dmg_floor, min_damage, "Floor damage should match combat.min_damage (1.0)")

	# Verify in simulation
	var sim := WorldSim.new(_zone, _registry)
	var attacker := sim.spawn("enemy", Vector2i(1, 1), 4.0, 100.0, stats_atk1)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, 100.0, stats_def1)

	sim.submit(Commands.attack_target(attacker.id, target.id))
	sim.step(sim.tick_length)

	var events := sim.drain_events()
	assert_eq(events.size(), 1)
	assert_eq(events[0].get("amount"), expected_dmg1)
	assert_almost_eq(target.hp, 100.0 - expected_dmg1, 0.001)


func test_hits_repeat_every_attack_interval() -> void:
	# Acceptance criterion 3:
	# Hits repeat every attack_interval (ticks ±1); no cooldown/mana involved.
	var sim := WorldSim.new(_zone, _registry)
	var interval_s := 0.5
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.5, interval_s, 5.0)
	var target_stats := Stats.new(1000.0, 0.0, 0.0, 1.5, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 4.0, 100.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, 1000.0, target_stats)

	sim.submit(Commands.attack_target(attacker.id, target.id))

	var hit_ticks: Array[int] = []
	var expected_ticks_interval := int(round(interval_s / sim.tick_length)) # 15 ticks at 30hz

	for tick in range(60):
		sim.step(sim.tick_length)
		var drained := sim.drain_events()
		for ev in drained:
			if ev.get("type") == "damage":
				hit_ticks.append(ev.get("tick"))

	assert_eq(hit_ticks.size(), 4, "Should have 4 hits in 60 ticks with 0.5s interval (30hz)")
	assert_eq(hit_ticks[0], 1, "First hit immediately on arrival (tick 1)")

	for i in range(1, hit_ticks.size()):
		var diff := hit_ticks[i] - hit_ticks[i - 1]
		assert_true(
			abs(diff - expected_ticks_interval) <= 1,
			"Hit interval should be %d ±1 ticks, got %d" % [expected_ticks_interval, diff]
		)


func test_target_death_emits_one_death_event_and_stops_attacker() -> void:
	# Acceptance criterion 4:
	# Target death emits one death event, stops the attacker's command, and no further damage events.
	var sim := WorldSim.new(_zone, _registry)
	var attacker_stats := Stats.new(100.0, 25.0, 0.0, 1.5, 1.0, 0.0) # 25 damage per hit
	var target_stats := Stats.new(20.0, 0.0, 0.0, 1.5, 1.0, 0.0) # 20 hp

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 4.0, 100.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, 20.0, target_stats)

	sim.submit(Commands.attack_target(attacker.id, target.id))

	# First tick: attack hits, deals 25 damage, target dies
	sim.step(sim.tick_length)

	assert_true(target.dead, "Target should be marked dead")
	assert_null(attacker.command, "Attacker command should end on target death")

	var events := sim.drain_events()
	assert_eq(events.size(), 2, "Expected 1 damage event and 1 death event")

	var dmg_count := 0
	var death_count := 0
	var expected_kill_damage := Combat.compute_damage(attacker_stats, target_stats, _registry)
	for ev in events:
		if ev.get("type") == "damage":
			dmg_count += 1
			assert_eq(ev.get("source"), attacker.id)
			assert_eq(ev.get("target"), target.id)
			assert_eq(ev.get("amount"), expected_kill_damage)
		elif ev.get("type") == "death":
			death_count += 1
			assert_eq(ev.get("target"), target.id)
			assert_eq(ev.get("source"), attacker.id)
			assert_eq(ev.get("tick"), 1)

	assert_eq(dmg_count, 1, "Exactly one damage event on kill")
	assert_eq(death_count, 1, "Exactly one death event on kill")

	# Step for another 40 ticks - no further events should occur
	for tick in range(40):
		sim.step(sim.tick_length)

	var subsequent_events := sim.drain_events()
	assert_eq(subsequent_events.size(), 0, "No further damage or death events after target death")
	assert_null(attacker.command)


func test_dead_entities_and_unknown_target() -> void:
	# Acceptance criterion 5:
	# Dead entities ignore MoveTo/AttackTarget; unknown target id ends the command safely.
	var sim := WorldSim.new(_zone, _registry)
	var stats := Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0)
	var live_entity := sim.spawn("player", Vector2i(1, 1), 4.0, 100.0, stats)
	var dead_entity := sim.spawn("enemy", Vector2i(2, 2), 2.0, 0.0, stats)

	assert_true(dead_entity.dead, "Spawned with hp 0.0 should be marked dead")

	# Dead entity ignores MoveTo
	sim.submit(Commands.move_to(dead_entity.id, Vector2i(4, 4)))
	sim.step(sim.tick_length)
	assert_null(dead_entity.command, "Dead entity must ignore MoveTo")
	assert_almost_eq(dead_entity.pos.x, 2.5, 0.001)
	assert_almost_eq(dead_entity.pos.y, 2.5, 0.001)

	# Dead entity ignores AttackTarget
	sim.submit(Commands.attack_target(dead_entity.id, live_entity.id))
	sim.step(sim.tick_length)
	assert_null(dead_entity.command, "Dead entity must ignore AttackTarget")
	assert_eq(sim.drain_events().size(), 0)

	# Unknown target id ends command safely
	sim.submit(Commands.attack_target(live_entity.id, 99999))
	sim.step(sim.tick_length)
	assert_null(live_entity.command, "Unknown target id should safely clear command")
	assert_eq(sim.drain_events().size(), 0)

	# Attacking an already dead entity ends safely
	sim.submit(Commands.attack_target(live_entity.id, dead_entity.id))
	sim.step(sim.tick_length)
	assert_null(live_entity.command, "Attacking already dead entity should safely clear command")
	assert_eq(sim.drain_events().size(), 0)


func test_target_moves_attacker_repairs_and_chases() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.0, 1.0, 0.0)
	var target_stats := Stats.new(500.0, 0.0, 0.0, 1.0, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 4.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 4.0, -1.0, target_stats)

	# In range initially, first hit at tick 1
	sim.submit(Commands.attack_target(attacker.id, target.id))
	sim.step(sim.tick_length)
	var initial_events := sim.drain_events()
	assert_eq(initial_events.size(), 1, "First hit on arrival")

	# Target moves east away from attacker to (4, 1)
	sim.submit(Commands.move_to(target.id, Vector2i(4, 1)))

	# Step until attacker catches up and lands another hit
	var hit_events: Array[Dictionary] = []
	for i in range(40):
		sim.step(sim.tick_length)
		var drained := sim.drain_events()
		for ev in drained:
			if ev.get("type") == "damage":
				hit_events.append(ev)

	# Attacker should have chased east towards target
	assert_true(attacker.pos.x > 2.0, "Attacker should have moved east chasing target")
	assert_almost_eq(attacker.pos.y, 1.5, 0.001)

	# Assert hit events: attacker caught up and hit the moving target again
	assert_gt(hit_events.size(), 0, "Attacker should have hit target again after chasing")
	assert_eq(hit_events[0].get("source"), attacker.id)
	assert_eq(hit_events[0].get("target"), target.id)


func test_attack_target_resubmitted_every_tick_throttled() -> void:
	# Regression test: submitting AttackTarget every tick does not bypass attack_interval
	var sim := WorldSim.new(_zone, _registry)
	var interval_s := 0.5 # 15 ticks at 30 Hz
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.5, interval_s, 5.0)
	var target_stats := Stats.new(1000.0, 0.0, 0.0, 1.5, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 4.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, -1.0, target_stats)

	var hit_ticks: Array[int] = []
	for tick in range(60):
		sim.submit(Commands.attack_target(attacker.id, target.id))
		sim.step(sim.tick_length)
		var drained := sim.drain_events()
		for ev in drained:
			if ev.get("type") == "damage":
				hit_ticks.append(ev.get("tick"))

	assert_eq(hit_ticks.size(), 4, "Right-click spam should yield only 4 hits in 60 ticks (interval 0.5s)")
	assert_eq(hit_ticks, [1, 16, 31, 46])


func test_target_leaves_and_reenters_range_no_extra_hit_before_interval() -> void:
	# Regression test: target leaving and re-entering range does not grant extra hits before interval
	var sim := WorldSim.new(_zone, _registry)
	var interval_s := 1.0 # 30 ticks at 30 Hz
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.0, interval_s, 5.0)
	var target_stats := Stats.new(1000.0, 0.0, 0.0, 1.0, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 0.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 4.0, -1.0, target_stats)

	# Tick 1: attacker attacks in-range target -> first hit
	sim.submit(Commands.attack_target(attacker.id, target.id))
	sim.step(sim.tick_length)
	var events := sim.drain_events()
	assert_eq(events.size(), 1, "First hit on tick 1")

	# Target moves out of range to (4, 1)
	sim.submit(Commands.move_to(target.id, Vector2i(4, 1)))
	for i in range(10):
		sim.step(sim.tick_length)
		var ev := sim.drain_events()
		assert_eq(ev.size(), 0)

	assert_true(attacker.pos.distance_to(target.pos) > attacker_stats.attack_range)

	# Target moves back to (2, 1) into range
	sim.submit(Commands.move_to(target.id, Vector2i(2, 1)))
	var reentered_damage_events: Array[Dictionary] = []
	for i in range(15):
		sim.step(sim.tick_length)
		var ev := sim.drain_events()
		for e in ev:
			if e.get("type") == "damage":
				reentered_damage_events.append(e)

	# Target is back in range, but interval (30 ticks) has not passed yet
	assert_true(attacker.pos.distance_to(target.pos) <= attacker_stats.attack_range + 0.001)
	assert_eq(reentered_damage_events.size(), 0, "No extra damage event before interval elapsed")

	# Step until tick 31 (when 30 ticks since tick 1 have passed)
	while sim.tick_count < 31:
		sim.step(sim.tick_length)
		var ev := sim.drain_events()
		for e in ev:
			if e.get("type") == "damage":
				reentered_damage_events.append(e)

	assert_eq(reentered_damage_events.size(), 1, "Second hit occurs only when interval has passed at tick 31")
	assert_eq(reentered_damage_events[0].get("tick"), 31)


func test_two_attackers_kill_target_same_tick_one_death_event() -> void:
	# Two attackers kill one low-hp target on the same tick:
	# exactly one death event, both commands become null, no subsequent damage events.
	var sim := WorldSim.new(_zone, _registry)
	var attacker_stats1 := Stats.new(100.0, 10.0, 0.0, 1.5, 1.0, 0.0) # 10 damage
	var attacker_stats2 := Stats.new(100.0, 10.0, 0.0, 1.5, 1.0, 0.0) # 10 damage
	var target_stats := Stats.new(10.0, 0.0, 0.0, 1.5, 1.0, 0.0) # 10 hp

	var attacker1 := sim.spawn("enemy", Vector2i(1, 1), 0.0, -1.0, attacker_stats1)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, -1.0, target_stats)
	var attacker2 := sim.spawn("enemy", Vector2i(3, 1), 0.0, -1.0, attacker_stats2)

	# Both attackers target the low-hp enemy on the same tick
	sim.submit(Commands.attack_target(attacker1.id, target.id))
	sim.submit(Commands.attack_target(attacker2.id, target.id))

	sim.step(sim.tick_length)

	assert_true(target.dead, "Target should be dead")
	assert_null(attacker1.command, "Attacker 1 command should be null after target death")
	assert_null(attacker2.command, "Attacker 2 command should be null after target death")

	var events := sim.drain_events()
	var dmg_events: Array[Dictionary] = []
	var death_events: Array[Dictionary] = []
	for ev in events:
		if ev.get("type") == "damage":
			dmg_events.append(ev)
		elif ev.get("type") == "death":
			death_events.append(ev)

	assert_eq(death_events.size(), 1, "Exactly one death event emitted")
	assert_eq(death_events[0].get("target"), target.id)
	assert_eq(death_events[0].get("source"), attacker1.id)
	assert_eq(dmg_events.size(), 1, "Only the lethal hit damage event emitted; second attacker does not hit dead target")

	# Step another 20 ticks
	for i in range(20):
		sim.step(sim.tick_length)
	var later_events := sim.drain_events()
	assert_eq(later_events.size(), 0, "No subsequent damage events after target death")


func test_attacker_killed_mid_attack() -> void:
	# Attacker killed mid-attack: command ends, no further hits
	var sim := WorldSim.new(_zone, _registry)
	var attacker_stats := Stats.new(20.0, 10.0, 0.0, 1.5, 1.0, 0.0) # 20 hp
	var target_stats := Stats.new(100.0, 0.0, 0.0, 1.5, 1.0, 0.0)
	var killer_stats := Stats.new(100.0, 50.0, 0.0, 1.5, 1.0, 0.0) # 50 damage

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 0.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, -1.0, target_stats)
	var killer := sim.spawn("enemy", Vector2i(1, 2), 0.0, -1.0, killer_stats)

	# Attacker hits target at tick 1
	sim.submit(Commands.attack_target(attacker.id, target.id))
	sim.step(sim.tick_length)
	var initial_events := sim.drain_events()
	assert_eq(initial_events.size(), 1, "Attacker hits target on tick 1")

	# Advance 3 ticks
	for i in range(3):
		sim.step(sim.tick_length)
	sim.drain_events()

	# Killer kills attacker at tick 5
	sim.submit(Commands.attack_target(killer.id, attacker.id))
	sim.step(sim.tick_length)

	assert_true(attacker.dead, "Attacker should be killed")
	assert_null(attacker.command, "Attacker command should end upon death")

	# Step past tick 31 (when attacker's second hit would have occurred)
	for i in range(30):
		sim.step(sim.tick_length)

	var events := sim.drain_events()
	for ev in events:
		if ev.get("type") == "damage":
			assert_ne(ev.get("source"), attacker.id, "Dead attacker must not produce damage events")


func test_retarget_mid_attack_timer_not_reset() -> void:
	# Retargeting from A to B mid-attack: correct target in events, timer not reset
	var sim := WorldSim.new(_zone, _registry)
	var interval_s := 1.0 # 30 ticks at 30 Hz
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.5, interval_s, 0.0)
	var target_a_stats := Stats.new(100.0, 0.0, 0.0, 1.5, 1.0, 0.0)
	var target_b_stats := Stats.new(100.0, 0.0, 0.0, 1.5, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(2, 2), 0.0, -1.0, attacker_stats)
	var target_a := sim.spawn("enemy", Vector2i(2, 1), 0.0, -1.0, target_a_stats)
	var target_b := sim.spawn("enemy", Vector2i(2, 3), 0.0, -1.0, target_b_stats)

	# Tick 1: attack A
	sim.submit(Commands.attack_target(attacker.id, target_a.id))
	sim.step(sim.tick_length)

	var ev1 := sim.drain_events()
	assert_eq(ev1.size(), 1)
	assert_eq(ev1[0].get("target"), target_a.id)
	assert_eq(ev1[0].get("tick"), 1)

	# Tick 5: retarget to B
	for i in range(3):
		sim.step(sim.tick_length)

	sim.submit(Commands.attack_target(attacker.id, target_b.id))
	sim.step(sim.tick_length) # tick 5

	var mid_events := sim.drain_events()
	assert_eq(mid_events.size(), 0, "Retargeting must not trigger immediate attack before timer ready")

	# Step until tick 30
	for i in range(25):
		sim.step(sim.tick_length)
		var tick_ev := sim.drain_events()
		assert_eq(tick_ev.size(), 0, "No damage events prior to interval expiry")

	# Tick 31: interval expires, hits target B
	sim.step(sim.tick_length)
	assert_eq(sim.tick_count, 31)
	var hit_events := sim.drain_events()
	assert_eq(hit_events.size(), 1, "Hit occurs at tick 31")
	assert_eq(hit_events[0].get("source"), attacker.id)
	assert_eq(hit_events[0].get("target"), target_b.id, "Target should be target B")


func test_interval_0_45s_drift_carry_over() -> void:
	# Interval 0.45s over many hits: spacing ~13.5 ticks, hit count within +-1 of expected
	var sim := WorldSim.new(_zone, _registry)
	var interval_s := 0.45
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.5, interval_s, 0.0)
	var target_stats := Stats.new(5000.0, 0.0, 0.0, 1.5, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 0.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, -1.0, target_stats)

	sim.submit(Commands.attack_target(attacker.id, target.id))

	var hit_ticks: Array[int] = []
	var total_ticks := 136
	for tick in range(total_ticks):
		sim.step(sim.tick_length)
		var drained := sim.drain_events()
		for ev in drained:
			if ev.get("type") == "damage":
				hit_ticks.append(ev.get("tick"))

	var expected_hits := int(round(float(total_ticks) / (interval_s * 30.0)))
	assert_true(
		abs(hit_ticks.size() - expected_hits) <= 1,
		"Total hits (%d) should be within +-1 of expected (%d)" % [hit_ticks.size(), expected_hits]
	)

	var diff_sum := 0
	for i in range(1, hit_ticks.size()):
		var diff := hit_ticks[i] - hit_ticks[i - 1]
		assert_true(
			diff == 13 or diff == 14,
			"Spacing between hits should be 13 or 14 ticks, got %d (between %d and %d)" % [diff, hit_ticks[i - 1], hit_ticks[i]]
		)
		diff_sum += diff

	var avg_spacing := float(diff_sum) / float(hit_ticks.size() - 1)
	assert_almost_eq(avg_spacing, 13.5, 0.2, "Average spacing should be ~13.5 ticks")


func test_spawn_with_stats_and_no_hp_gives_max_hp() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var stats := Stats.new(350.0, 10.0, 2.0, 1.5, 1.0, 5.0)

	var entity := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, stats)
	assert_eq(entity.hp, 350.0, "Spawn with stats and hp -1.0 should take stats.max_hp")
	assert_false(entity.dead)

	var entity2 := sim.spawn("player", Vector2i(2, 2), 4.0, -1.0, stats)
	assert_eq(entity2.hp, 350.0, "spawn should take stats.max_hp")
	assert_false(entity2.dead)


func test_explicit_hp_overrides_max_hp() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var stats := Stats.new(500.0, 10.0, 2.0, 1.5, 1.0, 5.0)

	var entity := sim.spawn("player", Vector2i(1, 1), 4.0, 100.0, stats)
	assert_eq(entity.hp, 100.0, "Explicit hp 100 with max_hp 500 should remain 100")
	assert_eq(entity.stats.max_hp, 500.0)
	assert_false(entity.dead)


func test_dispatch_refactor_and_types() -> void:
	# Acceptance criterion 6:
	# Movement tests still pass; dispatch refactor covered by existing + new tests.
	var sim := WorldSim.new(_zone, _registry)
	var entity := sim.spawn("player", Vector2i(1, 1), 4.0)

	var move_cmd := Commands.move_to(entity.id, Vector2i(3, 1))
	assert_true(move_cmd is Commands.Command)
	sim.submit(move_cmd)

	sim.step(sim.tick_length)
	assert_not_null(entity.command)
	assert_true(entity.command is Commands.MoveTo)

	# Read-only tick_length
	assert_gt(sim.tick_length, 0.0)


func test_shared_apply_damage_logic_and_events() -> void:
	# Item 1: Extract ONE shared apply_damage in WorldSim (damage event + hp + death handling)
	var sim := WorldSim.new(_zone, _registry)
	var target_stats := Stats.new(50.0, 0.0, 0.0, 1.0, 1.0, 0.0)
	var attacker := sim.spawn("player", Vector2i(1, 1), 4.0)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, 50.0, target_stats)

	# Deal non-lethal damage
	sim.apply_damage(attacker.id, target, 20.0)
	assert_eq(target.hp, 30.0)
	assert_false(target.dead)

	var events := sim.drain_events()
	assert_eq(events.size(), 1)
	assert_eq(events[0], {
		"type": "damage",
		"tick": 0,
		"source": attacker.id,
		"target": target.id,
		"amount": 20.0,
	})

	# Deal lethal damage
	sim.apply_damage(attacker.id, target, 35.0)
	assert_true(target.hp <= 0.0)
	assert_true(target.dead)

	var death_events := sim.drain_events()
	assert_eq(death_events.size(), 2)
	assert_eq(death_events[0], {
		"type": "damage",
		"tick": 0,
		"source": attacker.id,
		"target": target.id,
		"amount": 35.0,
	})
	assert_eq(death_events[1], {
		"type": "death",
		"tick": 0,
		"target": target.id,
		"source": attacker.id,
	})

	# Subsequent damage to already dead target is ignored
	sim.apply_damage(attacker.id, target, 10.0)
	assert_eq(sim.drain_events().size(), 0)


func test_attack_interrupted_by_moveto_and_resumed_no_hit_before_ready_tick() -> void:
	# Item 7: attack (hit), MoveTo, AttackTarget again before the interval -> no hit before attack_ready_tick
	var sim := WorldSim.new(_zone, _registry)
	var interval_s := 1.0 # 30 ticks
	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.5, interval_s, 0.0)
	var target_stats := Stats.new(100.0, 0.0, 0.0, 1.5, 1.0, 0.0)

	var attacker := sim.spawn("enemy", Vector2i(1, 1), 4.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(2, 1), 0.0, -1.0, target_stats)

	# Tick 1: attack lands first hit
	sim.submit(Commands.attack_target(attacker.id, target.id))
	sim.step(sim.tick_length)
	var events := sim.drain_events()
	assert_eq(events.size(), 1, "First hit on tick 1")
	assert_almost_eq(attacker.attack_ready_tick, 31.0, 0.001)

	# Tick 2: interrupt attack with MoveTo
	sim.submit(Commands.move_to(attacker.id, Vector2i(1, 2)))
	for i in range(5):
		sim.step(sim.tick_length)
	sim.drain_events()

	# Tick 7: resume AttackTarget before interval expires (ready at tick 31)
	sim.submit(Commands.attack_target(attacker.id, target.id))

	# Advance to tick 30: no damage events allowed
	while sim.tick_count < 30:
		sim.step(sim.tick_length)
		var tick_events := sim.drain_events()
		assert_eq(tick_events.size(), 0, "No damage events before ready tick (at tick %d)" % sim.tick_count)

	# Tick 31: interval expires, hit lands
	sim.step(sim.tick_length)
	assert_eq(sim.tick_count, 31)
	var hit_events := sim.drain_events()
	assert_eq(hit_events.size(), 1, "Hit lands at tick 31")
	assert_eq(hit_events[0].get("tick"), 31)
	assert_eq(hit_events[0].get("source"), attacker.id)
	assert_eq(hit_events[0].get("target"), target.id)


func test_attack_target_on_self_ends_command_no_damage() -> void:
	# Item 3: AttackTarget on self (target_id == entity.id) ends the command, no damage
	var sim := WorldSim.new(_zone, _registry)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0)
	var initial_hp := player.hp

	sim.submit(Commands.attack_target(player.id, player.id))
	sim.step(sim.tick_length)

	assert_null(player.command, "Self-attack must end command immediately")
	assert_eq(player.hp, initial_hp, "Self-attack must deal no damage")
	assert_eq(sim.drain_events().size(), 0, "Self-attack must produce no events")


func test_unhandled_command_type_ends_command_without_stalling() -> void:
	# Item 3: Unhandled command types end the command instead of stalling the entity
	var sim := WorldSim.new(_zone, _registry)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0)

	var unhandled_cmd := CustomUnhandledCommand.new(player.id)
	sim.submit(unhandled_cmd)
	sim.step(sim.tick_length)

	assert_null(player.command, "Unhandled command should end immediately")

	# Entity can immediately accept and execute a valid command without being stalled
	sim.submit(Commands.move_to(player.id, Vector2i(3, 1)))
	sim.step(sim.tick_length)
	assert_not_null(player.command, "Entity should immediately accept next command")
	assert_true(player.pos.x > 1.5, "Entity should move towards destination")


func test_spawn_without_resolving_hp_pushes_error_and_spawns_dead() -> void:
	# Item 4: No entity may silently spawn dead: push_error when no hp source resolves
	var sim := WorldSim.new(_zone, _registry)
	var mob := sim.spawn("unknown_mob_kind", Vector2i(1, 1), 2.0)

	assert_push_error_count(1, "Should push error when no HP source resolves")
	assert_true(mob.dead, "Entity without HP source must be dead")
	assert_eq(mob.hp, 0.0)


func test_entity_without_usable_stats_cannot_attack() -> void:
	# Item 4: Values come from data/Stats; if missing use push_error and safe no-op (entity without usable stats cannot attack)
	var sim := WorldSim.new(_zone, _registry)
	var target_stats := Stats.new(100.0, 0.0, 0.0, 1.0, 1.0, 0.0)
	var target := sim.spawn("player", Vector2i(2, 1), 0.0, 100.0, target_stats)

	# Spawn entity with explicit hp but no stats, and kind not in registry
	var mob := sim.spawn("mob_without_stats", Vector2i(1, 1), 2.0, 50.0, null)
	assert_null(mob.stats)

	sim.submit(Commands.attack_target(mob.id, target.id))
	sim.step(sim.tick_length)

	assert_push_error_count(2, "Should push error for missing attack_range and attack_interval")
	assert_null(mob.command, "Entity without usable stats cannot attack (safe no-op)")
	assert_eq(sim.drain_events().size(), 0, "No damage events produced")
	assert_eq(target.hp, 100.0, "Target HP unchanged")


func test_combat_missing_registry_pushes_error() -> void:
	# Item 4: Combat.compute_damage pushes error and safely returns 0 when registry missing
	var stats1 := Stats.new(100.0, 10.0, 0.0, 1.0, 1.0, 0.0)
	var stats2 := Stats.new(100.0, 0.0, 0.0, 1.0, 1.0, 0.0)

	var dmg_no_reg := Combat.compute_damage(stats1, stats2, null)
	assert_push_error_count(1)
	assert_eq(dmg_no_reg, 0.0)


func test_combat_missing_stats_pushes_error() -> void:
	# Item 4: Combat.compute_damage pushes error and safely returns 0 when attacker stats missing
	var stats2 := Stats.new(100.0, 0.0, 0.0, 1.0, 1.0, 0.0)

	var dmg_no_stats := Combat.compute_damage(null, stats2, _registry)
	assert_push_error_count(1)
	assert_eq(dmg_no_stats, 0.0)


func test_repath_unreachable_target_only_when_target_tile_changes() -> void:
	# Item 5: Re-path an unreachable target only when the target's tile changed (no find_path every tick)
	var spy_zone := SpyZone.new(_zone)
	spy_zone.unreachable_target = true
	var sim := WorldSim.new(spy_zone, _registry)

	var attacker_stats := Stats.new(100.0, 10.0, 0.0, 1.0, 1.0, 0.0)
	var target_stats := Stats.new(100.0, 0.0, 0.0, 1.0, 1.0, 0.0)

	var attacker := sim.spawn("player", Vector2i(1, 1), 4.0, -1.0, attacker_stats)
	var target := sim.spawn("enemy", Vector2i(6, 3), 0.0, -1.0, target_stats)

	sim.submit(Commands.attack_target(attacker.id, target.id))

	# Tick 1: attacker starts attack command and paths (find_path returns [], nearest_reachable returns (-1,-1))
	sim.step(sim.tick_length)
	assert_eq(spy_zone.find_path_calls, 1, "Should attempt target path once on initial targeting")
	assert_true(attacker.path.is_empty(), "Attacker path must be empty for unreachable target")

	# Step for 10 more ticks while target stays on the same tile (6, 3)
	for i in range(10):
		sim.step(sim.tick_length)

	assert_eq(spy_zone.find_path_calls, 1, "Must NOT call find_path every tick when target tile has not changed")

	# Now target moves to a different tile (6, 2)
	target.pos = WorldSim.tile_center(Vector2i(6, 2))
	sim.step(sim.tick_length)
	assert_eq(spy_zone.find_path_calls, 2, "Should re-path once when target tile changes")
	assert_true(attacker.path.is_empty(), "Attacker path remains empty")

	# Step for 5 more ticks with target stationary at (5, 2)
	for i in range(5):
		sim.step(sim.tick_length)

	assert_eq(spy_zone.find_path_calls, 2, "Must NOT call find_path again while target remains at (5, 2)")


func test_spawn_without_stats_matches_balance_and_hit_computes_damage() -> void:
	var sim := WorldSim.new(_zone, _registry)

	var player_speed: float = float(_registry.get_balance("player.move_speed_tiles_per_s"))
	var enemy_speed: float = float(_registry.get_balance("enemy.move_speed_tiles_per_s"))

	var player := sim.spawn("player", Vector2i(1, 1), player_speed)
	var enemy := sim.spawn("enemy", Vector2i(2, 1), enemy_speed)

	var player_balance_variant: Variant = _registry.get_balance("player")
	assert_true(player_balance_variant is Dictionary, "Registry should have 'player' balance dictionary")
	var player_balance: Dictionary = player_balance_variant as Dictionary

	var enemy_balance_variant: Variant = _registry.get_balance("enemy")
	assert_true(enemy_balance_variant is Dictionary, "Registry should have 'enemy' balance dictionary")
	var enemy_balance: Dictionary = enemy_balance_variant as Dictionary

	# Player stats verification against data/balance.json
	assert_not_null(player.stats, "Player should have resolved Stats from balance")
	assert_eq(player.stats.max_hp, float(player_balance.get("max_hp")))
	assert_eq(player.stats.atk, float(player_balance.get("atk")))
	assert_eq(player.stats.defense, float(player_balance.get("defense")))
	assert_eq(player.stats.attack_range, float(player_balance.get("attack_range")))
	assert_eq(player.stats.attack_interval, float(player_balance.get("attack_interval")))
	assert_eq(player.stats.weapon_damage, float(player_balance.get("weapon_damage")))
	assert_eq(player.hp, player.stats.max_hp)

	# Enemy stats verification against data/balance.json
	assert_not_null(enemy.stats, "Enemy should have resolved Stats from balance")
	assert_eq(enemy.stats.max_hp, float(enemy_balance.get("max_hp")))
	assert_eq(enemy.stats.atk, float(enemy_balance.get("atk")))
	assert_eq(enemy.stats.defense, float(enemy_balance.get("defense")))
	assert_eq(enemy.stats.attack_range, float(enemy_balance.get("attack_range")))
	assert_eq(enemy.stats.attack_interval, float(enemy_balance.get("attack_interval")))
	assert_eq(enemy.stats.weapon_damage, float(enemy_balance.get("weapon_damage")))
	assert_eq(enemy.hp, enemy.stats.max_hp)

	# Player-vs-enemy hit test asserting damage event amount equals Combat.compute_damage
	var expected_damage: float = Combat.compute_damage(player.stats, enemy.stats, _registry)
	assert_gt(expected_damage, 0.0, "Expected damage should be positive")
	var initial_enemy_hp: float = enemy.hp

	sim.submit(Commands.attack_target(player.id, enemy.id))
	sim.step(sim.tick_length)
	sim.drain_events()
	for i in range(5):
		sim.step(sim.tick_length)

	var events := sim.drain_events()
	assert_eq(events.size(), 2, "Strike and damage events emitted on first hit")
	var ev: Dictionary = events[1]
	assert_eq(ev.get("type"), "damage")
	assert_eq(ev.get("source"), player.id)
	assert_eq(ev.get("target"), enemy.id)
	assert_eq(ev.get("amount"), expected_damage, "Damage amount should equal Combat.compute_damage result")
	assert_almost_eq(enemy.hp, initial_enemy_hp - expected_damage, 0.001)


func _swing_fixture(interval: float = 1.0) -> Dictionary:
	var sim := WorldSim.new(_zone, _registry)
	var stats := Stats.new(100.0, 10.0, 0.0, 1.5, interval, 0.0)
	var target_stats := Stats.new(1000.0, 0.0, 0.0, 1.0, 1.0, 0.0)
	var player := sim.spawn("player", Vector2i(2, 2), 4.0, 100.0, stats)
	var target := sim.spawn("enemy", Vector2i(3, 2), 0.0, 1000.0, target_stats)
	return {"sim": sim, "player": player, "target": target}


func _advance(sim: WorldSim, count: int) -> void:
	for i in range(count):
		sim.step(sim.tick_length)


func test_pursuit_tracks_target_within_same_tile_and_keeps_cadence() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var stats := Stats.new(100.0, 10.0, 0.0, 0.1, 1.0, 0.0)
	var target_stats := Stats.new(1000.0, 0.0, 0.0, 1.0, 1.0, 0.0)
	var attacker := sim.spawn("enemy", Vector2i(1, 1), 2.0, -1.0, stats)
	var target := sim.spawn("enemy", Vector2i(3, 1), 0.0, -1.0, target_stats)
	sim.submit(Commands.attack_target(attacker.id, target.id))
	_advance(sim, 1)
	assert_eq(attacker.path_goal, Vector2.INF)
	target.pos = Vector2(3.9, 1.5)
	_advance(sim, 1)
	assert_eq(attacker.path_goal, target.pos)
	target.pos = WorldSim.tile_center(target.tile())
	_advance(sim, 1)
	assert_eq(attacker.path_goal, Vector2.INF)
	target.pos = Vector2(3.9, 1.5)
	_advance(sim, 98)
	var hits: Array[Dictionary] = _events_of_type(sim.drain_events(), "damage")
	assert_gte(hits.size(), 2)
	if hits.size() >= 2:
		assert_almost_eq(float(hits[1].tick - hits[0].tick) * sim.tick_length, 1.0, sim.tick_length)
	assert_lte(attacker.pos.distance_to(target.pos), 0.1 + 0.001)


func test_removed_target_clears_pursuit_during_swing() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	sim.entities.erase(target.id)
	_advance(sim, 1)
	assert_null(player.command)
	assert_true(player.path.is_empty())
	_advance(sim, 30)
	assert_true(_events_of_type(sim.drain_events(), "damage").is_empty())


func test_retarget_and_ground_move_replace_pursuit() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var first: Entity = f.target
	first.pos = Vector2(4.5, 1.5)
	var second := sim.spawn("enemy", Vector2i(2, 5), 0.0, 1000.0, first.stats)
	sim.submit(Commands.attack_target(player.id, first.id))
	_advance(sim, 1)
	sim.submit(Commands.attack_target(player.id, second.id))
	_advance(sim, 1)
	assert_eq((player.command as Commands.AttackTarget).target_id, second.id)
	sim.submit(Commands.move_to(player.id, Vector2i(1, 2)))
	_advance(sim, 30)
	assert_eq(player.tile(), Vector2i(1, 2))
	assert_eq(first.hp, 1000.0)
	assert_eq(second.hp, 1000.0)


func _events_of_type(events: Array[Dictionary], type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event: Dictionary in events:
		if event.get("type") == type:
			result.append(event)
	return result


func test_player_swing_timeline_and_default_cadence() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	var start := _events_of_type(sim.drain_events(), "swing_start")
	assert_eq(start.size(), 1)
	assert_eq(start[0].tick, 1)
	assert_eq(start[0].facing, "right")
	assert_eq(player.swing_phase, "attacking")
	_advance(sim, 4)
	assert_eq(target.hp, 1000.0)
	assert_eq(sim.drain_events().size(), 0)
	_advance(sim, 1)
	var events := sim.drain_events()
	var strike := _events_of_type(events, "swing_strike")
	assert_eq(strike.size(), 1)
	assert_eq(strike[0].tick, 6)
	assert_eq(strike[0].swing_id, start[0].swing_id)
	assert_true(strike[0].hit)
	assert_eq(_events_of_type(events, "damage").size(), 1)
	_advance(sim, 8)
	assert_eq(player.swing_phase, "attacking")
	_advance(sim, 1)
	assert_eq(player.swing_phase, "recovering")
	_advance(sim, 6)
	assert_eq(player.swing_phase, "")
	_advance(sim, 10)
	var next := _events_of_type(sim.drain_events(), "swing_start")
	assert_eq(next.size(), 1)
	assert_eq(next[0].tick, 31)
	assert_ne(next[0].swing_id, start[0].swing_id)


func test_immediate_swing_strikes_once_on_start_tick() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim._swing_strike_s = 0.0
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	var events := sim.drain_events()
	var start := _events_of_type(events, "swing_start")
	var strikes := _events_of_type(events, "swing_strike")
	assert_eq(strikes.size(), 1)
	assert_eq(strikes[0].swing_id, start[0].swing_id)
	assert_eq(strikes[0].tick, start[0].tick)
	assert_eq(_events_of_type(events, "damage").size(), 1)
	sim._update_swing(player)
	var repeated := sim.drain_events()
	assert_eq(_events_of_type(repeated, "swing_strike").size(), 0)
	assert_eq(_events_of_type(repeated, "damage").size(), 0)
	_advance(sim, 20)
	assert_eq(_events_of_type(sim.drain_events(), "swing_strike").size(), 0)


func test_equipped_weapon_changes_player_swing_damage() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	var item_db := ItemDB.new(_registry)
	sim.inventory = Inventory.new(item_db)
	var owner := "character:%d" % player.id
	var sword := sim.inventory.create("iron_sword", owner)
	var base_damage := Combat.compute_damage(sim.effective_stats(player), sim.effective_stats(target), _registry)
	assert_true(sim.inventory.equip(owner, sword))
	assert_true(sim.inventory.equip(owner, sword))
	var equipped_damage := Combat.compute_damage(sim.effective_stats(player), sim.effective_stats(target), _registry)
	assert_gt(equipped_damage, base_damage)
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 6)
	var damage := _events_of_type(sim.drain_events(), "damage")
	assert_eq(damage.size(), 1)
	assert_eq(damage[0].amount, equipped_damage)
	assert_true(sim.inventory.unequip(owner, "weapon"))
	assert_eq(Combat.compute_damage(sim.effective_stats(player), sim.effective_stats(target), _registry), base_damage)


func test_player_swing_cadence_floor_and_fractional_interval() -> void:
	for interval in [0.1, 0.65, 0.75]:
		var f := _swing_fixture(interval)
		var sim: WorldSim = f.sim
		var player: Entity = f.player
		var target: Entity = f.target
		sim.submit(Commands.attack_target(player.id, target.id))
		_advance(sim, 100)
		var starts := _events_of_type(sim.drain_events(), "swing_start")
		assert_gt(starts.size(), 3)
		for i in range(1, starts.size()):
			var spacing: int = starts[i].tick - starts[i - 1].tick
			assert_gte(spacing, 20)
			if interval == 0.75:
				assert_true(spacing == 22 or spacing == 23)
		assert_eq(player.stats.attack_interval, interval)


func test_player_swing_contact_and_whiffs() -> void:
	for condition in ["range", "sector", "coincident", "dead", "despawned"]:
		var f := _swing_fixture()
		var sim: WorldSim = f.sim
		var player: Entity = f.player
		var target: Entity = f.target
		sim.submit(Commands.attack_target(player.id, target.id))
		_advance(sim, 1)
		sim.drain_events()
		match condition:
			"range": target.pos = player.pos + Vector2(2.0, 0.0)
			"sector": target.pos = player.pos + Vector2.LEFT
			"coincident": target.pos = player.pos
			"dead": target.dead = true
			"despawned": sim.entities.erase(target.id)
		_advance(sim, 5)
		var events := sim.drain_events()
		var strikes := _events_of_type(events, "swing_strike")
		assert_eq(strikes.size(), 1, condition)
		assert_eq(strikes[0].hit, condition == "coincident", condition)
		assert_eq(_events_of_type(events, "damage").size(), 1 if condition == "coincident" else 0, condition)
		assert_eq(player.swing_facing, "right")


func test_player_swing_repeated_and_rejected_commands_preserve_context() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	var original := player.command
	for command in [Commands.attack_target(player.id, target.id), Commands.attack_target(player.id, 99999), Commands.move_to(player.id, player.tile()), Commands.dash(player.id, Vector2.ZERO), Commands.cast_skill(player.id, "missing", player.pos + Vector2.RIGHT)]:
		sim.submit(command)
		_advance(sim, 1)
		assert_eq(player.command, original)
		assert_eq(player.swing_phase, "attacking")
	assert_lt(target.hp, 1000.0)
	assert_eq(_events_of_type(sim.drain_events(), "swing_strike").size(), 1)


func test_player_swing_commands_preserve_committed_strike_and_cadence() -> void:
	for kind in ["move", "retarget", "dash", "skill"]:
		var f := _swing_fixture()
		var sim: WorldSim = f.sim
		var player: Entity = f.player
		var target: Entity = f.target
		var other := sim.spawn("enemy", Vector2i(2, 3), 0.0, 1000.0, target.stats.duplicate())
		sim.submit(Commands.attack_target(player.id, target.id))
		_advance(sim, 5)
		match kind:
			"move": sim.submit(Commands.move_to(player.id, Vector2i(1, 2)))
			"retarget": sim.submit(Commands.attack_target(player.id, other.id))
			"dash": sim.submit(Commands.dash(player.id, Vector2.LEFT))
			"skill": sim.submit(Commands.cast_skill(player.id, "R", player.pos + Vector2.RIGHT))
		_advance(sim, 1)
		assert_eq(player.swing_phase, "attacking", kind)
		assert_lt(target.hp, 1000.0, kind)
		assert_eq(_events_of_type(sim.drain_events(), "swing_strike").size(), 1, kind)
		assert_almost_eq(player.attack_ready_tick, 31.0, 0.001)
		if kind == "move":
			assert_true(player.command is Commands.AttackTarget)
		if kind == "retarget":
			assert_eq((player.command as Commands.AttackTarget).target_id, other.id)


func test_player_swing_post_strike_command_and_death() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 6)
	sim.submit(Commands.move_to(player.id, Vector2i(1, 2)))
	_advance(sim, 1)
	assert_eq(player.swing_phase, "attacking")
	assert_eq(_events_of_type(sim.drain_events(), "swing_strike").size(), 1)
	assert_lt(target.hp, 1000.0)
	sim.apply_damage(target.id, player, 1000.0)
	assert_eq(player.swing_phase, "")
	_advance(sim, 6)
	assert_eq(_events_of_type(sim.drain_events(), "swing_strike").size(), 0)


func test_player_approach_and_swing_suspends_chase() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	target.pos = Vector2(4.5, 2.5)
	sim.submit(Commands.attack_target(player.id, target.id))
	while player.swing_phase.is_empty() and sim.tick_count < 30:
		_advance(sim, 1)
		assert_eq(target.hp, 1000.0)
	assert_eq(player.swing_phase, "attacking")
	var stopped := player.pos
	target.pos = Vector2(4.5, 3.5)
	_advance(sim, 5)
	assert_eq(player.pos, stopped)
	assert_eq(target.hp, 1000.0)
	assert_false(_events_of_type(sim.drain_events(), "swing_strike")[0].hit)
	_advance(sim, 15)
	assert_ne(player.pos, stopped)


func test_simultaneous_player_swings_resolve_one_death_and_one_whiff() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var first: Entity = f.player
	var target: Entity = f.target
	target.hp = 10.0
	var second := sim.spawn("player", Vector2i(3, 3), 0.0, 100.0, first.stats.duplicate())
	sim.submit(Commands.attack_target(first.id, target.id))
	sim.submit(Commands.attack_target(second.id, target.id))
	_advance(sim, 6)
	var events := sim.drain_events()
	var strikes := _events_of_type(events, "swing_strike")
	assert_eq(strikes.size(), 2)
	assert_true(strikes[0].hit)
	assert_false(strikes[1].hit)
	assert_eq(_events_of_type(events, "damage").size(), 1)
	assert_eq(_events_of_type(events, "death").size(), 1)


func test_exit_and_new_session_clear_pending_swing() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	_zone.exits.append({"tile": player.tile(), "to_zone": "town"})
	assert_eq(sim.check_exit(player.id).get("type"), "floor_cleared")
	assert_eq(player.swing_phase, "")
	player.command = null
	_advance(sim, 5)
	assert_eq(target.hp, 1000.0)
	var new_session := GameSession.new(_zone, _registry)
	var replacement := new_session.spawn_player(Vector2i(1, 1))
	assert_eq(replacement.swing_phase, "")
	assert_eq(replacement.swing_next_start_tick, 0.0)


func test_invalid_replacement_preserves_attack_approach() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var stats := Stats.new(100.0, 10.0, 0.0, 1.0, 1.0, 0.0)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, 100.0, stats)
	var target := sim.spawn("enemy", Vector2i(4, 1), 0.0, 100.0, stats.duplicate())
	var attack := Commands.attack_target(player.id, target.id)
	sim.submit(attack)
	sim.step(sim.tick_length)
	var before := player.pos
	sim.submit(Commands.attack_target(player.id, player.id))
	sim.step(sim.tick_length)
	assert_eq(player.command, attack)
	assert_gt(player.pos.x, before.x)
	assert_eq(player.path.back(), target.tile())


func test_swing_buffers_latest_reachable_move_until_next_tick() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	var start_pos := player.pos
	sim.submit(Commands.move_to(player.id, Vector2i(1, 2)))
	sim.submit(Commands.move_to(player.id, Vector2i(2, 4)))
	sim.submit(Commands.move_to(player.id, Vector2i(5, 2)))
	_advance(sim, 20)
	assert_eq(player.swing_phase, "")
	assert_eq(player.pos, start_pos)
	var events := sim.drain_events()
	assert_eq(_events_of_type(events, "swing_start").size(), 1)
	assert_eq(_events_of_type(events, "swing_strike").size(), 1)
	_advance(sim, 1)
	assert_true(player.command is Commands.MoveTo)
	assert_eq((player.command as Commands.MoveTo).target, Vector2i(2, 4))
	assert_gt(player.pos.y, start_pos.y)


func test_swing_buffer_is_discarded_on_death() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	sim.submit(Commands.move_to(player.id, Vector2i(2, 4)))
	_advance(sim, 1)
	sim.apply_damage(target.id, player, 10000.0)
	assert_false(sim._deferred_moves.has(player.id))
	_advance(sim, 25)
	assert_null(player.command)


func test_jgt5_contact_and_recovery_follow_committed_swing() -> void:
	var fixture := _swing_fixture()
	var sim: WorldSim = fixture.sim
	var player: Entity = fixture.player
	var target: Entity = fixture.target
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var metadata := CharacterAppearance.load_json("res://assets/characters/player_design/staged_action/jgt5/frames.json")
	var timing: Dictionary = metadata["timing"]
	assert_eq(float(timing["strike_s"]), sim._swing_strike_s)
	assert_eq(float(timing["attack_s"]), sim._swing_attack_s)
	assert_eq(float(timing["recovery_s"]), sim._swing_recovery_s)
	sim.submit(Commands.attack_target(player.id, target.id))
	var attack_frames := {}
	var recovery_frames := {}
	var strike_ticks: Array[int] = []
	for tick in range(1, 22):
		_advance(sim, 1)
		var events: Array[Dictionary] = sim.drain_events()
		design.sync_player(player, sim, events, sim.tick_length)
		for strike: Dictionary in _events_of_type(events, "swing_strike"):
			strike_ticks.append(int(strike["tick"]))
			assert_true(strike["hit"])
			assert_eq(design.current_anim, "attack")
			assert_eq(design.current_frame, int(metadata["contact_frame"]))
		assert_eq(design.current_dir, "right")
		if design.current_anim == "attack":
			attack_frames[design.current_frame] = true
		elif design.current_anim == "recovery":
			recovery_frames[design.current_frame] = true
		if tick == 1:
			sim.stop_movement(player.id)
		if tick == 20:
			assert_eq(design.current_anim, "recovery")
			assert_eq(design.current_frame, 2)
	assert_eq(strike_ticks, [6])
	assert_eq(attack_frames.keys(), [0, 1, 2, 3, 4, 5])
	assert_eq(recovery_frames.keys(), [0, 1, 2])
	assert_eq(player.swing_phase, "")
	assert_eq(design.current_anim, "idle")


func test_hunting_bow_uses_the_existing_adjacent_swing_events() -> void:
	var expected_events: Array[Dictionary] = []
	var item_db := ItemDB.new(_registry)
	for id: String in ["iron_sword", "hunting_bow"]:
		var f := _swing_fixture()
		var sim: WorldSim = f.sim
		var player: Entity = f.player
		var target: Entity = f.target
		sim.inventory = Inventory.new(item_db)
		var owner := "character:%d" % player.id
		assert_true(sim.inventory.equip(owner, sim.inventory.create(id, owner)), id)
		var feet := player.pos
		assert_eq(feet.distance_to(target.pos), 1.0, id)
		assert_gt(target.hp, 0.0, id)
		sim.submit(Commands.attack_target(player.id, target.id))
		_advance(sim, 21)
		var events: Array[Dictionary] = sim.drain_events()
		var types: Array = events.map(func(event: Dictionary) -> String: return event["type"])
		assert_eq(types, ["swing_start", "swing_strike", "damage"], id)
		if events.size() != 3:
			return
		var start: Dictionary = events[0]
		var strike: Dictionary = events[1]
		var damage: Dictionary = events[2]
		assert_eq(start["tick"], 1, id)
		assert_eq(strike["tick"], 6, id)
		assert_eq(damage["tick"], strike["tick"], id)
		assert_eq(strike["swing_id"], start["swing_id"], id)
		assert_true(strike["hit"], id)
		assert_eq(damage["target"], target.id, id)
		assert_eq(damage["source"], player.id, id)
		var amount := Combat.compute_damage(sim.effective_stats(player), sim.effective_stats(target), _registry)
		assert_eq(damage["amount"], amount, id)
		assert_eq(target.hp, 1000.0 - amount, id)
		assert_eq(player.pos, feet, id)
		assert_eq(player.swing_phase, "", id)
		damage.erase("amount")
		if id == "iron_sword":
			expected_events = events
		else:
			assert_eq(events, expected_events, "Weapon art and item damage leave melee event geometry and timing unchanged")


func test_hunting_bow_does_not_strike_a_distant_enemy() -> void:
	var f := _swing_fixture()
	var sim: WorldSim = f.sim
	var player: Entity = f.player
	var target: Entity = f.target
	sim.inventory = Inventory.new(ItemDB.new(_registry))
	var owner := "character:%d" % player.id
	assert_true(sim.inventory.equip(owner, sim.inventory.create("hunting_bow", owner)))
	target.pos = WorldSim.tile_center(Vector2i(4, 2))
	var distance := player.pos.distance_to(target.pos)
	var melee_range := sim.effective_stats(player).attack_range
	assert_gt(distance, melee_range)
	assert_gt(target.hp, 0.0)
	sim.submit(Commands.attack_target(player.id, target.id))
	_advance(sim, 1)
	var events: Array[Dictionary] = sim.drain_events()
	assert_eq(events, [])
	assert_lt(player.pos.distance_to(target.pos), distance)
	assert_gt(player.pos.distance_to(target.pos), melee_range)
	assert_eq(target.hp, 1000.0)
	assert_eq(player.swing_phase, "")
