extends GutTest

const TEST_ROOT := "user://test_chunk_save_resume"
const WORLD_PATH := "res://data/zones/floor1/world.json"
const ZONES_DIR := "res://data/zones/floor1"
const DUNGEON_MAP := "res://data/zones/floor1/floor1.map"
const DUNGEON_JSON := "res://data/zones/floor1/floor1.json"

class FailingWorldStore extends SaveStore:
	var fail_write := false

	func save_world(slot: String, state: WorldState) -> Dictionary:
		if fail_write:
			return {"ok": false, "error": "injected failure"}
		return super.save_world(slot, state)

var _registry: DataRegistry = null
var _item_db: ItemDB = null
var _store: SaveStore = null


func before_each() -> void:
	_clean_dir(TEST_ROOT)
	LaunchRequest.reset()
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")
	_item_db = ItemDB.new(_registry)
	_store = SaveStore.new(TEST_ROOT, _item_db)


func after_each() -> void:
	LaunchRequest.reset()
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


func _chunked_world() -> ChunkedWorld:
	var chunked := ChunkedWorld.load_file(WORLD_PATH, ZONES_DIR)
	assert_true(chunked.is_valid(), "chunked floor must load: %s" % str(chunked.errors))
	return chunked


func _make_character(chunk: String, position: Array) -> CharacterState:
	var world := WorldState.new()
	world.inventory = Inventory.new(_item_db)
	var created := Lifecycle.new_character(
		world,
		"Rowan",
		{},
		Vector2i.ZERO,
		null,
		"",
		null,
		"floor1",
		_registry,
		chunk
	)
	assert_true(created.get("ok", false), str(created.get("error", "")))
	var character: CharacterState = created.get("value")
	character.position = position
	return character


func _save_and_load(character: CharacterState) -> CharacterState:
	var save_res := _store.save_character("slot", character)
	assert_true(save_res.get("ok", false), str(save_res.get("error", "")))
	var load_res := _store.load_character("slot", character.id)
	assert_true(load_res.get("ok", false), str(load_res.get("error", "")))
	return load_res.get("value")


func _new_view(root: String, slot: String) -> MainView:
	LaunchRequest.reset()
	var view := MainView.new()
	view.save_root = root
	view.save_slot = slot
	autofree(view)
	view._ready()
	return view


func test_plains_chunk_survives_save_and_resume() -> void:
	var chunked := _chunked_world()
	var map := chunked.map
	var character := _make_character("floor1_x5_y3", [5.0, 10.0])

	var loaded := _save_and_load(character)
	assert_not_null(loaded)
	assert_eq(loaded.chunk, "floor1_x5_y3", "the save keeps the chunk")
	assert_eq(loaded.position, [5.0, 10.0], "the save keeps the chunk-local position")

	var expected_world_tile := map.chunk_to_world("floor1_x5_y3", Vector2i(5, 10))
	var result := ChunkResume.resume(map, chunked.loader, loaded)

	assert_true(result.get("ok", false), str(result))
	assert_true(result.get("chunked", false))
	assert_eq(result.get("world_tile"), expected_world_tile, "the local position maps back to its world tile")
	assert_true(chunked.is_walkable(expected_world_tile), "the resumed tile is walkable in the plains")
	assert_true(chunked.is_loaded("floor1_x5_y3"), "the saved chunk is streamed back in")
	assert_eq(loaded.zone, "floor1", "resume keeps the floor id in zone")


func test_dungeon_door_save_resumes_on_the_chunked_floor() -> void:
	var chunked := _chunked_world()
	var map := chunked.map

	# The dungeon is a door's zone, not a chunk: entering it records the chunk
	# and tile the door returns to.
	# Floor 1 has no zone door yet (the boss gate comes later), so the door
	# return link is built the way world.json describes one.
	var door := {"return_chunk": "floor1_x4_y3", "return_to_tile": Vector2i(29, 16)}
	assert_false(map.has_chunk("floor1"), "the dungeon zone is not a chunk")
	var return_tile: Vector2i = door.get("return_to_tile")

	var character := _make_character("floor1_x4_y3", [float(return_tile.x), float(return_tile.y)])
	var capture := ChunkResume.capture_door_return(map, character, {
		"chunk": door.get("return_chunk"),
		"to_tile": return_tile,
	})
	assert_true(capture.get("ok", false), str(capture))
	assert_eq(character.chunk, "floor1_x4_y3")
	assert_eq(character.position, [float(return_tile.x), float(return_tile.y)])

	var loaded := _save_and_load(character)
	assert_not_null(loaded)
	assert_eq(loaded.chunk, "floor1_x4_y3")
	var expected_world_tile := map.chunk_to_world("floor1_x4_y3", return_tile)
	var result := ChunkResume.resume(map, chunked.loader, loaded)

	assert_true(result.get("ok", false), str(result))
	assert_eq(result.get("world_tile"), expected_world_tile, "loading resumes at the door's return tile")
	assert_true(chunked.is_loaded("floor1_x4_y3"), "the return chunk is loaded after resume")
	assert_true(chunked.is_walkable(expected_world_tile), "the door's return tile is walkable")


func test_classic_save_with_empty_chunk_is_unchanged() -> void:
	var chunked := _chunked_world()
	var before := chunked.loaded_ids()
	var character := _make_character("", [4.0, 8.0])

	var loaded := _save_and_load(character)
	assert_not_null(loaded)
	assert_eq(loaded.chunk, "", "a classic save keeps an empty chunk")
	assert_eq(loaded.position, [4.0, 8.0], "a classic save keeps its raw world position")

	var result := ChunkResume.resume(chunked.map, chunked.loader, loaded)
	assert_true(result.get("ok", false), str(result))
	assert_false(result.get("chunked", false))
	assert_false(result.has("world_tile"), "a classic save has no world tile to resume")
	assert_eq(chunked.loaded_ids(), before, "a classic save does not stream any chunk")


func test_failed_resume_falls_back_to_the_town_entry() -> void:
	var root := TEST_ROOT.path_join("fallback")
	var world := WorldState.new()
	world.inventory = Inventory.new(_item_db)
	var created := Lifecycle.new_character(
		world,
		"Lost",
		{},
		Vector2i(2, 3),
		SaveStore.new(root, _item_db),
		"slot_bad",
		null,
		"floor1",
		_registry,
		"missing_chunk"
	)
	assert_true(created.get("ok", false), str(created.get("error", "")))

	var view := _new_view(root, "slot_bad")
	var start := ChunkResume.start_position(view.chunked_world)
	assert_true(start.get("ok", false), str(start))
	var start_chunk := str(start.get("chunk"))
	var start_local: Vector2 = start.get("local_position")
	var start_pos: Vector2 = start.get("world_pos")

	assert_not_null(view.character_state)
	assert_eq(view.character_state.chunk, start_chunk, "the unreadable chunk is replaced by the start chunk")
	assert_eq(view.character_state.position, [start_local.x, start_local.y], "the start position is recorded")
	assert_eq(view.player.pos, start_pos, "the player spawns at the town entry")
	assert_true(view.chunked_world.is_loaded(start_chunk), "the start chunk is streamed")


func test_save_in_a_removed_chunk_falls_back_to_the_town_entry() -> void:
	# Saves made on the old 4-chunk strip name chunks the 9x4 grid no longer has.
	var root := TEST_ROOT.path_join("old_strip")
	var world := WorldState.new()
	world.inventory = Inventory.new(_item_db)
	var created := Lifecycle.new_character(
		world,
		"Veteran",
		{},
		Vector2i(5, 10),
		SaveStore.new(root, _item_db),
		"slot_old",
		null,
		"floor1",
		_registry,
		"floor1_plains_east"
	)
	assert_true(created.get("ok", false), str(created.get("error", "")))

	var view := _new_view(root, "slot_old")
	var start := ChunkResume.start_position(view.chunked_world)
	assert_true(start.get("ok", false), str(start))
	assert_eq(view.character_state.chunk, "floor1_x2_y1", "the old chunk id falls back to the city start chunk")
	assert_eq(view.player.pos, start.get("world_pos"), "the player spawns at the city entry")
	assert_true(view.zone.is_safe(Vector2i(view.player.pos)), "the fallback spawn is inside the safe city")


func test_new_character_starts_in_the_town_chunk() -> void:
	var root := TEST_ROOT.path_join("new")
	var view := _new_view(root, "slot_new")
	var start := ChunkResume.start_position(view.chunked_world)
	assert_true(start.get("ok", false), str(start))
	var start_chunk := str(start.get("chunk"))
	var start_tile: Vector2i = start.get("local_tile")
	var start_world_tile: Vector2i = start.get("world_tile")

	assert_not_null(view.character_state)
	assert_eq(start_chunk, "floor1_x2_y1", "the chunked floor starts in the town")
	assert_eq(view.character_state.chunk, "floor1_x2_y1")
	assert_eq(view.character_state.position, [float(start_tile.x), float(start_tile.y)], "the town entry is stored chunk-local")
	assert_eq(view.player.pos, WorldSim.tile_center(start_world_tile), "the player spawns at the town entry")

	var load_res := view.save_store.load_character("slot_new", view.character_state.id)
	assert_true(load_res.get("ok", false), str(load_res.get("error", "")))
	var saved: CharacterState = load_res.get("value")
	assert_eq(saved.chunk, "floor1_x2_y1", "the new character is saved already in the town chunk")
	assert_eq(saved.position, [float(start_tile.x), float(start_tile.y)])


func test_new_character_after_death_starts_in_the_town_chunk() -> void:
	var root := TEST_ROOT.path_join("death")
	var view := _new_view(root, "slot_death")
	var owner := "character:%d" % view.player.id
	assert_true(view._commit_bat_quest("accept", owner))
	assert_true(view._commit_bat_quest("defeat", owner))

	# Die in the eastern plains, far from the town.
	view.player.pos = Vector2(170.5, 110.5)
	view._process(0.016)
	view.world.apply_damage(99, view.player, 9999.0)
	view._process(0.016)
	view.player_flash.advance(view.player_flash.duration_s)
	view.camera.advance_shake(view.camera.shake_duration_s)
	view._process(0.016)
	assert_true(view.death_screen.is_open(), "the death screen opens")

	view.death_screen.name_input.text = "Wanderer"
	view.death_screen.start_button.pressed.emit()

	assert_false(view.death_screen.is_open(), "the new character starts")
	assert_not_null(view.character_state)
	assert_eq(view.character_state.status, "alive")
	assert_eq(view.world_state.flags.get("q13_bat.state"), "active")
	assert_eq(view.world_state.flags.get("q13_bat.count"), 1)
	var saved_world: WorldState = view.save_store.load_world("slot_death").get("value")
	assert_eq(saved_world.flags.get("q13_bat.count"), 1)
	assert_eq(view.character_state.chunk, "floor1_x2_y1", "the new character starts in the town chunk")

	assert_gte(view.world_state.cemetery.size(), 1, "the cemetery keeps the death entry")
	assert_eq(view.world_state.cemetery[0].get("chunk"), "floor1_x5_y3", "the cemetery entry keeps the death chunk")


func test_progression_survives_view_save_reload_and_death() -> void:
	var root := TEST_ROOT.path_join("progression")
	var first := _new_view(root, "slot_progression")
	var enemy := first.world.spawn_enemy("cinder_bat", first.player.tile())
	first.player.xp = 95
	first.world.apply_damage(first.player.id, enemy, 9999.0)
	assert_eq(first.player.level, 2)
	assert_eq(first.player.xp, 5)
	var saved_stats := first.player.stats.to_dict()
	assert_true(first.save_now().get("ok", false))
	var second := _new_view(root, "slot_progression")
	assert_eq(second.player.level, 2)
	assert_eq(second.player.xp, 5)
	assert_eq(second.player.stats.to_dict(), saved_stats)
	assert_eq(second.hud.xp_bar_comp.label.text, "Lv 2   XP 5/125")
	assert_almost_eq(second.hud.xp_bar_comp.ratio, 0.04, 0.001)
	second.world.apply_damage(0, second.player, 9999.0)
	second._process(0.016)
	var loaded: CharacterState = second.save_store.load_character("slot_progression", second.character_state.id).get("value")
	assert_eq(loaded.status, "dead")
	assert_eq(loaded.level, 2)
	assert_eq(loaded.xp, 5)
	assert_eq(loaded.stats.to_dict(), saved_stats)


func test_save_then_reload_resumes_in_the_plains() -> void:
	var root := TEST_ROOT.path_join("plains_reload")
	var first := _new_view(root, "slot_plains")
	var plains_tile: Vector2i = first.chunked_world.map.chunk_to_world("floor1_x5_y3", Vector2i(5, 10))
	var saved_world_pos := Vector2(plains_tile) + Vector2(0.25, 0.75)
	first.player.pos = saved_world_pos
	assert_true(first.save_now().get("ok", false), "saving on the chunked floor must succeed")

	var saved_res := first.save_store.load_character("slot_plains", first.character_state.id)
	assert_true(saved_res.get("ok", false), str(saved_res.get("error", "")))
	var saved: CharacterState = saved_res.get("value")
	assert_eq(saved.chunk, "floor1_x5_y3", "the save stores the chunk")
	assert_eq(saved.position, [5.25, 10.75], "the save stores the chunk-local position, sub-tile precision")

	var second := _new_view(root, "slot_plains")
	assert_not_null(second.character_state)
	assert_eq(second.character_state.chunk, "floor1_x5_y3")
	assert_eq(second.player.pos, saved_world_pos, "the player is back at the saved sub-tile position")
	assert_true(second.chunked_world.is_loaded("floor1_x5_y3"), "the saved chunk is streamed at load")


func test_save_inside_the_dungeon_records_the_door_return() -> void:
	var root := TEST_ROOT.path_join("dungeon")
	var view := _new_view(root, "slot_dungeon")

	# Put the session inside the dungeon the way its door does: a classic zone
	# world, with the chunked floor kept for the return link.
	var dungeon := Zone.load_files(DUNGEON_MAP, DUNGEON_JSON)
	assert_true(dungeon.is_valid(), str(dungeon.errors))
	var session := GameSession.new(dungeon, view.registry, view.inventory, view.item_db)
	session.chunked_world = view.chunked_world
	session.active_door = {
		"id": "boss_door",
		"zone": "floor1",
		"tile": Vector2i(20, 8),
		"chunk": "floor1_x4_y3",
		"to_tile": Vector2i(29, 16),
	}
	var dungeon_player := session.spawn_player(Vector2i(20, 7), 4.0)
	view.session = session
	view.world = session.world
	view.player = dungeon_player

	assert_false(view.in_chunked_mode(), "the session is inside the dungeon zone")
	assert_true(view.save_now().get("ok", false), "saving inside the dungeon must succeed")

	var saved_res := view.save_store.load_character("slot_dungeon", view.character_state.id)
	assert_true(saved_res.get("ok", false), str(saved_res.get("error", "")))
	var saved: CharacterState = saved_res.get("value")
	assert_eq(saved.chunk, "floor1_x4_y3", "the door's return chunk is recorded")
	assert_eq(saved.position, [29.0, 16.0], "the door's return tile replaces zone coordinates")

	var resumed := ChunkResume.resume(view.chunked_world.map, view.chunked_world.loader, saved)
	assert_true(resumed.get("ok", false), str(resumed))
	var expected: Vector2i = view.chunked_world.map.chunk_to_world("floor1_x4_y3", Vector2i(29, 16))
	assert_eq(resumed.get("world_tile"), expected, "loading resumes on the chunked floor at the door")


func test_door_inventory_save_reload_with_same_player_id() -> void:
	_check_door_inventory_save_reload(false)


func test_door_inventory_save_reload_with_changed_player_id() -> void:
	_check_door_inventory_save_reload(true)


func _check_door_inventory_save_reload(change_id: bool) -> void:
	var root := TEST_ROOT.path_join("door_changed" if change_id else "door_same")
	var view := _new_view(root, "slot_door")
	var stock := view.world_state.get_stock("floor1_smith")
	assert_eq(stock.size(), 2)
	assert_eq(view.inventory.def_id_of(stock[0]), "iron_sword")
	assert_eq(view.inventory.def_id_of(stock[1]), "leather_vest")
	var tavi_stock := view.world_state.get_stock("floor1_city_merchant")
	var apothecary_stock := view.world_state.get_stock("floor1_apothecary")
	assert_eq(tavi_stock.size(), 1)
	assert_eq(apothecary_stock.size(), 2)
	for uid: int in tavi_stock + apothecary_stock:
		assert_eq(view.inventory.def_id_of(uid), "healing_draught")
	if change_id:
		view.player = view.session.spawn_player(view.player.tile())
	var original_id := view.player.id
	var owner := "character:%d" % original_id
	var sword := view.inventory.create("ruin_sword", owner)
	var armor := view.inventory.create("leather_vest", owner)
	var diamond := view.inventory.create("quest_diamond", owner)
	assert_true(view.inventory.equip(owner, sword))
	assert_true(view.inventory.equip(owner, armor))
	view.world.quest_flags["diamond_quest"] = "seeking"
	view.world.bosses_defeated.append("floor1_ruin_guardian")
	var expected := [sword, armor, diamond]
	var door_tile := view.chunked_world.map.chunk_to_world("floor1_x5_y3", Vector2i(2, 31))
	view.session.update_chunks(door_tile)
	view.player.pos = WorldSim.tile_center(door_tile)
	var enter := view.session.check_world_travel(view.player.id)
	assert_true(enter.get("ok", false), str(enter))
	view._handle_travel(enter)
	assert_ne(view.player.id, original_id)
	_assert_view_door_inventory(view, expected, stock, tavi_stock, apothecary_stock)
	assert_true(view.save_now().get("ok", false))
	_assert_view_door_inventory(view, expected, stock, tavi_stock, apothecary_stock)
	var saved_world: WorldState = view.save_store.load_world("slot_door").get("value")
	assert_eq(saved_world.version, 1)
	var saved_owner := "character:" + view.character_state.id
	assert_eq(saved_world.inventory.items_of(saved_owner), expected)
	assert_eq(saved_world.inventory.get_equipped(saved_owner, "weapon"), sword)
	assert_eq(saved_world.inventory.get_equipped(saved_owner, "armor"), armor)
	assert_eq(saved_world.get_stock("floor1_smith"), stock)
	assert_eq(saved_world.get_stock("floor1_city_merchant"), tavi_stock)
	assert_eq(saved_world.get_stock("floor1_apothecary"), apothecary_stock)
	assert_eq(saved_world.inventory.to_dict()["items"].size(), expected.size() + stock.size() + tavi_stock.size() + apothecary_stock.size())
	var reloaded := _new_view(root, "slot_door")
	_assert_view_door_inventory(reloaded, expected, stock, tavi_stock, apothecary_stock)
	assert_true(reloaded.in_chunked_mode())
	assert_eq(reloaded.player.tile(), reloaded.chunked_world.map.chunk_to_world("floor1_x5_y3", Vector2i(2, 29)))
	view.player.pos = WorldSim.tile_center(Vector2i(20, 6))
	view.session.check_world_travel(view.player.id)
	view.player.pos = WorldSim.tile_center(Vector2i(20, 7))
	var leave := view.session.check_world_travel(view.player.id)
	assert_true(leave.get("ok", false), str(leave))
	view._handle_travel(leave)
	_assert_view_door_inventory(view, expected, stock, tavi_stock, apothecary_stock)
	assert_true(view.save_now().get("ok", false))
	var returned := _new_view(root, "slot_door")
	_assert_view_door_inventory(returned, expected, stock, tavi_stock, apothecary_stock)
	if change_id:
		assert_true(view.inventory.items_of(owner).is_empty())


func _assert_view_door_inventory(view: MainView, expected: Array, stock: Array[int], tavi_stock: Array[int], apothecary_stock: Array[int]) -> void:
	var owner := "character:%d" % view.player.id
	assert_eq(view.inventory.items_of(owner), expected)
	assert_eq(view.inventory.get_equipped(owner, "weapon"), expected[0])
	assert_eq(view.inventory.get_equipped(owner, "armor"), expected[1])
	assert_eq(view.inventory.items_of("merchant:floor1_smith"), stock)
	assert_eq(view.inventory.items_of("merchant:floor1_city_merchant"), tavi_stock)
	assert_eq(view.inventory.items_of("merchant:floor1_apothecary"), apothecary_stock)
	assert_eq(view.inventory.to_dict()["items"].size(), expected.size() + stock.size() + tavi_stock.size() + apothecary_stock.size())
	assert_eq(view.world.quest_flags.get("diamond_quest"), "seeking")
	assert_has(view.world.bosses_defeated, "floor1_ruin_guardian")


func _enter_tavi_house(view: MainView) -> void:
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(30, 25))
	view.session.update_chunks(entrance)
	view.player.pos = WorldSim.tile_center(entrance)
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)


func _open_tavi(view: MainView) -> MerchantPanel:
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, WorldSim.npc_center(view.world.get_npc("floor1_city_merchant")))
	var panel := view.hud.get_merchant_panel()
	assert_true(panel.is_shown())
	return panel


func test_tavi_house_route_and_legacy_positions() -> void:
	var view := _new_view(TEST_ROOT.path_join("tavi_route"), "slot")
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(30, 25))
	var outside := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(30, 26))
	assert_false(ChunkedZone.new(view.chunked_world).find_path(view.player.tile(), entrance).is_empty())
	assert_eq(view.chunked_world.zone_for("floor1_x1_y1").decor_at(Vector2i(30, 24)), "shop_parapet_m")
	for crossing in range(2):
		_enter_tavi_house(view)
		assert_eq(view.session.zone_id, "tavi_house")
		assert_eq(view.zone.npcs.size(), 1)
		assert_eq(view.npc_views.size(), 1)
		assert_true(view.zone.is_safe(Vector2i(5, 5)))
		assert_false(view.session.check_world_travel(view.player.id).get("ok", false))
		var panel := _open_tavi(view)
		assert_eq(panel.quest_button.text, "Accept quest")
		if crossing == 0:
			var stock := view.world_state.get_stock("floor1_city_merchant")
			assert_eq(stock.size(), 1)
			assert_true(panel.take(stock[0]))
		else:
			assert_eq(view.world_state.get_stock("floor1_city_merchant"), [])
		panel.close()
		assert_true(view.save_now().get("ok", false))
		var saved: CharacterState = view.save_store.load_character("slot", view.character_state.id).get("value")
		assert_eq(saved.chunk, "floor1_x1_y1")
		assert_eq(saved.position, [30.0, 26.0])
		var resumed := _new_view(TEST_ROOT.path_join("tavi_route"), "slot")
		assert_eq(resumed.player.tile(), outside)
		assert_eq(resumed.world_state.get_stock("floor1_city_merchant"), [])
		view.player.pos = WorldSim.tile_center(Vector2i(5, 6))
		var travel := view.session.check_world_travel(view.player.id)
		assert_true(travel.get("ok", false), str(travel))
		view._handle_travel(travel)
		assert_eq(view.player.tile(), outside)
		assert_false(view.session.check_world_travel(view.player.id).get("ok", false))
	for saved_tile: Vector2i in [Vector2i(30, 25), Vector2i(30, 26), Vector2i(26, 28)]:
		var chunk := "floor1_x1_y1" if saved_tile.x == 30 else "floor1_x2_y1"
		var character := _make_character(chunk, [float(saved_tile.x) + 0.25, float(saved_tile.y) + 0.75])
		var restored := ChunkResume.resume(view.chunked_world.map, view.chunked_world.loader, _save_and_load(character))
		var expected := outside if saved_tile == Vector2i(30, 25) else view.chunked_world.map.chunk_to_world(chunk, saved_tile)
		assert_eq(restored.get("world_tile"), expected)


func test_tavi_house_quest_and_old_diamond_save() -> void:
	var root := TEST_ROOT.path_join("tavi_quest")
	var view := _new_view(root, "slot")
	var owner := "character:%d" % view.player.id
	var stock: int = view.world_state.get_stock("floor1_city_merchant")[0]
	_enter_tavi_house(view)
	var panel := _open_tavi(view)
	assert_true(panel.take(stock))
	panel.quest_button.pressed.emit()
	assert_eq(view.world.quest_flags.get("diamond_quest"), "seeking")
	assert_true(panel.quest_button.disabled)
	var seeking_stock := view.inventory.create("healing_draught", "merchant:floor1_city_merchant")
	panel.refresh()
	assert_true(panel.take(seeking_stock))
	panel.close()
	owner = "character:%d" % view.player.id
	var diamond := view.inventory.create("quest_diamond", owner)
	assert_true(view.save_now().get("ok", false))
	var old_save := _new_view(root, "slot")
	_enter_tavi_house(old_save)
	panel = _open_tavi(old_save)
	assert_false(panel.quest_button.disabled)
	var diamond_stock := old_save.inventory.create("healing_draught", "merchant:floor1_city_merchant")
	panel.refresh()
	assert_true(panel.take(diamond_stock))
	panel.quest_button.pressed.emit()
	assert_eq(old_save.world.quest_flags.get("diamond_quest"), "completed")
	assert_true(old_save.inventory.is_consumed(diamond))
	owner = "character:%d" % old_save.player.id
	var items := old_save.inventory.items_of(owner)
	var swords := 0
	for uid: int in items:
		if old_save.inventory.def_id_of(uid) == "ruin_sword":
			swords += 1
			assert_true(old_save.inventory.equip(owner, uid))
			assert_almost_eq(old_save.world.effective_stats(old_save.player).atk, old_save.player.stats.atk + 5.0, 0.001)
	assert_eq(swords, 1)
	assert_true(old_save.save_now().get("ok", false))
	var completed := _new_view(root, "slot")
	_enter_tavi_house(completed)
	panel = _open_tavi(completed)
	assert_false(panel.quest_button.visible)
	var completed_owner := "character:%d" % completed.player.id
	var equipped := completed.inventory.get_equipped(completed_owner, "weapon")
	assert_eq(completed.inventory.def_id_of(equipped), "ruin_sword")
	assert_almost_eq(completed.world.effective_stats(completed.player).atk, completed.player.stats.atk + 5.0, 0.001)
	var completed_stock := completed.inventory.create("healing_draught", "merchant:floor1_city_merchant")
	panel.refresh()
	assert_true(panel.take(completed_stock))
	panel._on_quest_pressed()
	assert_eq(completed.world.quest_flags.get("diamond_quest"), "completed")
	assert_eq(completed.inventory.items_of(completed_owner).size(), items.size() + 1)


func test_tavi_guardian_route_save_failure_retry_and_resume() -> void:
	var root := TEST_ROOT.path_join("tavi_guardian_route")
	var view := _new_view(root, "slot")
	var store := FailingWorldStore.new(root, view.item_db)
	view.save_store = store
	_enter_tavi_house(view)
	var panel := _open_tavi(view)
	panel.quest_button.pressed.emit()
	assert_eq(view.world.quest_flags.get("diamond_quest"), "seeking")
	panel.close()
	view.player.pos = WorldSim.tile_center(Vector2i(5, 6))
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 14))
	view.session.update_chunks(entrance)
	view.player.pos = WorldSim.tile_center(entrance)
	travel = view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)
	assert_eq(view.session.zone_id, "guardian_room")
	var guardian: Entity = null
	for entity: Entity in view.world.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			guardian = entity
	assert_not_null(guardian)
	if guardian == null:
		return
	var owner := "character:%d" % view.player.id
	var before := view.inventory.to_dict()
	store.fail_write = true
	view.world.apply_damage(view.player.id, guardian, guardian.hp + 1.0)
	assert_false(guardian.dead)
	assert_false(view.world.bosses_defeated.has("floor1_ruin_guardian"))
	assert_eq(view.inventory.to_dict(), before)
	var failed_events: Array[Dictionary] = view.world.drain_events()
	var saw_failure := false
	for event: Dictionary in failed_events:
		assert_ne(event.get("type"), "ruin_diamond_acquired")
		if event.get("type") == "ruin_diamond_save_failed":
			saw_failure = true
			view.hud.handle_event(event)
	assert_true(saw_failure)
	assert_true(view.hud.get_travel_message_label().text.contains("retry"))
	var previous: WorldState = store.load_world("slot").get("value")
	assert_false(previous.bosses_defeated.has("floor1_ruin_guardian"))
	store.fail_write = false
	view.player.pos = guardian.pos + Vector2(0.0, 1.0)
	view.player.stats.atk = 10000.0
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	var attack := view.player_input.handle_input(click, guardian.pos)
	assert_true(attack is Commands.AttackTarget)
	for tick in range(120):
		view.session.step(view.world.tick_length)
		if guardian.dead:
			break
	assert_true(guardian.dead)
	var diamonds := view.inventory.items_of(owner)
	assert_eq(diamonds.size(), 1)
	if diamonds.size() != 1:
		return
	var diamond := diamonds[0]
	assert_eq(view.inventory.def_id_of(diamond), "quest_diamond")
	var saved: WorldState = store.load_world("slot").get("value")
	assert_has(saved.bosses_defeated, "floor1_ruin_guardian")
	assert_eq(saved.inventory.items_of("character:" + view.character_state.id), [diamond])
	view.player.pos = WorldSim.tile_center(Vector2i(10, 14))
	travel = view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)
	_enter_tavi_house(view)
	panel = _open_tavi(view)
	assert_false(panel.quest_button.disabled)
	panel.quest_button.pressed.emit()
	assert_true(panel.quest_label.text.contains("Ruin Sword"))
	assert_true(view.inventory.is_consumed(diamond))
	owner = "character:%d" % view.player.id
	var rewards := view.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	if rewards.size() != 1:
		return
	assert_eq(view.inventory.def_id_of(rewards[0]), "ruin_sword")
	assert_true(view.inventory.equip(owner, rewards[0]))
	panel._on_quest_pressed()
	assert_eq(view.inventory.items_of(owner), rewards)
	var resumed := _new_view(root, "slot")
	_enter_tavi_house(resumed)
	panel = _open_tavi(resumed)
	assert_true(panel.quest_label.text.contains("Ruin Sword"))
	assert_false(panel.quest_button.visible)
	owner = "character:%d" % resumed.player.id
	var resumed_items := resumed.inventory.items_of(owner)
	assert_eq(resumed_items.size(), 1)
	if resumed_items.size() == 1:
		assert_eq(resumed.inventory.def_id_of(resumed_items[0]), "ruin_sword")


func test_candidate_art_loads_for_new_and_continue() -> void:
	LaunchRequest.mode = "new"
	var first := autofree(MainView.new()) as MainView
	first.save_root = TEST_ROOT
	first.save_slot = "candidate"
	first.character_128_candidate = true
	first._ready()
	assert_eq(first.player_sprite_source, "player_design_128")
	assert_not_null(first.player_sprite)
	var character_id := first.character_state.id
	assert_true(first.save_now().get("ok", false))
	LaunchRequest.mode = "continue"
	LaunchRequest.character_id = character_id
	var resumed := autofree(MainView.new()) as MainView
	resumed.save_root = TEST_ROOT
	resumed.save_slot = "candidate"
	resumed.character_128_candidate = true
	resumed._ready()
	assert_eq(resumed.character_state.id, character_id)
	assert_eq(resumed.player_sprite_source, "player_design_128")
	assert_not_null(resumed.player_sprite)


func _enter_apothecary_house(view: MainView) -> void:
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x2_y1", Vector2i(20, 9))
	view.session.update_chunks(entrance)
	view.player.pos = WorldSim.tile_center(entrance)
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)


func test_apothecary_interaction_save_resume_and_exit() -> void:
	var root := TEST_ROOT.path_join("apothecary")
	var view := _new_view(root, "slot")
	var outside := view.chunked_world.map.chunk_to_world("floor1_x2_y1", Vector2i(20, 10))
	_enter_apothecary_house(view)
	assert_eq(view.session.zone_id, "apothecary_house")
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, WorldSim.npc_center(view.world.get_npc("floor1_apothecary")))
	var panel := view.hud.get_merchant_panel()
	assert_true(panel.is_shown())
	assert_eq(panel.merchant_id, "floor1_apothecary")
	var stock := view.world_state.get_stock("floor1_apothecary")
	assert_eq(stock.size(), 2)
	assert_true(panel.take(stock[0]))
	panel.close()
	assert_true(view.save_now().get("ok", false))
	var saved: CharacterState = view.save_store.load_character("slot", view.character_state.id).get("value")
	assert_eq(saved.version, 1)
	assert_eq(saved.chunk, "floor1_x2_y1")
	assert_eq(saved.position, [20.0, 10.0])
	var resumed := _new_view(root, "slot")
	assert_eq(resumed.player.tile(), outside)
	_enter_apothecary_house(resumed)
	assert_eq(resumed.session.zone_id, "apothecary_house")
	assert_eq(resumed.world_state.get_stock("floor1_apothecary"), [stock[1]])
	assert_eq(resumed.inventory.def_id_of(stock[0]), "healing_draught")
	resumed.player.pos = WorldSim.tile_center(Vector2i(5, 6))
	var travel := resumed.session.check_world_travel(resumed.player.id)
	assert_true(travel.get("ok", false), str(travel))
	resumed._handle_travel(travel)
	assert_eq(resumed.player.tile(), outside)
	assert_false(resumed.session.check_world_travel(resumed.player.id).get("ok", false))
	for tile: Vector2i in [Vector2i(20, 9), Vector2i(20, 10), Vector2i(21, 10)]:
		var character := _make_character("floor1_x2_y1", [float(tile.x) + 0.25, float(tile.y) + 0.75])
		var restored := ChunkResume.resume(view.chunked_world.map, view.chunked_world.loader, _save_and_load(character))
		var expected := outside if tile == Vector2i(20, 9) else view.chunked_world.map.chunk_to_world("floor1_x2_y1", tile)
		assert_eq(restored.get("world_tile"), expected)


func _enter_watchkeeper_house(view: MainView) -> void:
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(19, 17))
	view.session.update_chunks(entrance)
	view.player.pos = WorldSim.tile_center(entrance)
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)


func test_watchkeeper_interaction_save_resume_and_exit() -> void:
	var root := TEST_ROOT.path_join("watchkeeper")
	var view := _new_view(root, "slot")
	var outside := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(19, 18))
	_enter_watchkeeper_house(view)
	assert_eq(view.session.zone_id, "watchkeeper_house")
	var flags_before := view.world_state.flags.duplicate(true)
	var inventory_before := view.inventory.to_dict().duplicate(true)
	view.player.pos = WorldSim.tile_center(Vector2i(7, 1))
	var notice_click := InputEventMouseButton.new()
	notice_click.button_index = MOUSE_BUTTON_RIGHT
	notice_click.pressed = true
	view.player_input.handle_input(notice_click, Vector2(7.5, 0.5))
	assert_true(view.hud.safety_notice_panel.visible)
	view.hud.safety_notice_panel.close()
	assert_false(view.hud.safety_notice_panel.visible)
	view.player_input.handle_input(notice_click, Vector2(7.5, 0.5))
	assert_true(view.hud.safety_notice_panel.visible)
	view.hud.safety_notice_panel.close()
	assert_eq(view.world_state.flags, flags_before)
	assert_eq(view.inventory.to_dict(), inventory_before)
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, WorldSim.npc_center(view.world.get_npc("floor1_watchkeeper")))
	var panel := view.hud.get_merchant_panel()
	assert_true(panel.is_shown())
	assert_eq(panel.merchant_id, "floor1_watchkeeper")
	panel.bat_button.pressed.emit()
	assert_eq(view.world_state.flags.get("q13_bat.state"), "active")
	panel.close()
	assert_true(view.save_now().get("ok", false))
	var saved: CharacterState = view.save_store.load_character("slot", view.character_state.id).get("value")
	assert_eq(saved.version, 1)
	assert_eq(saved.chunk, "floor1_x1_y1")
	assert_eq(saved.position, [19.0, 18.0])
	var resumed := _new_view(root, "slot")
	assert_eq(resumed.world_state.flags.get("q13_bat.state"), "active")
	assert_eq(resumed.world_state.flags.get("q13_bat.count"), 0)
	assert_eq(resumed.player.tile(), outside)
	_enter_watchkeeper_house(resumed)
	assert_eq(resumed.session.zone_id, "watchkeeper_house")
	resumed.player.pos = WorldSim.tile_center(Vector2i(7, 1))
	resumed.player_input.handle_input(notice_click, Vector2(7.5, 0.5))
	assert_true(resumed.hud.safety_notice_panel.visible)
	resumed.hud.safety_notice_panel.close()
	assert_eq(resumed.world_state.flags.get("q13_bat.count"), 0)
	assert_true(resumed.world.bat_defeat_commit.is_valid())
	var bat := resumed.world.spawn_enemy("cinder_bat", Vector2i(3, 3))
	resumed.world.apply_damage(resumed.player.id, bat, 1000.0)
	assert_eq(resumed.world_state.flags.get("q13_bat.count"), 1)
	resumed.player.pos = WorldSim.tile_center(Vector2i(5, 6))
	var travel := resumed.session.check_world_travel(resumed.player.id)
	assert_true(travel.get("ok", false), str(travel))
	resumed._handle_travel(travel)
	assert_eq(resumed.player.tile(), outside)
	assert_false(resumed.session.check_world_travel(resumed.player.id).get("ok", false))
	for tile: Vector2i in [Vector2i(19, 17), Vector2i(19, 18), Vector2i(20, 18)]:
		var character := _make_character("floor1_x1_y1", [float(tile.x) + 0.25, float(tile.y) + 0.75])
		var restored := ChunkResume.resume(view.chunked_world.map, view.chunked_world.loader, _save_and_load(character))
		var expected := outside if tile == Vector2i(19, 17) else view.chunked_world.map.chunk_to_world("floor1_x1_y1", tile)
		assert_eq(restored.get("world_tile"), expected)


func _enter_cartographer_house(view: MainView) -> void:
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 17))
	view.session.update_chunks(entrance)
	view.player.pos = WorldSim.tile_center(entrance)
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)


func test_cartographer_interaction_save_resume_and_exit() -> void:
	var root := TEST_ROOT.path_join("cartographer")
	var view := _new_view(root, "slot")
	var outside := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 18))
	_enter_cartographer_house(view)
	assert_eq(view.session.zone_id, "cartographer_house")
	var flags_before := view.world_state.flags.duplicate(true)
	var inventory_before := view.inventory.to_dict().duplicate(true)
	view.player.pos = WorldSim.tile_center(Vector2i(3, 2))
	var notes_click := InputEventMouseButton.new()
	notes_click.button_index = MOUSE_BUTTON_RIGHT
	notes_click.pressed = true
	view.player_input.handle_input(notes_click, Vector2(3.5, 1.5))
	assert_true(view.hud.route_notes_panel.visible)
	view.hud.route_notes_panel.close()
	assert_false(view.hud.route_notes_panel.visible)
	view.player_input.handle_input(notes_click, Vector2(3.5, 1.5))
	assert_true(view.hud.route_notes_panel.visible)
	view.hud.route_notes_panel.close()
	assert_eq(view.world_state.flags, flags_before)
	assert_eq(view.inventory.to_dict(), inventory_before)
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, WorldSim.npc_center(view.world.get_npc("floor1_cartographer")))
	var panel := view.hud.get_merchant_panel()
	assert_true(panel.is_shown())
	assert_eq(panel.merchant_id, "floor1_cartographer")
	panel.close()
	assert_true(view.save_now().get("ok", false))
	var saved: CharacterState = view.save_store.load_character("slot", view.character_state.id).get("value")
	assert_eq(saved.version, 1)
	assert_eq(saved.chunk, "floor1_x1_y1")
	assert_eq(saved.position, [28.0, 18.0])
	var resumed := _new_view(root, "slot")
	assert_eq(resumed.player.tile(), outside)
	_enter_cartographer_house(resumed)
	assert_eq(resumed.session.zone_id, "cartographer_house")
	resumed.player.pos = WorldSim.tile_center(Vector2i(3, 2))
	resumed.player_input.handle_input(notes_click, Vector2(3.5, 1.5))
	assert_true(resumed.hud.route_notes_panel.visible)
	resumed.hud.route_notes_panel.close()
	resumed.player.pos = WorldSim.tile_center(Vector2i(5, 6))
	var travel := resumed.session.check_world_travel(resumed.player.id)
	assert_true(travel.get("ok", false), str(travel))
	resumed._handle_travel(travel)
	assert_eq(resumed.player.tile(), outside)
	assert_false(resumed.session.check_world_travel(resumed.player.id).get("ok", false))
	for tile: Vector2i in [Vector2i(28, 17), Vector2i(28, 18), Vector2i(29, 18)]:
		var character := _make_character("floor1_x1_y1", [float(tile.x) + 0.25, float(tile.y) + 0.75])
		var restored := ChunkResume.resume(view.chunked_world.map, view.chunked_world.loader, _save_and_load(character))
		var expected := outside if tile == Vector2i(28, 17) else view.chunked_world.map.chunk_to_world("floor1_x1_y1", tile)
		assert_eq(restored.get("world_tile"), expected)


func test_ledger_cue_interaction_requires_active_quest_and_range() -> void:
	var chunked := _chunked_world()
	var tile := chunked.chunk_offset("floor1_x1_y1") + Vector2i(12, 28)
	chunked.update(tile)
	var zone := ChunkedZone.new(chunked)
	var inventory := Inventory.new(_item_db)
	var sim := WorldSim.new(zone, _registry, inventory, _item_db)
	var player := sim.spawn("player", tile, 0.0)
	player.pos = WorldSim.tile_center(tile)
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, _registry)
	var calls: Array[int] = []
	input.ledger_interact.connect(func() -> void: calls.append(1))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 0)
	sim.quest_flags["q03_ledger.state"] = "active"
	player.pos = WorldSim.tile_center(tile + Vector2i(10, 0))
	input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 0)
	player.pos = WorldSim.tile_center(tile)
	input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 1)
	var ledger := inventory.create("q03_ledger", "character:%d" % player.id)
	assert_gt(ledger, 0)
	var move := input.handle_input(click, WorldSim.tile_center(tile))
	assert_true(move is Commands.MoveTo)
	assert_eq(calls.size(), 1)
	for owner: String in ["character:other", "merchant:floor1_city_merchant", "ground:floor1"]:
		assert_true(inventory.transfer(ledger, owner))
		move = input.handle_input(click, WorldSim.tile_center(tile))
		assert_true(move is Commands.MoveTo, owner)
		assert_eq(calls.size(), 1, owner)
		assert_eq(inventory.owner_of(ledger), owner)
	assert_eq(inventory.to_dict()["items"].size(), 1)


func test_ledger_cue_interaction_priority() -> void:
	var chunked := _chunked_world()
	var tile := chunked.chunk_offset("floor1_x1_y1") + Vector2i(12, 28)
	chunked.update(tile)
	var zone := ChunkedZone.new(chunked)
	zone.npcs.append({"id": "test_merchant", "kind": "merchant", "name": "Test", "tile": [tile.x, tile.y]})
	var inventory := Inventory.new(_item_db)
	var sim := WorldSim.new(zone, _registry, inventory, _item_db)
	var player := sim.spawn("player", tile, 0.0)
	player.pos = WorldSim.tile_center(tile)
	sim.quest_flags["q03_ledger.state"] = "active"
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, _registry)
	var ledger_calls: Array[int] = []
	var npc_calls: Array[String] = []
	input.ledger_interact.connect(func() -> void: ledger_calls.append(1))
	input.npc_interact.connect(func(id: String) -> void: npc_calls.append(id))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	input.attack_target_mode = true
	input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(ledger_calls.size(), 0)
	assert_eq(npc_calls.size(), 0)
	input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(ledger_calls.size(), 1)
	assert_eq(npc_calls.size(), 0)
	var ledger := inventory.create("q03_ledger", "merchant:floor1_city_merchant")
	assert_gt(ledger, 0)
	input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(ledger_calls.size(), 1)
	assert_eq(npc_calls, ["test_merchant"])


func test_marker_cue_persists_through_quest_states_and_resume() -> void:
	var root := TEST_ROOT.path_join("marker_cue")
	var view := _new_view(root, "slot")
	var tile := view.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(19, 18))
	view.session.update_chunks(tile)
	view._sync_chunk_views()
	var chunk: ZoneView = view.chunk_views["floor1_x7_y2"]
	var cue: Node2D = null
	for child: Node in chunk.get_children():
		if child.get_script() == MainView.MarkerCue:
			cue = child as Node2D
	assert_not_null(cue)
	if cue == null:
		return
	assert_eq(cue.position, ZoneView.tile_to_world_coords(Vector2i(19, 18), view.zone_view.tile_px))
	var owner := "character:%d" % view.player.id
	for action: String in ["accept", "collect", "hand_in"]:
		assert_true(view._commit_marker(action, owner))
		assert_true(cue.visible)
	var resumed := _new_view(root, "slot")
	assert_eq(resumed.world.quest_flags.get("q03_marker.state"), "completed")
	var rewards := 0
	for uid: int in resumed.inventory.items_of("character:%d" % resumed.player.id):
		if resumed.inventory.def_id_of(uid) == "healing_draught":
			rewards += 1
	assert_eq(rewards, 1)
	assert_false(resumed._commit_marker("hand_in", "character:%d" % resumed.player.id))


func test_supply_cache_placement_interaction_and_resume() -> void:
	var root := TEST_ROOT.path_join("supply_cache")
	var view := _new_view(root, "slot")
	var tile := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(12, 26))
	view.session.update_chunks(tile)
	view._sync_chunk_views()
	var chunk: ZoneView = view.chunk_views["floor1_x1_y1"]
	var cue := chunk.get_node_or_null("SupplyCache") as Node2D
	assert_not_null(cue)
	if cue == null:
		return
	assert_true(cue.visible)
	assert_eq(cue.position, ZoneView.tile_to_world_coords(Vector2i(12, 26), view.zone_view.tile_px))
	var calls: Array[int] = []
	view.player_input.supply_cache_interact.connect(func() -> void: calls.append(1))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player.pos = WorldSim.tile_center(tile + Vector2i(10, 0))
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 0)
	view.player.pos = WorldSim.tile_center(tile + Vector2i(0, 1))
	view.player_input.attack_target_mode = true
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 0)
	var store := FailingWorldStore.new(root, view.item_db)
	view.save_store = store
	store.fail_write = true
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 1)
	assert_true(view.hud.get_travel_message_label().text.contains("try again"))
	store.fail_write = false
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 2)
	assert_true(view.hud.get_travel_message_label().text.contains("Healing Draught"))
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 3)
	assert_true(view.hud.get_travel_message_label().text.contains("empty"))
	_enter_tavi_house(view)
	assert_eq(view.session.zone_id, "tavi_house")
	var resumed := _new_view(root, "slot")
	assert_true(resumed.world_state.flags.get("q17_supply_cache.claimed", false))
	var rewards := 0
	for uid: int in resumed.inventory.items_of("character:%d" % resumed.player.id):
		if resumed.inventory.def_id_of(uid) == "healing_draught":
			rewards += 1
	assert_eq(rewards, 1)
	assert_false(resumed._claim_supply_cache("character:%d" % resumed.player.id))


func test_ruin_cache_interaction_travel_and_resume() -> void:
	var root := TEST_ROOT.path_join("ruin_cache")
	var view := _new_view(root, "slot")
	var tile := view.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(20, 16))
	view.session.update_chunks(tile)
	view._sync_chunk_views()
	var chunk: ZoneView = view.chunk_views["floor1_x7_y2"]
	var cue := chunk.get_node_or_null("RuinCache") as Node2D
	assert_not_null(cue)
	if cue == null:
		return
	assert_true(cue.visible)
	assert_eq(cue.position, ZoneView.tile_to_world_coords(Vector2i(20, 16), view.zone_view.tile_px))
	var calls: Array[int] = []
	view.player_input.ruin_cache_interact.connect(func() -> void: calls.append(1))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player.pos = WorldSim.tile_center(tile + Vector2i(0, 1))
	view.player_input.attack_target_mode = true
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 0)
	var store := FailingWorldStore.new(root, view.item_db)
	view.save_store = store
	store.fail_write = true
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 1)
	assert_true(view.hud.get_travel_message_label().text.contains("try again"))
	store.fail_write = false
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_true(view.hud.get_travel_message_label().text.contains("Healing Draught"))
	view.player_input.handle_input(click, WorldSim.tile_center(tile))
	assert_eq(calls.size(), 3)
	assert_true(view.hud.get_travel_message_label().text.contains("empty"))
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 14))
	view.player.pos = WorldSim.tile_center(entrance)
	var travel := view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)
	assert_eq(view.session.zone_id, "guardian_room")
	view.player.pos = WorldSim.tile_center(Vector2i(10, 14))
	travel = view.session.check_world_travel(view.player.id)
	assert_true(travel.get("ok", false), str(travel))
	view._handle_travel(travel)
	var resumed := _new_view(root, "slot")
	assert_true(resumed.world_state.flags.get("q18_ruin_cache.claimed", false))
	var rewards := 0
	for uid: int in resumed.inventory.items_of("character:%d" % resumed.player.id):
		if resumed.inventory.def_id_of(uid) == "healing_draught":
			rewards += 1
	assert_eq(rewards, 1)
	assert_false(resumed._claim_supply_cache("character:%d" % resumed.player.id, "q18_ruin_cache.claimed"))
