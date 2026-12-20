extends GutTest

const TEST_ROOT := "user://test_close_arc"

class FailingStore extends SaveStore:
	func save_character(_slot: String, _character: CharacterState) -> Dictionary:
		return {"ok": false, "error": "injected failure"}


func _view() -> MainView:
	var view := MainView.new()
	autofree(view)
	view.registry = DataRegistry.new()
	view.registry.load_dir("res://data")
	view.zone = Zone.load_files("res://data/zones/floor1/orrin_workshop.map", "res://data/zones/floor1/orrin_workshop.json")
	view.session = GameSession.new(view.zone, view.registry)
	view.world = view.session.world
	view.player = view.session.spawn_player(Vector2i(5, 2))
	view.character_state = CharacterState.new()
	view.character_state.id = "hero"
	view.character_state.name = "Hero"
	view.character_state.zone = "floor1"
	view.character_state.stats = view.player.stats.duplicate()
	view.save_slot = "close_arc"
	view.save_store = SaveStore.new(TEST_ROOT, view.session.item_db)
	return view


func test_orrin_unlock_and_loadout_survive_reload_and_travel() -> void:
	var view := _view()
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.skill_state = view._skill_state
	panel.skill_commit = view._commit_skill
	panel.open_for(view.world.get_npc("floor1_smith"), null, view.session.item_db, "character:%d" % view.player.id)
	assert_true(panel.skill_box.visible)
	assert_eq(panel.skill_unlock.text, "Unlock Close Arc")
	panel.skill_unlock.pressed.emit()
	assert_eq(panel.skill_unlock.text, "Close Arc unlocked")
	assert_true(panel.skill_unlock.disabled)
	assert_ne(view._commit_skill("unlock", "", "close_arc"), "")
	for slot: String in ["Q", "W", "R"]:
		assert_eq(view._commit_skill("select", slot, "close_arc"), "")
		var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
		assert_true(loaded.unlocked_skills.has("close_arc"))
		assert_eq(loaded.skill_loadout[slot], "close_arc")
		for other: String in ["Q", "W", "R"]:
			if other != slot:
				assert_eq(loaded.skill_loadout[other], CharacterState.DEFAULT_SKILLS[other])
		assert_eq(view._commit_skill("select", slot, CharacterState.DEFAULT_SKILLS[slot]), "")
	assert_eq(view._commit_skill("select", "Q", "close_arc"), "")
	var moved := view.session._spawn_in_zone(view.zone, Vector2i(5, 2), "floor1")
	assert_eq(moved.skills["Q"], "close_arc")


func test_failed_unlock_does_not_grant_skill() -> void:
	var view := _view()
	view.save_store = FailingStore.new(TEST_ROOT, view.session.item_db)
	assert_ne(view._commit_skill("unlock", "", "close_arc"), "")
	assert_false(view.character_state.unlocked_skills.has("close_arc"))


func test_cone_boundaries_cast_and_cooldown() -> void:
	var view := _view()
	var skill := view.registry.get_entry("skills", "close_arc")
	assert_true(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(1.7, 0)))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(1.701, 0)))
	for side in [-1.0, 1.0]:
		assert_true(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2.from_angle(deg_to_rad(70.0 * side))))
		assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2.from_angle(deg_to_rad(70.1 * side))))
	view.player.skills["Q"] = "close_arc"
	var inside := view.world.spawn("enemy", Vector2i(6, 2), 0.0, 500.0)
	var beyond := view.world.spawn("enemy", Vector2i(7, 2), 0.0, 500.0)
	var behind := view.world.spawn("enemy", Vector2i(4, 2), 0.0, 500.0)
	assert_not_null(inside)
	assert_not_null(beyond)
	assert_not_null(behind)
	if inside == null or beyond == null or behind == null:
		return
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT))
	var cast_events: Array[Dictionary] = []
	for tick in range(int(round(0.15 / view.world.tick_length))):
		view.world.step(view.world.tick_length)
		cast_events.append_array(view.world.drain_events())
	var hits := 0
	for event: Dictionary in cast_events:
		if event.get("type") == "damage" and event.get("source") == view.player.id and event.get("target") == inside.id:
			hits += 1
	assert_eq(hits, 1)
	assert_eq(beyond.hp, 500.0)
	assert_eq(behind.hp, 500.0)
	var ready := float(view.player.skill_ready_ticks["Q"])
	assert_almost_eq(ready - float(view.world.tick_count), 4.0 / view.world.tick_length, 0.001)
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT))
	view.world.step(view.world.tick_length)
	var events := view.world.drain_events()
	assert_true(events.any(func(event: Dictionary) -> bool: return event.get("type") == "cast_failed" and event.get("reason") == "cooldown"))
	while float(view.world.tick_count) < ready - 1.0:
		view.world.step(view.world.tick_length)
		view.world.drain_events()
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT))
	view.world.step(view.world.tick_length)
	assert_true(view.player.command is Commands.CastSkill)


func test_selection_rejects_casting_and_cooldown() -> void:
	var view := _view()
	assert_eq(view._commit_skill("unlock", "", "close_arc"), "")
	view.player.command = Commands.cast_skill(view.player.id, "Q", Vector2.RIGHT)
	assert_ne(view._commit_skill("select", "Q", "close_arc"), "")
	view.player.command = null
	view.player.skill_ready_ticks["Q"] = float(view.world.tick_count) + 10.0
	assert_ne(view._commit_skill("select", "Q", "close_arc"), "")
	assert_eq(view.character_state.skill_loadout, CharacterState.DEFAULT_SKILLS)


func test_vfx_preserves_close_arc_direction_reach_and_target_center() -> void:
	var view := _view()
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(view.world, null, view.registry)
	layer.handle_event({
		"type": "skill_cast",
		"source": view.player.id,
		"skill": "close_arc",
		"aim": Vector2.UP,
		"tick": 1,
	})
	var effects := layer.get_effects()
	assert_eq(effects.size(), 1)
	assert_eq(effects[0].art, "close_arc")
	assert_eq(effects[0].position, view.player.pos)
	assert_eq(effects[0].params["dir"], Vector2.UP)
	assert_almost_eq(float(effects[0].params["range"]), 1.7, 0.001)
	assert_almost_eq(float(effects[0].params["angle_deg"]), 140.0, 0.001)
	assert_almost_eq(effects[0].duration_s, 0.2, 0.001)
