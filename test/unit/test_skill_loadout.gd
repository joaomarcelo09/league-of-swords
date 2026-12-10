extends GutTest

const TEST_ROOT := "user://test_skill_loadout"

class FailingStore extends SaveStore:
	func save_character(_slot: String, _character: CharacterState) -> Dictionary:
		return {"ok": false, "error": "injected failure"}


func _view() -> MainView:
	var view := MainView.new()
	autofree(view)
	view.registry = DataRegistry.new()
	view.registry.load_dir("res://data")
	view.zone = Zone.load_files("res://data/zones/floor1/watchkeeper_house.map", "res://data/zones/floor1/watchkeeper_house.json")
	view.session = GameSession.new(view.zone, view.registry)
	view.world = view.session.world
	view.player = view.session.spawn_player(Vector2i(5, 2))
	view.character_state = CharacterState.new()
	view.character_state.id = "hero"
	view.character_state.name = "Hero"
	view.character_state.zone = "floor1"
	view.character_state.stats = view.player.stats.duplicate()
	view.character_state.appearance = {"custom": "kept"}
	view.save_slot = "loadout"
	view.save_store = SaveStore.new(TEST_ROOT, view.session.item_db)
	return view


func test_watchkeeper_skill_panel_formats_and_assigns_loadout() -> void:
	var view := _view()
	view.character_state.unlocked_skills.append("piercing_point")
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.skill_state = view._skill_state
	panel.skill_commit = view._commit_skill
	panel.open_for(view.world.get_npc("floor1_watchkeeper"), null, view.session.item_db, "character:%d" % view.player.id)
	assert_true(panel.is_shown())
	assert_true(panel.skill_box.visible)
	assert_eq(panel.skill_label.text, "Piercing Point: line, range 3.5 tiles, width 0.6, 135% damage, cooldown 5s.\nQ: ember_lance  W: crescent_sweep  R: mending_gale")
	for i in range(panel.skill_choice.item_count):
		if panel.skill_choice.get_item_metadata(i) == "piercing_point":
			panel.skill_choice.select(i)
	var buttons: HBoxContainer = panel.skill_box.get_child(3)
	var assign_q: Button = buttons.get_child(0)
	assign_q.pressed.emit()
	assert_eq(view.character_state.skill_loadout["Q"], "piercing_point")
	assert_eq(panel.skill_label.text, "Piercing Point: line, range 3.5 tiles, width 0.6, 135% damage, cooldown 5s.\nQ: piercing_point  W: crescent_sweep  R: mending_gale")
	assert_engine_error_count(0, "Opening and updating the skill panel should not produce formatting errors")


func test_old_save_defaults_and_round_trip() -> void:
	var view := _view()
	var raw := view.character_state.to_dict()
	raw.erase("unlocked_skills")
	raw.erase("skill_loadout")
	var restored := CharacterState.from_dict(raw)
	assert_eq(restored.skill_loadout, CharacterState.DEFAULT_SKILLS)
	assert_false(restored.unlocked_skills.has("piercing_point"))
	assert_eq(restored.appearance, {"custom": "kept"})


func test_unlock_selection_persistence_and_restrictions() -> void:
	var view := _view()
	view.character_state.unlocked_outfits.append("wayfarer")
	view.character_state.selected_outfit = "wayfarer"
	assert_ne(view._commit_skill("select", "Q", "piercing_point"), "")
	assert_eq(view._commit_skill("unlock", "", "piercing_point"), "")
	assert_ne(view._commit_skill("unlock", "", "piercing_point"), "")
	assert_ne(view._commit_skill("select", "E", "piercing_point"), "")
	assert_ne(view._commit_skill("select", "Q", "missing"), "")
	view.player.command = Commands.cast_skill(view.player.id, "Q", Vector2.RIGHT)
	assert_ne(view._commit_skill("select", "Q", "piercing_point"), "")
	view.player.command = null
	view.player.skill_ready_ticks["Q"] = float(view.world.tick_count) + 10.0
	assert_ne(view._commit_skill("select", "Q", "piercing_point"), "")
	view.player.skill_ready_ticks["Q"] = 0.0
	assert_eq(view._commit_skill("select", "Q", "piercing_point"), "")
	var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
	assert_eq(loaded.skill_loadout["Q"], "piercing_point")
	assert_eq(loaded.unlocked_outfits, ["wayfarer"])
	assert_eq(loaded.selected_outfit, "wayfarer")
	assert_eq(loaded.appearance, {"custom": "kept"})
	assert_eq(view._commit_skill("select", "Q", "ember_lance"), "")


func test_failed_unlock_has_no_partial_grant() -> void:
	var view := _view()
	view.save_store = FailingStore.new(TEST_ROOT, view.session.item_db)
	assert_ne(view._commit_skill("unlock", "", "piercing_point"), "")
	assert_false(view.character_state.unlocked_skills.has("piercing_point"))
	assert_eq(view.player.skills, CharacterState.DEFAULT_SKILLS)


func test_skill_transactions_save_live_character_snapshot() -> void:
	var view := _view()
	view.player.pos = Vector2(5.25, 2.25)
	view.player.level = 3
	view.player.xp = 42
	view.player.hp = 31.0
	view.player.stats.max_hp = 125.0
	assert_eq(view._commit_skill("unlock", "", "piercing_point"), "")
	var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
	assert_eq(loaded.position, [5.25, 2.25])
	assert_eq(loaded.level, 3)
	assert_eq(loaded.xp, 42)
	assert_eq(loaded.hp, 31.0)
	assert_eq(loaded.stats.max_hp, 125.0)
	assert_true(loaded.unlocked_skills.has("piercing_point"))
	view.player.pos = Vector2(5.75, 2.25)
	view.player.level = 4
	view.player.xp = 57
	view.player.hp = 22.0
	view.player.stats.max_hp = 140.0
	assert_eq(view._commit_skill("select", "Q", "piercing_point"), "")
	loaded = view.save_store.load_character(view.save_slot, "hero").get("value")
	assert_eq(loaded.position, [5.75, 2.25])
	assert_eq(loaded.level, 4)
	assert_eq(loaded.xp, 57)
	assert_eq(loaded.hp, 22.0)
	assert_eq(loaded.stats.max_hp, 140.0)
	assert_eq(loaded.skill_loadout["Q"], "piercing_point")


func test_failed_skill_transaction_preserves_character_snapshot() -> void:
	var view := _view()
	var before := view.character_state.to_dict()
	view.player.level = 3
	view.player.hp = 25.0
	view.save_store = FailingStore.new(TEST_ROOT, view.session.item_db)
	assert_ne(view._commit_skill("unlock", "", "piercing_point"), "")
	assert_eq(view.character_state.to_dict(), before)
	assert_eq(view.player.skills, CharacterState.DEFAULT_SKILLS)


func test_point_geometry_and_travel_cooldown() -> void:
	var view := _view()
	var skill := view.registry.get_entry("skills", "piercing_point")
	assert_true(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(3.5, 0.3)))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(2.0, 0.31)))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(3.51, 0.0)))
	view.player.skills["Q"] = "piercing_point"
	view.player.skill_ready_ticks["Q"] = float(view.world.tick_count) + 20.0
	var moved := view.session._spawn_in_zone(view.zone, Vector2i(5, 2), "floor1")
	assert_eq(moved.skills["Q"], "piercing_point")
	assert_eq(float(moved.skill_ready_ticks["Q"]), 20.0)


func test_point_cast_hits_only_the_line_and_starts_cooldown() -> void:
	var view := _view()
	view.player.skills["Q"] = "piercing_point"
	var inside := view.world.spawn("enemy", Vector2i(7, 2), 0.0, 500.0)
	var outside := view.world.spawn("enemy", Vector2i(7, 3), 0.0, 500.0)
	view.world.submit(Commands.cast_skill(view.player.id, "Q", view.player.pos + Vector2.RIGHT * 3.0))
	for tick in range(15):
		view.world.step(view.world.tick_length)
	assert_lt(inside.hp, 500.0)
	assert_eq(outside.hp, 500.0)
	assert_gt(float(view.player.skill_ready_ticks["Q"]), float(view.world.tick_count))
