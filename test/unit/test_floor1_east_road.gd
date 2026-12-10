extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/east_road_baseline"
const Y := 2

var world: WorldMap
var chunked: ChunkedWorld
var zones: Dictionary = {}


func before_all() -> void:
	world = WorldMap.load_file(DIR + "/world.json")
	chunked = ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for x: int in range(4, 8):
		var stem := "chunk_x%d_y%d" % [x, Y]
		zones[x] = Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func test_baseline_collision_safe_status_and_road_art() -> void:
	for x: int in range(4, 8):
		var stem := "chunk_x%d_y%d" % [x, Y]
		var zone: Zone = zones[x]
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		assert_true(zone.is_valid(), str(zone.errors))
		assert_true(baseline.is_valid(), str(baseline.errors))
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		for y: int in range(32):
			for local_x: int in range(32):
				var tile := Vector2i(local_x, y)
				var on_road := x * 32 + local_x >= 157 and x * 32 + local_x <= 230 and y <= 1
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str([x, tile]))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str([x, tile]))
				var southern_route := x == 6 and local_x in [10, 11] and y >= 2
				if on_road or southern_route:
					assert_eq(zone.tile_type(tile), "path", str([x, tile]))
					assert_false(zone.is_safe(tile), str([x, tile]))
					assert_eq(view.get_cell_atlas_coords(tile), Vector2i(5, 1), str([x, tile]))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str([x, tile]))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str([x, tile]))


func test_route_seams_entries_and_encounters() -> void:
	for x: int in range(4, 8):
		var zone: Zone = zones[x]
		var start := Vector2i(maxi(157 - x * 32, 0), 0)
		var finish := Vector2i(mini(230 - x * 32, 31), 0)
		assert_false(zone.find_path(start, finish).is_empty(), "east through chunk %d" % x)
		assert_false(zone.find_path(finish, start).is_empty(), "west through chunk %d" % x)
		assert_false(zone.find_path(zone.entry, start).is_empty(), "entry in chunk %d" % x)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_false(zone.find_path(start, tile).is_empty(), str(tile))
	for x: int in range(4, 7):
		for y: int in range(2):
			assert_true((zones[x] as Zone).is_walkable(Vector2i(31, y)))
			assert_true((zones[x + 1] as Zone).is_walkable(Vector2i(0, y)))
	assert_true((zones[4] as Zone).is_walkable(Vector2i(28, 0)))
	assert_eq((zones[4] as Zone).tile_type(Vector2i(28, 0)), "road")
	assert_true((zones[7] as Zone).is_walkable(Vector2i(7, 0)))


func test_old_chunk_local_positions_keep_precision() -> void:
	for x: int in range(4, 8):
		var chunk := "floor1_x%d_y2" % x
		var tile: Vector2i = (zones[x] as Zone).entry
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = chunk
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		var resumed := ChunkResume.resume(world, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(world.chunk_to_world(chunk, tile)) + Vector2(0.25, 0.75))
