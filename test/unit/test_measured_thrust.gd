extends GutTest


class FailingStore extends SaveStore:
	func save_character(_slot: String, _character: CharacterState) -> Dictionary:
		return {"ok": false, "error": "injected failure"}


func _registry() -> DataRegistry:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	return registry


func _view() -> MainView:
	var view := MainView.new()
	autofree(view)
	view.registry = _registry()
	view.zone = Zone.load_files("res://data/zones/floor1/cartographer_house.map", "res://data/zones/floor1/cartographer_house.json")
	view.session = GameSession.new(view.zone, view.registry)
	view.world = view.session.world
	view.player = view.session.spawn_player(Vector2i(5, 2))
	view.character_state = CharacterState.new()
	view.character_state.id = "measured_hero"
	view.character_state.name = "Hero"
	view.character_state.zone = "floor1"
	view.character_state.stats = view.player.stats.duplicate()
	view.character_state.appearance = {"custom": "kept"}
	view.save_slot = "measured_thrust"
	view.save_store = SaveStore.new("user://test_measured_thrust", view.session.item_db)
	return view


func test_neris_unlock_selection_and_save_failure() -> void:
	var view := _view()
	assert_ne(view._commit_skill("unlock", "", "close_arc"), "")
	view.character_state.unlocked_skills.append("close_arc")
	view.character_state.unlocked_skills.append("guarding_cut")
	assert_eq(view._commit_skill("select", "W", "guarding_cut"), "")
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.skill_state = view._skill_state
	panel.skill_commit = view._commit_skill
	panel.open_for(view.world.get_npc("floor1_cartographer"), null, view.session.item_db, "character:%d" % view.player.id)
	assert_true(panel.skill_box.visible)
	assert_eq(panel.skill_unlock.text, "Unlock Measured Thrust")
	var choices: Array = []
	for i in range(panel.skill_choice.item_count):
		choices.append(panel.skill_choice.get_item_metadata(i))
	assert_true(choices.has("close_arc"))
	assert_true(choices.has("guarding_cut"))
	view.save_store = FailingStore.new("user://test_measured_thrust", view.session.item_db)
	panel.skill_unlock.pressed.emit()
	assert_false(view.character_state.unlocked_skills.has("measured_thrust"))
	assert_false(panel.skill_error.is_empty())
	view.save_store = SaveStore.new("user://test_measured_thrust", view.session.item_db)
	panel.skill_unlock.pressed.emit()
	assert_eq(panel.skill_unlock.text, "Measured Thrust unlocked")
	assert_ne(view._commit_skill("unlock", "", "measured_thrust"), "")
	view.player.command = Commands.cast_skill(view.player.id, "Q", Vector2.RIGHT)
	assert_ne(view._commit_skill("select", "Q", "measured_thrust"), "")
	view.player.command = null
	view.player.skill_ready_ticks["Q"] = 10.0
	assert_ne(view._commit_skill("select", "Q", "measured_thrust"), "")
	view.player.skill_ready_ticks["Q"] = 0.0
	assert_eq(view._commit_skill("select", "Q", "measured_thrust"), "")
	var loaded: CharacterState = view.save_store.load_character(view.save_slot, "measured_hero").get("value")
	assert_true(loaded.unlocked_skills.has("measured_thrust"))
	assert_true(loaded.unlocked_skills.has("close_arc"))
	assert_true(loaded.unlocked_skills.has("guarding_cut"))
	assert_eq(loaded.skill_loadout["W"], "guarding_cut")
	assert_eq(loaded.skill_loadout["Q"], "measured_thrust")
	assert_eq(loaded.appearance, {"custom": "kept"})
	var moved := view.session._spawn_in_zone(view.zone, Vector2i(5, 2), "floor1")
	assert_eq(moved.skills["Q"], "measured_thrust")


func test_bounds_timing_damage_and_cooldown() -> void:
	var registry := _registry()
	var skill := registry.get_entry("skills", "measured_thrust")
	assert_eq(skill["cast_time_s"], 0.55)
	assert_eq(skill["cooldown_s"], 8.0)
	assert_true(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(4.5, 0.25)))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(4.51, 0.0)))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(2.0, 0.26)))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(-0.01, 0.0)))
	var zone := Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")
	var sim := WorldSim.new(zone, registry)
	var player := sim.spawn("player", Vector2i(1, 1), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	var enemy := sim.spawn("enemy", Vector2i(3, 1), 0.0, 200.0, Stats.new(200.0, 5.0, 2.0, 1.0, 1.0, 0.0))
	var outside := sim.spawn("enemy", Vector2i(3, 2), 0.0, 200.0)
	player.skills["Q"] = "measured_thrust"
	sim.submit(Commands.cast_skill(player.id, "Q", enemy.pos))
	var cast_ticks := int(round(0.55 / sim.tick_length))
	for tick in range(cast_ticks - 1):
		sim.step(sim.tick_length)
		assert_eq(enemy.hp, 200.0)
	sim.step(sim.tick_length)
	var hits := 0
	for event: Dictionary in sim.drain_events():
		if event.get("type") == "damage" and event.get("target") == enemy.id:
			hits += 1
			assert_almost_eq(float(event.get("amount")), 22.1, 0.001)
	assert_eq(hits, 1)
	assert_eq(outside.hp, 200.0)
	assert_almost_eq(float(player.skill_ready_ticks["Q"]), float(sim.tick_count) + 8.0 / sim.tick_length, 0.001)
	sim.submit(Commands.cast_skill(player.id, "Q", enemy.pos))
	sim.step(sim.tick_length)
	var failed := false
	for event: Dictionary in sim.drain_events():
		if event.get("type") == "cast_failed" and event.get("reason") == "cooldown":
			failed = true
	assert_true(failed)
	var ready_tick := int(player.skill_ready_ticks["Q"])
	while sim.tick_count < ready_tick - 1:
		sim.step(sim.tick_length)
	sim.submit(Commands.cast_skill(player.id, "Q", enemy.pos))
	sim.step(sim.tick_length)
	assert_true(player.command is Commands.CastSkill)


func test_interrupted_windup_has_no_damage_or_cooldown() -> void:
	var registry := _registry()
	var zone := Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")
	var sim := WorldSim.new(zone, registry)
	var player := sim.spawn("player", Vector2i(1, 1), 0.0, 100.0)
	var enemy := sim.spawn("enemy", Vector2i(3, 1), 0.0, 200.0)
	player.skills["Q"] = "measured_thrust"
	sim.submit(Commands.cast_skill(player.id, "Q", enemy.pos))
	sim.step(sim.tick_length)
	player.dead = true
	for tick in range(int(round(0.55 / sim.tick_length))):
		sim.step(sim.tick_length)
	assert_eq(enemy.hp, 200.0)
	assert_eq(float(player.skill_ready_ticks.get("Q", 0.0)), 0.0)


func test_vfx_keeps_measured_thrust_range_width_and_cast_origin() -> void:
	var registry := _registry()
	var zone := Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")
	var world := WorldSim.new(zone, registry)
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(world, null, registry)
	layer.handle_event({
		"type": "skill_cast",
		"source": player.id,
		"skill": "measured_thrust",
		"aim": Vector2.RIGHT,
		"tick": 1,
	})
	var effects := layer.get_effects()
	assert_eq(effects.size(), 1)
	assert_eq(effects[0].art, "measured_thrust")
	assert_eq(effects[0].position, player.pos)
	assert_almost_eq(float(effects[0].params["length"]), 4.5, 0.001)
	assert_almost_eq(float(effects[0].params["width"]), 0.5, 0.001)
	assert_true(bool(effects[0].params["rectangular"]))
	assert_almost_eq(effects[0].duration_s, 0.22, 0.001)
