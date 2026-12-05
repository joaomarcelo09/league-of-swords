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
	var zone := ChunkedZone.new(chunked)
	sim = WorldSim.new(zone, registry, Inventory.new(db), db, RandomNumberGenerator.new(), "floor1")
	player = sim.spawn("player", chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16)), 4.0)
	sim.spawn_zone_enemies()


func _guardian() -> Entity:
	for entity: Entity in sim.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			return entity
	return null


func test_entrance_and_return_are_reachable_and_unsafe() -> void:
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 16))
	var inside := chunked.map.chunk_to_world(CHUNK, Vector2i(15, 8))
	var path := sim.zone.find_path(outside, inside)
	assert_false(path.is_empty())
	var through_entrance := false
	for tile: Vector2i in path:
		if tile.y == 78 and tile.x >= 238 and tile.x <= 240:
			through_entrance = true
	assert_true(through_entrance)
	assert_false(sim.zone.find_path(inside, outside).is_empty())
	assert_false(sim.zone.is_safe(inside))
	assert_true(sim.zone.is_safe(chunked.start_entry()))
	assert_false(sim.zone.is_walkable(chunked.map.chunk_to_world(CHUNK, Vector2i(8, 8))))
	var character := CharacterState.new()
	assert_true(ChunkResume.capture_position(chunked.map, character, Vector2(inside) + Vector2(0.5, 0.5)).get("ok", false))
	assert_eq(character.chunk, CHUNK)
	var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
	assert_true(resumed.get("ok", false))
	assert_eq(resumed.get("world_tile"), inside)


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
	var reloaded := WorldSim.new(sim.zone, registry, restored.inventory, db, RandomNumberGenerator.new(), "floor1")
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
	player.pos = WorldSim.tile_center(chunked.map.chunk_to_world(CHUNK, Vector2i(15, 25)))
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
