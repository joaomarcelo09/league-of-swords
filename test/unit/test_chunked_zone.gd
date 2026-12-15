extends GutTest

const CHUNK_SIZE := 4
const OPEN_MAP := "....\n....\n....\n...."
const WALL_MAP := "....\n.#..\n....\n...."
const SAFE_MAP := "SS..\n....\n....\n...."
const LEGEND := {
	".": {"type": "floor", "walkable": true},
	"#": {"type": "wall", "walkable": false},
	"S": {"type": "floor", "walkable": true, "safe": true},
}

var _zones: Dictionary = {}  # chunk id -> Zone
var _registry: DataRegistry = null


func before_each() -> void:
	_zones.clear()
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")


func _make_zone(rows: String, extra: Dictionary = {}) -> Zone:
	var data := {"legend": LEGEND, "entry": [0, 0]}
	for key: Variant in extra.keys():
		data[key] = extra[key]
	return Zone.load_from_strings(rows, data, "chunk.map", "chunk.json")


func _load_zone(chunk_id: String) -> Zone:
	var zone: Zone = _zones.get(chunk_id, null)
	return zone


func _chunk(chunk_id: String, x: int) -> Dictionary:
	return {"id": chunk_id, "grid": [x, 0], "zone": chunk_id, "kind": "plains"}


func _make_world(radius: int = 1) -> ChunkedWorld:
	var map := WorldMap.load_from_dict({
		"chunk_size": [CHUNK_SIZE, CHUNK_SIZE],
		"load_radius": radius,
		"chunks": [_chunk("a", 0), _chunk("b", 1), _chunk("c", 2)],
	})
	assert_true(map.is_valid(), "test world map must be valid: %s" % str(map.errors))
	return ChunkedWorld.new(map, Callable(self, "_load_zone"), "a")


func _open_chunks() -> void:
	_zones["a"] = _make_zone(WALL_MAP)
	_zones["b"] = _make_zone(SAFE_MAP)
	_zones["c"] = _make_zone(OPEN_MAP)


func _enemy_of_type(sim: WorldSim, type_id: String) -> Entity:
	for entity: Entity in sim.entities.values():
		if entity.kind == "enemy" and entity.enemy_type_id == type_id:
			return entity
	return null


func _enemy_count(sim: WorldSim, type_id: String) -> int:
	var count := 0
	for entity: Entity in sim.entities.values():
		if entity.kind == "enemy" and entity.enemy_type_id == type_id:
			count += 1
	return count


func test_walkability_is_looked_up_in_the_covering_chunk() -> void:
	_open_chunks()
	var world := _make_world()
	var chunked := ChunkedZone.new(world)

	assert_true(chunked.is_valid(), "chunked zone must be valid: %s" % str(chunked.errors))
	assert_eq(chunked.width, CHUNK_SIZE * 3)
	assert_eq(chunked.height, CHUNK_SIZE)

	assert_true(chunked.is_walkable(Vector2i(0, 0)), "chunk a floor")
	assert_false(chunked.is_walkable(Vector2i(1, 1)), "wall inside chunk a")
	assert_true(chunked.is_walkable(Vector2i(4, 0)), "first tile of chunk b")
	assert_true(chunked.is_walkable(Vector2i(6, 1)), "chunk b floor")
	assert_false(chunked.is_walkable(Vector2i(9, 1)), "chunk c is not loaded")
	assert_false(chunked.is_walkable(Vector2i(0, 0) - Vector2i(1, 0)), "outside the world")

	assert_true(chunked.is_safe(Vector2i(4, 0)), "safe tile comes from chunk b's legend")
	assert_true(chunked.is_safe(Vector2i(5, 0)))
	assert_false(chunked.is_safe(Vector2i(6, 0)), "chunk b floor is not safe")
	assert_eq(chunked.tile_type(Vector2i(1, 1)), "wall")
	assert_eq(chunked.entry, Vector2i(0, 0), "start chunk entry in world tiles")


func test_path_crosses_the_chunk_boundary() -> void:
	_open_chunks()
	var chunked := ChunkedZone.new(_make_world())

	var path := chunked.find_path(Vector2i(1, 0), Vector2i(6, 1))

	assert_gt(path.size(), 0, "a path between two loaded chunks must exist")
	assert_eq(path[0], Vector2i(1, 0))
	assert_eq(path[path.size() - 1], Vector2i(6, 1))
	var crossed := false
	for tile: Vector2i in path:
		if tile.x >= CHUNK_SIZE:
			crossed = true
	assert_true(crossed, "the path must step into chunk b")

	var blocked := chunked.find_path(Vector2i(1, 0), Vector2i(9, 1))
	assert_eq(blocked.size(), 0, "no path into an unloaded chunk")


func test_real_floor_path_crosses_city_and_plains_chunks() -> void:
	var world := ChunkedWorld.load_file(
		"res://data/zones/floor1/world.json",
		"res://data/zones/floor1",
		"floor1_x2_y1"
	)
	assert_true(world.is_valid(), "chunked floor 1 must load: %s" % str(world.errors))
	var chunked := ChunkedZone.new(world)

	# From the city entry west across the chunk seam (x = 64) out onto the plains.
	var target := Vector2i(33, 58)
	assert_true(chunked.is_walkable(Vector2i(63, 58)), "city tile west of the seam")
	assert_true(chunked.is_walkable(Vector2i(64, 58)), "city tile east of the seam")
	assert_false(chunked.is_safe(target), "the target is on the plains")
	var path := chunked.find_path(chunked.entry, target)
	assert_gt(path.size(), 0, "the city opens seamlessly into the neighbouring plains chunk")
	if path.size() > 0:
		assert_eq(path[path.size() - 1], target)


func test_real_chunk_views_join_meadow_at_the_same_logical_boundary() -> void:
	var world := ChunkedWorld.load_file(
		"res://data/zones/floor1/world.json",
		"res://data/zones/floor1",
		"floor1_x2_y1"
	)
	assert_true(world.is_valid(), str(world.errors))
	var main: MainView = autofree(MainView.new())
	main.registry = _registry
	main.chunked_world = world
	main.zone_view = ZoneView.new(_registry)
	main.add_child(main.zone_view)
	main._ensure_chunks_root()
	main._sync_chunk_views()
	var centers: Array[Vector2] = []
	for world_tile: Vector2i in [Vector2i(191, 80), Vector2i(192, 80)]:
		var id := world.chunk_at(world_tile)
		var view: ZoneView = main.chunk_views[id]
		var local := world.local_tile_at(world_tile)
		assert_eq(view.current_zone.tile_type(local), "grass")
		var meadow := view.get_node("Terrain_grass") as TileMapLayer
		var coords: Array[Vector2i] = view.tileset.terrain_sources["grass"]["variants"]
		assert_eq(meadow.get_cell_atlas_coords(local), coords[TilesetData.variant_index(world_tile, coords.size())])
		var center := view.transform * meadow.transform * meadow.map_to_local(local)
		assert_eq(center, main.zone_view.tile_to_world(world_tile))
		assert_eq(main.zone_view.world_to_tile(center), world_tile)
		assert_eq(main.zone_view.entity_to_world(main.zone_view.world_to_entity(center)), center)
		centers.append(center)
	assert_eq(centers[1] - centers[0], Vector2(32, 0))
	var boundary := (centers[0] + centers[1]) * 0.5
	assert_eq(main.zone_view.world_to_tile(boundary - Vector2(0.01, 0)), Vector2i(191, 80))
	assert_eq(main.zone_view.world_to_tile(boundary), Vector2i(192, 80))


func test_entry_stays_the_town_entry_across_the_whole_map() -> void:
	var world := ChunkedWorld.load_file(
		"res://data/zones/floor1/world.json",
		"res://data/zones/floor1",
		"floor1_x2_y1"
	)
	assert_true(world.is_valid(), "chunked floor 1 must load: %s" % str(world.errors))
	var chunked := ChunkedZone.new(world)
	var town_entry := chunked.entry
	assert_eq(town_entry, Vector2i(93, 58), "the start spawn is the city entry")

	world.update(Vector2i(180, 110))
	assert_true(world.is_loaded("floor1_x2_y1"), "the whole floor stays loaded, the city included")
	chunked.refresh()
	assert_eq(chunked.entry, town_entry, "entry must not depend on the loaded chunks")

	world.update(Vector2i(64, 32))
	chunked.refresh()
	assert_true(world.is_loaded("floor1_x2_y1"), "the city start chunk stays loaded")
	assert_eq(chunked.entry, town_entry, "moving back keeps the same entry")
	assert_true(chunked.is_walkable(chunked.entry), "the town entry is walkable with the town loaded")


func test_sim_moves_player_across_chunks() -> void:
	_open_chunks()
	var chunked := ChunkedZone.new(_make_world())
	var sim := WorldSim.new(chunked, _registry)
	var player := sim.spawn("player", Vector2i(1, 0), 4.0, 100.0)
	assert_not_null(player, "player must spawn on chunk a")

	sim.submit(Commands.move_to(player.id, Vector2i(6, 1)))
	for _tick in range(200):
		sim.step(sim.tick_length)

	assert_eq(player.tile(), Vector2i(6, 1), "player walks from chunk a into chunk b")


func test_chunk_spawns_follow_streaming() -> void:
	_zones["a"] = _make_zone(WALL_MAP, {
		"spawns": [{"enemy": "cinder_bat", "tile": [1, 0]}],
		"npcs": [{"id": "npc_a", "kind": "merchant", "tile": [2, 0]}],
	})
	_zones["b"] = _make_zone(SAFE_MAP, {
		"spawns": [{"enemy": "ash_stalker", "tile": [1, 0]}],
		"npcs": [{"id": "npc_b", "kind": "merchant", "tile": [2, 0]}],
	})
	_zones["c"] = _make_zone(OPEN_MAP, {
		"spawns": [{"enemy": "bog_slime", "tile": [1, 0]}],
	})

	var chunked := ChunkedZone.new(_make_world())
	var sim := WorldSim.new(chunked, _registry)

	var spawned := sim.spawn_zone_enemies()
	assert_eq(spawned.size(), 2, "both loaded chunks spawn their enemies")
	assert_eq(sim.spawn_zone_enemies().size(), 0, "loaded chunks are not spawned twice")

	var bat := _enemy_of_type(sim, "cinder_bat")
	var stalker := _enemy_of_type(sim, "ash_stalker")
	assert_not_null(bat)
	assert_not_null(stalker)
	assert_eq(Vector2i(bat.pos), Vector2i(1, 0), "chunk a spawn stays at its world tile")
	assert_eq(Vector2i(stalker.pos), Vector2i(5, 0), "chunk b spawn is offset by the chunk origin")

	assert_eq(WorldSim.parse_tile_coord(sim.get_npc("npc_a").get("tile")), Vector2i(2, 0))
	assert_eq(WorldSim.parse_tile_coord(sim.get_npc("npc_b").get("tile")), Vector2i(6, 0))

	var changes := sim.update_chunks(Vector2i(9, 0))
	assert_true(bool(changes.get("changed", false)))
	assert_eq(changes["loaded"], ["c"])
	assert_eq(changes["unloaded"], ["a"])
	assert_null(sim.get_entity(bat.id), "the unloaded chunk's enemies are dropped")
	assert_not_null(sim.get_entity(stalker.id), "the still-loaded chunk keeps its enemies")
	assert_eq(_enemy_count(sim, "bog_slime"), 1, "the newly loaded chunk spawns its enemies")
	assert_eq(Vector2i(_enemy_of_type(sim, "bog_slime").pos), Vector2i(9, 0))
	assert_true(sim.get_npc("npc_a").is_empty(), "NPCs of the unloaded chunk disappear")
	assert_false(sim.get_npc("npc_b").is_empty(), "NPCs of a loaded chunk stay available")

	var repeat := sim.update_chunks(Vector2i(9, 0))
	assert_false(bool(repeat.get("changed", false)), "no change when the player stays put")
	assert_eq(_enemy_count(sim, "bog_slime"), 1, "staying put does not duplicate spawns")

	var back := sim.update_chunks(Vector2i(1, 0))
	assert_eq(back["loaded"], ["a"])
	assert_eq(back["unloaded"], ["c"])
	assert_eq(_enemy_count(sim, "cinder_bat"), 1, "a reloaded chunk spawns its enemies again")
	assert_eq(_enemy_count(sim, "bog_slime"), 0, "the unloaded chunk's enemies are gone")


func test_game_session_streams_chunks() -> void:
	_open_chunks()
	var chunked := ChunkedZone.new(_make_world())
	var session := GameSession.new(chunked, _registry)

	var changes := session.update_chunks(Vector2i(9, 0))

	assert_eq(changes["loaded"], ["c"])
	assert_eq(changes["unloaded"], ["a"])
	assert_eq(changes["player_chunk"], "c")


func _spawn_area() -> Dictionary:
	return {
		"id": "field",
		"enemies": ["bog_slime", "ash_stalker"],
		"tiles": [[0, 0], [1, 0], [1, 1], [2, 2], [3, 3]],
		"max_population": 2,
		"respawn_s": 30.0,
		"player_exclusion_tiles": 1.5,
	}


func _living_enemies(sim: WorldSim) -> Array[Entity]:
	var result: Array[Entity] = []
	for entity: Entity in sim.entities.values():
		if entity.kind == "enemy" and not entity.dead:
			result.append(entity)
	return result


func test_spawn_area_mixes_types_rejects_tiles_and_repeats_after_delay() -> void:
	var area := _spawn_area()
	area["tiles"].append([4, 4])
	var local := _make_zone("S#...\n.....\n.....\n.....\n.....", {"spawn_areas": [area]})
	var sim := WorldSim.new(local, _registry)
	var player := sim.spawn("player", Vector2i(1, 1), 1.0, 100.0)
	var initial := sim.spawn_zone_enemies()
	assert_eq(initial.size(), 2)
	assert_eq(initial[0].enemy_type_id, "bog_slime")
	assert_eq(initial[1].enemy_type_id, "ash_stalker")
	for enemy: Entity in initial:
		assert_false(local.is_safe(enemy.tile()))
		assert_true(local.is_walkable(enemy.tile()))
		assert_gte(enemy.pos.distance_to(player.pos), 1.5)
	assert_eq(sim.spawn_zone_enemies().size(), 0)
	player.dead = true
	for round_index in range(2):
		var victim := _living_enemies(sim)[0]
		sim.apply_damage(player.id, victim, 99999.0)
		assert_eq(_living_enemies(sim).size(), 1)
		sim.step(29.0)
		assert_eq(_living_enemies(sim).size(), 1)
		sim.step(1.0)
		assert_eq(_living_enemies(sim).size(), 2)


func test_respawned_enemy_awards_xp_again() -> void:
	var area := _spawn_area()
	area["enemies"] = ["cinder_bat"]
	area["tiles"] = [[3, 3]]
	area["max_population"] = 1
	var local := _make_zone(OPEN_MAP, {"spawn_areas": [area]})
	var sim := WorldSim.new(local, _registry)
	var player := sim.spawn("player", Vector2i(0, 0), 1.0, 100.0)
	var enemy := sim.spawn_zone_enemies()[0]
	sim.apply_damage(player.id, enemy, 99999.0)
	sim.apply_damage(player.id, enemy, 99999.0)
	assert_eq(player.xp, 10)
	sim.step(30.0)
	var replacement := _living_enemies(sim)[0]
	assert_ne(replacement.id, enemy.id)
	sim.apply_damage(player.id, replacement, 99999.0)
	assert_eq(player.xp, 20)


func test_spawn_area_waits_for_player_to_leave() -> void:
	var area := _spawn_area()
	area["tiles"] = [[1, 1]]
	area["max_population"] = 1
	var local := _make_zone(OPEN_MAP, {"spawn_areas": [area]})
	var sim := WorldSim.new(local, _registry)
	var player := sim.spawn("player", Vector2i(1, 1), 1.0, 100.0)
	assert_eq(sim.spawn_zone_enemies().size(), 0)
	player.pos = Vector2(3.5, 3.5)
	sim.step(sim.tick_length)
	assert_eq(_living_enemies(sim).size(), 1)


func test_spawn_area_chunk_reload_and_save_preserve_delay() -> void:
	_zones["a"] = _make_zone(OPEN_MAP, {"spawn_areas": [_spawn_area()]})
	_zones["b"] = _make_zone(OPEN_MAP)
	_zones["c"] = _make_zone(OPEN_MAP)
	var chunks := _make_world(0)
	var sim := WorldSim.new(ChunkedZone.new(chunks), _registry)
	var initial := sim.spawn_zone_enemies()
	assert_eq(initial.size(), 2)
	sim.apply_damage(0, initial[0], 99999.0)
	sim.update_chunks(Vector2i(8, 0))
	sim.step(10.0)
	sim.update_chunks(Vector2i(0, 0))
	assert_eq(_living_enemies(sim).size(), 1)
	var state := WorldState.new()
	state.inventory = Inventory.new(ItemDB.new(_registry))
	state.spawn_timers = sim.spawn_timers
	var loaded := WorldState.from_dict(state.to_dict(), ItemDB.new(_registry))
	assert_not_null(loaded)
	var resumed := WorldSim.new(ChunkedZone.new(chunks), _registry)
	resumed.spawn_timers = loaded.spawn_timers
	assert_eq(resumed.spawn_zone_enemies().size(), 1)
	resumed.step(19.0)
	assert_eq(_living_enemies(resumed).size(), 1)
	resumed.step(1.0)
	assert_eq(_living_enemies(resumed).size(), 2)


func test_fixed_respawn_and_boss_persistence() -> void:
	var local := _make_zone(OPEN_MAP, {"spawns": [
		{"enemy": "bog_slime", "tile": [1, 1], "respawn_s": 30},
		{"id": "boss", "enemy": "ash_stalker", "tile": [3, 3], "boss": true},
	]})
	var sim := WorldSim.new(local, _registry)
	var spawned := sim.spawn_zone_enemies()
	assert_eq(spawned.size(), 2)
	for enemy: Entity in spawned:
		sim.apply_damage(0, enemy, 99999.0)
	assert_true(sim.is_boss_defeated("boss"))
	var resumed := WorldSim.new(local, _registry)
	resumed.set_bosses_defeated(sim.bosses_defeated)
	resumed.spawn_timers = sim.spawn_timers.duplicate(true)
	assert_eq(resumed.spawn_zone_enemies().size(), 0)
	resumed.step(30.0)
	assert_eq(_living_enemies(resumed).size(), 1)
	assert_eq(_living_enemies(resumed)[0].enemy_type_id, "bog_slime")


func test_spawn_area_rejects_invalid_definition() -> void:
	var area := _spawn_area()
	area["respawn_s"] = -1
	var local := _make_zone(OPEN_MAP, {"spawn_areas": [area]})
	assert_false(local.is_valid())


func _distance_to_route(pos: Vector2, from: Vector2, to: Vector2) -> float:
	var nearest := Vector2(clampf(pos.x, from.x, to.x), clampf(pos.y, from.y, to.y))
	return pos.distance_to(nearest)


func test_real_floor_hunting_areas_are_accessible_and_keep_routes_clear() -> void:
	var world := ChunkedWorld.load_file("res://data/zones/floor1/world.json", "res://data/zones/floor1")
	assert_true(world.is_valid(), str(world.errors))
	var zone := ChunkedZone.new(world)
	var bands := {"light": 0, "medium": 0, "edge": 0}
	for chunk_id: String in world.map.chunk_ids():
		var local := world.zone_for(chunk_id)
		assert_not_null(local, chunk_id)
		if local == null:
			continue
		assert_true(local.is_valid(), str(local.errors))
		assert_eq(local.spawns.size(), 0, "overworld fixed spawns must not bypass hunting areas")
		for area: Dictionary in local.spawn_areas:
			var band := str(area["id"]).trim_suffix("_fields")
			assert_true(bands.has(band), chunk_id)
			if not bands.has(band):
				continue
			bands[band] += 1
			var grid := world.map.grid_cell(chunk_id)
			var expected := "edge"
			if grid.x == 5:
				expected = "light"
			elif grid.x == 6:
				expected = "medium"
			assert_eq(band, expected, chunk_id)
			var caps := {"light": 2, "medium": 3, "edge": 4}
			assert_eq(int(area["max_population"]), caps[band])
			assert_eq(int(area["respawn_s"]), 30)
			assert_gte(float(area["player_exclusion_tiles"]), 8.0)
			assert_gte(area["tiles"].size(), int(area["max_population"]))
			var types: Array = area["enemies"]
			assert_eq(types.size(), int(area["max_population"]))
			assert_true(types.has("bog_slime"))
			assert_true(types.has("ash_stalker"))
			assert_eq(types.count("cinder_bat"), {"light": 0, "medium": 1, "edge": 2}[band])
			for candidate: Array in area["tiles"]:
				var tile := Vector2i(int(candidate[0]), int(candidate[1])) + world.chunk_offset(chunk_id)
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_gt(zone.find_path(zone.entry, tile).size(), 0, str(tile))
				assert_true(tile.y < 48 or tile.y > 69, "east-west route: %s" % str(tile))
				assert_true(tile.x < 150 or tile.x > 176 or tile.y < 96, "boss gate approach: %s" % str(tile))
				if grid.x == 0:
					assert_gt(Vector2(tile).distance_to(Vector2(zone.entry)), 70.0, "western edge distance: %s" % str(tile))
				var spawn_pos := WorldSim.tile_center(tile)
				for type_id: String in types:
					var config := _registry.get_entry("enemies", type_id)
					var reach := maxf(float(config["aggro_radius"]), float(config["leash_radius"]))
					assert_gt(_distance_to_route(spawn_pos, Vector2(0, 48), Vector2(288, 70)), reach, "%s east-west route: %s" % [type_id, str(tile)])
					assert_gt(_distance_to_route(spawn_pos, Vector2(150, 96), Vector2(177, 128)), reach, "%s boss approach: %s" % [type_id, str(tile)])
	assert_eq(bands, {"light": 4, "medium": 4, "edge": 12})
	assert_gt(zone.find_path(zone.entry, Vector2i(5, 58)).size(), 0)
	assert_gt(zone.find_path(zone.entry, Vector2i(280, 58)).size(), 0)
	assert_gt(zone.find_path(zone.entry, Vector2i(165, 127)).size(), 0)


func test_real_floor_hunting_population_spawns_its_configured_mix() -> void:
	var world := ChunkedWorld.load_file("res://data/zones/floor1/world.json", "res://data/zones/floor1")
	var sim := WorldSim.new(ChunkedZone.new(world), _registry)
	var spawned := sim.spawn_zone_enemies()
	assert_eq(spawned.size(), 68)
	assert_eq(_enemy_count(sim, "bog_slime"), 20)
	assert_eq(_enemy_count(sim, "ash_stalker"), 20)
	assert_eq(_enemy_count(sim, "cinder_bat"), 28)
	assert_eq(sim.spawn_zone_enemies().size(), 0)
