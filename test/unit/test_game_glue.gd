extends GutTest

const MAP_PATH := "res://data/zones/floor1/test_arena.map"
const JSON_PATH := "res://data/zones/floor1/test_arena.json"
const DATA_DIR := "res://data"

var _registry: DataRegistry = null
var _zone: Zone = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(MAP_PATH, JSON_PATH)


func test_ground_move_feedback_placement_repeats_fades_and_clears_on_travel() -> void:
	var view: MainView = autofree(MainView.new())
	view.zone_view = ZoneView.new()
	view.add_child(view.zone_view)
	view.vfx_layer = VfxLayer.new()
	view.add_child(view.vfx_layer)
	var first := Vector2(2.25, 1.5)
	var second := Vector2(3.5, 2.75)
	view._on_ground_move_requested(first)
	view._on_ground_move_requested(second)
	var effects := view.vfx_layer.get_effects()
	assert_eq(effects.size(), 2)
	if effects.size() == 2:
		assert_eq(effects[0].position, view.zone_view.entity_to_world(first))
		assert_eq(effects[1].position, view.zone_view.entity_to_world(second))
		assert_eq(effects[0].duration_s, 0.3)
		assert_not_null(effects[0].texture)
		assert_eq(effects[0].texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_false(effects[0].advance(0.15))
		assert_almost_eq(VfxLayer.fade_alpha(effects[0].elapsed, effects[0].duration_s), 0.5, 0.001)
		assert_true(effects[0].advance(0.15))
	view._handle_travel({"ok": true})
	for effect: VfxLayer.VfxEffect in effects:
		assert_true(effect.is_queued_for_deletion())


func test_feedback_textures_have_clear_centers() -> void:
	var view: MainView = autofree(MainView.new())
	var cursor := view._attack_cursor_texture().get_image()
	var marker := view._ground_move_texture().get_image()
	assert_eq(cursor.get_size(), Vector2i(21, 21))
	assert_eq(cursor.get_pixel(10, 10).a, 0.0)
	assert_eq(marker.get_size(), Vector2i(21, 21))
	assert_gt(marker.get_pixel(10, 10).a, 0.0)


func test_zone_spawns_create_enemies_at_right_tiles() -> void:
	assert_true(_zone.is_valid(), "Zone should be valid: %s" % str(_zone.errors))
	assert_eq(_zone.spawns.size(), 3, "test_arena should define 3 spawns")

	var session := GameSession.new(_zone, _registry)
	var spawned := session.spawn_zone_enemies()
	assert_eq(spawned.size(), 3, "Should spawn 3 enemies from zone")

	# Check each expected spawn from test_arena
	for i in range(_zone.spawns.size()):
		var s: Dictionary = _zone.spawns[i]
		var tile_arr: Array = s["tile"]
		var expected_tile := Vector2i(int(tile_arr[0]), int(tile_arr[1]))
		var expected_center := WorldSim.tile_center(expected_tile)
		var expected_type: String = str(s["enemy"])

		var entity: Entity = spawned[i]
		assert_not_null(entity, "Spawned entity %d should not be null" % i)
		assert_eq(entity.kind, "enemy", "Entity %d kind should be 'enemy'" % i)
		assert_eq(entity.enemy_type_id, expected_type, "Entity %d enemy_type_id should match" % i)
		assert_eq(entity.pos, expected_center, "Entity %d position should be center of %s" % [i, str(expected_tile)])
		assert_eq(entity.spawn_pos, expected_center, "Entity %d spawn_pos should match pos" % i)
		assert_eq(entity.state, "idle", "Entity %d state should be idle" % i)
		assert_gt(entity.hp, 0.0, "Entity %d should have positive HP" % i)
		assert_gt(entity.speed, 0.0, "Entity %d should have positive speed" % i)
		assert_eq(session.world.get_entity(entity.id), entity, "Entity should exist in WorldSim")


func test_ordinary_enemy_drops_configured_item_once() -> void:
	var item_db := ItemDB.new(_registry)
	var inventory := Inventory.new(item_db)
	item_db.register_loot_table("ash_stalker", {
		"roll_count": 1,
		"entries": [{"item_id": "healing_draught", "chance": 1.0}]
	})
	var session := GameSession.new(_zone, _registry, inventory, item_db, RandomNumberGenerator.new(), "floor1")
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	assert_false(enemy.is_boss)
	session.world.apply_damage(player.id, enemy, 9999.0)
	session.world.apply_damage(player.id, enemy, 9999.0)
	assert_true(enemy.dead)
	var loot_events: Array[Dictionary] = []
	for event: Dictionary in session.world.drain_events():
		if event.get("type") == "loot_drop":
			loot_events.append(event)
	assert_eq(loot_events.size(), 1)
	var ground_items := inventory.items_of("ground:floor1")
	assert_eq(ground_items.size(), 1)
	if loot_events.size() == 1 and ground_items.size() == 1:
		var event_items: Array = loot_events[0].get("items", [])
		assert_eq(event_items, ground_items)
		assert_eq(loot_events[0].get("entity"), enemy.id)
		assert_eq(loot_events[0].get("tile"), Vector2i(4, 10))
		assert_eq(inventory.def_id_of(ground_items[0]), "healing_draught")
		assert_eq(inventory.owner_of(ground_items[0]), "ground:floor1")


func test_enemy_xp_rewards_and_duplicate_deaths() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	for enemy_type: String in ["cinder_bat", "ash_stalker", "bog_slime"]:
		var enemy := session.world.spawn_enemy(enemy_type, Vector2i(4, 10))
		session.world.apply_damage(player.id, enemy, 9999.0)
		session.world.apply_damage(player.id, enemy, 9999.0)
		var expected: Dictionary = {"cinder_bat": 10, "ash_stalker": 25, "bog_slime": 45}
		assert_eq(player.xp, expected[enemy_type])
	var boss := session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	boss.is_boss = true
	session.world.apply_damage(player.id, boss, 9999.0)
	assert_eq(player.xp, 45)
	var replacement := session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	session.world.apply_damage(player.id, replacement, 9999.0)
	assert_eq(player.xp, 55)


func test_progression_thresholds_and_multiple_levels() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var initial := player.stats.duplicate()
	player.xp = 90
	var enemy := session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	session.world.apply_damage(player.id, enemy, 9999.0)
	assert_eq(player.level, 2)
	assert_eq(player.xp, 0)
	assert_eq(player.stats.max_hp, initial.max_hp + 10.0)
	assert_eq(player.stats.atk, initial.atk + 1.0)
	assert_eq(player.stats.defense, initial.defense + 0.5)
	_registry.get_entry("enemies", "cinder_bat")["xp_reward"] = 280
	enemy = session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	session.world.apply_damage(player.id, enemy, 9999.0)
	assert_eq(player.level, 4)
	assert_eq(player.xp, 5)
	assert_eq(player.stats.max_hp, initial.max_hp + 30.0)
	assert_eq(player.stats.atk, initial.atk + 3.0)
	assert_eq(player.stats.defense, initial.defense + 1.5)
	session._spawn_in_zone(_zone, Vector2i(4, 10), "floor1")
	assert_eq(session.player.level, 4)
	assert_eq(session.player.xp, 5)
	assert_eq(session.player.stats.max_hp, initial.max_hp + 30.0)


func test_non_enemy_death_player_rolls_no_loot() -> void:
	var item_db := ItemDB.new(_registry)
	item_db.register_loot_table("ash_stalker", {
		"roll_count": 1,
		"entries": [{"item_id": "healing_draught", "chance": 1.0}]
	})
	var inventory := Inventory.new(item_db)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	var session := GameSession.new(_zone, _registry, inventory, item_db, rng, "floor1")
	var player := session.spawn_player()
	assert_not_null(player)
	player.enemy_type_id = "ash_stalker"

	# Initial item count in inventory
	var initial_item_count := 0
	# Damage player to death
	session.world.apply_damage(0, player, 9999.0)
	assert_true(player.dead, "Player should be dead")

	var events := session.world.drain_events()
	var death_seen := false
	var loot_drop_seen := false

	for ev: Dictionary in events:
		if ev.get("type") == "death" and ev.get("target") == player.id:
			death_seen = true
		if ev.get("type") == "loot_drop":
			loot_drop_seen = true

	assert_true(death_seen, "Player death event should be emitted")
	assert_false(loot_drop_seen, "Player death must not emit any loot_drop event")

	# Ensure no ground items exist in inventory
	var ground_items := inventory.items_of("ground:floor1")
	assert_eq(ground_items.size(), 0, "No items should be created in inventory on player death")


func test_same_seed_gives_same_drops() -> void:
	# Real data loot table: ash_stalker has healing_draught (0.5) and iron_sword (0.2)
	var run_with_seed := func(seed_val: int) -> Array[String]:
		var idb := ItemDB.new(_registry)
		var inv := Inventory.new(idb)
		var r := RandomNumberGenerator.new()
		r.seed = seed_val

		var sess := GameSession.new(_zone, _registry, inv, idb, r, "floor1")
		var p := sess.spawn_player()

		var dropped_defs: Array[String] = []
		# Spawn and kill 5 enemies in sequence
		for k in range(5):
			var en := sess.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
			en.is_boss = true
			sess.world.apply_damage(p.id, en, 9999.0)
			var evs := sess.world.drain_events()
			for ev in evs:
				if ev.get("type") == "loot_drop":
					for uid_val in ev.get("items", []):
						dropped_defs.append(inv.def_id_of(int(uid_val)))
		return dropped_defs

	var drops_run1: Array = run_with_seed.call(777)
	var drops_run2: Array = run_with_seed.call(777)
	assert_eq(drops_run1, drops_run2, "Same seed must produce identical loot drops in same order")


func test_main_view_integration() -> void:
	var temp_root := "user://test_saves/main_view_glue_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	_clean_dir(temp_root)
	var view := MainView.new()
	view.save_root = temp_root
	view.save_slot = "glue_slot"
	autofree(view)
	view._ready()

	assert_not_null(view.session, "MainView must create GameSession")
	assert_not_null(view.world, "MainView must have WorldSim")
	assert_eq(view.world, view.session.world, "MainView world should reference session.world")
	assert_not_null(view.item_db, "MainView must have ItemDB")
	assert_not_null(view.inventory, "MainView must have Inventory")
	assert_not_null(view.player, "MainView must spawn player")
	assert_not_null(view.player_input, "MainView must create PlayerInput")
	assert_true(view.player_input.attack_mode_changed.is_connected(view._on_attack_mode_changed), "MainView must connect to attack_mode_changed")
	assert_true(view.chunk_views.has("floor1_x7_y2"), "startup loads the guardian entrance chunk")
	if view.chunk_views.has("floor1_x7_y2"):
		var chunk_view: ZoneView = view.chunk_views["floor1_x7_y2"]
		var ground := chunk_view.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
		var ruin := chunk_view.tile_set.get_source(ZoneView.RUIN_SOURCE_ID) as TileSetAtlasSource
		assert_not_null(ruin.texture)
		assert_eq(ruin.texture.get_size(), Vector2(192, 1152))
		assert_eq(ruin.texture_region_size, Vector2i(64, 64))
		assert_eq(ruin.get_tiles_count(), 54)
		for y in range(18):
			for x in range(3):
				assert_true(ruin.has_tile(Vector2i(x, y)))
		for coord: Vector2i in chunk_view.tileset.all_coords():
			assert_true(ground.has_tile(coord), "ground atlas contains %s" % str(coord))
		var entrances := 0
		for y in range(chunk_view.current_zone.height):
			for x in range(chunk_view.current_zone.width):
				var cell := Vector2i(x, y)
				if chunk_view.current_zone.decor_at(cell) == "guardian_hole":
					entrances += 1
					assert_true(ground.has_tile(chunk_view.get_cell_atlas_coords(cell)))
		assert_eq(entrances, 1)
	# Check that zone enemies were spawned in world
	var enemy_count := 0
	for entity: Entity in view.world.entities.values():
		if entity.kind == "enemy":
			enemy_count += 1
	assert_lte(enemy_count, view.zone.spawns.size(), "Nearby fixed spawns may wait for the player to move away")

	# Test stepping
	var initial_tick: int = view.world.tick_count
	view._process(0.05)
	assert_gt(view.world.tick_count, initial_tick, "MainView _process must step simulation")

	_clean_dir(temp_root)


func test_saved_hp_restores_after_equipment_and_clamps() -> void:
	var temp_root := "user://test_saves/vest_hp_glue_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	_clean_dir(temp_root)
	var item_db := ItemDB.new(_registry)
	var store := SaveStore.new(temp_root, item_db)
	for scenario in [
		{"hp": 110.0, "equipped": true, "expected": 110.0},
		{"hp": 999.0, "equipped": true, "expected": 115.0},
		{"hp": 110.0, "equipped": false, "expected": 100.0},
	]:
		var character := CharacterState.new()
		character.id = "vest_hero"
		character.name = "Hero"
		character.zone = "floor1"
		character.stats = Stats.new(100.0, 10.0, 2.0, 1.0, 1.0, 5.0)
		character.hp = scenario["hp"]
		var saved_world := WorldState.new()
		saved_world.inventory = Inventory.new(item_db)
		var vest := saved_world.inventory.create("reinforced_vest", "character:vest_hero")
		if scenario["equipped"]:
			assert_true(saved_world.inventory.equip("character:vest_hero", vest))
		assert_true(store.save_character("vest_slot", character).get("ok", false))
		assert_true(store.save_world("vest_slot", saved_world).get("ok", false))
		var character_result := store.load_character("vest_slot", character.id)
		var world_result := store.load_world("vest_slot")
		assert_true(character_result.get("ok", false))
		assert_true(world_result.get("ok", false))
		var view := MainView.new()
		autofree(view)
		view.save_root = temp_root
		view.save_slot = "vest_slot"
		view.character_state = character_result.get("value")
		view.world_state = world_result.get("value")
		view._ready()
		assert_eq(view.player.hp, scenario["expected"])
		if scenario["equipped"]:
			assert_eq(view.world.effective_stats(view.player).max_hp, 115.0)
			assert_true(PlayerInput.activate_inventory_item(view.inventory, view.item_db, vest, view.player))
			assert_eq(view.player.hp, 100.0)
			assert_true(PlayerInput.activate_inventory_item(view.inventory, view.item_db, vest, view.player))
			assert_eq(view.player.hp, 100.0)
	_clean_dir(temp_root)


func test_new_character_preserves_spawn_delay_after_death() -> void:
	var temp_root := "user://test_saves/main_view_respawn_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	_clean_dir(temp_root)
	var view := MainView.new()
	view.save_root = temp_root
	view.save_slot = "respawn_slot"
	autofree(view)
	view._ready()
	var deceased := view.character_state
	deceased.unlocked_outfits.append("wayfarer")
	deceased.selected_outfit = "wayfarer"

	_zone.spawns.clear()
	_zone.spawn_areas = [{
		"id": "test_area",
		"enemies": ["bog_slime"],
		"tiles": [[2, 2]],
		"max_population": 1,
		"respawn_s": 30.0,
		"player_exclusion_tiles": 0.0,
	}]
	view.chunked_world = null
	view.zone = _zone
	view.session = GameSession.new(_zone, view.registry, view.inventory, view.item_db)
	view.world = view.session.world
	view.world.spawn_timers = view.world_state.spawn_timers
	view.player = view.session.spawn_player()
	var enemies := view.session.spawn_zone_enemies()
	assert_eq(enemies.size(), 1)
	view.world.apply_damage(view.player.id, enemies[0], 99999.0)
	view.world.apply_damage(0, view.player, 99999.0)
	view._handle_player_death({"type": "death", "target": view.player.id})
	assert_true(view._death_persisted)
	view._on_new_character_requested("New Hero")

	assert_eq(view.character_state.name, "New Hero")
	var panel := view.hud.get_merchant_panel()
	assert_eq(panel.outfit_character, view.character_state)
	panel.open_for({"id": "floor1_city_merchant"}, view.inventory, view.item_db, "character:%d" % view.player.id)
	var row := panel.outfit_box.get_child(1)
	assert_eq((row.get_child(0) as Button).text, "Claim Wayfarer outfit")
	(row.get_child(0) as Button).pressed.emit()
	row = panel.outfit_box.get_child(1)
	assert_eq((row.get_child(1) as Button).text, "Wear Wayfarer")
	(row.get_child(1) as Button).pressed.emit()
	assert_eq(view.character_state.selected_outfit, "wayfarer")
	row = panel.outfit_box.get_child(1)
	(row.get_child(0) as Button).pressed.emit()
	assert_eq(view.character_state.selected_outfit, "default")
	assert_eq(deceased.selected_outfit, "wayfarer")
	assert_eq(deceased.unlocked_outfits, ["wayfarer"])
	var loaded := view.save_store.load_character(view.save_slot, view.character_state.id)
	assert_true(loaded.get("ok", false))
	assert_eq((loaded.get("value") as CharacterState).selected_outfit, "default")
	assert_eq((loaded.get("value") as CharacterState).unlocked_outfits, ["wayfarer"])
	assert_eq(view.world.spawn_timers["floor1//test_area"][0], 30.0)
	assert_eq(view.world.spawn_zone_enemies().size(), 0)
	view.world.step(29.0)
	assert_gt(view.world_state.spawn_timers["floor1//test_area"][0], 0.0)
	assert_eq(view.world.spawn_zone_enemies().size(), 0)
	view.world.step(1.0)
	var living := 0
	for entity: Entity in view.world.entities.values():
		if entity.kind == "enemy" and not entity.dead:
			living += 1
	assert_eq(living, 1)
	assert_almost_eq(float(view.world_state.spawn_timers["floor1//test_area"][0]), 0.0, 0.000001)
	_clean_dir(temp_root)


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


func test_enemy_without_loot_table_produces_no_loot_drop() -> void:
	var item_db := ItemDB.new(_registry)
	var inventory := Inventory.new(item_db)
	var rng := RandomNumberGenerator.new()
	rng.seed = 123

	var session := GameSession.new(_zone, _registry, inventory, item_db, rng, "floor1")
	var player := session.spawn_player()

	# Create a dummy enemy with no loot table in ItemDB
	var enemy := session.world.spawn("enemy", Vector2i(4, 10), 2.0, 50.0)
	enemy.enemy_type_id = "unregistered_dummy"

	session.world.apply_damage(player.id, enemy, 100.0)
	assert_true(enemy.dead)

	var events := session.world.drain_events()
	var loot_events: Array[Dictionary] = []
	for e: Dictionary in events:
		if e.get("type") == "loot_drop":
			loot_events.append(e)
	assert_eq(loot_events.size(), 0, "No loot_drop event should be emitted for enemy without loot table")


func test_boss_loot_remains_available() -> void:
	var item_db := ItemDB.new(_registry)
	var inventory := Inventory.new(item_db)
	item_db.register_loot_table("ash_stalker", {
		"roll_count": 1,
		"entries": [{"item_id": "healing_draught", "chance": 1.0}]
	})
	var session := GameSession.new(_zone, _registry, inventory, item_db, RandomNumberGenerator.new(), "floor1")
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	enemy.is_boss = true
	session.world.apply_damage(0, enemy, 9999.0)
	var drops := 0
	for event: Dictionary in session.world.drain_events():
		if event.get("type") == "loot_drop":
			drops += 1
	assert_eq(drops, 1)


func test_flagged_startup_loads_saved_outfit_then_commits_default() -> void:
	var temp_root := "user://test_saves/flagged_outfit_glue_%d" % Time.get_ticks_usec()
	var store := SaveStore.new(temp_root, ItemDB.new(_registry))
	var character := CharacterState.new()
	character.id = "outfit_hero"
	character.name = "Hero"
	character.zone = "floor1"
	character.stats = Stats.new(100.0, 10.0, 2.0, 1.0, 1.0, 5.0)
	character.hp = 70.0
	character.unlocked_outfits.append("wayfarer")
	character.selected_outfit = "wayfarer"
	assert_true(store.save_character("outfit_slot", character).get("ok", false))
	var view: MainView = autofree(MainView.new())
	view.character_128_candidate = true
	view.save_root = temp_root
	view.save_slot = "outfit_slot"
	view._ready()
	assert_eq(view.character_state.selected_outfit, "wayfarer")
	assert_eq(view.player_sprite_source, "player_design_128")
	var design = view.player_sprite
	var sheet := "res://assets/characters/player_design/wayfarer/candidate/locomotion/tee.png"
	assert_eq(design.pose_layers["tee"].texture, load(sheet))
	assert_eq(view.player.hp, 70.0)
	assert_true(view._commit_outfit("default", "character:%d" % view.player.id))
	assert_eq(view.player_sprite_source, "player_design_128")
	assert_ne(view.player_sprite, design)
	var default_design = view.player_sprite
	assert_eq(default_design.pose_layers["tee"].texture,
		load("res://assets/characters/player_design/staged_locomotion/jgt2/tee.png"))
	var saved: CharacterState = store.load_character(view.save_slot, character.id).get("value")
	assert_eq(saved.selected_outfit, "default")
	assert_eq(saved.unlocked_outfits, ["wayfarer"])
	_clean_dir(temp_root)


const PlayerDesignCandidate = preload("res://src/view/player_design_candidate.gd")
const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")


func test_default_launch_and_explicit_previous_renderer_selection() -> void:
	var view := MainView.new()
	autofree(view)
	var default_sprite := autofree(view._build_player_sprite()) as PlayerDesignCandidate
	assert_not_null(default_sprite)
	if default_sprite == null:
		return
	assert_eq(view.player_sprite_source, "player_design_128")
	assert_eq(default_sprite.scale, Vector2(0.625, 0.625))
	assert_eq(default_sprite.ground_anchor, Vector2(64, 120))
	assert_eq(default_sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	view.force_previous_player_renderer = true
	var previous := autofree(view._build_player_sprite()) as PlayerDesignSprite
	assert_not_null(previous)
	assert_eq(view.player_sprite_source, "player_design")
	assert_false(previous is PlayerDesignCandidate)
	view.character_128_candidate = true
	var flagged := autofree(view._build_player_sprite()) as PlayerDesignCandidate
	assert_not_null(flagged)
	if flagged == null:
		return
	assert_eq(view.player_sprite_source, "player_design_128")
	assert_eq(flagged.data, default_sprite.data)


func test_chunk_interaction_cues_keep_identity_and_placement_after_reload() -> void:
	var view: MainView = autofree(MainView.new())
	view.registry = _registry
	view.zone_view = ZoneView.new()
	view.add_child(view.zone_view)
	view.chunks_root = Node2D.new()
	view.add_child(view.chunks_root)
	view.chunked_world = ChunkedWorld.load_file(MainView.WORLD_PATH, MainView.ZONES_DIR)
	var sites := {
		"floor1_x1_y1": {MainView.LedgerCue: Vector2i(12, 28), MainView.SupplyCacheCue: Vector2i(12, 26)},
		"floor1_x2_y1": {MainView.ToolCue: Vector2i(8, 26)},
		"floor1_x7_y2": {MainView.RuinCacheCue: Vector2i(20, 16), MainView.HerbCue: Vector2i(12, 18), MainView.MarkerCue: Vector2i(19, 18)},
	}
	for chunk_id: String in sites:
		var other := "floor1_x1_y1" if chunk_id == "floor1_x7_y2" else "floor1_x7_y2"
		for cycle in range(2):
			view.chunked_world.update(view.chunked_world.map.chunk_to_world(chunk_id, Vector2i(12, 18)))
			view._sync_chunk_views()
			view._sync_chunk_views()
			assert_true(view.chunk_views.has(chunk_id))
			if view.chunk_views.has(chunk_id):
				var chunk_view: ZoneView = view.chunk_views[chunk_id]
				var expected: Dictionary = sites[chunk_id]
				for script: Variant in expected:
					var matches: Array[Node] = []
					for child: Node in chunk_view.get_children():
						if child.get_script() == script:
							matches.append(child)
					assert_eq(matches.size(), 1, "one cue of each kind in %s" % chunk_id)
					if matches.size() == 1:
						var cue := matches[0] as Node2D
						var center := ZoneView.tile_to_world_coords(expected[script], view.zone_view.tile_px)
						assert_eq(cue.position, center)
						assert_eq(cue.global_position, chunk_view.global_position + center)
						assert_true(cue.visible)
			view.chunked_world.update(view.chunked_world.map.chunk_to_world(other, Vector2i(12, 18)))
			view._sync_chunk_views()
			assert_false(view.chunk_views.has(chunk_id), "cue chunk unloads before recreation")


func test_load_error_presents_message_and_return_control() -> void:
	var view := MainView.new()
	autofree(view)
	view.load_error = "Cannot continue: save is unreadable"
	view._show_load_error()
	var layer := view.get_node_or_null("LoadError")
	assert_not_null(layer)
	var panel := layer.get_node_or_null("ErrorPanel") as PanelContainer
	assert_not_null(panel)
	assert_eq(panel.theme_type_variation, &"ErrorPanel")
	var message := panel.find_child("ErrorMessage", true, false) as Label
	var button := panel.find_child("ReturnToTitle", true, false) as Button
	assert_eq(message.text, view.load_error)
	assert_not_null(button)
	assert_false(button.disabled)
