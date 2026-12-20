extends GutTest

const TEST_ROOT := "user://test_saves/death_flow"
const TEST_SLOT := "test_slot"


func before_each() -> void:
	_clean_dir(TEST_ROOT)


func after_each() -> void:
	_clean_dir(TEST_ROOT)


func after_all() -> void:
	_clean_dir(TEST_ROOT)


func _clean_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	if dir != null:
		dir.list_dir_begin()
		var file_name := dir.get_next()
		while not file_name.is_empty():
			var full_sub := path.path_join(file_name)
			if dir.current_is_dir():
				if file_name != "." and file_name != "..":
					_clean_dir(full_sub)
			else:
				DirAccess.remove_absolute(full_sub)
			file_name = dir.get_next()
		dir.list_dir_end()
	DirAccess.remove_absolute(path)


func _finish_death_feedback(view: MainView) -> void:
	for _sequence in range(100):
		if view.death_screen.is_open():
			return
		if view.player_flash != null:
			view.player_flash.advance(view.player_flash.duration_s)
		if view.camera != null:
			view.camera.advance_shake(view.camera.shake_duration_s)
		view._process(0.016)


func test_death_waits_for_all_hit_feedback() -> void:
	var view := MainView.new()
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	autofree(view)
	view._ready()

	view.world.apply_damage(99, view.player, 1.0)
	view.world.apply_damage(99, view.player, 1.0)
	view.world.apply_damage(99, view.player, 9999.0)
	view._process(0.016)
	assert_true(view.player.dead)
	assert_true(view._death_persisted)
	assert_eq(view.player_input.process_mode, Node.PROCESS_MODE_DISABLED)
	var tick := view.world.tick_count
	for sequence in range(1, 4):
		assert_false(view.death_screen.is_open())
		assert_true(view.player_flash.active)
		assert_true(view.camera.shaking)
		assert_eq(view.camera.shake_seed, sequence)
		var flash_color: Color = view.player_flash.target.modulate
		view._handle_player_death({"type": "death", "target": view.player.id})
		assert_eq(view.world_state.cemetery.size(), 1)
		view.player_flash.advance(view.player_flash.duration_s * 0.5)
		view.camera.advance_shake(view.camera.shake_duration_s * 0.5)
		assert_gt(flash_color.r, view.player_flash.target.modulate.r)
		view._process(0.016)
		assert_false(view.death_screen.is_open())
		assert_eq(view.world.tick_count, tick)
		view.player_flash.advance(view.player_flash.duration_s)
		view.camera.advance_shake(view.camera.shake_duration_s)
		view._process(0.016)
	assert_true(view.death_screen.is_open())
	assert_true(view.death_screen.visible)
	assert_eq(view.world.tick_count, tick)


func test_death_screen_flow_full() -> void:
	# 1. Instantiate MainView with temporary save root
	var view := MainView.new()
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	autofree(view)
	view._ready()

	# Assert initial setup
	assert_not_null(view.player, "Player entity should be spawned")
	assert_not_null(view.character_state, "Character state should be created")
	assert_not_null(view.world_state, "World state should be created")
	assert_not_null(view.death_screen, "Death screen should be instantiated")
	assert_false(view.death_screen.is_open(), "Death screen should initially be closed")

	var char_a_id: String = view.character_state.id
	var char_a_name: String = view.character_state.name
	var char_a_level: int = view.character_state.level
	assert_false(char_a_id.is_empty(), "Character A ID must not be empty")

	# Spawn loot drop and capture old entities before death/respawn
	var loot_uid := view.inventory.create("iron_sword", "ground:floor1")
	view.hud.spawn_loot_drop({"type": "loot_drop", "items": [loot_uid], "tile": Vector2i(5, 5)})
	assert_gt(view.hud.get_loot_markers().size(), 0, "HUD should have loot markers before respawn")
	var old_enemy_entities := view.world.entities.values().duplicate()

	# 2. Kill the player
	view.world.apply_damage(99, view.player, 9999.0)
	assert_true(view.player.dead, "Player entity should be dead")

	# Step view to drain events and trigger death handler
	view._process(0.016)
	_finish_death_feedback(view)

	# 3. Assert DeathScreen is visible and shows cemetery entry
	assert_true(view.death_screen.is_open(), "Death screen should be open")
	assert_true(view.death_screen.visible, "Death screen should be visible")
	assert_eq(view.death_screen.name_label.text, char_a_name, "Name on death screen must match dead character")
	assert_eq(view.death_screen.level_label.text, str(char_a_level), "Level on death screen must match dead character")
	assert_eq(view.death_screen.zone_label.text, "floor1", "Zone on death screen must match dead character")
	assert_eq(view.death_screen.cause_label.text, "99", "Cause on death screen must match killer entity")
	assert_false(view.death_screen.date_label.text.is_empty(), "Date on death screen must not be empty")

	# Cemetery in WorldState has Char A
	assert_gte(view.world_state.cemetery.size(), 1, "Cemetery should have at least 1 entry")
	var cem_entry: Dictionary = view.world_state.cemetery[0]
	assert_eq(cem_entry.get("character_id", ""), char_a_id)
	assert_eq(cem_entry.get("name", ""), char_a_name)

	# Sim stepping should be stopped while death screen is open
	var tick_during: int = view.world.tick_count
	view._process(0.05)
	assert_eq(view.world.tick_count, tick_during, "Simulation must not step while death screen is open")

	# 4. Reject empty or whitespace name
	view.death_screen.name_input.text = "   "
	view.death_screen.start_button.pressed.emit()
	assert_true(view.death_screen.is_open(), "Death screen should remain open after empty name submission")
	assert_true(view.death_screen.error_label.visible, "Error label should be shown for empty name")

	view.death_screen.name_input.text = "A".repeat(CharacterNaming.MAX_NAME_LENGTH + 1)
	view.death_screen.start_button.pressed.emit()
	assert_true(view.death_screen.is_open())
	assert_true(view.death_screen.error_label.visible)
	assert_true(view.death_screen.error_label.text.contains("exceed"))
	assert_eq(view.character_state.id, char_a_id)

	# 5. Submit valid new character name
	var new_name := "Brand"
	view.death_screen.name_input.text = new_name
	view.death_screen.start_button.pressed.emit()

	# 6. Assert new character is alive, has different id, at entry, and cemetery preserved
	assert_false(view.death_screen.is_open(), "Death screen should close after valid respawn")
	assert_false(view.death_screen.visible, "Death screen should be hidden")
	assert_not_null(view.character_state, "New character state should exist")
	assert_eq(view.character_state.name, new_name, "New character name should match submitted name")
	assert_eq(view.character_state.status, "alive", "New character must be alive")
	assert_ne(view.character_state.id, char_a_id, "New character must have a different ID")
	var local_entry: Vector2i = view.zone.entry - view.chunked_world.chunk_offset(view.chunked_world.start_chunk)
	assert_eq(view.character_state.position, [float(local_entry.x), float(local_entry.y)], "New character should be at floor entry (chunk-local)")

	# Cemetery still has Char A's entry
	assert_gte(view.world_state.cemetery.size(), 1, "Cemetery must still contain prior entry")
	assert_eq(view.world_state.cemetery[0].get("character_id", ""), char_a_id)
	assert_eq(view.world_state.cemetery[0].get("name", ""), char_a_name)
	var saved_world_result := view.save_store.load_world(TEST_SLOT)
	assert_true(saved_world_result.get("ok", false))
	var saved_world: WorldState = saved_world_result.get("value")
	assert_eq(saved_world.cemetery[0].get("character_id", ""), char_a_id)
	assert_eq(saved_world.cemetery[0].get("name", ""), char_a_name)

	# New player entity in world is alive and positioned at zone entry
	assert_not_null(view.player, "New player entity should exist")
	assert_false(view.player.dead, "New player entity must be alive")
	assert_eq(Vector2i(view.player.pos), view.zone.entry, "New player entity position must be at zone entry")

	# Reset HUD loot markers and rebuild views verification
	assert_eq(view.hud.get_loot_markers().size(), 0, "HUD loot markers must be reset after respawn")
	assert_not_null(view.entity_layer, "EntityLayer must exist")
	var views := view.entity_layer.get_views()
	var new_enemy_count := 0
	for entity: Entity in view.world.entities.values():
		if entity.kind == "enemy":
			new_enemy_count += 1
			assert_true(view.entity_layer.has_entity_view(entity.id), "New enemy %d must have an EntityView" % entity.id)
			var ev: EntityView = view.entity_layer.get_entity_view(entity.id)
			assert_not_null(ev, "EntityView for enemy %d must not be null" % entity.id)
			assert_eq(ev.entity, entity, "EntityView.entity must match entity in new world")
			assert_false(old_enemy_entities.has(ev.entity), "EntityView must not point to an old entity from previous session")

	assert_gt(new_enemy_count, 0, "New world should have spawned enemies")
	for id_val: Variant in views.keys():
		var ev: EntityView = views[id_val]
		assert_true(view.world.entities.values().has(ev.entity), "Every EntityView.entity must belong to the new world")

	# 7. Sim runs again
	var tick_before_run: int = view.world.tick_count
	view._process(0.05)
	assert_gt(view.world.tick_count, tick_before_run, "Simulation should resume stepping after respawn")


func test_handoff_clears_held_input_and_persists_same_world() -> void:
	var view := MainView.new()
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	autofree(view)
	view._ready()

	var dead_id := view.character_state.id
	view.world_state.flags["handoff_flag"] = true
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, view.player.pos)
	assert_true(view.player_input.is_holding_right)

	view.world.apply_damage(99, view.player, 9999.0)
	view._process(0.016)
	_finish_death_feedback(view)
	assert_true(view.death_screen.is_open())
	view._handle_player_death({"type": "death", "target": view.player.id})
	assert_eq(view.world_state.cemetery.size(), 1)

	view.death_screen.name_input.text = "Successor"
	view.death_screen.start_button.pressed.emit()
	assert_false(view.death_screen.is_open())
	assert_false(view.player_input.is_holding_right)
	assert_eq(view.player_input.held_destination, Vector2.INF)
	assert_eq(view.player_input.world, view.world)
	assert_eq(view.player_input.player_id, view.player.id)
	assert_eq(view.player_input.process_mode, Node.PROCESS_MODE_INHERIT)
	assert_null(view.player_input.handle_process(0.2, view.player.pos + Vector2(2, 0)))
	assert_null(view.player.command)
	assert_not_null(view.player_input.handle_input(click, view.player.pos))

	var store := SaveStore.new(TEST_ROOT, view.item_db)
	var saved_world: WorldState = store.load_world(TEST_SLOT, view.item_db).get("value")
	assert_true(saved_world.flags.get("handoff_flag", false))
	assert_eq(saved_world.cemetery.size(), 1)
	assert_eq(saved_world.cemetery[0].get("character_id"), dead_id)
	assert_false(Lifecycle.load_playable(store, TEST_SLOT, dead_id, view.item_db).get("ok", false))
	assert_true(Lifecycle.load_playable(store, TEST_SLOT, view.character_state.id, view.item_db).get("ok", false))


func test_respawn_after_death_far_from_town_starts_in_town() -> void:
	var view := MainView.new()
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	autofree(view)
	view._ready()

	assert_not_null(view.chunked_world, "floor 1 must run on the chunked world")
	assert_true(view.chunked_world.is_loaded("floor1_x2_y1"), "the game starts in the town chunk")

	# Die far from town, on the south-east plains; the whole floor stays loaded.
	view.player.pos = Vector2(180.5, 110.5)
	view._process(0.016)
	assert_true(view.chunked_world.is_loaded("floor1_x2_y1"), "the town stays loaded away from it")
	assert_eq(view.zone.entry, Vector2i(93, 58), "the zone entry stays the town entry")

	view.world.apply_damage(99, view.player, 9999.0)
	view._process(0.016)
	_finish_death_feedback(view)
	assert_true(view.death_screen.is_open(), "the death screen opens")

	view.death_screen.name_input.text = "Wanderer"
	view.death_screen.start_button.pressed.emit()

	var town_entry := Vector2i(93, 58)
	assert_false(view.death_screen.is_open(), "the new character starts")
	assert_true(view.chunked_world.is_loaded("floor1_x2_y1"), "the town chunk is loaded for the respawn")
	assert_eq(Vector2i(view.player.pos), town_entry, "the new player spawns at the town entry")
	assert_true(view.zone.is_walkable(town_entry), "the town entry tile is walkable")
	assert_eq(view.character_state.position, [29.0, 26.0], "the new character is saved at the town entry, chunk-local")


func _enter_guardian_room(view: MainView) -> void:
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 14))
	view.session.update_chunks(entrance)
	view.player.pos = WorldSim.tile_center(entrance)
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)


func test_replacement_guardian_defeat_persists_and_recovers_after_diamond_loss() -> void:
	var view := MainView.new()
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	view._ready()
	view.world_state.bosses_defeated.append("floor1_warden")
	view.world.apply_damage(99, view.player, 9999.0)
	view._process(0.016)
	_finish_death_feedback(view)
	view.death_screen.name_input.text = "Wanderer"
	view.death_screen.start_button.pressed.emit()
	assert_false(view.death_screen.is_open())
	assert_has(view.world.bosses_defeated, "floor1_warden")
	_enter_guardian_room(view)
	var guardian: Entity = null
	for entity: Entity in view.world.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			guardian = entity
	assert_not_null(guardian)
	if guardian == null:
		view.free()
		return
	view.world.apply_damage(view.player.id, guardian, guardian.hp + 1.0)
	assert_has(view.world_state.bosses_defeated, "floor1_ruin_guardian")
	var items := view.inventory.items_of("character:%d" % view.player.id)
	assert_eq(items.size(), 1)
	if items.is_empty():
		view.free()
		return
	var diamond: int = items[0]
	assert_eq(view.inventory.def_id_of(diamond), "quest_diamond")
	var character_id := view.character_state.id
	assert_true(view.save_now().get("ok", false))
	view.free()

	LaunchRequest.mode = "continue"
	LaunchRequest.character_id = character_id
	var restored := MainView.new()
	restored.save_root = TEST_ROOT
	restored.save_slot = TEST_SLOT
	autofree(restored)
	restored._ready()
	assert_eq(restored.character_state.id, character_id)
	assert_eq(restored.player.tile(), restored.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 16)))
	_enter_guardian_room(restored)
	assert_has(restored.world_state.bosses_defeated, "floor1_warden")
	assert_has(restored.world_state.bosses_defeated, "floor1_ruin_guardian")
	assert_has(restored.inventory.items_of("character:%d" % restored.player.id), diamond)
	restored.world.step(restored.world.tick_length)
	for entity: Entity in restored.world.entities.values():
		assert_ne(entity.spawn_id, "floor1_ruin_guardian")
	assert_true(restored.inventory.transfer(diamond, "consumed"))
	restored.world.step(restored.world.tick_length)
	var returned := false
	for entity: Entity in restored.world.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			returned = true
	assert_true(returned)
	assert_false(restored.world_state.bosses_defeated.has("floor1_ruin_guardian"))
	assert_has(restored.world_state.bosses_defeated, "floor1_warden")


func test_death_save_failure_blocks_new_character() -> void:
	var temp_root := TEST_ROOT.path_join("fail_store")
	_clean_dir(temp_root)
	var view := MainView.new()
	view.save_root = temp_root
	view.save_slot = "fail_slot"
	autofree(view)
	view._ready()

	assert_not_null(view.player, "Player should be spawned")
	assert_not_null(view.character_state, "Character state should exist")
	var orig_char_name := view.character_state.name

	# Make store unwritable by pointing save_store to a subpath of a regular file
	var blocker := temp_root.path_join("file_blocker")
	var f := FileAccess.open(blocker, FileAccess.WRITE)
	f.store_string("blocker")
	f.close()
	view.save_store = SaveStore.new(blocker.path_join("unwritable_root"), view.item_db)

	# Kill the player
	view.world.apply_damage(99, view.player, 9999.0)
	assert_true(view.player.dead, "Player should be dead")

	# Step view to trigger death handler
	view._process(0.016)
	_finish_death_feedback(view)

	# Assert death screen is open and shows error
	assert_true(view.death_screen.is_open(), "Death screen should be open")
	assert_true(view.death_screen.error_label.visible, "Error label should be visible on save failure")
	assert_false(view.death_screen.error_label.text.is_empty(), "Error text should describe failure")
	assert_eq(view.death_screen.name_label.text, orig_char_name, "Death screen should show dying character name, not fallback")

	# Attempt to create new character while store is failing
	view.death_screen.name_input.text = "NewHero"
	view.death_screen.start_button.pressed.emit()

	# Assert new character is blocked: death screen stays open, error still visible, character not created
	assert_true(view.death_screen.is_open(), "Death screen must remain open when death persistence fails")
	assert_true(view.death_screen.error_label.visible, "Error label must stay visible")
	assert_true(view.player.dead, "Player entity must remain dead")
	assert_eq(view.character_state.name, orig_char_name, "No new character should be created")

	assert_engine_error_count(2, "Unwritable directory should trigger 2 engine errors on failed directory creation")

	_clean_dir(temp_root)


func test_corrupt_world_file_stays_byte_identical() -> void:
	var corrupt_root := TEST_ROOT.path_join("corrupt_test")
	_clean_dir(corrupt_root)
	var store := SaveStore.new(corrupt_root)
	var slot := "corrupt_slot"
	var world_path := store.get_world_file_path(slot)
	DirAccess.make_dir_recursive_absolute(world_path.get_base_dir())

	var corrupt_data := "{\"corrupted_json\": [bad_syntax_no_close..."
	var f := FileAccess.open(world_path, FileAccess.WRITE)
	f.store_string(corrupt_data)
	f.close()

	var original_bytes := FileAccess.get_file_as_bytes(world_path)
	assert_gt(original_bytes.size(), 0, "Corrupt world file should have bytes")

	var view := MainView.new()
	view.save_root = corrupt_root
	view.save_slot = slot
	autofree(view)
	view._ready()

	var after_bytes := FileAccess.get_file_as_bytes(world_path)
	assert_eq(after_bytes, original_bytes, "Corrupt world.json must stay byte-identical after starting MainView")
	assert_null(view.world_state, "world_state should remain null on load failure")

	assert_push_error_count(1, "Loading corrupt world file must push_error")

	_clean_dir(corrupt_root)


const PlayerDesignCandidate = preload("res://src/view/player_design_candidate.gd")


func test_guardian_travel_death_successor_and_reload_keep_current_layered_appearance() -> void:
	LaunchRequest.reset()
	var view: MainView = autofree(MainView.new())
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	view._ready()
	var old_player_id := view.player.id
	var owner := "character:%d" % old_player_id
	assert_true(view._commit_outfit("claim_surveyor", owner))
	assert_true(view._commit_outfit("surveyor", owner))
	var bow := view.inventory.create("hunting_bow", owner)
	var plate := view.inventory.create("iron_plate", owner)
	assert_true(view.inventory.equip(owner, bow))
	assert_true(view.inventory.equip(owner, plate))
	view._update_views()
	_enter_guardian_room(view)
	assert_ne(view.player.id, old_player_id)
	owner = "character:%d" % view.player.id
	assert_eq(view.inventory.get_equipped(owner, "weapon"), bow)
	assert_eq(view.inventory.get_equipped(owner, "armor"), plate)
	var design := view.player_sprite as PlayerDesignCandidate
	assert_not_null(design)
	if design == null:
		return
	assert_eq(design.weapon_id, "hunting_bow")
	assert_eq(design.armor_id, "iron_plate")
	assert_eq(design.armor_outfit, "surveyor")
	view.world.apply_damage(99, view.player, 1.0)
	view._update_views()
	assert_not_null(view.player_flash)
	if view.player_flash == null:
		return
	assert_true(view.player_flash.active)
	assert_eq(view.player_flash.target, design)
	view.world.apply_damage(99, view.player, view.player.hp + 1.0)
	view._update_views()
	assert_true(view.player.dead)
	assert_eq(design.current_anim, "death")
	assert_eq(design.weapon_id, "hunting_bow")
	assert_true(design.armor_sprite.visible)
	assert_eq(view.inventory.get_equipped(owner, "weapon"), 0)
	_finish_death_feedback(view)
	assert_true(view.death_screen.is_open())
	var dead_id := view.character_state.id
	view.death_screen.name_input.text = "Rook"
	view.death_screen.start_button.pressed.emit()
	assert_false(view.player.dead)
	assert_ne(view.character_state.id, dead_id)
	assert_eq(view.character_state.selected_outfit, "default")
	var successor := view.player_sprite as PlayerDesignCandidate
	assert_not_null(successor)
	if successor == null:
		return
	assert_eq(successor.current_anim, "idle")
	assert_eq(successor.weapon_id, PlayerDesignCandidate.DEFAULT_WEAPON)
	assert_eq(successor.armor_id, "")
	var title: TitleMenu = autofree(TitleMenu.new())
	title.setup(TEST_ROOT, TEST_SLOT)
	assert_false(title.continue_button.disabled)
	title.continue_button.pressed.emit()
	var restored: MainView = autofree(MainView.new())
	restored.save_root = TEST_ROOT
	restored.save_slot = TEST_SLOT
	restored._ready()
	LaunchRequest.reset()
	assert_eq(restored.character_state.id, view.character_state.id)
	assert_eq(restored.character_state.selected_outfit, "default")
	var reloaded := restored.player_sprite as PlayerDesignCandidate
	assert_not_null(reloaded)
	if reloaded == null:
		return
	assert_eq(reloaded.current_anim, "idle")
	assert_eq(reloaded.weapon_id, PlayerDesignCandidate.DEFAULT_WEAPON)
	assert_eq(reloaded.armor_id, "")


class FailingSuccessorStore extends SaveStore:
	var fail_character: bool = true

	func save_character(slot: String, character_state: CharacterState) -> Dictionary:
		if fail_character:
			return {"ok": false, "error": "simulated successor save failure", "value": null}
		return super.save_character(slot, character_state)


func test_successor_creation_failure_remains_visible_and_can_retry() -> void:
	var view := MainView.new()
	view.save_root = TEST_ROOT
	view.save_slot = TEST_SLOT
	autofree(view)
	view._ready()
	view.world.apply_damage(99, view.player, 9999.0)
	view._process(0.016)
	_finish_death_feedback(view)
	assert_true(view.death_screen.is_open())
	var dead_id := view.character_state.id
	var store := FailingSuccessorStore.new(TEST_ROOT, view.save_store.item_db)
	view.save_store = store

	view.death_screen.name_input.text = "Successor"
	view.death_screen.start_button.pressed.emit()
	assert_true(view.death_screen.is_open())
	assert_eq(view.death_screen.error_label.text, "simulated successor save failure")
	assert_true(view.death_screen.error_label.visible)
	assert_eq(view.character_state.id, dead_id)
	assert_eq(view.player_input.process_mode, Node.PROCESS_MODE_DISABLED)

	store.fail_character = false
	view.death_screen.start_button.pressed.emit()
	assert_false(view.death_screen.is_open())
	assert_eq(view.character_state.name, "Successor")
	assert_ne(view.character_state.id, dead_id)
