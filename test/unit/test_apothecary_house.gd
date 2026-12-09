extends GutTest

const DIR := "res://data/zones/floor1"
const CHUNK := "floor1_x2_y1"
const APOTHECARY := "floor1_apothecary"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


func test_apothecary_layout_and_cues() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(20, 10))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(20, 9))
	chunked.update(outside)
	var field := ChunkedZone.new(chunked)
	assert_false(field.find_path(chunked.start_entry(), entrance).is_empty())
	assert_false(field.find_path(outside, entrance).is_empty())
	assert_true(field.is_safe(entrance))
	var door := chunked.map.transition_at(CHUNK, Vector2i(20, 9))
	assert_eq(door.get("id"), "apothecary_house_door")
	assert_eq(door.get("return_to_tile"), Vector2i(20, 10))
	var zone := _load_room("apothecary_house")
	assert_true(zone.is_valid(), str(zone.errors))
	assert_eq(zone.npcs.size(), 1)
	assert_eq(zone.npcs[0].get("id"), APOTHECARY)
	assert_true(zone.spawns.is_empty())
	for y in range(zone.height):
		for x in range(zone.width):
			assert_true(zone.is_safe(Vector2i(x, y)))
	assert_false(zone.find_path(zone.entry, Vector2i(5, 3)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 6)).is_empty())
	var view: ZoneView = autofree(ZoneView.new())
	var shop := _load_room("chunk_x2_y1")
	assert_eq(shop.decor_at(Vector2i(19, 8)), "shop_wall_apothecary")
	assert_false(shop.is_walkable(Vector2i(19, 8)))
	assert_true(shop.is_walkable(Vector2i(20, 9)))
	view.build(shop)
	assert_eq(view.decor_layer.get_cell_atlas_coords(Vector2i(19, 8)), view.tileset.decor_coords("shop_wall"))
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(19, 8)), ZoneView.APOTHECARY_CUE_SOURCE_ID)
	view.build(zone)
	assert_eq(view.decor_layer.get_cell_source_id(Vector2i(5, 6)), ZoneView.APOTHECARY_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(19, 8)), -1)


