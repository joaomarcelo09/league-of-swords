extends GutTest

const DIR := "res://data/zones/floor1"
const CHUNK := "floor1_x7_y2"

var registry: DataRegistry
var db: ItemDB
var chunked: ChunkedWorld
var sim: WorldSim
var player: Entity


func before_each() -> void:
	registry = DataRegistry.new()
	registry.load_dir("res://data")
	db = ItemDB.new(registry)
	chunked = ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16)))
	var zone := Zone.load_files(DIR + "/guardian_room.map", DIR + "/guardian_room.json")
	sim = WorldSim.new(zone, registry, Inventory.new(db), db, RandomNumberGenerator.new(), "guardian_room")
	player = sim.spawn("player", Vector2i(10, 13), 4.0)
	sim.spawn_zone_enemies()


func _guardian() -> Entity:
	for entity: Entity in sim.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			return entity
	return null


func test_entrance_and_return_are_reachable_and_unsafe() -> void:
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 14))
	var field := ChunkedZone.new(chunked)
	assert_false(field.find_path(outside, entrance).is_empty())
	assert_false(field.is_safe(entrance))
	for tile: Vector2i in [Vector2i(14, 12), Vector2i(15, 12), Vector2i(16, 12), Vector2i(14, 13), Vector2i(15, 13), Vector2i(16, 13), Vector2i(14, 14), Vector2i(16, 14)]:
		assert_false(field.is_walkable(chunked.map.chunk_to_world(CHUNK, tile)))
	for tile: Vector2i in [Vector2i(13, 12), Vector2i(17, 14), Vector2i(14, 15), Vector2i(15, 15), Vector2i(16, 15)]:
		assert_true(field.is_walkable(chunked.map.chunk_to_world(CHUNK, tile)))
	assert_true(field.is_safe(chunked.start_entry()))
	assert_true(sim.zone.is_walkable(Vector2i(10, 13)))
	assert_true(sim.zone.is_walkable(Vector2i(10, 14)))
	assert_false(sim.zone.find_path(Vector2i(10, 13), Vector2i(10, 14)).is_empty())


func test_guardian_room_masonry_preserves_geometry_and_entry() -> void:
	var zone := _load_room("guardian_room")
	assert_true(zone.is_valid(), str(zone.errors))
	assert_eq(zone.width, 21)
	assert_eq(zone.height, 17)
	assert_eq(zone.entry, Vector2i(10, 13))
	assert_eq(zone.spawns.size(), 1)
	assert_eq(zone.spawns[0].get("id"), "floor1_ruin_guardian")
	assert_eq(zone.spawns[0].get("tile"), [10, 5])
	assert_eq(zone.spawns[0].get("enemy"), "ruin_guardian")
	assert_true(zone.spawns[0].get("boss", false))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var inlays := 0
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var tile := Vector2i(x, y)
			var wall := x == 0 or x == 20 or y == 0 or y == 16
			assert_eq(zone.is_walkable(tile), not wall, str(tile))
			assert_eq(zone.tile_type(tile), "wall" if wall else "floor")
			assert_eq(view.get_cell_source_id(tile), ZoneView.GUARDIAN_ROOM_SOURCE_ID)
			var atlas := view.get_cell_atlas_coords(tile)
			if wall:
				assert_eq(atlas, Vector2i(2, 0))
			elif atlas == Vector2i(3, 0):
				inlays += 1
	assert_gt(inlays, 0)
	assert_lt(inlays, 20)
	assert_ne(view.get_cell_atlas_coords(zone.entry), Vector2i(3, 0))
	assert_ne(view.get_cell_atlas_coords(Vector2i(10, 5)), Vector2i(3, 0))
	assert_eq(zone.decor_at(Vector2i(10, 14)), "guardian_room_floor")
	assert_eq(view.get_cell_atlas_coords(Vector2i(10, 14)), Vector2i(4, 0))
	assert_eq(view.guardian_room_layer.get_cell_atlas_coords(Vector2i(10, 14)), Vector2i(4, 0))
	assert_eq(view.guardian_room_layer.scale, Vector2(0.5, 0.5))
	assert_eq(view.guardian_room_layer.get_used_cells().size(), zone.width * zone.height)
	assert_false(zone.find_path(zone.entry, Vector2i(10, 5)).is_empty())
	var exterior := _load_room("chunk_x7_y2")
	view.build(exterior)
	var meadow := view.get_node("Terrain_grass") as TileMapLayer
	var coords: Array[Vector2i] = view.tileset.terrain_sources["grass"]["variants"]
	assert_eq(exterior.tile_type(zone.entry), "grass")
	assert_eq(meadow.get_cell_source_id(zone.entry), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(meadow.get_cell_atlas_coords(zone.entry), coords[TilesetData.variant_index(zone.entry, coords.size())])
	assert_eq(view.get_cell_source_id(zone.entry), -1)
	assert_true(view.get_used_cells_by_id(ZoneView.GUARDIAN_ROOM_SOURCE_ID).is_empty())


func test_legacy_positions_preserve_safe_tiles_and_relocate_obstructions() -> void:
	for tile: Vector2i in [Vector2i(15, 8), Vector2i(15, 16)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_not_null(character)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))
	for tile: Vector2i in [Vector2i(14, 13), Vector2i(15, 14)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [tile.x, tile.y]
		character = CharacterState.from_dict(character.to_dict())
		assert_not_null(character)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_tile"), chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16)))


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


func test_guardian_door_round_trips_and_interior_save_return() -> void:
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.zone_loader = Callable(self, "_load_room")
	var approach := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 14))
	session.spawn_player(approach)
	session.spawn_zone_enemies()
	for entity: Entity in session.world.entities.values():
		assert_ne(entity.spawn_id, "floor1_ruin_guardian")
	for crossing in range(2):
		session.world.submit(Commands.move_to(session.player.id, entrance))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.zone_id == "guardian_room":
				break
		var enter := session.take_travel()
		assert_true(enter.get("ok", false), str(enter))
		assert_eq(session.zone_id, "guardian_room")
		assert_eq(session.player.tile(), Vector2i(10, 13))
		assert_false(session.check_world_travel(session.player.id).get("ok", false))
		var found := 0
		for entity: Entity in session.world.entities.values():
			if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
				found += 1
		assert_eq(found, 1)
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		assert_true(ChunkResume.capture_door_return(chunked.map, character, session.active_door).get("ok", false))
		character = CharacterState.from_dict(character.to_dict())
		assert_not_null(character)
		assert_eq(ChunkResume.resume(chunked.map, chunked.loader, character).get("world_tile"), approach)
		session.world.submit(Commands.move_to(session.player.id, Vector2i(10, 14)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.in_chunked_world():
				break
		var leave := session.take_travel()
		assert_true(leave.get("ok", false), str(leave))
		assert_eq(session.player.tile(), approach)
		assert_false(session.check_world_travel(session.player.id).get("ok", false))


func test_entrance_art_is_grounded_on_the_existing_walkable_door() -> void:
	var view: ZoneView = autofree(ZoneView.new())
	var zone := Zone.load_files(DIR + "/chunk_x7_y2.map", DIR + "/chunk_x7_y2.json")
	var entrance := Vector2i(15, 14)
	var entrance_cells: Array[Vector2i] = [entrance]
	view.build(zone)
	assert_eq(zone.decor_at(entrance), "guardian_hole")
	assert_true(zone.is_walkable(entrance))
	var door: Dictionary = chunked.map.transition_at(CHUNK, entrance)
	assert_eq(door.get("id"), "guardian_hole")
	assert_eq(door.get("to_zone"), "guardian_room")
	assert_eq(door.get("to_tile"), Vector2i(10, 13))
	assert_eq(door.get("return_tile"), Vector2i(10, 14))
	assert_eq(door.get("return_chunk"), CHUNK)
	assert_eq(door.get("return_to_tile"), Vector2i(15, 16))
	assert_eq(view.entrance_layer.get_used_cells(), entrance_cells)
	assert_eq(view.entrance_layer.get_cell_source_id(entrance), ZoneView.ENTRANCE_SOURCE_ID)
	assert_eq(view.entrance_layer.get_cell_atlas_coords(entrance), Vector2i.ZERO)
	assert_gt(view.entrance_layer.get_index(), view.ruin_layers.back().get_index())
	var source := view.tile_set.get_source(ZoneView.ENTRANCE_SOURCE_ID) as TileSetAtlasSource
	assert_eq(source.texture.get_size(), Vector2(64, 64))
	assert_eq(source.texture_region_size, Vector2i(64, 64))
	assert_eq(view.entrance_layer.scale, Vector2(0.5, 0.5))
	var image := source.texture.get_image()
	assert_eq(image.get_pixel(0, 0).a, 0.0)
	assert_eq(image.get_pixel(32, 32).a, 1.0)
	assert_ne(image.get_pixel(32, 32), image.get_pixel(14, 14))
	view.build(_load_room("guardian_room"))
	assert_true(view.entrance_layer.get_used_cells().is_empty())
	view.build(zone)
	assert_eq(view.entrance_layer.get_used_cells(), entrance_cells)


func test_ruin_visual_layers_align_and_clear_on_reload() -> void:
	var view: ZoneView = autofree(ZoneView.new())
	var zone := Zone.load_files(DIR + "/chunk_x7_y2.map", DIR + "/chunk_x7_y2.json")
	var room := _load_room("guardian_room")
	var room_layers := [&"DecorLayer", &"RuinFoundation", &"RuinShadow", &"RuinStairs",
		&"RuinWalls", &"RuinPillars", &"RuinDecoration", &"RuinEntrance"]
	var exterior_layers := [&"Terrain_path", &"Terrain_grass", &"PathShoulders"] + room_layers
	var decor_children := [&"ShopCueLayer", &"GenericShopCues", &"Architecture", &"LandmarkProps", &"Foliage"]
	var layer_name := func(layer: Node) -> StringName: return layer.name
	view.build(zone)
	assert_eq(view.get_children().map(layer_name), exterior_layers)
	assert_eq(view.decor_layer.get_children().map(layer_name), decor_children)
	var path := view.get_node("Terrain_path") as TileMapLayer
	var grass := view.get_node("Terrain_grass") as TileMapLayer
	var shoulders := view.path_shoulder_layer
	assert_eq(path.get_used_cells().size(), 216)
	assert_eq(grass.get_used_cells().size(), 807)
	assert_eq(shoulders.get_used_cells().size(), 199)
	assert_eq(view.ruin_layers.size(), 6)
	var source := view.tile_set.get_source(ZoneView.RUIN_SOURCE_ID) as TileSetAtlasSource
	assert_eq(source.texture.get_size(), Vector2(192, 1152))
	assert_eq(source.texture_region_size, Vector2i(64, 64))
	assert_eq(source.get_tiles_count(), 54)
	var image := source.texture.get_image()
	for index in range(6):
		var layer := view.ruin_layers[index]
		assert_eq(layer.name, "Ruin" + ZoneView.RUIN_LAYER_NAMES[index])
		assert_eq(layer.get_index(), view.decor_layer.get_index() + index + 1)
		assert_eq(layer.position, Vector2.ZERO)
		assert_eq(layer.scale, Vector2(0.5, 0.5))
		assert_eq(layer.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_eq(layer.get_used_cells().size(), 9)
		assert_eq(image.get_pixel(0, index * 192).a, 0.0)
		for y in range(3):
			for x in range(3):
				var coords := Vector2i(x, index * 3 + y)
				var cell := Vector2i(14 + x, 12 + y)
				assert_true(source.has_tile(coords))
				assert_eq(layer.get_cell_source_id(cell), ZoneView.RUIN_SOURCE_ID)
				assert_eq(layer.get_cell_atlas_coords(cell), coords)
				assert_eq(layer.to_global(layer.map_to_local(cell)), ZoneView.tile_to_world_coords(cell))
	var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
	assert_true(props.show_behind_parent)
	assert_eq(props.get_used_cells().size(), 2)
	for cell: Vector2i in [Vector2i(8, 3), Vector2i(11, 14)]:
		assert_eq(props.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID)
		assert_eq(props.get_cell_atlas_coords(cell), Vector2i(7, 2))
		assert_eq(view.decor_layer.get_cell_source_id(cell), -1)

	var exterior_cells := _ruin_visual_cells(view)
	var retained_layers := view.get_children().slice(3)
	view.build(room)
	assert_eq(view.get_children().map(layer_name), [&"GuardianRoom"] + room_layers)
	assert_eq(view.get_children().slice(1), retained_layers)
	assert_eq(view.decor_layer.get_children().map(layer_name), decor_children)
	assert_false(is_instance_valid(path))
	assert_false(is_instance_valid(grass))
	assert_false(is_instance_valid(shoulders))
	assert_null(view.path_shoulder_layer)
	for layer: TileMapLayer in view.get_children().slice(1) + view.decor_layer.get_children():
		assert_eq(layer.get_used_cells().size(), 0)
	var room_cells := view.get_used_cells()
	assert_eq(room_cells.size(), room.width * room.height)
	for cell: Vector2i in room_cells:
		assert_true(room.is_in_bounds(cell))
		assert_eq(view.get_cell_source_id(cell), ZoneView.GUARDIAN_ROOM_SOURCE_ID)
	view.build(zone)
	assert_eq(view.get_children().map(layer_name), exterior_layers)
	assert_eq(view.get_children().slice(3), retained_layers)
	assert_eq(view.decor_layer.get_children().map(layer_name), decor_children)
	assert_true(view.has_node("Terrain_grass"))
	for layer: TileMapLayer in view.ruin_layers:
		assert_eq(layer.get_used_cells().size(), 9)
	assert_eq_deep(_ruin_visual_cells(view), exterior_cells)


func _ruin_visual_cells(view: ZoneView) -> Dictionary:
	var visual_cells := {}
	var layers := [view] + view.get_children() + view.decor_layer.get_children()
	for layer: TileMapLayer in layers:
		var cells := {}
		for cell: Vector2i in layer.get_used_cells():
			cells[cell] = [layer.get_cell_source_id(cell), layer.get_cell_atlas_coords(cell)]
		visual_cells[layer.name] = cells
	return visual_cells


func test_ruin_southern_stairs_open_onto_terrain() -> void:
	var texture := load(ZoneView.RUIN_TEXTURE_PATH) as Texture2D
	var image := texture.get_image()
	for y in range(160, 192):
		for x in range(64, 128):
			assert_eq(image.get_pixel(x, y).a, 0.0)
			assert_eq(image.get_pixel(x, 192 + y).a, 0.0)
	for x in range(64, 128):
		assert_eq(image.get_pixel(x, 384 + 156).a, 1.0)
	for y in range(62, 162):
		assert_eq(image.get_pixel(96, 384 + y).a, 1.0)
	assert_eq(image.get_pixel(96, 384 + 170).a, 0.0)
	for point: Vector2i in [Vector2i(8, 88), Vector2i(184, 70), Vector2i(24, 186), Vector2i(168, 186)]:
		assert_eq(image.get_pixelv(point).a, 0.0)


func test_ruin_sources_and_return_cue_in_both_atlas_modes() -> void:
	var exterior := Zone.load_files(DIR + "/chunk_x7_y2.map", DIR + "/chunk_x7_y2.json")
	var room := _load_room("guardian_room")
	var entrance := Vector2i(15, 14)
	var door: Dictionary = chunked.map.transition_at(CHUNK, entrance)
	var return_tile: Vector2i = door.get("return_tile")
	for fallback: bool in [false, true]:
		var view: ZoneView = autofree(ZoneView.new())
		if fallback:
			view.tileset = TilesetData.load_file(TilesetData.DEFAULT_PATH)
			view.tileset.atlas_path = TilesetData.DEFAULT_ATLAS
		view.build(exterior)
		assert_eq(view.entrance_layer.get_used_cells(), [entrance])
		var entrance_source := view.entrance_layer.tile_set.get_source(ZoneView.ENTRANCE_SOURCE_ID) as TileSetAtlasSource
		assert_eq(entrance_source.texture.resource_path, ZoneView.ENTRANCE_TEXTURE_PATH)
		assert_eq(entrance_source.texture_region_size, Vector2i(64, 64))
		for index in range(6):
			var layer := view.ruin_layers[index]
			var source := layer.tile_set.get_source(ZoneView.RUIN_SOURCE_ID) as TileSetAtlasSource
			assert_eq(source.texture_region_size, Vector2i(64, 64))
			assert_eq(source.get_tiles_count(), 54)
			for y in range(3):
				for x in range(3):
					var cell := entrance + Vector2i(x - 1, y - 2)
					assert_eq(layer.get_cell_atlas_coords(cell), Vector2i(x, index * 3 + y))
					assert_true(source.has_tile(Vector2i(x, index * 3 + y)))
		view.build(room)
		assert_true(view.entrance_layer.get_used_cells().is_empty())
		for layer: TileMapLayer in view.ruin_layers:
			assert_true(layer.get_used_cells().is_empty())
		assert_eq(return_tile, Vector2i(10, 14))
		assert_true(room.is_walkable(return_tile))
		assert_eq(view.guardian_room_layer.get_cell_atlas_coords(return_tile), Vector2i(4, 0))
		assert_eq(view.guardian_room_layer.get_used_cells_by_id(ZoneView.GUARDIAN_ROOM_SOURCE_ID, Vector2i(4, 0)), [return_tile])
		var room_source := view.guardian_room_layer.tile_set.get_source(ZoneView.GUARDIAN_ROOM_SOURCE_ID) as TileSetAtlasSource
		assert_eq(room_source.texture.get_size(), Vector2(320, 64))
		assert_eq(room_source.texture_region_size, Vector2i(64, 64))
		assert_eq(room_source.get_tiles_count(), 5)
		var marker := view.tile_set.get_source(ZoneView.GUARDIAN_ROOM_SOURCE_ID) as TileSetAtlasSource
		assert_eq(marker.get_tile_data(Vector2i(4, 0), 0).modulate.a, 0.0)
		assert_eq(room_source.get_tile_data(Vector2i(4, 0), 0).modulate.a, 1.0)
		view.build(exterior)
		assert_null(view.guardian_room_layer)
		assert_eq(view.entrance_layer.get_used_cells(), [entrance])
	var other_room := _load_room("guardian_room")
	other_room.spawns.clear()
	var other_view: ZoneView = autofree(ZoneView.new())
	other_view.build(other_room)
	assert_ne(other_view.guardian_room_layer.get_cell_atlas_coords(return_tile), Vector2i(4, 0))


func test_diamond_without_defeat_flag_suppresses_then_allows_respawn() -> void:
	var inventory := Inventory.new(db)
	var diamond := inventory.create("quest_diamond", "character:1")
	var world := WorldSim.new(sim.zone, registry, inventory, db, RandomNumberGenerator.new(), "guardian_room")
	world.spawn("player", Vector2i(10, 13), 4.0)
	world.spawn_zone_enemies()
	world.step(world.tick_length)
	for entity: Entity in world.entities.values():
		assert_ne(entity.spawn_id, "floor1_ruin_guardian")
	inventory.transfer(diamond, "consumed")
	world.step(world.tick_length)
	world.step(world.tick_length)
	var count := 0
	for entity: Entity in world.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			count += 1
	assert_eq(count, 1)


func test_defeat_awards_diamond_and_world_save_preserves_it() -> void:
	var guardian := _guardian()
	assert_not_null(guardian)
	if guardian == null:
		return
	sim.apply_damage(player.id, guardian, guardian.hp + 1.0)
	assert_has(sim.bosses_defeated, "floor1_ruin_guardian")
	var items := sim.inventory.items_of("character:%d" % player.id)
	assert_eq(items.size(), 1)
	if items.is_empty():
		return
	assert_eq(sim.inventory.def_id_of(items[0]), "quest_diamond")
	var state := WorldState.new()
	state.inventory = sim.inventory
	state.bosses_defeated = sim.bosses_defeated
	var restored := WorldState.from_dict(state.to_dict(), db)
	assert_not_null(restored)
	assert_has(restored.bosses_defeated, "floor1_ruin_guardian")
	assert_eq(restored.inventory.def_id_of(items[0]), "quest_diamond")
	var reloaded := WorldSim.new(sim.zone, registry, restored.inventory, db, RandomNumberGenerator.new(), "guardian_room")
	reloaded.set_bosses_defeated(restored.bosses_defeated)
	reloaded.spawn("player", player.tile(), 4.0)
	reloaded.spawn_zone_enemies()
	reloaded.step(reloaded.tick_length)
	for entity: Entity in reloaded.entities.values():
		assert_ne(entity.spawn_id, "floor1_ruin_guardian")


func test_lost_diamond_allows_guardian_to_return_after_player_leaves() -> void:
	var guardian := _guardian()
	assert_not_null(guardian)
	if guardian == null:
		return
	sim.apply_damage(player.id, guardian, guardian.hp + 1.0)
	var uid := sim.inventory.items_of("character:%d" % player.id)[0]
	assert_true(sim.inventory.transfer(uid, "consumed"))
	player.pos = WorldSim.tile_center(guardian.tile())
	sim.step(sim.tick_length)
	assert_null(_guardian())
	player.pos = WorldSim.tile_center(Vector2i(10, 13))
	sim.step(sim.tick_length)
	var returned := _guardian()
	assert_not_null(returned)
	if returned != null:
		sim.apply_damage(player.id, returned, returned.hp + 1.0)
		assert_eq(sim.inventory.items_of("character:%d" % player.id).size(), 1)


func test_normal_enemy_drops_no_items_and_floor_boss_remains_separate() -> void:
	var enemy := sim.spawn_enemy("ash_stalker", player.tile())
	sim.apply_damage(player.id, enemy, enemy.hp + 1.0)
	assert_gt(player.xp, 0)
	assert_true(sim.inventory.items_of("ground:floor1").is_empty())
	assert_true(sim.inventory.items_of("character:%d" % player.id).is_empty())
	var dungeon := Zone.load_files(DIR + "/floor1.map", DIR + "/floor1.json")
	assert_eq(dungeon.boss_spawns().size(), 1)
	assert_eq(dungeon.boss_spawns()[0]["id"], "floor1_warden")
	assert_false(sim.bosses_defeated.has("floor1_warden"))
	assert_false(sim.is_exit_unlocked({"requires_boss": "floor1_warden"}))


func test_mixed_spawn_area_keeps_thirty_second_delay_and_exclusion() -> void:
	sim = WorldSim.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db, RandomNumberGenerator.new(), "floor1")
	player = sim.spawn("player", chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16)), 4.0)
	sim.spawn_zone_enemies()
	var zone := chunked.zone_for(CHUNK)
	var area: Dictionary = zone.spawn_areas[0]
	assert_eq(float(area["respawn_s"]), 30.0)
	assert_gt(area["enemies"].size(), 1)
	var enemy: Entity = null
	for id: Variant in sim._area_entities:
		var slot: Dictionary = sim._area_entities[id]
		if str(slot["key"]).contains(CHUNK):
			enemy = sim.get_entity(int(id))
			break
	assert_not_null(enemy)
	if enemy == null:
		return
	var slot: Dictionary = sim._area_entities[enemy.id]
	sim.apply_damage(player.id, enemy, enemy.hp + 1.0)
	assert_eq(float(sim.spawn_timers[slot["key"]][slot["index"]]), 30.0)
	sim.spawn_timers[slot["key"]][slot["index"]] = 0.0
	for tile: Variant in area["tiles"]:
		var world_tile := chunked.map.chunk_to_world(CHUNK, Vector2i(tile[0], tile[1]))
		player.pos = WorldSim.tile_center(world_tile)
		assert_false(sim._area_tile_available(world_tile, float(area["player_exclusion_tiles"])))


func test_merchant_quest_turn_in_equipment_and_reload() -> void:
	var state := WorldState.new()
	state.inventory = sim.inventory
	state.bosses_defeated = sim.bosses_defeated
	sim.quest_flags = state.flags
	var owner := "character:%d" % player.id
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	watch_signals(panel)
	panel.open_for({"id": "floor1_city_merchant", "kind": "merchant"}, sim.inventory, db, owner, state.flags)
	assert_true(panel.quest_label.text.contains("ruin"))
	assert_eq(panel.quest_button.text, "Accept quest")
	panel.quest_button.pressed.emit()
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_true(panel.quest_button.disabled)
	assert_signal_emitted(panel, "quest_changed")
	var seeking := WorldState.from_dict(state.to_dict(), db)
	assert_eq(seeking.flags.get("diamond_quest"), "seeking")
	var guardian := _guardian()
	assert_not_null(guardian)
	if guardian == null:
		return
	sim.apply_damage(player.id, guardian, guardian.hp + 1.0)
	var diamond := sim.inventory.items_of(owner)[0]
	assert_eq(sim.inventory.def_id_of(diamond), "quest_diamond")
	var acquired := WorldState.from_dict(state.to_dict(), db)
	assert_eq(acquired.inventory.def_id_of(diamond), "quest_diamond")
	panel.refresh()
	assert_false(panel.quest_button.disabled)
	panel.quest_button.pressed.emit()
	assert_eq(state.flags.get("diamond_quest"), "completed")
	assert_true(sim.inventory.is_consumed(diamond))
	assert_true(panel.quest_label.text.contains("Thank you"))
	assert_false(panel.quest_button.visible)
	var items := sim.inventory.items_of(owner)
	assert_eq(items.size(), 1)
	var sword := items[0]
	assert_eq(sim.inventory.def_id_of(sword), "ruin_sword")
	assert_true(sim.inventory.equip(owner, sword))
	assert_almost_eq(sim.effective_stats(player).atk, player.stats.atk + 5.0, 0.001)
	panel._on_quest_pressed()
	assert_eq(sim.inventory.items_of(owner).size(), 1)
	var restored := WorldState.from_dict(state.to_dict(), db)
	assert_eq(restored.flags.get("diamond_quest"), "completed")
	assert_true(restored.inventory.is_consumed(diamond))
	assert_eq(restored.inventory.get_equipped(owner, "weapon"), sword)
	assert_eq(restored.inventory.def_id_of(sword), "ruin_sword")
	var reloaded := WorldSim.new(sim.zone, registry, restored.inventory, db, RandomNumberGenerator.new(), "guardian_room")
	reloaded.quest_flags = restored.flags
	reloaded.set_bosses_defeated(restored.bosses_defeated)
	var loaded_player := reloaded.spawn("player", player.tile(), 4.0)
	reloaded.spawn_zone_enemies()
	reloaded.step(reloaded.tick_length)
	assert_almost_eq(reloaded.effective_stats(loaded_player).atk, loaded_player.stats.atk + 5.0, 0.001)
	for entity: Entity in reloaded.entities.values():
		assert_ne(entity.spawn_id, "floor1_ruin_guardian")


func test_death_preserves_quest_and_allows_guardian_retry() -> void:
	var state := WorldState.new()
	state.inventory = sim.inventory
	state.bosses_defeated = sim.bosses_defeated
	state.flags["diamond_quest"] = "seeking"
	sim.quest_flags = state.flags
	var guardian := _guardian()
	assert_not_null(guardian)
	if guardian == null:
		return
	sim.apply_damage(player.id, guardian, guardian.hp + 1.0)
	var owner := "character:%d" % player.id
	var diamond := sim.inventory.items_of(owner)[0]
	var character := CharacterState.new()
	character.id = str(player.id)
	character.name = "Adventurer"
	assert_true(Lifecycle.on_player_death(state, character, "guardian", "2026-01-01").get("ok", false))
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_false(sim.inventory.owner_of(diamond).begins_with("character:"))
	var restored := WorldState.from_dict(state.to_dict(), db)
	assert_eq(restored.flags.get("diamond_quest"), "seeking")
	player.pos = WorldSim.tile_center(Vector2i(10, 13))
	sim.step(sim.tick_length)
	var returned := _guardian()
	assert_not_null(returned)
	if returned != null:
		sim.apply_damage(player.id, returned, returned.hp + 1.0)
		assert_eq(sim.inventory.def_id_of(sim.inventory.items_of(owner)[0]), "quest_diamond")


func test_completed_reward_survives_death_and_cannot_be_repeated() -> void:
	var state := WorldState.new()
	state.inventory = sim.inventory
	state.flags["diamond_quest"] = "completed"
	var owner := "character:%d" % player.id
	var sword := sim.inventory.create("ruin_sword", owner)
	assert_true(sim.inventory.equip(owner, sword))
	var character := CharacterState.new()
	character.id = str(player.id)
	character.name = "Adventurer"
	assert_true(Lifecycle.on_player_death(state, character, "guardian", "2026-01-01").get("ok", false))
	var restored := WorldState.from_dict(state.to_dict(), db)
	assert_eq(restored.flags.get("diamond_quest"), "completed")
	assert_eq(restored.inventory.get_equipped(owner, "weapon"), sword)
	var result := Lifecycle.new_character(restored, "Successor", {})
	assert_true(result.get("ok", false))
	var successor: CharacterState = result.get("value")
	var successor_owner := "character:" + successor.id
	assert_eq(restored.inventory.get_equipped(successor_owner, "weapon"), sword)
	assert_almost_eq(restored.inventory.equipped_stats(successor.stats, successor_owner).atk, successor.stats.atk + 5.0, 0.001)
	restored = WorldState.from_dict(restored.to_dict(), db)
	assert_eq(restored.inventory.get_equipped(successor_owner, "weapon"), sword)
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.open_for({"id": "floor1_city_merchant"}, restored.inventory, db, successor_owner, restored.flags)
	panel._on_quest_pressed()
	assert_eq(restored.inventory.items_of(successor_owner).size(), 1)


func test_ruin_cache_and_approach_reach_the_entrance() -> void:
	var field := ChunkedZone.new(chunked)
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 14))
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16))
	for local_tile: Vector2i in [Vector2i(20, 16), Vector2i(19, 16), Vector2i(20, 17), Vector2i(19, 18), Vector2i(12, 18)]:
		var tile := chunked.map.chunk_to_world(CHUNK, local_tile)
		assert_true(field.is_walkable(tile))
		assert_false(field.find_path(outside, tile).is_empty())
		assert_false(field.find_path(tile, entrance).is_empty())


func test_clearing_preserves_collision_and_draws_activity_approaches() -> void:
	var zone := _load_room("chunk_x7_y2")
	var baseline := Zone.load_files("res://test/fixtures/ruin_clearing_baseline/chunk_x7_y2.map", DIR + "/chunk_x7_y2.json")
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var path_layer := view.get_node("Terrain_path") as TileMapLayer
	var objects: Array[Vector2i] = [Vector2i(12, 18), Vector2i(19, 18), Vector2i(20, 16)]
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var route := ((x >= 11 and x <= 20 and y in [19, 20]) or (x in [11, 12] and y >= 16 and y <= 20) or (x in [18, 19] and y >= 15 and y <= 20)) and tile not in objects
			assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(tile))
			assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			if route:
				assert_eq(zone.tile_type(tile), "path", str(tile))
				assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(tile))
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	for tile: Vector2i in objects:
		assert_true(zone.is_walkable(tile), str(tile))
		assert_false(zone.find_path(zone.entry, tile).is_empty(), str(tile))
		assert_false(zone.find_path(tile, zone.entry).is_empty(), str(tile))
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area["tiles"]:
			var tile := Vector2i(int(spawn[0]), int(spawn[1]))
			assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
			assert_true(zone.is_walkable(tile), str(tile))
			assert_false(zone.is_safe(tile), str(tile))
			assert_false(zone.find_path(zone.entry, tile).is_empty(), str(tile))


func test_clearing_seam_activity_routes_and_spawn_exclusion() -> void:
	var segments: Array[Array] = [
		[Vector2i(218, 64), Vector2i(229, 64)],
		[Vector2i(229, 64), Vector2i(229, 79)],
		[Vector2i(229, 79), Vector2i(236, 82)],
		[Vector2i(236, 82), Vector2i(243, 82)],
		[Vector2i(243, 82), Vector2i(244, 80)],
		[Vector2i(244, 80), Vector2i(239, 80)],
		[Vector2i(239, 80), Vector2i(239, 78)],
	]
	for segment: Array in segments:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))
	chunked.update(Vector2i(239, 80))
	var field_sim := WorldSim.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db, RandomNumberGenerator.new(), "floor1")
	var field_player := field_sim.spawn("player", Vector2i(239, 80), 4.0)
	var zone := chunked.zone_for(CHUNK)
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area["tiles"]:
			var tile := chunked.map.chunk_to_world(CHUNK, Vector2i(int(spawn[0]), int(spawn[1])))
			field_player.pos = WorldSim.tile_center(tile)
			assert_false(field_sim._area_tile_available(tile, float(area["player_exclusion_tiles"])))
	for tile: Vector2i in [Vector2i(11, 19), Vector2i(18, 20), Vector2i(12, 18), Vector2i(19, 18), Vector2i(20, 16)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(ChunkResume.resume(chunked.map, chunked.loader, character).get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))


func test_clearing_visit_and_guardian_return() -> void:
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(Vector2i(229, 79))
	var targets: Array[Vector2i] = [Vector2i(236, 82), Vector2i(243, 82), Vector2i(244, 80), Vector2i(239, 80)]
	for target: Vector2i in targets:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(1200):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))
	session.world.submit(Commands.move_to(session.player.id, Vector2i(239, 78)))
	for tick in range(120):
		session.step(session.world.tick_length)
		if session.zone_id == "guardian_room":
			break
	assert_true(session.take_travel().get("ok", false))
	assert_eq(session.zone_id, "guardian_room")
	session.world.submit(Commands.move_to(session.player.id, Vector2i(10, 14)))
	for tick in range(120):
		session.step(session.world.tick_length)
		if session.in_chunked_world():
			break
	assert_true(session.take_travel().get("ok", false))
	assert_eq(session.player.tile(), Vector2i(239, 80))
	session.world.submit(Commands.move_to(session.player.id, Vector2i(229, 79)))
	for tick in range(1200):
		session.step(session.world.tick_length)
		if session.player.tile() == Vector2i(229, 79):
			break
	assert_eq(session.player.tile(), Vector2i(229, 79))


func test_guardian_room_cone_boundary_clears_charge_art() -> void:
	var guardian := _guardian()
	assert_not_null(guardian)
	if guardian == null:
		return
	var zone_view := ZoneView.new()
	autofree(zone_view)
	zone_view.setup(registry)
	zone_view.build(sim.zone)
	var view := EntityView.new()
	autofree(view)
	view.tick_length = sim.tick_length
	view.setup(guardian, zone_view, registry)
	assert_true(view.has_sprite())
	if not view.has_sprite():
		return
	var attack: Dictionary = registry.get_entry("enemies", "ruin_guardian")["attack"]
	var telegraph := TelegraphView.new()
	autofree(telegraph)
	telegraph.range_val = float(attack["range"])
	telegraph.angle_deg = float(attack["angle_deg"])
	telegraph.tile_px = int(registry.get_balance("view.tile_px"))
	var body := view.sprite.get_layer_sprite("body")
	var sheet := body.texture.get_image()
	var directions := {"up": Vector2.UP, "left": Vector2.LEFT, "down": Vector2.DOWN, "right": Vector2.RIGHT}
	for direction: String in directions:
		telegraph.dir = directions[direction]
		view.sprite.play("windup", direction)
		for frame: int in 3:
			view.sprite.set_frame(frame)
			var pose := sheet.get_region(Rect2i(body.region_rect))
			for margin: float in [-3.0, 0.0, 3.0]:
				var points := telegraph.cone_points(telegraph.range_val * float(telegraph.tile_px) + margin)
				for i: int in range(1, points.size()):
					var pixel := points[i] / (view.sprite.scale * body.scale) + Vector2(96, 96) - body.offset
					var at := Vector2i(roundi(pixel.x), roundi(pixel.y))
					if at.x >= 0 and at.x < 192 and at.y >= 0 and at.y < 192:
						assert_eq(pose.get_pixelv(at).a, 0.0, "%s frame %d cone point %d" % [direction, frame, i])
