extends GutTest

const TEST_ROOT := "user://test_skill_loadout"

class FailingStore extends SaveStore:
	func save_character(_slot: String, _character: CharacterState) -> Dictionary:
		return {"ok": false, "error": "injected failure"}


class FailingWorldStore extends SaveStore:
	func save_world(_slot: String, _world: WorldState) -> Dictionary:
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
	assert_eq(panel.skill_label.text, "Piercing Point: line, range 3.5 tiles, width 0.6, 135% damage, cooldown 5s.\nGuarding Cut: 2 tile cone, 70°, 80% damage; +30% defense for 3s, cooldown 8s.\nQ: ember_lance  W: crescent_sweep  R: mending_gale")
	for i in range(panel.skill_choice.item_count):
		if panel.skill_choice.get_item_metadata(i) == "piercing_point":
			panel.skill_choice.select(i)
	var buttons: HBoxContainer = panel.skill_box.get_child(4)
	var assign_q: Button = buttons.get_child(0)
	assign_q.pressed.emit()
	assert_eq(view.character_state.skill_loadout["Q"], "piercing_point")
	assert_eq(panel.skill_label.text, "Piercing Point: line, range 3.5 tiles, width 0.6, 135% damage, cooldown 5s.\nGuarding Cut: 2 tile cone, 70°, 80% damage; +30% defense for 3s, cooldown 8s.\nQ: piercing_point  W: crescent_sweep  R: mending_gale")
	assert_engine_error_count(0, "Opening and updating the skill panel should not produce formatting errors")


func test_disabled_skill_controls_fit_the_scrolling_panel() -> void:
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.skill_state = func() -> Dictionary:
		return {"unlocked": ["piercing_point"], "loadout": {"Q": "piercing_point"}, "guarding_claim": "another", "character_id": "hero"}
	panel.skill_commit = func(_action: String, _slot: String, _skill: String) -> String:
		return ""
	panel.open_for({"id": "floor1_watchkeeper", "name": "Watchkeeper"}, null, null, "character:hero")
	await wait_process_frames(2)
	var scroll := panel.get_node("VBox/Scroll") as ScrollContainer
	assert_true(panel.skill_unlock.disabled)
	assert_true(panel.guarding_unlock.disabled)
	assert_eq(panel.guarding_unlock.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	assert_lte(panel.guarding_unlock.size.x, scroll.size.x)
	assert_gte(panel.guarding_unlock.size.y, panel.guarding_unlock.get_combined_minimum_size().y)
	assert_true(panel.skill_label.text.contains("Q: piercing_point"))
	assert_eq(panel.theme, MerchantPanel.INTERFACE_THEME)


func test_old_save_defaults_and_round_trip() -> void:
	var view := _view()
	var raw := view.character_state.to_dict()
	raw.erase("unlocked_skills")
	raw.erase("skill_loadout")
	var restored := CharacterState.from_dict(raw)
	assert_eq(restored.skill_loadout, CharacterState.DEFAULT_SKILLS)
	assert_false(restored.unlocked_skills.has("piercing_point"))
	assert_false(restored.unlocked_skills.has("guarding_cut"))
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


func _guarding_world(view: MainView) -> void:
	view.item_db = view.session.item_db
	view.world_state = WorldState.new()
	view.world_state.inventory = view.session.inventory
	view.inventory = view.world_state.inventory
	view.world.quest_flags = view.world_state.flags


func test_guarding_cut_unlock_select_save_and_world_claim() -> void:
	var view := _view()
	_guarding_world(view)
	assert_ne(view._commit_skill("select", "W", "guarding_cut"), "")
	assert_eq(view._commit_skill("unlock", "", "guarding_cut"), "")
	assert_ne(view._commit_skill("unlock", "", "guarding_cut"), "")
	view.player.skill_ready_ticks["W"] = float(view.world.tick_count) + 10.0
	assert_ne(view._commit_skill("select", "W", "guarding_cut"), "")
	view.player.skill_ready_ticks["W"] = 0.0
	assert_eq(view._commit_skill("select", "W", "guarding_cut"), "")
	var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
	var loaded_world: WorldState = view.save_store.load_world(view.save_slot, view.item_db).get("value")
	assert_has(loaded.unlocked_skills, "guarding_cut")
	assert_eq(loaded.skill_loadout["W"], "guarding_cut")
	assert_eq(loaded_world.flags.get("i02_guarding_cut.owner"), "hero")
	assert_eq(loaded.appearance, {"custom": "kept"})
	var moved := view.session._spawn_in_zone(view.zone, Vector2i(5, 2), "floor1")
	assert_eq(moved.skills["W"], "guarding_cut")


func test_guarding_and_close_arc_coexist_in_save_and_watchkeeper_panel() -> void:
	var view := _view()
	_guarding_world(view)
	view.character_state.unlocked_skills.append("close_arc")
	assert_ne(view._commit_skill("unlock", "", "close_arc"), "")
	assert_eq(view._commit_skill("unlock", "", "guarding_cut"), "")
	assert_eq(view._commit_skill("select", "Q", "close_arc"), "")
	assert_eq(view._commit_skill("select", "W", "guarding_cut"), "")
	var loaded: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
	assert_has(loaded.unlocked_skills, "close_arc")
	assert_has(loaded.unlocked_skills, "guarding_cut")
	assert_eq(loaded.skill_loadout["Q"], "close_arc")
	assert_eq(loaded.skill_loadout["W"], "guarding_cut")
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.skill_state = view._skill_state
	panel.skill_commit = view._commit_skill
	panel.open_for(view.world.get_npc("floor1_watchkeeper"), null, view.session.item_db, "character:%d" % view.player.id)
	var choices: Array = []
	for i in range(panel.skill_choice.item_count):
		choices.append(panel.skill_choice.get_item_metadata(i))
	assert_has(choices, "close_arc")
	assert_has(choices, "guarding_cut")
	assert_true(panel.guarding_unlock.visible)


func test_guarding_cut_failed_character_save_can_retry_reserved_claim() -> void:
	var view := _view()
	_guarding_world(view)
	view.save_slot = "guarding_partial"
	var owner := "character:%d" % view.player.id
	var sword := view.inventory.create("iron_sword", owner)
	assert_true(view.inventory.equip(owner, sword))
	view.save_store = FailingStore.new(TEST_ROOT, view.item_db)
	assert_ne(view._commit_skill("unlock", "", "guarding_cut"), "")
	assert_false(view.character_state.unlocked_skills.has("guarding_cut"))
	assert_eq(view.world_state.flags.get("i02_guarding_cut.owner"), "hero")
	assert_eq(view.inventory.owner_of(sword), owner)
	assert_eq(view.inventory.get_equipped(owner, "weapon"), sword)
	view.save_store = SaveStore.new(TEST_ROOT, view.item_db)
	var loaded_world: WorldState = view.save_store.load_world(view.save_slot, view.item_db).get("value")
	assert_eq(loaded_world.flags.get("i02_guarding_cut.owner"), "hero")
	assert_eq(loaded_world.inventory.items_of("character:hero"), [sword])
	assert_eq(loaded_world.inventory.get_equipped("character:hero", "weapon"), sword)
	view.world_state = loaded_world
	view.inventory = loaded_world.inventory
	view._sync_items_to_entity()
	view.character_state.id = "other"
	assert_ne(view._commit_skill("unlock", "", "guarding_cut"), "")
	view.character_state.id = "hero"
	assert_eq(view._commit_skill("unlock", "", "guarding_cut"), "")
	assert_has(view.character_state.unlocked_skills, "guarding_cut")
	var loaded_character: CharacterState = view.save_store.load_character(view.save_slot, "hero").get("value")
	assert_has(loaded_character.unlocked_skills, "guarding_cut")
	assert_eq(view.inventory.items_of(owner), [sword])
	assert_eq(view.inventory.get_equipped(owner, "weapon"), sword)
	assert_ne(view._commit_skill("unlock", "", "guarding_cut"), "")


func test_guarding_cut_claim_preserves_inventory_and_equipment_on_reload() -> void:
	var view := _view()
	_guarding_world(view)
	view.save_slot = "guarding_items"
	var owner := "character:%d" % view.player.id
	var sword := view.inventory.create("iron_sword", owner)
	var armor := view.inventory.create("reinforced_vest", owner)
	var potion := view.inventory.create("healing_draught", owner)
	var merchant_item := view.inventory.create("iron_sword", "merchant:test")
	assert_true(view.inventory.equip(owner, sword))
	assert_true(view.inventory.equip(owner, armor))
	var live_before := view.inventory.to_dict()
	assert_eq(view._commit_skill("unlock", "", "guarding_cut"), "")
	assert_eq(view.inventory.to_dict(), live_before)
	var loaded: WorldState = view.save_store.load_world(view.save_slot, view.item_db).get("value")
	assert_eq(loaded.inventory.items_of("character:hero"), [sword, armor, potion])
	assert_eq(loaded.inventory.items_of(owner), [])
	assert_eq(loaded.inventory.get_equipped("character:hero", "weapon"), sword)
	assert_eq(loaded.inventory.get_equipped("character:hero", "armor"), armor)
	assert_eq(loaded.inventory.owner_of(merchant_item), "merchant:test")
	view.world_state = loaded
	view.inventory = loaded.inventory
	view._sync_items_to_entity()
	assert_eq(view.inventory.items_of(owner), [sword, armor, potion])
	assert_eq(view.inventory.get_equipped(owner, "weapon"), sword)
	assert_eq(view.inventory.get_equipped(owner, "armor"), armor)


func test_guarding_cut_failed_world_save_preserves_live_inventory() -> void:
	var view := _view()
	_guarding_world(view)
	var owner := "character:%d" % view.player.id
	var sword := view.inventory.create("iron_sword", owner)
	assert_true(view.inventory.equip(owner, sword))
	var live_before := view.inventory.to_dict()
	view.save_store = FailingWorldStore.new(TEST_ROOT, view.item_db)
	assert_ne(view._commit_skill("unlock", "", "guarding_cut"), "")
	assert_eq(view.inventory.to_dict(), live_before)
	assert_false(view.world_state.flags.has("i02_guarding_cut.owner"))
	assert_false(view.character_state.unlocked_skills.has("guarding_cut"))


func test_guarding_cut_geometry_damage_buff_and_cooldown() -> void:
	var view := _view()
	var skill := view.registry.get_entry("skills", "guarding_cut")
	assert_true(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2.from_angle(deg_to_rad(35.0)) * 2.0))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2.from_angle(deg_to_rad(36.0))))
	assert_false(SkillSystem.in_shape(skill, Vector2.ZERO, Vector2.RIGHT, Vector2(2.01, 0.0)))
	view.player.skills["W"] = "guarding_cut"
	view.player.stats.defense = 10.0
	var inside := view.world.spawn("enemy", Vector2i(7, 2), 0.0, 500.0)
	var outside := view.world.spawn("enemy", Vector2i(7, 3), 0.0, 500.0)
	inside.stats.atk = 30.0
	var expected := 0.8 * Combat.compute_damage(view.world.effective_stats(view.player), view.world.effective_stats(inside), view.registry)
	view.world.submit(Commands.cast_skill(view.player.id, "W", view.player.pos + Vector2.RIGHT * 2.0))
	for tick in range(6):
		view.world.step(view.world.tick_length)
	assert_almost_eq(inside.hp, 500.0 - expected, 0.001)
	assert_eq(outside.hp, 500.0)
	assert_almost_eq(view.world.effective_stats(view.player).defense, 13.0, 0.001)
	var guarded_damage := Combat.compute_damage(view.world.effective_stats(inside), view.world.effective_stats(view.player), view.registry)
	assert_eq(view.player.buffs.size(), 1)
	var expiry := int(view.player.buffs[0]["expires_tick"])
	assert_almost_eq(float(view.player.skill_ready_ticks["W"]) - float(view.world.tick_count), 8.0 / view.world.tick_length, 0.01)
	view.world.submit(Commands.cast_skill(view.player.id, "W", view.player.pos + Vector2.RIGHT))
	view.world.step(view.world.tick_length)
	assert_eq(view.player.buffs.size(), 1)
	assert_almost_eq(inside.hp, 500.0 - expected, 0.001)
	while view.world.tick_count < expiry:
		view.world.step(view.world.tick_length)
	assert_almost_eq(view.world.effective_stats(view.player).defense, 10.0, 0.001)
	var normal_damage := Combat.compute_damage(view.world.effective_stats(inside), view.world.effective_stats(view.player), view.registry)
	assert_lt(guarded_damage, normal_damage)
	assert_true(view.player.buffs.is_empty())


func test_select_skill_refreshes_hud_icon_immediately() -> void:
	var view := _view()
	view.hud = HUD.new()
	autofree(view.hud)
	view.hud.setup(view.session, view.world, view.player, view.session.inventory, view.session.item_db, view.registry)
	view.character_state.unlocked_skills.append("piercing_point")
	var slot: HUD.SkillSlotComponent = view.hud.get_skill_slot("Q")
	var original := slot.icon_texture
	assert_eq(view._commit_skill("select", "Q", "piercing_point"), "")
	assert_eq(slot.icon_texture, SkillIcons.load_texture("res://assets/ui/icons/icon_piercing_point.png"))
	assert_ne(slot.icon_texture, original)
