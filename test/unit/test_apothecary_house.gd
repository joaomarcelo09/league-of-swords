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
	var architecture := view.decor_layer.get_node("Architecture") as TileMapLayer
	var wall_tile := Vector2i(19, 8)
	assert_eq(architecture.get_cell_atlas_coords(wall_tile), view.tileset.decor_coords("shop_wall"))
	assert_eq(architecture.get_cell_source_id(wall_tile), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(wall_tile), -1)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(19, 8)), ZoneView.APOTHECARY_CUE_SOURCE_ID)
	view.build(zone)
	assert_eq(view.decor_layer.get_cell_source_id(Vector2i(5, 6)), ZoneView.APOTHECARY_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(19, 8)), -1)




func test_herb_site_is_reachable_from_ruin_entrance() -> void:
	var zone := _load_room("chunk_x7_y2")
	assert_true(zone.is_walkable(Vector2i(12, 18)))
	assert_false(zone.find_path(Vector2i(15, 16), Vector2i(12, 18)).is_empty())


func test_herb_input_selection_and_unavailable_feedback() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var target := chunked.map.chunk_to_world("floor1_x7_y2", Vector2i(12, 18))
	chunked.update(target)
	var inventory := Inventory.new(db)
	var sim := WorldSim.new(ChunkedZone.new(chunked), registry, inventory, db)
	var player := sim.spawn("player", target, 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, registry)
	watch_signals(input)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_F
	input.handle_input(key)
	assert_signal_emitted(input, "herb_interact")
	assert_true(input.herb_message().contains("Ask Elowen"))
	sim.quest_flags["q03_herb.state"] = "active"
	assert_true(input.herb_available())
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	sim.quest_flags["q03_herb.state"] = "not_started"
	input.is_holding_right = true
	input.hold_timer = 1.0
	input.held_destination = Vector2(target)
	assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
	assert_signal_emit_count(input, "herb_interact", 2)
	assert_true(input.herb_message().contains("Ask Elowen"))
	assert_false(input.is_holding_right)
	assert_eq(input.hold_timer, 0.0)
	assert_eq(input.held_destination, Vector2.INF)
	sim.quest_flags["q03_herb.state"] = "active"
	input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5))
	assert_signal_emit_count(input, "herb_interact", 3)
	assert_eq(input.herb_message(), "")
	var owner := "character:%d" % player.id
	var herb := inventory.create("q03_herb", owner)
	assert_false(input.herb_available())
	assert_true(input.herb_message().contains("Tavi"))
	for item_owner: String in [owner, "ground:floor1", "merchant:floor1_city_merchant"]:
		assert_true(inventory.transfer(herb, item_owner))
		assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
		assert_true(input.herb_message().contains("Tavi"))
		assert_eq(inventory.owner_of(herb), item_owner)
	assert_signal_emit_count(input, "herb_interact", 6)
	assert_true(inventory.transfer(herb, "ground:floor1"))
	assert_true(inventory.pickup(herb, owner))
	assert_eq(inventory.items_of(owner), [herb])
	sim.quest_flags["q03_herb.state"] = "completed"
	assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
	assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
	assert_signal_emit_count(input, "herb_interact", 8)
	assert_true(input.herb_message().contains("already been returned"))
	assert_eq(inventory.items_of(owner), [herb])
	var away := Vector2(target) + Vector2(3.5, -1.5)
	var command := input.handle_input(click, away)
	assert_true(command is Commands.MoveTo)
	assert_true(input.is_holding_right)
	assert_signal_emit_count(input, "herb_interact", 8)
	var distant_tile := chunked.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 16))
	player.pos = Vector2(distant_tile) + Vector2(0.5, 0.5)
	command = input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5))
	assert_true(command is Commands.MoveTo)
	assert_signal_emit_count(input, "herb_interact", 8)
	player.pos = Vector2(target) + Vector2(0.5, 0.5)
	input.attack_target_mode = true
	input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5))
	assert_signal_emit_count(input, "herb_interact", 8)
	assert_false(input.attack_target_mode)
