extends GutTest

const DIR := "res://data/zones/floor1"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


func test_marker_site_is_reachable_from_ruin_entrance() -> void:
	var zone := _load_room("chunk_x7_y2")
	assert_true(zone.is_walkable(Vector2i(19, 18)))
	assert_false(zone.find_path(Vector2i(15, 16), Vector2i(19, 18)).is_empty())


func test_marker_input_selection_and_unavailable_feedback() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var target := chunked.map.chunk_to_world("floor1_x7_y2", Vector2i(19, 18))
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
	assert_signal_emitted(input, "marker_interact")
	assert_true(input.marker_message().contains("Ask Neris"))
	sim.quest_flags["q03_marker.state"] = "active"
	assert_true(input.marker_available())
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	sim.quest_flags["q03_marker.state"] = "not_started"
	input.is_holding_right = true
	input.hold_timer = 1.0
	input.held_destination = Vector2(target)
	assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
	assert_signal_emit_count(input, "marker_interact", 2)
	assert_true(input.marker_message().contains("Ask Neris"))
	assert_false(input.is_holding_right)
	assert_eq(input.hold_timer, 0.0)
	assert_eq(input.held_destination, Vector2.INF)
	sim.quest_flags["q03_marker.state"] = "active"
	input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5))
	assert_signal_emit_count(input, "marker_interact", 3)
	assert_eq(input.marker_message(), "")
	var owner := "character:%d" % player.id
	var marker := inventory.create("q03_marker", owner)
	assert_false(input.marker_available())
	assert_true(input.marker_message().contains("Tavi"))
	for item_owner: String in [owner, "ground:floor1", "merchant:floor1_city_merchant"]:
		assert_true(inventory.transfer(marker, item_owner))
		assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
		assert_true(input.marker_message().contains("Tavi"))
		assert_eq(inventory.owner_of(marker), item_owner)
	assert_signal_emit_count(input, "marker_interact", 6)
	assert_true(inventory.transfer(marker, "ground:floor1"))
	assert_true(inventory.pickup(marker, owner))
	assert_eq(inventory.items_of(owner), [marker])
	sim.quest_flags["q03_marker.state"] = "completed"
	assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
	assert_null(input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5)))
	assert_signal_emit_count(input, "marker_interact", 8)
	assert_true(input.marker_message().contains("already been returned"))
	assert_eq(inventory.items_of(owner), [marker])
	var away := Vector2(target) + Vector2(3.5, -1.5)
	var command := input.handle_input(click, away)
	assert_true(command is Commands.MoveTo)
	assert_true(input.is_holding_right)
	assert_signal_emit_count(input, "marker_interact", 8)
	var distant_tile := chunked.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 16))
	player.pos = Vector2(distant_tile) + Vector2(0.5, 0.5)
	command = input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5))
	assert_true(command is Commands.MoveTo)
	assert_signal_emit_count(input, "marker_interact", 8)
	player.pos = Vector2(target) + Vector2(0.5, 0.5)
	input.attack_target_mode = true
	input.handle_input(click, Vector2(target) + Vector2(0.5, 0.5))
	assert_signal_emit_count(input, "marker_interact", 8)
	assert_false(input.attack_target_mode)
