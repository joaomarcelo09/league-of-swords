extends GutTest

const TEST_ROOT := "user://test_turning_blade"

class FailingStore extends SaveStore:
	func save_character(_slot: String, _character: CharacterState) -> Dictionary:
		return {"ok": false, "error": "injected failure"}


func _view() -> MainView:
	var view := MainView.new()
	autofree(view)
	view.registry = DataRegistry.new()
	view.registry.load_dir("res://data")
	view.zone = Zone.load_files("res://data/zones/floor1/tavi_house.map", "res://data/zones/floor1/tavi_house.json")
	view.session = GameSession.new(view.zone, view.registry)
	view.world = view.session.world
	view.player = view.session.spawn_player(Vector2i(5, 2))
	view.character_state = CharacterState.new()
	view.character_state.id = "hero"
	view.character_state.name = "Hero"
	view.character_state.zone = "floor1"
	view.character_state.stats = view.player.stats.duplicate()
	view.save_slot = "turning_blade"
	view.save_store = SaveStore.new(TEST_ROOT, view.session.item_db)
	return view


func test_tavi_unlock_and_loadout_survive_reload_and_travel() -> void:
	var view := _view()
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.skill_state = view._skill_state
	panel.skill_commit = view._commit_skill
	panel.open_for(view.world.get_npc("floor1_city_merchant"), null, view.session.item_db, "character:%d" % view.player.id)
	assert_true(panel.skill_box.visible)
	assert_eq(panel.skill_unlock.text, "Unlock Turning Blade")
	panel.skill_unlock.pressed.emit()
	assert_eq(panel.skill_unlock.text, "Turning Blade unlocked")
	assert_true(panel.skill_unlock.disabled)
	assert_eq(view.character_state.skill_loadout, CharacterState.DEFAULT_SKILLS)
	assert_ne(view._commit_skill("unlock", "", "turning_blade"), "")
	for slot: String in ["Q", "W", "R"]:
		assert_eq(view._commit_skill("select", slot, "turning_blade"), "")
		var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
		assert_true(loaded.unlocked_skills.has("turning_blade"))
		assert_eq(loaded.skill_loadout[slot], "turning_blade")
		for other: String in ["Q", "W", "R"]:
			if other != slot:
				assert_eq(loaded.skill_loadout[other], CharacterState.DEFAULT_SKILLS[other])
		assert_eq(view._commit_skill("select", slot, CharacterState.DEFAULT_SKILLS[slot]), "")
	assert_eq(view._commit_skill("select", "Q", "turning_blade"), "")
	var moved := view.session._spawn_in_zone(view.zone, Vector2i(5, 2), "floor1")
	assert_eq(moved.skills["Q"], "turning_blade")


func test_turning_blade_and_guarding_cut_coexist_in_save_and_panel() -> void:
	var view := _view()
	view.character_state.unlocked_skills.append("guarding_cut")
	view.character_state.skill_loadout["W"] = "guarding_cut"
	assert_eq(view._commit_skill("unlock", "", "turning_blade"), "")
	assert_eq(view._commit_skill("select", "Q", "turning_blade"), "")
	var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
	assert_has(loaded.unlocked_skills, "guarding_cut")
	assert_has(loaded.unlocked_skills, "turning_blade")
	assert_eq(loaded.skill_loadout["W"], "guarding_cut")
	assert_eq(loaded.skill_loadout["Q"], "turning_blade")
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.skill_state = view._skill_state
	panel.skill_commit = view._commit_skill
	panel.open_for(view.world.get_npc("floor1_city_merchant"), null, view.session.item_db, "character:%d" % view.player.id)
	var choices: Array = []
	for i in range(panel.skill_choice.item_count):
		choices.append(panel.skill_choice.get_item_metadata(i))
	assert_has(choices, "guarding_cut")
	assert_has(choices, "turning_blade")


func test_failed_unlock_does_not_grant_skill() -> void:
	var view := _view()
	view.save_store = FailingStore.new(TEST_ROOT, view.session.item_db)
	assert_ne(view._commit_skill("unlock", "", "turning_blade"), "")
	assert_false(view.character_state.unlocked_skills.has("turning_blade"))


func test_circle_boundaries_cast_and_cooldown() -> void:
	var view := _view()
	var skill := view.registry.get_entry("skills", "turning_blade")
	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		assert_true(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, direction * 1.5))
		assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, direction * 1.501))
	view.player.skills["Q"] = "turning_blade"
	var targets: Array[Entity] = []
	for tile: Vector2i in [Vector2i(6, 2), Vector2i(4, 2), Vector2i(5, 1), Vector2i(5, 3)]:
		targets.append(view.world.spawn("enemy", tile, 0.0, 500.0))
	var beyond := view.world.spawn("enemy", Vector2i(7, 2), 0.0, 500.0)
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT))
	var events: Array[Dictionary] = []
	for tick in range(int(round(0.35 / view.world.tick_length))):
		view.world.step(view.world.tick_length)
		events.append_array(view.world.drain_events())
	for target: Entity in targets:
		assert_not_null(target)
		if target == null:
			continue
		var hits := 0
		for event: Dictionary in events:
			if event.get("type") == "damage" and event.get("source") == view.player.id and event.get("target") == target.id:
				hits += 1
		assert_eq(hits, 1)
	assert_not_null(beyond)
	if beyond != null:
		assert_eq(beyond.hp, 500.0)
	var ready := float(view.player.skill_ready_ticks["Q"])
	assert_almost_eq(ready - float(view.world.tick_count), 7.0 / view.world.tick_length, 0.001)
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT))
	view.world.step(view.world.tick_length)
	assert_true(view.world.drain_events().any(func(event: Dictionary) -> bool: return event.get("type") == "cast_failed" and event.get("reason") == "cooldown"))
	while float(view.world.tick_count) < ready - 1.0:
		view.world.step(view.world.tick_length)
		view.world.drain_events()
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT))
	view.world.step(view.world.tick_length)
	assert_true(view.player.command is Commands.CastSkill)


func test_selection_rejects_casting_and_cooldown() -> void:
	var view := _view()
	assert_eq(view._commit_skill("unlock", "", "turning_blade"), "")
	view.player.command = Commands.cast_skill(view.player.id, "Q", Vector2.RIGHT)
	assert_ne(view._commit_skill("select", "Q", "turning_blade"), "")
	view.player.command = null
	view.player.skill_ready_ticks["Q"] = float(view.world.tick_count) + 10.0
	assert_ne(view._commit_skill("select", "Q", "turning_blade"), "")
	assert_eq(view.character_state.skill_loadout, CharacterState.DEFAULT_SKILLS)


func test_ring_uses_simulation_radius() -> void:
	var view := _view()
	var skill := view.registry.get_entry("skills", "turning_blade")
	var shape := VfxLayer.shape_params(view.registry, "turning_blade", VfxLayer.KIND_CIRCLE)
	assert_eq(shape["radius"], skill["radius"])
	assert_eq(shape["range"], 0.0)
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(view.world, null, view.registry)
	layer.handle_event({
		"type": "skill_cast",
		"source": view.player.id,
		"skill": "turning_blade",
		"aim": Vector2.RIGHT,
		"tick": 1,
	})
	var effects := layer.get_effects()
	assert_eq(effects.size(), 1)
	assert_eq(effects[0].art, "turning_blade")
	assert_eq(effects[0].position, view.player.pos)
	assert_almost_eq(float(effects[0].params["radius"]), float(skill["radius"]), 0.001)
	assert_true(bool(effects[0].params["fixed_radius"]))
	assert_almost_eq(effects[0].duration_s, 0.25, 0.001)
