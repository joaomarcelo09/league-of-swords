extends GutTest

const MAP_PATH := "res://data/zones/floor1/test_arena.map"
const JSON_PATH := "res://data/zones/floor1/test_arena.json"
const DATA_DIR := "res://data"

var _registry: DataRegistry = null
var _zone: Zone = null
var _zone_view: ZoneView = null
var _item_db: ItemDB = null
var _inventory: Inventory = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(MAP_PATH, JSON_PATH)
	_zone_view = ZoneView.new()
	_zone_view.setup(_registry)
	_zone_view.build(_zone)
	autofree(_zone_view)

	_item_db = ItemDB.new(_registry)
	_inventory = Inventory.new(_item_db)


# --- 1. Cooldown Pure Static Functions ---

func test_cooldown_fraction_calculations() -> void:
	# Total 60 ticks, 30 ticks remaining -> 0.5
	var frac := HUD.cooldown_fraction(60.0, 30.0, 60.0)
	assert_almost_eq(frac, 0.5, 0.001, "Remaining 30/60 should be 0.5")

	# Total 90 ticks, 90 ticks remaining -> 1.0
	assert_almost_eq(HUD.cooldown_fraction(90.0, 0.0, 90.0), 1.0, 0.001)

	# Cooldown finished (now >= ready) -> 0.0
	assert_eq(HUD.cooldown_fraction(30.0, 30.0, 60.0), 0.0, "Ready tick reached should return 0.0")
	assert_eq(HUD.cooldown_fraction(30.0, 35.0, 60.0), 0.0, "Past ready tick should return 0.0")

	# Invalid total ticks
	assert_eq(HUD.cooldown_fraction(30.0, 0.0, 0.0), 0.0, "Zero total ticks should return 0.0")
	assert_eq(HUD.cooldown_fraction(30.0, 0.0, -10.0), 0.0, "Negative total ticks should return 0.0")

	# Clamped if remaining exceeds total
	assert_eq(HUD.cooldown_fraction(100.0, 0.0, 50.0), 1.0, "Fraction must clamp to 1.0")


func test_cooldown_remaining_seconds_and_text() -> void:
	var tick_length := 1.0 / 30.0 # 30Hz

	# 45 ticks remaining at 30Hz = 1.5 seconds
	var rem_s := HUD.cooldown_remaining_seconds(45.0, 0.0, tick_length)
	assert_almost_eq(rem_s, 1.5, 0.001)

	var text := HUD.cooldown_remaining_text(rem_s)
	assert_eq(text, "1.5", "1.5s remaining should format to '1.5'")
	assert_eq(HUD.format_cooldown_text(rem_s), "1.5")

	# Cooldown finished (<= 0s) -> empty string
	assert_eq(HUD.cooldown_remaining_text(0.0), "", "0 remaining should return empty string")
	assert_eq(HUD.cooldown_remaining_text(-0.5), "", "Negative remaining should return empty string")

	# Cooldown text visibly counts down with fractional values
	assert_eq(HUD.cooldown_remaining_text(2.36), "2.4")
	assert_eq(HUD.cooldown_remaining_text(0.81), "0.8")


# --- 2. HP Pure Static Functions ---

func test_format_hp_text_and_ratio() -> void:
	assert_eq(HUD.format_hp_text(100.0, 100.0), "100/100")
	assert_eq(HUD.format_hp_text(45.2, 100.0), "45/100")
	assert_eq(HUD.format_hp_text(0.0, 100.0), "0/100")
	assert_eq(HUD.format_hp_text(-5.0, 100.0), "0/100", "Negative HP should clamp to 0")
	assert_eq(HUD.format_hp_text(120.0, 100.0), "100/100")
	assert_eq(HUD.format_hp_text(5.0, 0.0), "0/1")

	assert_almost_eq(HUD.hp_fraction(50.0, 100.0), 0.5, 0.001)
	assert_almost_eq(HUD.hp_fraction(100.0, 100.0), 1.0, 0.001)
	assert_almost_eq(HUD.hp_fraction(0.0, 100.0), 0.0, 0.001)
	assert_almost_eq(HUD.hp_fraction(120.0, 100.0), 1.0, 0.001, "Over max HP clamps to 1.0")
	assert_almost_eq(HUD.hp_fraction(50.0, 0.0), 0.0, 0.001, "Zero max HP returns 0.0")


# --- 3. Inventory Row Building ---

func test_health_display_tracks_damage_healing_and_maximum() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	var bar := hud.get_hp_bar() as HUD.HPBarComponent
	assert_eq(bar.label.text, "100/100")
	assert_eq(bar.ratio, 1.0)
	assert_false(bar.is_low_health())
	assert_eq(bar.label.get_theme_font_size("font_size"), 15)
	assert_eq(bar.label.get_theme_constant("outline_size"), 2)
	assert_gt(bar.border_color.r, 0.8)

	session.world.apply_damage(0, player, 50.0)
	hud.update_view()
	assert_eq(bar.label.text, "50/100")
	assert_almost_eq(bar.ratio, 0.5, 0.001)
	assert_false(bar.is_low_health())

	session.world.apply_damage(0, player, 25.0)
	hud.update_view()
	assert_eq(bar.label.text, "25/100")
	assert_true(bar.is_low_health())
	assert_false(hud.xp_bar_comp.is_low_health())

	session.world.apply_heal(player.id, player, 10.0)
	hud.update_view()
	assert_eq(bar.label.text, "35/100")
	assert_false(bar.is_low_health())

	player.stats.max_hp = 200.0
	hud.update_view()
	assert_eq(bar.label.text, "35/200")
	assert_almost_eq(bar.ratio, 0.175, 0.001)
	assert_true(bar.is_low_health())


func test_boss_bar_tracks_encounter_health_and_end() -> void:
	var world := WorldSim.new(_zone, _registry)
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.setup(null, world, null, null, null, _registry)
	var boss := world.spawn_enemy("ruin_guardian", Vector2i(2, 2))
	boss.is_boss = true
	boss.target_id = 99
	boss.hp = boss.stats.max_hp * 0.5
	hud.update_view()
	var bar := hud.get_boss_bar()
	assert_true(bar.visible)
	assert_eq(bar.get_boss_name(), "Ruin Guardian")
	assert_almost_eq(bar.get_ratio(), 0.5, 0.001)
	assert_eq(bar.hp_label.text, HUD.format_hp_text(boss.hp, boss.stats.max_hp))
	boss.target_id = 0
	hud.update_view()
	assert_false(bar.visible)


func test_inventory_row_building_and_equipped_marker() -> void:
	var unequipped_row := HUD.format_inventory_row("Iron Sword", false)
	assert_eq(unequipped_row, "Iron Sword")
	assert_false(unequipped_row.contains("[E]"), "Unequipped item should not contain [E]")

	var equipped_row := HUD.format_inventory_row("Iron Sword", true)
	assert_eq(equipped_row, "Iron Sword [E]")
	assert_true(equipped_row.contains("[E]"), "Equipped item must contain [E]")

	var row_dict := HUD.build_inventory_row(101, "Leather Vest", true)
	assert_eq(row_dict["uid"], 101)
	assert_eq(row_dict["name"], "Leather Vest")
	assert_true(row_dict["equipped"])
	assert_eq(row_dict["text"], "Leather Vest [E]")

	var unequipped_dict := HUD.build_inventory_row(102, "Healing Draught", false)
	assert_eq(unequipped_dict["text"], "Healing Draught")
	assert_false(unequipped_dict["equipped"])


# --- 4. Loot Drop Marker Spawn ---

func test_loot_marker_spawn_from_loot_drop_event() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()

	var entities_root := Node2D.new()
	entities_root.name = "Entities"
	autofree(entities_root)

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, entities_root, _zone_view)

	# Create a dropped item on the ground
	var uid := _inventory.create("iron_sword", "ground:floor1")
	assert_gt(uid, 0)

	var items: Array[int] = [uid]
	var drop_event: Dictionary = {
		"type": "loot_drop",
		"tick": 10,
		"entity": 2,
		"items": items,
		"tile": Vector2i(5, 7),
	}

	var spawned := hud.spawn_loot_drop(drop_event)
	assert_eq(spawned.size(), 1, "Must spawn exactly 1 marker for 1 item")

	var marker: LootDropView = spawned[0]
	assert_not_null(marker)
	assert_eq(marker.uid, uid)
	assert_eq(marker.tile, Vector2i(5, 7))
	assert_eq(marker.item_name, "Iron Sword")
	assert_eq(marker.get_parent(), entities_root, "Marker must be parented to entities_root")
	assert_eq(marker.label.text, marker.item_name)
	assert_eq(marker.label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(marker.label.get_parent(), marker)
	assert_eq(marker.marker_color, LootDropView.DEFAULT_MARKER_COLOR)
	assert_eq(marker.marker_border_color, LootDropView.DEFAULT_BORDER_COLOR)
	assert_gt(LootDropView.HALO_COLOR.a, 0.0)
	assert_lt(LootDropView.HALO_COLOR.a, 0.25)
	var backing: StyleBoxFlat = marker.label.get_theme_stylebox("normal")
	assert_eq(backing.bg_color, LootDropView.LABEL_BACKING_COLOR)
	assert_gt(backing.bg_color.a, 0.8)
	assert_gte(marker.label.size.x, marker.label.get_combined_minimum_size().x)
	assert_almost_eq(marker.label.position.x + marker.label.size.x * 0.5, 0.0, 0.001)
	assert_lt(marker.label.position.y + marker.label.size.y, -marker.marker_size)

	var expected_pos := _zone_view.tile_to_world(Vector2i(5, 7))
	assert_eq(marker.position, expected_pos, "Marker world position must match tile center")

	assert_true(hud.get_loot_markers().has(uid), "HUD must track marker by uid")
	assert_eq(hud.get_loot_marker(uid), marker)


func test_loot_labels_group_items_and_update_after_pickup() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, null, _zone_view)
	var first_uid := _inventory.create("iron_sword", "ground:floor1")
	var second_uid := _inventory.create("healing_draught", "ground:floor1")
	var third_uid := _inventory.create("iron_plate", "ground:floor1")
	hud.spawn_loot_drop({"items": [first_uid, second_uid, third_uid], "tile": player.tile()})
	var first := hud.get_loot_marker(first_uid)
	var second := hud.get_loot_marker(second_uid)
	var third := hud.get_loot_marker(third_uid)
	assert_eq(first.label.text, "Iron Sword +2")
	assert_true(first.label.visible)
	assert_false(second.label.visible)
	assert_false(third.label.visible)
	assert_eq(first.item_type, "weapon")
	assert_eq(second.item_type, "consumable")
	assert_eq(third.item_type, "armor")
	assert_eq(first.stack_labels.size(), 2)
	assert_eq(first.stack_labels[0].text, second.item_name)
	assert_eq(first.stack_labels[1].text, third.item_name)
	assert_lt(first.stack_labels[1].position.y + first.stack_labels[1].size.y, first.stack_labels[0].position.y)
	assert_true(hud.pickup_loot_item(second_uid))
	assert_eq(first.label.text, "Iron Sword +1")
	assert_eq(first.stack_labels.size(), 1)
	assert_eq(first.stack_labels[0].text, third.item_name)
	assert_true(second.is_queued_for_deletion())
	assert_true(hud.pickup_loot_item(first_uid))
	assert_false(first.label.visible)
	assert_true(third.label.visible)
	assert_eq(third.label.text, third.item_name)
	assert_true(hud.pickup_loot_item(third_uid))
	assert_true(third.is_queued_for_deletion())
	assert_true(hud.get_loot_markers().is_empty())


func test_loot_label_fallback_for_missing_display_data() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, null, _zone_view)
	var first_uid := _inventory.create("iron_sword", "ground:floor1")
	var second_uid := _inventory.create("healing_draught", "ground:floor1")
	_item_db._items.erase("iron_sword")
	_item_db._items["healing_draught"]["name"] = "  "
	hud.spawn_loot_drop({"items": [first_uid, second_uid], "tile": player.tile()})
	assert_eq(hud.get_loot_marker(first_uid).label.text, "Item +1")
	assert_eq(hud.get_loot_marker(first_uid).item_type, "")
	assert_eq(hud.get_loot_marker(first_uid).stack_labels[0].text, "Item")
	assert_true(hud.pickup_loot_item(first_uid))
	assert_eq(hud.get_loot_marker(second_uid).label.text, "Item")
	assert_true(hud.pickup_loot_item(second_uid))
	assert_true(hud.get_loot_markers().is_empty())


func test_loot_stack_refreshes_across_events_and_clear() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, null, _zone_view)
	var sword_uid := _inventory.create("iron_sword", "ground:floor1")
	var quest_uid := _inventory.create("q03_supply_request", "ground:floor1")
	hud.spawn_loot_drop({"items": [sword_uid], "tile": player.tile()})
	hud.spawn_loot_drop({"items": [quest_uid], "tile": player.tile()})
	var sword := hud.get_loot_marker(sword_uid)
	var quest := hud.get_loot_marker(quest_uid)
	assert_eq(quest.item_type, "quest")
	assert_ne(sword.category_color(), quest.category_color())
	assert_eq(sword.stack_labels.size(), 1)
	assert_eq(sword.stack_labels[0].text, "Elowen's Supply Request")
	assert_gte(sword.stack_labels[0].size.x, sword.stack_labels[0].get_combined_minimum_size().x)
	assert_true(hud.pickup_loot_item(sword_uid))
	assert_true(sword.stack_labels.is_empty())
	assert_true(quest.label.visible)
	assert_eq(quest.label.text, quest.item_name)
	hud.clear_loot_markers()
	assert_true(hud.get_loot_markers().is_empty())
	assert_true(quest.is_queued_for_deletion())


# --- 5. Loot Pickup Removes Marker and Moves Item to Owner ---

func test_loot_pickup_removes_marker_and_moves_item_to_owner() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var char_owner := "character:%d" % player.id

	var entities_root := Node2D.new()
	autofree(entities_root)

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, entities_root, _zone_view)

	var uid := _inventory.create("healing_draught", "ground:floor1")
	assert_eq(_inventory.owner_of(uid), "ground:floor1")

	var items: Array[int] = [uid]
	var drop_event: Dictionary = {
		"type": "loot_drop",
		"tick": 1,
		"entity": 0,
		"items": items,
		"tile": Vector2i(4, 4),
	}
	hud.spawn_loot_drop(drop_event)

	assert_true(hud.get_loot_markers().has(uid))
	var marker := hud.get_loot_marker(uid)
	var label := marker.label
	assert_eq(label.text, "Healing Draught")
	assert_eq(label.get_parent(), marker)

	# Perform pickup via HUD
	var picked_up := hud.pickup_loot_item(uid)
	assert_true(picked_up, "pickup_loot_item must succeed")
	assert_eq(hud.acquisition_label.text, "Acquired: Healing Draught x1")
	assert_true(hud.acquisition_label.visible)
	assert_eq(hud.acquisition_label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	hud._advance_acquisition_message(HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S + 0.1)
	assert_false(hud.acquisition_label.visible)

	# Item moved to player
	assert_eq(_inventory.owner_of(uid), char_owner, "Item owner must now be player")
	assert_has(_inventory.items_of(char_owner), uid, "Player items must contain picked up uid")

	# Marker removed and queued for deletion
	assert_false(hud.get_loot_markers().has(uid), "Marker must be removed from HUD tracking")
	assert_true(marker.is_queued_for_deletion(), "Marker must be queued for deletion")
	assert_eq(label.get_parent(), marker)
	assert_false(hud.pickup_loot_item(uid))
	assert_eq(_inventory.items_of(char_owner).count(uid), 1)


func test_loot_pickup_rejects_dead_player_and_unmarked_item() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, null, _zone_view)
	var uid := _inventory.create("healing_draught", "ground:floor1")
	assert_false(hud.pickup_loot_item(uid))
	assert_false(hud.acquisition_label.visible)
	hud.spawn_loot_drop({"items": [uid], "tile": player.tile()})
	player.dead = true
	assert_false(hud.pickup_loot_item(uid))
	assert_false(hud.acquisition_label.visible)
	assert_eq(_inventory.owner_of(uid), "ground:floor1")
	assert_true(hud.get_loot_markers().has(uid))
	player.dead = false
	assert_true(hud.pickup_loot_item(uid))


func test_repeated_loot_drop_after_pickup_only_spawns_ground_items() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, null, _zone_view)
	var picked_uid := _inventory.create("healing_draught", "ground:floor1")
	var ground_uid := _inventory.create("iron_sword", "ground:floor1")
	var items: Array[int] = [picked_uid, ground_uid]
	var event: Dictionary = {"type": "loot_drop", "items": items, "tile": player.tile()}
	assert_eq(hud.spawn_loot_drop(event).size(), 2)
	var ground_marker := hud.get_loot_marker(ground_uid)
	assert_true(hud.pickup_loot_item(picked_uid))
	var new_ground_uid := _inventory.create("iron_plate", "ground:floor1")
	items.append(new_ground_uid)
	assert_eq(hud.spawn_loot_drop(event).size(), 1)
	assert_eq(hud.spawn_loot_drop(event).size(), 0)
	assert_false(hud.get_loot_markers().has(picked_uid))
	assert_eq(hud.get_loot_marker(ground_uid), ground_marker)
	assert_true(hud.get_loot_markers().has(new_ground_uid))
	var owner := "character:%d" % player.id
	assert_eq(_inventory.owner_of(picked_uid), owner)
	assert_eq(_inventory.items_of(owner).count(picked_uid), 1)
	assert_eq(_inventory.owner_of(ground_uid), "ground:floor1")
	assert_eq(_inventory.owner_of(new_ground_uid), "ground:floor1")
	assert_false(hud.pickup_loot_item(picked_uid))
	assert_true(hud.pickup_loot_item(ground_uid))


# --- 6. Proximity Pickup ---

func test_proximity_pickup_when_player_walks_within_radius() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var char_owner := "character:%d" % player.id

	var entities_root := Node2D.new()
	autofree(entities_root)

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, entities_root, _zone_view)

	# Spawn loot at player's current tile (zone entry [3, 2])
	var player_tile := player.tile()
	var uid := _inventory.create("iron_plate", "ground:floor1")
	hud.spawn_loot_drop({
		"type": "loot_drop",
		"tick": 1,
		"entity": 0,
		"items": [uid],
		"tile": player_tile,
	})

	assert_true(hud.get_loot_markers().has(uid))

	# Proximity check in update_view picks it up
	hud.update_view()

	assert_eq(_inventory.owner_of(uid), char_owner, "Item must be picked up automatically by proximity")
	assert_false(hud.get_loot_markers().has(uid), "Marker must be removed after proximity pickup")


# --- 7. Inventory UI Toggle and Equip/Use Interaction ---

func test_proximity_acquisition_groups_identical_items() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, null, _zone_view)
	var first := _inventory.create("healing_draught", "ground:floor1")
	var second := _inventory.create("healing_draught", "ground:floor1")
	hud.spawn_loot_drop({"items": [first, second], "tile": player.tile()})
	hud.update_view()
	assert_eq(hud.acquisition_label.text, "Acquired: Healing Draught x2")
	assert_true(hud.acquisition_label.visible)


func test_loading_and_refresh_do_not_show_acquisition() -> void:
	var owner := "character:1"
	_inventory.create("healing_draught", owner)
	var loaded := Inventory.from_dict(_inventory.to_dict(), _item_db)
	var session := GameSession.new(_zone, _registry, loaded, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, loaded, _item_db, _registry)
	hud.refresh_inventory()
	assert_false(hud.acquisition_label.visible)


func test_inventory_toggle_and_item_equip() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var char_owner := "character:%d" % player.id

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)

	assert_false(hud.is_inventory_open(), "Inventory should start closed")

	hud.toggle_inventory()
	assert_true(hud.is_inventory_open(), "Inventory should open after toggle")

	# Add sword to player inventory and refresh
	var sword_uid := _inventory.create("iron_sword", char_owner)
	hud.refresh_inventory()

	# Equip via thin input function
	var equip_ok := PlayerInput.equip_item(_inventory, player.id, sword_uid)
	assert_true(equip_ok)
	assert_eq(_inventory.get_equipped(char_owner, "weapon"), sword_uid)

	hud.refresh_inventory()

	hud.toggle_inventory()
	assert_false(hud.is_inventory_open(), "Inventory should close after second toggle")


func test_panels_block_world_input_and_release_held_movement() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	add_child_autofree(viewport)
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var input := PlayerInput.new(player.id, session.world, null, _registry)
	viewport.add_child(input)
	input.set_process(false)
	var hud := HUD.new()
	viewport.add_child(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.set_process(false)
	await wait_process_frames(1)

	for merchant in [false, true]:
		var panel: Control
		if merchant:
			panel = hud.get_merchant_panel()
			hud.get_merchant_panel().open_for({"id": "test", "kind": "merchant"}, _inventory, _item_db, "character:%d" % player.id)
		else:
			hud.open_inventory()
			panel = hud.get_inventory_panel()
		await wait_process_frames(1)
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_RIGHT
		press.pressed = true
		var destination := player.pos + Vector2(1.0, 0.0)
		assert_true(input.handle_input(press, destination) is Commands.MoveTo)
		var queued := session.world._command_queue.size()
		var motion := InputEventMouseMotion.new()
		motion.position = panel.position + Vector2(4.0, 4.0)
		viewport.push_input(motion, true)
		input._process(0.1)
		assert_eq(session.world._command_queue.size(), queued)
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_RIGHT
		release.position = motion.position
		viewport.push_input(release, true)
		assert_false(input.is_holding_right)
		assert_eq(session.world._command_queue.size(), queued)
		press.position = motion.position
		viewport.push_input(press, true)
		assert_eq(session.world._command_queue.size(), queued)
		if merchant:
			hud.get_merchant_panel().close()
		else:
			hud.close_inventory()
		var attack := InputEventKey.new()
		attack.physical_keycode = KEY_A
		attack.pressed = true
		viewport.push_input(attack, true)
		assert_true(input.attack_target_mode)
		input.cancel_attack_mode()
		session.world._command_queue.clear()


func test_focused_panels_only_block_consumed_keyboard_events() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	add_child_autofree(viewport)
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var input := PlayerInput.new(player.id, session.world, null, _registry)
	viewport.add_child(input)
	input.set_process(false)
	var hud := HUD.new()
	viewport.add_child(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.set_process(false)
	await wait_process_frames(1)

	for merchant in [false, true]:
		var button: Button
		if merchant:
			hud.get_merchant_panel().open_for({"id": "test", "kind": "merchant"}, _inventory, _item_db, "character:%d" % player.id)
			button = hud.get_merchant_panel().close_button
		else:
			hud.open_inventory()
			button = hud.get_inventory_panel().get_node("MainVBox/Header/CloseButton") as Button
		await wait_process_frames(1)
		var motion := InputEventMouseMotion.new()
		motion.position = Vector2(10.0, 10.0)
		viewport.push_input(motion, true)
		button.grab_focus()
		assert_eq(viewport.gui_get_focus_owner(), button)
		var state := {"consume": true, "received": 0}
		var on_gui_input := func(event: InputEvent) -> void:
			if event is InputEventKey and event.pressed:
				state.received += 1
				if state.consume:
					button.accept_event()
		button.gui_input.connect(on_gui_input)
		for key in [KEY_A, KEY_Q, KEY_W, KEY_R, KEY_E]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			event.pressed = true
			state.consume = true
			var received: int = state.received
			viewport.push_input(event, true)
			assert_eq(state.received, received + 1)
			assert_false(input.attack_target_mode)
			assert_eq(session.world._command_queue.size(), 0)
			state.consume = false
			viewport.push_input(event, true)
			assert_eq(state.received, received + 2)
			if key == KEY_A:
				assert_true(input.attack_target_mode)
				input.cancel_attack_mode()
			else:
				assert_eq(session.world._command_queue.size(), 1)
				if session.world._command_queue.size() == 1:
					var command: Commands.Command = session.world._command_queue[0]
					if key == KEY_E:
						assert_true(command is Commands.Dash)
					else:
						assert_true(command is Commands.CastSkill)
						if command is Commands.CastSkill:
							assert_eq((command as Commands.CastSkill).slot, char(key))
				session.world._command_queue.clear()
		button.gui_input.disconnect(on_gui_input)
		if merchant:
			hud.get_merchant_panel().close()
		else:
			hud.close_inventory()


func test_consumable_use_heals_player_and_consumes_item() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var char_owner := "character:%d" % player.id

	# Damage player
	player.hp = 50.0

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)

	var potion_uid := _inventory.create("healing_draught", char_owner)
	assert_has(_inventory.items_of(char_owner), potion_uid)

	# Activate item (healing draught heals 30 HP)
	var activated := PlayerInput.activate_inventory_item(_inventory, _item_db, potion_uid, player)
	assert_true(activated, "Consumable activation should succeed")

	assert_almost_eq(player.hp, 80.0, 0.001, "Player HP should increase from 50 to 80")
	assert_eq(_inventory.owner_of(potion_uid), "consumed", "Item should be marked consumed")
	assert_does_not_have(_inventory.items_of(char_owner), potion_uid, "Consumed item should no longer be in inventory")

	hud.refresh_inventory()
	hud.update_view()

	# HP bar should now show 80/100
	var hp_bar := hud.get_hp_bar() as HUD.HPBarComponent
	assert_eq(hp_bar.label.text, "80/100")


func test_click_pickup_at_world_pos() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var char_owner := "character:%d" % player.id

	var entities_root := Node2D.new()
	autofree(entities_root)

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry, entities_root, _zone_view)

	var tile := Vector2i(4, 3)
	var uid := _inventory.create("iron_sword", "ground:floor1")
	hud.spawn_loot_drop({
		"type": "loot_drop",
		"tick": 1,
		"entity": 0,
		"items": [uid],
		"tile": tile,
	})

	var world_pos := _zone_view.tile_to_world(tile)
	# Click directly on marker world position
	var handled := hud._try_pickup_at_world_pos(world_pos)
	assert_true(handled, "Click on loot marker position should pick up item")

	assert_eq(_inventory.owner_of(uid), char_owner)
	assert_false(hud.get_loot_markers().has(uid))


func test_unequip_item_when_already_equipped() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var char_owner := "character:%d" % player.id

	var sword_uid := _inventory.create("iron_sword", char_owner)
	# Equip
	var ok1 := PlayerInput.activate_inventory_item(_inventory, _item_db, sword_uid, player)
	assert_true(ok1)
	assert_eq(_inventory.get_equipped(char_owner, "weapon"), sword_uid)

	# Activate again -> unequips
	var ok2 := PlayerInput.activate_inventory_item(_inventory, _item_db, sword_uid, player)
	assert_true(ok2)
	assert_eq(_inventory.get_equipped(char_owner, "weapon"), 0, "Activating equipped weapon should unequip it")


func test_inventory_buttons_refresh_and_reopen() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var potion := _inventory.create("healing_draught", owner)
	player.hp = player.stats.max_hp - 10.0
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	var button := hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button
	button.pressed.emit()
	assert_eq(_inventory.get_equipped(owner, "weapon"), sword)
	assert_eq(hud.inventory_items_vbox.get_child_count(), 2)
	button = hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button
	assert_eq(button.text, HUD.format_inventory_row("Iron Sword", true, "weapon"))
	button.pressed.emit()
	assert_eq(_inventory.get_equipped(owner, "weapon"), 0)
	button = hud.inventory_items_vbox.get_node("ItemBtn_%d" % potion) as Button
	button.pressed.emit()
	assert_eq(player.hp, player.stats.max_hp)
	assert_true(_inventory.is_consumed(potion))
	assert_eq(hud.inventory_items_vbox.get_child_count(), 1)
	hud.close_inventory()
	hud.open_inventory()
	assert_eq(hud.inventory_items_vbox.get_child_count(), 1)
	assert_eq((hud.inventory_items_vbox.get_child(0) as Button).text, "Iron Sword")


func test_inventory_equipment_markers_follow_replacement() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var bow := _inventory.create("hunting_bow", owner)
	var vest := _inventory.create("leather_vest", owner)
	var plate := _inventory.create("iron_plate", owner)
	var potion := _inventory.create("healing_draught", owner)
	var note := _inventory.create("q03_tavi_note", owner)
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	for uid: int in [sword, vest, bow, plate]:
		(hud.inventory_items_vbox.get_node("ItemBtn_%d" % uid) as Button).pressed.emit()
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).text, "Iron Sword")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button).text, "Leather Vest")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % bow) as Button).text, "[E] Weapon Hunting Bow")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % plate) as Button).text, "[E] Armor Iron Plate")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % potion) as Button).text, "Healing Draught")
	var note_button := hud.inventory_items_vbox.get_node("ItemBtn_%d" % note) as Button
	assert_eq(note_button.text, "Tavi's Note")
	assert_false(note_button.disabled)


func test_inventory_equipment_markers_follow_transfer() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var vest := _inventory.create("leather_vest", owner)
	assert_true(_inventory.equip(owner, sword))
	assert_true(_inventory.equip(owner, vest))
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	assert_true(_inventory.transfer(sword, "character:999"))
	assert_false(hud.inventory_items_vbox.has_node("ItemBtn_%d" % sword))
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button).text, "[E] Armor Leather Vest")
	assert_true(_inventory.transfer(sword, owner))
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).text, "Iron Sword")
	assert_true(_inventory.transfer(vest, "character:999"))
	assert_false(hud.inventory_items_vbox.has_node("ItemBtn_%d" % vest))


func test_inventory_equipment_markers_after_restore() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var vest := _inventory.create("leather_vest", owner)
	assert_true(_inventory.equip(owner, sword))
	assert_true(_inventory.equip(owner, vest))
	var restored := Inventory.from_dict(_inventory.to_dict(), _item_db)
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, restored, _item_db, _registry)
	hud.open_inventory()
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).text, "[E] Weapon Iron Sword")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button).text, "[E] Armor Leather Vest")
	assert_true(restored.unequip(owner, "weapon"))
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).text, "Iron Sword")
	restored.restore(_inventory.to_dict())
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).text, "[E] Weapon Iron Sword")


func test_equipment_comparison_tracks_selection_and_equipment() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	player.stats.weapon_damage = 3.0
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var ruin := _inventory.create("ruin_sword", owner)
	var vest := _inventory.create("reinforced_vest", owner)
	var plate := _inventory.create("iron_plate", owner)
	var potion := _inventory.create("healing_draught", owner)
	var quest := _inventory.create("q03_marker", owner)
	var foreign := _inventory.create("iron_sword", "character:999")
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	var button := hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button
	button.mouse_entered.emit()
	assert_string_contains(hud.inventory_comparison.text, "Equipped: empty slot")
	assert_string_contains(hud.inventory_comparison.text, "Weapon damage: 8.0 (+5.0)")
	assert_eq(_inventory.get_equipped(owner, "weapon"), 0)
	button.pressed.emit()
	assert_string_contains(hud.inventory_comparison.text, "Weapon damage: 8.0 (+0.0)")
	button = hud.inventory_items_vbox.get_node("ItemBtn_%d" % ruin) as Button
	button.focus_entered.emit()
	assert_string_contains(hud.inventory_comparison.text, "Weapon damage: 3.0 (-5.0)")
	assert_string_contains(hud.inventory_comparison.text, "ATK bonus: 5.0 (+5.0)")
	button.pressed.emit()
	assert_string_contains(hud.inventory_comparison.text, "Equipped: Ruin Sword")
	assert_string_contains(hud.inventory_comparison.text, "ATK bonus: 5.0 (+0.0)")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % ruin) as Button).text, "[E] Weapon Ruin Sword")
	assert_eq((hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).text, "Iron Sword")
	button = hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button
	button.mouse_entered.emit()
	assert_string_contains(hud.inventory_comparison.text, "ATK bonus: 0.0 (-5.0)")
	_inventory.equip(owner, plate)
	button = hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button
	button.mouse_entered.emit()
	assert_string_contains(hud.inventory_comparison.text, "Defense bonus: 2.0 (-4.0)")
	assert_string_contains(hud.inventory_comparison.text, "Max HP bonus: 15.0 (+15.0)")
	_inventory.unequip(owner, "armor")
	hud.update_view()
	assert_string_contains(hud.inventory_comparison.text, "Equipped: empty slot")
	assert_string_contains(hud.inventory_comparison.text, "Defense bonus: 2.0 (+2.0)")
	for uid: int in [potion, quest, foreign]:
		hud._select_inventory_item(uid)
		assert_eq(hud.inventory_comparison.text, "")
	assert_eq(_inventory.owner_of(sword), owner)
	assert_eq(_inventory.owner_of(foreign), "character:999")
	hud._select_inventory_item(ruin)
	assert_true(_inventory.transfer(ruin, "character:999"))
	assert_false(hud.inventory_items_vbox.has_node("ItemBtn_%d" % ruin))
	assert_eq(hud.inventory_comparison.text, "")
	assert_eq(_inventory.get_equipped(owner, "weapon"), 0)


func test_effective_inventory_stats_refresh_with_equipment_levels_and_buffs() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	player.stats = Stats.new(100.0, 10.0, 2.0, 1.0, 1.0, 5.0)
	player.hp = 73.0
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var ruin := _inventory.create("ruin_sword", owner)
	var vest := _inventory.create("reinforced_vest", owner)
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	assert_string_contains(hud.inventory_stats.text, "includes temporary buffs")
	assert_string_contains(hud.inventory_stats.text, "Weapon damage: 5.0  Attack: 10.0")
	assert_string_contains(hud.inventory_stats.text, "Defense: 2.0  Max HP: 100.0")
	(hud.inventory_items_vbox.get_node("ItemBtn_%d" % sword) as Button).pressed.emit()
	assert_string_contains(hud.inventory_stats.text, "Weapon damage: 8.0  Attack: 10.0")
	(hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button).pressed.emit()
	assert_string_contains(hud.inventory_stats.text, "Defense: 4.0  Max HP: 115.0")
	(hud.inventory_items_vbox.get_node("ItemBtn_%d" % ruin) as Button).pressed.emit()
	assert_string_contains(hud.inventory_stats.text, "Weapon damage: 5.0  Attack: 15.0")
	player.buffs.append({"stat": "atk", "mult": 2.0, "expires_tick": 10.0})
	hud.update_view()
	assert_string_contains(hud.inventory_stats.text, "Attack: 30.0")
	player.buffs.clear()
	player.xp = 90
	var enemy := session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	session.world._award_defeat_xp(player.id, enemy)
	assert_eq(player.level, 2)
	var leveled_stats := player.stats.to_dict()
	hud.update_view()
	assert_string_contains(hud.inventory_stats.text, "Weapon damage: 5.0  Attack: 16.0")
	assert_string_contains(hud.inventory_stats.text, "Defense: 4.5  Max HP: 125.0")
	(hud.inventory_items_vbox.get_node("ItemBtn_%d" % ruin) as Button).pressed.emit()
	(hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button).pressed.emit()
	assert_string_contains(hud.inventory_stats.text, "Weapon damage: 5.0  Attack: 11.0")
	assert_string_contains(hud.inventory_stats.text, "Defense: 2.5  Max HP: 110.0")
	assert_eq(player.hp, 73.0)
	assert_eq(player.stats.to_dict(), leveled_stats)


func test_effective_inventory_stats_after_reload() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	player.stats = Stats.new(120.0, 12.0, 3.0, 1.0, 1.0, 5.0)
	player.hp = 80.0
	var owner := "character:%d" % player.id
	var sword := _inventory.create("ruin_sword", owner)
	var vest := _inventory.create("reinforced_vest", owner)
	assert_true(_inventory.equip(owner, sword))
	assert_true(_inventory.equip(owner, vest))
	var loaded_inventory := Inventory.from_dict(_inventory.to_dict(), _item_db)
	var loaded_session := GameSession.new(_zone, _registry, loaded_inventory, _item_db)
	var loaded_player := loaded_session.spawn_player()
	loaded_player.stats = Stats.from_dict(player.stats.to_dict())
	loaded_player.hp = player.hp
	var hud := HUD.new()
	autofree(hud)
	hud.setup(loaded_session, loaded_session.world, loaded_player, loaded_inventory, _item_db, _registry)
	hud.open_inventory()
	assert_string_contains(hud.inventory_stats.text, "Weapon damage: 5.0  Attack: 17.0")
	assert_string_contains(hud.inventory_stats.text, "Defense: 5.0  Max HP: 135.0")
	assert_eq(loaded_player.hp, 80.0)
	assert_eq(loaded_player.stats.to_dict(), player.stats.to_dict())


func test_activation_rejects_missing_and_foreign_items() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var foreign_sword := _inventory.create("hunting_bow", "character:999")
	var foreign_potion := _inventory.create("healing_draught", "character:999")
	assert_true(PlayerInput.activate_inventory_item(_inventory, _item_db, sword, player))
	player.hp = 50.0
	var before := _inventory.to_dict()
	var weapon_damage := session.world.effective_stats(player).weapon_damage
	for uid in [999999, foreign_sword, foreign_potion]:
		assert_false(PlayerInput.activate_inventory_item(_inventory, _item_db, uid, player))
		assert_eq(_inventory.to_dict(), before)
		assert_eq(player.hp, 50.0)
		assert_eq(session.world.effective_stats(player).weapon_damage, weapon_damage)


func test_inventory_action_feedback_and_recovery() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var foreign := _inventory.create("iron_plate", "character:999")
	var potion := _inventory.create("healing_draught", owner)
	var quest := _inventory.create("q03_marker", owner)
	var unknown := _inventory.create("iron_plate", owner)
	var snapshot := _inventory.to_dict()
	snapshot["items"][unknown]["def_id"] = "missing_item"
	_inventory.restore(snapshot)
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	player.hp = 50.0
	var before := _inventory.to_dict()
	for uid in [foreign, 999999]:
		hud._on_inventory_item_activated(uid)
		assert_string_contains(hud.inventory_feedback.text, "no longer owned")
		assert_eq(_inventory.to_dict(), before)
		assert_eq(player.hp, 50.0)
	for uid in [quest, unknown]:
		hud._on_inventory_item_activated(uid)
		assert_false(hud.inventory_feedback.text.is_empty())
		assert_eq(_inventory.to_dict(), before)
		assert_eq(player.hp, 50.0)
	assert_string_contains(hud.inventory_feedback.text, "unavailable")
	player.dead = true
	hud._on_inventory_item_activated(potion)
	assert_string_contains(hud.inventory_feedback.text, "alive")
	assert_eq(_inventory.to_dict(), before)
	assert_eq(player.hp, 50.0)
	player.dead = false
	player.kind = "enemy"
	hud._on_inventory_item_activated(potion)
	assert_string_contains(hud.inventory_feedback.text, "player")
	assert_eq(_inventory.to_dict(), before)
	assert_eq(player.hp, 50.0)
	player.kind = "player"
	hud._on_inventory_item_activated(sword)
	assert_eq(hud.inventory_feedback.text, "")
	assert_eq(_inventory.get_equipped(owner, "weapon"), sword)
	hud._on_inventory_item_activated(potion)
	assert_eq(hud.inventory_feedback.text, "")
	assert_true(_inventory.is_consumed(potion))
	assert_gt(player.hp, 50.0)
	before = _inventory.to_dict()
	var healed_hp := player.hp
	hud._on_inventory_item_activated(potion)
	assert_string_contains(hud.inventory_feedback.text, "Already consumed")
	assert_eq(_inventory.to_dict(), before)
	assert_eq(player.hp, healed_hp)
	hud._on_inventory_item_activated(quest)
	assert_string_contains(hud.inventory_feedback.text, "cannot be used")


func test_xp_bar_updates_after_enemy_defeats() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)

	assert_eq(hud.xp_bar_comp.label.text, "Lv 1   XP 0/100")
	assert_eq(hud.xp_bar_comp.ratio, 0.0)
	assert_eq(hud.bottom_hud.get_child_count(), 3)
	assert_eq(hud.xp_bar_comp.custom_minimum_size, hud.hp_bar_comp.custom_minimum_size)
	assert_eq(hud.xp_bar_comp.label.get_theme_font_size("font_size"), 12)
	assert_eq(hud.bottom_hud.size.y, 2.0 * hud.hp_bar_comp.bar_height + 12.0 + 48.0)

	var enemy := session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	session.world.apply_damage(player.id, enemy, 9999.0)
	hud.update_view()
	assert_eq(hud.xp_bar_comp.label.text, "Lv 1   XP 10/100")
	assert_almost_eq(hud.xp_bar_comp.ratio, 0.1, 0.001)

	player.xp = 95
	enemy = session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	session.world.apply_damage(player.id, enemy, 9999.0)
	hud.update_view()
	assert_eq(hud.xp_bar_comp.label.text, "Lv 2   XP 5/125")
	assert_almost_eq(hud.xp_bar_comp.ratio, 0.04, 0.001)


func test_skill_slots_cooldown_updates() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()

	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)

	var slots := hud.get_skill_slots()
	assert_eq(slots.size(), 4, "HUD must have 4 skill slots (Q, W, R, E)")
	assert_has(slots, "Q")
	assert_has(slots, "W")
	assert_has(slots, "R")
	assert_has(slots, "E")

	# Put Q on cooldown: 30 ticks remaining (1.0s at 30Hz)
	player.skill_ready_ticks["Q"] = float(session.world.tick_count) + 30.0
	hud.update_view()

	var q_slot: HUD.SkillSlotComponent = slots["Q"]
	assert_gt(q_slot.cd_fraction, 0.0, "Q slot cooldown fraction should be > 0")
	assert_eq(q_slot.current_border_color(), q_slot.border_color)
	assert_eq(q_slot.cd_label.text, "1.0", "Q slot remaining text should display 1.0")
	assert_true(q_slot.cd_label.visible, "Q slot CD label must be visible on cooldown")
	assert_gt(q_slot.sweep_color.a, 0.0)
	assert_lt(q_slot.sweep_color.a, 1.0)
	assert_eq(q_slot.cd_label.get_theme_constant("outline_size"), 3)

	# Step world past cooldown
	for _i in range(35):
		session.step(session.world.tick_length)
	hud.update_view()

	assert_eq(q_slot.cd_fraction, 0.0, "Cooldown fraction should return to 0 after ready")
	assert_false(q_slot.cd_label.visible, "CD label should be hidden when ready")
	assert_eq(q_slot.cd_label.text, "")
	assert_ne(q_slot.current_border_color(), q_slot.border_color)


func test_cooldown_slot_clears_at_ready() -> void:
	var slot := HUD.SkillSlotComponent.new("Q")
	autofree(slot)
	slot.set_cooldown(0.5, 0.01)
	assert_eq(slot.cd_label.text, "0.1")
	assert_true(slot.cd_label.visible)
	slot.set_cooldown(0.5, 0.0)
	assert_eq(slot.cd_fraction, 0.0)
	assert_eq(slot.cd_label.text, "")
	assert_false(slot.cd_label.visible)
	slot.set_cooldown(0.0, 0.1)
	assert_true(slot.cd_label.visible)
	assert_eq(slot.current_border_color(), slot.border_color)


func test_locked_travel_event_shows_a_short_message() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)

	hud.handle_event({"type": "world_travel_locked", "boss": "warden", "label": "Dungeon Entrance"})

	var label := hud.get_travel_message_label()
	assert_not_null(label, "the HUD must build a travel message label")
	assert_true(label.visible, "a locked transition must show its message")
	assert_true(label.text.contains("warden"), "the message must name the boss: '%s'" % label.text)

	hud._advance_travel_message(HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S + 0.1)
	assert_false(label.visible, "the message disappears after its duration")


func test_overlapping_messages_wrap_replace_and_expire_independently() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	add_child_autofree(viewport)
	var hud := HUD.new()
	viewport.add_child(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	var items: Array[String] = []
	for i in range(30):
		items.append("long_item_name_%d" % i)
	hud.show_items_acquired(items)
	hud.show_travel_locked({"boss": "warden"})
	var travel := hud.travel_message_label
	var acquired := hud.acquisition_label
	assert_eq(travel.text, "Locked: defeat warden first")
	assert_true(acquired.text.contains("long_item_name_29 x1"))
	assert_gt(acquired.size.y, 30.0)
	assert_lte(travel.position.y + travel.size.y, acquired.position.y)
	for label: Label in [travel, acquired]:
		assert_gte(label.position.x, 0.0)
		assert_gte(label.position.y, 0.0)
		assert_lte(label.position.x + label.size.x, viewport.get_visible_rect().size.x)
		assert_lte(label.position.y + label.size.y, viewport.get_visible_rect().size.y)
		assert_gte(label.get_theme_font_size("font_size"), 16)
		assert_gte(label.size.y, hud._message_height(label, label.size.x, label.get_theme_font_size("font_size")))
	assert_eq(travel.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(acquired.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_not_null(travel.get_theme_stylebox("normal"))
	hud._advance_acquisition_message(1.0)
	hud.show_travel_message("Could not collect the herb. Please try again.")
	assert_eq(travel.text, "Could not collect the herb. Please try again.")
	hud._advance_acquisition_message(HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S - 1.0)
	assert_false(acquired.visible)
	assert_true(travel.visible)
	hud._advance_travel_message(HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S)
	assert_false(travel.visible)
	hud.show_items_acquired(["new_item"])
	assert_eq(acquired.text, "Acquired: new_item x1")
	assert_true(acquired.visible)
	hud._advance_acquisition_message(HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S)
	assert_false(acquired.visible)


func test_merchant_reward_messages_avoid_controls_and_relayout() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	add_child_autofree(viewport)
	var hud := HUD.new()
	viewport.add_child(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	var merchant := hud.get_merchant_panel()
	hud.show_items_acquired(["existing_item"])
	merchant.open_for({"id": "test", "kind": "merchant"}, _inventory, _item_db, "character:%d" % player.id)
	assert_false(hud.acquisition_label.get_rect().intersects(merchant.get_rect()))
	var items: Array[String] = []
	for i in range(30):
		items.append("long_item_name_%d" % i)
	merchant.items_acquired.emit(items)
	hud.show_travel_locked({"boss": "warden"})
	var acquired := hud.acquisition_label
	var travel := hud.travel_message_label
	for label: Label in [acquired, travel]:
		assert_false(label.get_rect().intersects(merchant.get_rect()))
		assert_gte(label.position.x, 0.0)
		assert_gte(label.position.y, 0.0)
		assert_lte(label.position.x + label.size.x, viewport.get_visible_rect().size.x)
		assert_lte(label.position.y + label.size.y, viewport.get_visible_rect().size.y)
		assert_gte(label.get_theme_font_size("font_size"), 12)
		assert_gte(label.size.y, hud._message_height(label, label.size.x, label.get_theme_font_size("font_size")))
	assert_true(acquired.text.contains("long_item_name_29 x1"))
	assert_lte(travel.position.y + travel.size.y, acquired.position.y)
	var replacement: Array[String] = ["replacement"]
	merchant.items_acquired.emit(replacement)
	assert_eq(acquired.text, "Acquired: replacement x1")
	assert_eq(hud.acquisition_time_left, HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S)
	merchant.close()
	assert_true(acquired.visible)
	assert_gt(acquired.position.x, merchant.position.x - acquired.size.x)
	hud._advance_acquisition_message(HUD.DEFAULT_TRAVEL_MESSAGE_DURATION_S)
	assert_false(acquired.visible)


func test_actual_actions_display_cooldown_until_ready() -> void:
	for key: String in ["Q", "W", "R", "E"]:
		var session := GameSession.new(_zone, _registry, _inventory, _item_db)
		var player := session.spawn_player()
		var hud := HUD.new()
		autofree(hud)
		hud.setup(session, session.world, player, _inventory, _item_db, _registry)
		if key == "E":
			session.world.submit(Commands.dash(player.id, Vector2.RIGHT))
		else:
			session.world.submit(Commands.cast_skill(player.id, key, player.pos + Vector2.RIGHT))
		for i in range(10):
			session.step(session.world.tick_length)
		var ready: float = player.dash_ready_tick if key == "E" else player.skill_ready_ticks.get(key, 0.0)
		var slot: HUD.SkillSlotComponent = hud.get_skill_slot(key)
		hud.update_view()
		assert_gt(ready, float(session.world.tick_count), key)
		assert_gt(slot.cd_fraction, 0.0, key)
		assert_true(slot.cd_label.visible, key)
		assert_eq(slot.cd_label.text, HUD.cooldown_remaining_text((ready - float(session.world.tick_count)) * session.world.tick_length), key)
		assert_eq(slot.current_border_color(), slot.border_color, key)
		session.world.tick_count = int(ceil(ready))
		hud.update_view()
		assert_eq(slot.cd_fraction, 0.0, key)
		assert_false(slot.cd_label.visible, key)
		assert_eq(slot.cd_label.text, "", key)
		assert_ne(slot.current_border_color(), slot.border_color, key)
	assert_eq(HUD.cooldown_remaining_text(0.001), "0.1")


func test_bottom_hud_theme_ratios_and_long_values() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	assert_eq(hud.root_control.theme, HUD.INTERFACE_THEME)
	assert_eq(hud.root_control.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(hud.root_control.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_not_null(HUD.INTERFACE_THEME.get_stylebox("focus", "Button"))
	assert_not_null(HUD.INTERFACE_THEME.get_stylebox("disabled", "Button"))
	assert_not_null(HUD.INTERFACE_THEME.get_stylebox("panel", "ErrorPanel"))

	var bar := hud.hp_bar_comp
	bar.set_hp(0.0, 100.0)
	assert_eq(bar.ratio, 0.0)
	assert_true(bar.is_low_health())
	bar.set_hp(1.0, 100.0)
	assert_almost_eq(bar.ratio, 0.01, 0.0001)
	bar.set_hp(100.0, 100.0)
	assert_eq(bar.ratio, 1.0)
	bar.set_hp(123456789.0, 987654321.0)
	assert_almost_eq(bar.ratio, 123456789.0 / 987654321.0, 0.0001)
	assert_eq(bar.label.text, HUD.format_hp_text(123456789.0, 987654321.0))
	assert_lte(bar.label.get_theme_font_size("font_size"), 15)
	bar.set_hp(100.0, 100.0)
	assert_eq(bar.label.get_theme_font_size("font_size"), 15)

	player.xp = 25
	hud.update_view()
	assert_almost_eq(hud.xp_bar_comp.ratio, 0.25, 0.0001)
	assert_eq(hud.xp_bar_comp.label.text, "Lv 1   XP 25/100")


func test_bottom_hud_anchors_and_all_cooldowns() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	var bottom := hud.bottom_hud
	assert_eq(bottom.anchor_left, 0.5)
	assert_eq(bottom.anchor_right, 0.5)
	assert_eq(bottom.anchor_top, 1.0)
	assert_eq(bottom.anchor_bottom, 1.0)
	for viewport_size: Vector2 in [Vector2(1280, 720), Vector2(640, 360)]:
		assert_gte(viewport_size.x * bottom.anchor_left + bottom.offset_left, 0.0)
		assert_lte(viewport_size.x * bottom.anchor_right + bottom.offset_right, viewport_size.x)
		assert_gte(viewport_size.y * bottom.anchor_top + bottom.offset_top, 0.0)
		assert_lte(viewport_size.y * bottom.anchor_bottom + bottom.offset_bottom, viewport_size.y)
	for key: String in ["Q", "W", "R", "E"]:
		var slot: HUD.SkillSlotComponent = hud.get_skill_slot(key)
		slot.set_cooldown(0.5, 12345.0)
		assert_eq(slot.cd_fraction, 0.5)
		assert_true(slot.cd_label.visible)
		assert_eq(slot.key_label.text, key)
		assert_lte(slot.cd_label.get_theme_font_size("font_size"), 14)
		slot.set_cooldown(0.0, 0.0)
		assert_false(slot.cd_label.visible)
		slot.set_icon(null, Color.WHITE, "")
		assert_false(slot.has_icon_texture())
		assert_eq(slot.fallback_letter, "")


func test_hud_shared_frames_and_typography() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	var hp := hud.hp_bar_comp
	var xp := hud.xp_bar_comp
	var slot: HUD.SkillSlotComponent = hud.get_skill_slot("Q")
	assert_eq(hp.label.theme_type_variation, &"HUDHealthLabel")
	assert_eq(xp.label.theme_type_variation, &"HUDExperienceLabel")
	assert_eq(slot.key_label.theme_type_variation, &"HUDKeyLabel")
	assert_eq(slot.cd_label.theme_type_variation, &"HUDCooldownLabel")
	assert_eq(hp.label.get_theme_color("font_color"), HUD.INTERFACE_THEME.get_color("font_color", "Label"))
	assert_eq(slot.cd_label.get_theme_constant("outline_size"), HUD.INTERFACE_THEME.get_constant("outline_size", "HUDCooldownLabel"))
	assert_false(hp.label.has_theme_font_size_override("font_size"))
	assert_false(slot.cd_label.has_theme_font_size_override("font_size"))
	var hp_frame := HUD.INTERFACE_THEME.get_stylebox("frame", "HUDHealth") as StyleBoxFlat
	var xp_frame := HUD.INTERFACE_THEME.get_stylebox("frame", "HUDExperience") as StyleBoxFlat
	var slot_frame := HUD.INTERFACE_THEME.get_stylebox("frame", "HUDSlot") as StyleBoxFlat
	assert_eq(hp.frame_style().border_width_left, hp_frame.border_width_left)
	assert_eq(xp.frame_style().border_width_left, xp_frame.border_width_left)
	slot.set_cooldown(0.5, 1.0)
	assert_eq(slot.current_border_color(), slot_frame.border_color)
	var original_width := hp_frame.border_width_left
	var original_color := slot_frame.border_color
	hp_frame.border_width_left = original_width + 2
	slot_frame.border_color = Color(0.7, 0.4, 0.2, 1.0)
	assert_eq(hp.frame_style().border_width_left, original_width + 2)
	assert_eq(slot.current_border_color(), slot_frame.border_color)
	hp_frame.border_width_left = original_width
	slot_frame.border_color = original_color


func test_health_fill_uses_visible_frame_interior() -> void:
	var bar := HUD.HPBarComponent.new()
	autofree(bar)
	bar.health_display = true
	var frame := bar.frame_style()
	var interior := Rect2(
		frame.border_width_left,
		frame.border_width_top,
		bar.bar_width - frame.border_width_left - frame.border_width_right,
		bar.bar_height - frame.border_width_top - frame.border_width_bottom
	)
	for health: float in [0.0, 1.0, 25.0, 100.0]:
		bar.set_hp(health, 100.0)
		var fill := bar.fill_rect()
		assert_eq(fill.position, interior.position)
		assert_almost_eq(fill.size.x, interior.size.x * health / 100.0, 0.0001)
		assert_eq(fill.size.y, interior.size.y)
		if health > 0.0:
			assert_eq(fill.intersection(interior), fill)
			assert_gt(fill.size.x, 0.0)
		else:
			assert_eq(fill.size.x, 0.0)


func test_skill_icons_refresh_for_three_loadouts_and_feedback() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	var loadouts: Array[Dictionary] = [
		{"Q": "ember_lance", "W": "crescent_sweep", "R": "mending_gale", "E": "shadow_step"},
		{"Q": "piercing_point", "W": "guarding_cut", "R": "measured_thrust", "E": "shadow_step"},
		{"Q": "close_arc", "W": "turning_blade", "R": "mending_gale", "E": "shadow_step"},
	]
	for loadout: Dictionary in loadouts:
		player.skills = loadout.duplicate()
		hud.refresh_skill_icons()
		for slot_key: String in loadout:
			var slot: HUD.SkillSlotComponent = hud.get_skill_slot(slot_key)
			var path := SkillIcons.icon_path(_registry, "icon_" + str(loadout[slot_key]))
			assert_eq(slot.icon_texture, SkillIcons.load_texture(path), "%s updates immediately" % slot_key)
			assert_eq(slot.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
			assert_eq(slot.icon_rect().size, Vector2(32, 32))
			var texture := slot.icon_texture
			slot.set_cooldown(0.5, 1.0)
			slot.show_fail("cooldown")
			assert_eq(slot.cd_fraction, 0.5)
			assert_true(slot.fail_active)
			assert_eq(slot.icon_texture, texture)


func test_inventory_rows_retain_selection_and_present_errors() -> void:
	var session := GameSession.new(_zone, _registry, _inventory, _item_db)
	var player := session.spawn_player()
	var owner := "character:%d" % player.id
	var sword := _inventory.create("iron_sword", owner)
	var vest := _inventory.create("reinforced_vest", owner)
	var quest := _inventory.create("q03_supply_request", owner)
	assert_true(_inventory.equip(owner, sword))
	var hud := HUD.new()
	autofree(hud)
	hud.setup(session, session.world, player, _inventory, _item_db, _registry)
	hud.open_inventory()
	var row := hud.inventory_items_vbox.get_node("ItemBtn_%d" % quest) as Button
	assert_eq(row.text, "Elowen's Supply Request")
	assert_eq(row.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	assert_eq(row.icon.resource_path, str(_item_db.get_item("q03_supply_request").get("icon")))
	hud._select_inventory_item(vest)
	assert_string_contains(hud.inventory_comparison.text, "Max HP bonus: 15.0 (+15.0)")
	hud.refresh_inventory()
	assert_eq(hud.selected_inventory_uid, vest)
	row = hud.inventory_items_vbox.get_node("ItemBtn_%d" % vest) as Button
	assert_true(row.has_theme_stylebox_override("normal"))
	assert_string_contains(hud.inventory_comparison.text, "Defense bonus: 2.0 (+2.0)")
	hud._on_inventory_item_activated(quest)
	assert_string_contains(hud.inventory_feedback.text, "cannot be used")
	assert_true((hud.inventory_feedback.get_parent() as Control).visible)
	hud._on_inventory_item_activated(sword)
	assert_eq(hud.inventory_feedback.text, "")
	assert_false((hud.inventory_feedback.get_parent() as Control).visible)


func test_quest_sections_show_offer_progress_ready_and_completion() -> void:
	var sections := [
		["quest", "floor1_city_merchant", "floor1_city_merchant", "diamond_quest", "seeking", "quest_diamond"],
		["slime", "floor1_watchkeeper", "floor1_watchkeeper", "q12_slime.state", "active", ""],
		["bat", "floor1_watchkeeper", "floor1_watchkeeper", "q13_bat.state", "active", ""],
		["supply", "floor1_apothecary", "floor1_city_merchant", "q03_supply_request.state", "active", "q03_supply_request"],
		["note", "floor1_city_merchant", "floor1_smith", "q03_tavi_note.state", "active", "q03_tavi_note"],
		["ledger", "floor1_city_merchant", "floor1_city_merchant", "q03_ledger.state", "active", "q03_ledger"],
		["tool", "floor1_smith", "floor1_smith", "q03_tool.state", "active", "q03_tool"],
		["herb", "floor1_apothecary", "floor1_apothecary", "q03_herb.state", "active", "q03_herb"],
		["marker", "floor1_cartographer", "floor1_cartographer", "q03_marker.state", "active", "q03_marker"],
	]
	for section: Array in sections:
		var panel := MerchantPanel.new()
		add_child_autofree(panel)
		var flags := {}
		panel.open_for({"id": section[1]}, _inventory, _item_db, "character:1", flags)
		var label: Label = panel.get(section[0] + "_label")
		var button: Button = panel.get(section[0] + "_button")
		var card := label.get_parent().get_parent() as PanelContainer
		assert_true(card.visible, section[0])
		assert_true(button.visible, section[0])
		assert_false(button.disabled, section[0])
		assert_eq(card.theme_type_variation, &"QuestOffer", section[0])
		flags[section[3]] = section[4]
		panel.merchant_id = section[2]
		panel.refresh()
		assert_true(button.disabled, section[0])
		assert_eq(card.theme_type_variation, &"QuestActive", section[0])
		if section[0] == "slime":
			flags["q12_slime.count"] = 3
		elif section[0] == "bat":
			flags["q13_bat.count"] = 3
		else:
			_inventory.create(section[5], "character:1")
		panel.refresh()
		assert_false(button.disabled, section[0])
		assert_eq(card.theme_type_variation, &"QuestReady", section[0])
		panel.set(section[0] + "_error", "That did not work. Please try again.")
		panel.refresh()
		assert_eq(card.theme_type_variation, &"QuestFailed", section[0])
		panel.set(section[0] + "_error", "")
		flags[section[3]] = "completed"
		panel.refresh()
		assert_true(card.visible, section[0])
		assert_false(button.visible, section[0])
		assert_eq(card.theme_type_variation, &"QuestComplete", section[0])


func test_item_reward_sections_and_failed_claim() -> void:
	var sections := [
		["field_tonic", "floor1_apothecary", "i14_field_tonic.claimed"],
		["reinforced_vest", "floor1_city_merchant", "i12_reinforced_vest.claimed"],
		["training_sword", "floor1_smith", "i09_training_sword.claimed"],
		["wardens_edge", "floor1_watchkeeper", "i11_wardens_edge.claimed"],
	]
	for section: Array in sections:
		var panel := MerchantPanel.new()
		add_child_autofree(panel)
		var flags := {}
		var bosses: Array[String] = ["floor1_warden"]
		panel.open_for({"id": section[1]}, _inventory, _item_db, "character:1", flags, bosses)
		var label: Label = panel.get(section[0] + "_label")
		var button: Button = panel.get(section[0] + "_button")
		var card := label.get_parent().get_parent() as PanelContainer
		assert_true(button.visible, section[0])
		assert_eq(card.theme_type_variation, &"QuestOffer", section[0])
		button.pressed.emit()
		assert_string_contains(label.text, "Could not save")
		assert_eq(card.theme_type_variation, &"QuestFailed", section[0])
		panel.set(section[0] + "_error", "")
		flags[section[2]] = true
		panel.refresh()
		assert_false(button.visible, section[0])
		assert_eq(card.theme_type_variation, &"QuestComplete", section[0])
		if section[0] == "wardens_edge":
			flags[section[2]] = false
			panel.bosses_defeated.clear()
			panel.refresh()
			assert_false(button.visible)
			assert_eq(card.theme_type_variation, &"QuestUnavailable")
