extends GutTest
## JGT-83: merchant NPC - interact range, pick, input signal, panel take + persistence.

const TEST_ROOT := "user://test_saves_npc"
const MAP := "##########\n#........#\n#........#\n#........#\n##########\n"
const LEGEND := {
	"#": {"type": "wall", "walkable": false},
	".": {"type": "floor", "walkable": true},
}
const NPC_ID := "test_smith"
const NPC_TILE := Vector2i(5, 2)

class FailingRewardInventory extends Inventory:
	var fail_reward := true
	var fail_diamond_transfer := false

	func create(def_id: String, owner: String) -> int:
		if def_id == "ruin_sword" and fail_reward:
			return -1
		return super.create(def_id, owner)

	func transfer(uid: int, new_owner: String) -> bool:
		if fail_diamond_transfer and def_id_of(uid) == "quest_diamond" and new_owner == "consumed":
			return false
		return super.transfer(uid, new_owner)

class FailingItemUseStore extends SaveStore:
	var fail_target := ""

	func _write_json_atomic(target_path: String, data: Dictionary) -> Dictionary:
		if not fail_target.is_empty() and target_path.ends_with(fail_target):
			return {"ok": false, "error": "injected failure", "value": null}
		return super._write_json_atomic(target_path, data)


class FailingQuestStore extends SaveStore:
	var fail_write := false

	func save_world(slot: String, state: WorldState) -> Dictionary:
		if fail_write:
			return {"ok": false, "error": "injected failure"}
		return super.save_world(slot, state)

var _registry: DataRegistry = null
var _item_db: ItemDB = null
var _zone: Zone = null
var _range: float = 0.0


func before_each() -> void:
	_clean_dir(TEST_ROOT)
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")
	_item_db = ItemDB.new(_registry)
	_range = float(_registry.get_balance("npc_interact_range", -1.0))
	_zone = Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [1, 2],
		"npcs": [{"id": NPC_ID, "kind": "merchant", "name": "Test Smith", "tile": [NPC_TILE.x, NPC_TILE.y]}],
	})
	assert_true(_zone.is_valid(), str(_zone.errors))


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


func _sim() -> WorldSim:
	return WorldSim.new(_zone, _registry)


func _player(sim: WorldSim, pos: Vector2) -> Entity:
	var p := sim.spawn("player", Vector2i(1, 1), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	p.pos = pos
	return p


func _center() -> Vector2:
	return WorldSim.tile_center(NPC_TILE)


# --- npc_in_range ---

func test_range_key_is_data_driven() -> void:
	assert_gt(_range, 0.0, "balance.json defines npc_interact_range")
	assert_eq(_sim().npc_interact_range(), _range)


func test_in_range() -> void:
	var sim := _sim()
	var p := _player(sim, _center() + Vector2(_range * 0.5, 0.0))
	assert_true(sim.npc_in_range(p.id, NPC_ID))


func test_out_of_range() -> void:
	var sim := _sim()
	var p := _player(sim, _center() + Vector2(0.0, -(_range + 0.5)))
	assert_false(sim.npc_in_range(p.id, NPC_ID))


func test_boundary() -> void:
	var sim := _sim()
	var p := _player(sim, _center() + Vector2(-_range, 0.0))
	assert_true(sim.npc_in_range(p.id, NPC_ID), "exactly at range counts")
	p.pos = _center() + Vector2(-(_range + 0.01), 0.0)
	assert_false(sim.npc_in_range(p.id, NPC_ID), "just past range does not")
	p.pos = _center() + Vector2(_range - 0.01, 0.0)
	assert_eq(PlayerInput.npc_to_interact(sim, p.id, _center(), 0.5), NPC_ID)
	p.pos = _center() + Vector2(_range + 0.01, 0.0)
	assert_eq(PlayerInput.npc_to_interact(sim, p.id, _center(), 0.5), "")


func test_unknown_npc_and_player() -> void:
	var sim := _sim()
	var p := _player(sim, _center())
	assert_false(sim.npc_in_range(p.id, "nobody"))
	assert_false(sim.npc_in_range(p.id, ""))
	assert_false(sim.npc_in_range(9999, NPC_ID))


func test_dead_player() -> void:
	var sim := _sim()
	var p := _player(sim, _center())
	p.dead = true
	assert_false(sim.npc_in_range(p.id, NPC_ID))


func test_missing_range_key_is_false() -> void:
	var sim := WorldSim.new(_zone, null)
	var p := _player(sim, _center())
	assert_false(sim.npc_in_range(p.id, NPC_ID))


# --- npc_at / input ---

func test_npc_at_picks_within_radius() -> void:
	var sim := _sim()
	assert_eq(str(sim.npc_at(_center() + Vector2(0.2, 0.1), 0.5).get("id", "")), NPC_ID)
	assert_true(sim.npc_at(_center() + Vector2(2.0, 0.0), 0.5).is_empty())
	assert_true(sim.npc_at(_center(), -1.0).is_empty())


func test_input_npc_to_interact() -> void:
	var sim := _sim()
	var p := _player(sim, _center() + Vector2(-_range * 0.5, 0.0))
	assert_eq(PlayerInput.npc_to_interact(sim, p.id, _center(), 0.5), NPC_ID)
	p.pos = Vector2(1.5, 1.5)
	assert_eq(PlayerInput.npc_to_interact(sim, p.id, _center(), 0.5), "", "too far: no interaction")
	assert_eq(PlayerInput.npc_to_interact(sim, p.id, Vector2(8.5, 3.5), 0.5), "", "no NPC under cursor")


func test_right_click_in_range_emits_signal_without_command() -> void:
	var sim := _sim()
	var p := _player(sim, _center() + Vector2(-_range * 0.5, 0.0))
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(p.id, sim, null, _registry)
	watch_signals(input)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	var cmd := input.handle_input(ev, _center())
	assert_null(cmd, "no move command when interacting")
	assert_signal_emitted_with_parameters(input, "npc_interact", [NPC_ID])
	assert_false(input.is_holding_right)


func test_right_click_out_of_range_walks_closer() -> void:
	var sim := _sim()
	var p := _player(sim, Vector2(1.5, 1.5))
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(p.id, sim, null, _registry)
	watch_signals(input)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	var cmd := input.handle_input(ev, _center())
	assert_signal_not_emitted(input, "npc_interact")
	assert_true(cmd is Commands.MoveTo, "falls back to move_to")


# --- merchant panel take logic ---

func test_take_item_moves_uid_and_survives_save_load() -> void:
	var world := WorldState.new()
	world.inventory = Inventory.new(_item_db)
	var inv := world.inventory
	var sword := inv.create("iron_sword", MerchantPanel.merchant_owner(NPC_ID))
	var potion := inv.create("healing_draught", MerchantPanel.merchant_owner(NPC_ID))
	var other := inv.create("iron_plate", "merchant:someone_else")
	var char_owner := "character:hero"

	var rows := MerchantPanel.stock_rows(inv, _item_db, NPC_ID)
	assert_eq(rows.size(), 2)
	assert_eq(rows[0]["uid"], sword)
	assert_eq(rows[0]["name"], str(_item_db.get_item("iron_sword")["name"]))

	assert_true(MerchantPanel.take_item(inv, NPC_ID, sword, char_owner))
	assert_eq(inv.owner_of(sword), char_owner)
	assert_eq(world.get_stock(NPC_ID), [potion])
	assert_false(MerchantPanel.take_item(inv, NPC_ID, sword, char_owner), "already taken")
	assert_false(MerchantPanel.take_item(inv, NPC_ID, other, char_owner), "not this merchant's stock")
	assert_false(MerchantPanel.take_item(inv, NPC_ID, potion, "merchant:x"), "recipient must be a character")
	assert_false(MerchantPanel.take_item(null, NPC_ID, potion, char_owner))

	var store := SaveStore.new(TEST_ROOT, _item_db)
	var save_res := store.save_world("slot_1", world)
	assert_true(save_res.get("ok", false), str(save_res.get("error")))
	var load_res := store.load_world("slot_1")
	assert_true(load_res.get("ok", false), str(load_res.get("error")))
	var loaded: WorldState = load_res.get("value")
	assert_not_null(loaded)
	assert_eq(loaded.get_character_items("hero"), [sword])
	assert_eq(loaded.get_stock(NPC_ID), [potion])


func test_panel_take_button_refreshes_list() -> void:
	var inv := Inventory.new(_item_db)
	var sword := inv.create("iron_sword", MerchantPanel.merchant_owner(NPC_ID))
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	watch_signals(panel)
	panel.open_for(_zone.npcs[0], inv, _item_db, "character:7")
	assert_true(panel.is_shown())
	assert_eq(panel.get_title(), "Test Smith - Merchant")
	assert_eq(panel.row_count(), 1)
	var btn := panel.rows_vbox.get_node("Row_%d/TakeButton" % sword) as Button
	assert_not_null(btn)
	btn.pressed.emit()
	assert_eq(inv.owner_of(sword), "character:7")
	assert_eq(panel.row_count(), 0)
	assert_signal_emitted_with_parameters(panel, "item_taken", [sword])
	panel.close_button.pressed.emit()
	assert_false(panel.is_shown())
	await wait_process_frames(1)  # let the queue_free'd rows go


func test_panel_empty_stock_and_many_rows_remain_scrollable() -> void:
	var inv := Inventory.new(_item_db)
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.open_for(_zone.npcs[0], inv, _item_db, "character:7")
	assert_eq(panel.row_count(), 0)
	assert_eq((panel.rows_vbox.get_node("EmptyLabel") as Label).text, MerchantPanel.EMPTY_TEXT)
	var last_uid := 0
	for i in range(30):
		last_uid = inv.create("iron_sword", MerchantPanel.merchant_owner(NPC_ID))
	panel.refresh()
	await wait_process_frames(2)
	var scroll := panel.get_node("VBox/Scroll") as ScrollContainer
	assert_eq(panel.row_count(), 30)
	assert_null(panel.rows_vbox.get_node_or_null("EmptyLabel"))
	assert_eq(scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED)
	assert_true(scroll.follow_focus)
	assert_gt(scroll.get_v_scroll_bar().max_value, scroll.get_v_scroll_bar().page)
	var row := panel.rows_vbox.get_node("Row_%d" % last_uid) as HBoxContainer
	var label := row.get_node("NameLabel") as Label
	assert_eq(label.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	var button := row.get_node("TakeButton") as Button
	button.pressed.emit()
	assert_eq(inv.owner_of(last_uid), "character:7")
	assert_eq(panel.row_count(), 29)


func test_panel_esc_closes() -> void:
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.open_for(_zone.npcs[0], Inventory.new(_item_db), _item_db, "character:1")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	panel._unhandled_input(ev)
	assert_false(panel.is_shown())


func test_npc_view_label_and_position() -> void:
	var root := Node2D.new()
	add_child_autofree(root)
	var views := NpcView.build_all(_zone, root)
	assert_eq(views.size(), 1)
	assert_eq(views[0].label.text, "Test Smith")
	assert_eq(views[0].position, ZoneView.tile_to_world_coords(NPC_TILE))
	assert_eq(NpcView.display_name_for({"id": "bare"}), "bare")


func test_town_figures_keep_names_positions_and_interaction() -> void:
	var zone := Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [1, 2],
		"npcs": [
			{"id": "smith", "kind": "merchant", "name": "Smith", "visual": "town", "tile": [5, 2]},
			{"id": "neighbor", "kind": "resident", "name": "Neighbor", "visual": "town", "tile": [7, 2]},
		],
	})
	assert_true(zone.is_valid(), str(zone.errors))
	var root := Node2D.new()
	add_child_autofree(root)
	var views := NpcView.build_all(zone, root)
	assert_eq(views.size(), 2)
	assert_true(views[0].town_visual)
	assert_true(views[1].town_visual)
	assert_eq(views[0].label.text, "Smith")
	assert_eq(views[1].label.text, "Neighbor")
	assert_eq(views[0].position, ZoneView.tile_to_world_coords(Vector2i(5, 2)))
	assert_eq(views[1].position, ZoneView.tile_to_world_coords(Vector2i(7, 2)))
	_assert_town_figure_bounds(views[0].figure, views[1].figure)
	var sim := WorldSim.new(zone, _registry)
	var player := _player(sim, WorldSim.tile_center(Vector2i(5, 2)))
	var input := PlayerInput.new(player.id, sim, null, _registry)
	add_child_autofree(input)
	var interactions: Array[String] = []
	input.npc_interact.connect(func(id: String) -> void: interactions.append(id))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	assert_null(input.handle_input(click, WorldSim.tile_center(Vector2i(5, 2))))
	assert_eq(interactions.size(), 1)
	assert_eq(interactions[0], "smith")


func test_floor1_merchant_data_selects_town_figures() -> void:
	var paths: Array[String] = ["floor1", "tavi_house"]
	for path: String in paths:
		var zone := Zone.load_files("res://data/zones/floor1/%s.map" % path, "res://data/zones/floor1/%s.json" % path)
		assert_true(zone.is_valid(), str(zone.errors))
		assert_eq(zone.npcs.size(), 1)
		var view := NpcView.new(zone.npcs[0])
		autofree(view)
		assert_true(view.town_visual)
		assert_eq(view.kind, "merchant")
		assert_eq(view.label.text, str(zone.npcs[0]["name"]))


func test_hud_opens_merchant_and_closes_out_of_range() -> void:
	var sim := _sim()
	var p := _player(sim, _center() + Vector2(-_range * 0.5, 0.0))
	var inv := Inventory.new(_item_db)
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.setup(null, sim, p, inv, _item_db, _registry)
	assert_true(hud.open_merchant(NPC_ID))
	assert_true(hud.get_merchant_panel().is_shown())
	assert_false(hud.open_merchant("nobody"))
	p.pos = Vector2(1.5, 1.5)
	hud.update_view()
	assert_false(hud.get_merchant_panel().is_shown(), "walking away closes it")


func test_tavi_hand_in_through_input_and_hud() -> void:
	var zone := Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [1, 2],
		"npcs": [{"id": "floor1_city_merchant", "kind": "merchant", "name": "Tavi", "tile": [NPC_TILE.x, NPC_TILE.y]}],
	})
	var inv := FailingRewardInventory.new(_item_db)
	var state := WorldState.new()
	state.inventory = inv
	var sim := WorldSim.new(zone, _registry, inv, _item_db)
	sim.quest_flags = state.flags
	var p := _player(sim, _center())
	var owner := "character:%d" % p.id
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.setup(null, sim, p, inv, _item_db, _registry)
	var main := MainView.new()
	autofree(main)
	main.hud = hud
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(p.id, sim, null, _registry)
	input.npc_interact.connect(main._on_npc_interact)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	input.handle_input(click, _center())
	var panel := hud.get_merchant_panel()
	assert_true(panel.is_shown())
	panel.quest_button.pressed.emit()
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_true(panel.quest_button.disabled)
	panel.quest_button.pressed.emit()
	assert_eq(inv.items_of(owner).size(), 0)
	var diamond := inv.create("quest_diamond", owner)
	panel.close()
	input.handle_input(click, _center())
	assert_false(panel.quest_button.disabled)
	panel.quest_button.pressed.emit()
	assert_eq(inv.owner_of(diamond), owner)
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_eq(inv.items_of(owner).size(), 1)
	inv.fail_reward = false
	inv.fail_diamond_transfer = true
	panel.quest_button.pressed.emit()
	assert_eq(inv.owner_of(diamond), owner)
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_eq(inv.items_of(owner), [diamond])
	inv.fail_diamond_transfer = false
	panel.quest_button.pressed.emit()
	assert_eq(state.flags.get("diamond_quest"), "completed")
	assert_true(inv.is_consumed(diamond))
	var items := inv.items_of(owner)
	assert_eq(items.size(), 1)
	if items.size() != 1:
		return
	var sword := items[0]
	assert_eq(inv.def_id_of(sword), "ruin_sword")
	assert_true(inv.equip(owner, sword))
	assert_almost_eq(inv.equipped_stats(p.stats, owner).atk, p.stats.atk + 5.0, 0.001)
	panel.close()
	input.handle_input(click, _center())
	assert_false(panel.quest_button.visible)
	panel.quest_button.pressed.emit()
	var restored := WorldState.from_dict(state.to_dict(), _item_db)
	assert_eq(restored.flags.get("diamond_quest"), "completed")
	assert_true(restored.inventory.is_consumed(diamond))
	assert_eq(restored.inventory.items_of(owner), [sword])
	assert_eq(restored.inventory.get_equipped(owner, "weapon"), sword)
	assert_almost_eq(restored.inventory.equipped_stats(p.stats, owner).atk, p.stats.atk + 5.0, 0.001)


func test_tavi_hand_in_after_loading_diamond_held_version_one_save() -> void:
	var zone := Zone.load_from_strings(MAP, {
		"legend": LEGEND,
		"entry": [1, 2],
		"npcs": [{"id": "floor1_city_merchant", "kind": "merchant", "name": "Tavi", "tile": [NPC_TILE.x, NPC_TILE.y]}],
	})
	var saved := WorldState.new()
	saved.inventory = Inventory.new(_item_db)
	saved.flags["diamond_quest"] = "seeking"
	saved.bosses_defeated.append("floor1_ruin_guardian")
	var diamond := saved.inventory.create("quest_diamond", "character:1")
	var serialized := saved.to_dict()
	assert_eq(serialized.get("version"), 1)
	var restored := WorldState.from_dict(serialized, _item_db)
	var sim := WorldSim.new(zone, _registry, restored.inventory, _item_db)
	sim.quest_flags = restored.flags
	var p := _player(sim, _center())
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.setup(null, sim, p, restored.inventory, _item_db, _registry)
	var main := MainView.new()
	autofree(main)
	main.hud = hud
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(p.id, sim, null, _registry)
	input.npc_interact.connect(main._on_npc_interact)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	input.handle_input(click, _center())
	var panel := hud.get_merchant_panel()
	assert_true(panel.is_shown())
	assert_false(panel.quest_button.disabled)
	panel.quest_button.pressed.emit()
	assert_eq(restored.flags.get("diamond_quest"), "completed")
	assert_true(restored.inventory.is_consumed(diamond))
	var items := restored.inventory.items_of("character:1")
	assert_eq(items.size(), 1)
	if items.size() == 1:
		assert_eq(restored.inventory.def_id_of(items[0]), "ruin_sword")
		assert_true(restored.inventory.equip("character:1", items[0]))
		assert_almost_eq(restored.inventory.equipped_stats(p.stats, "character:1").atk, p.stats.atk + 5.0, 0.001)


func test_tavi_quest_save_failure_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	sim.quest_flags = state.flags
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("quest", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "quest"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.quest_commit = main._commit_merchant_quest
	panel.open_for({"id": "floor1_city_merchant"}, state.inventory, _item_db, owner, state.flags)
	store.fail_write = true
	panel.quest_button.pressed.emit()
	assert_false(state.flags.has("diamond_quest"))
	assert_true(panel.quest_label.text.contains("try again"))
	store.fail_write = false
	panel.quest_button.pressed.emit()
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_true(panel.quest_label.text.contains("ruin"))
	var diamond := state.inventory.create("quest_diamond", owner)
	assert_true(main._commit_merchant_quest(owner))
	panel.refresh()
	assert_true(panel.quest_label.text.contains("Hand it over"))
	store.fail_write = true
	panel.quest_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [diamond])
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	assert_true(panel.quest_label.text.contains("try again"))
	var previous: WorldState = store.load_world("quest").get("value")
	assert_eq(previous.flags.get("diamond_quest"), "seeking")
	assert_eq(previous.inventory.items_of("character:char_1"), [diamond])
	store.fail_write = false
	panel.quest_button.pressed.emit()
	assert_true(panel.quest_label.text.contains("Ruin Sword"))
	var saved: WorldState = store.load_world("quest").get("value")
	assert_eq(saved.flags.get("diamond_quest"), "completed")
	assert_true(saved.inventory.is_consumed(diamond))
	var rewards := saved.inventory.items_of("character:char_1")
	assert_eq(rewards.size(), 1)
	if rewards.size() == 1:
		assert_eq(saved.inventory.def_id_of(rewards[0]), "ruin_sword")
	panel.close()
	panel.open_for({"id": "floor1_city_merchant"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.quest_label.text.contains("Ruin Sword"))
	panel.quest_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner).size(), 1)


func test_merchant_click_during_swing_stops_pursuit_after_panel_closes() -> void:
	var sim := _sim()
	var player := _player(sim, _center() + Vector2.LEFT)
	player.speed = 4.0
	var enemy := sim.spawn("enemy", Vector2i(3, 2), 0.0, 1000.0)
	var inv := Inventory.new(_item_db)
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.setup(null, sim, player, inv, _item_db, _registry)
	var main := MainView.new()
	autofree(main)
	main.hud = hud
	var input: PlayerInput = autofree(PlayerInput.new(player.id, sim, null, _registry))
	input.npc_interact.connect(main._on_npc_interact)
	var interactions: Array[String] = []
	input.npc_interact.connect(func(id: String) -> void: interactions.append(id))
	sim.submit(Commands.attack_target(player.id, enemy.id))
	sim.step(sim.tick_length)
	assert_false(player.swing_phase.is_empty())
	assert_true(player.command is Commands.AttackTarget)
	var swing_id := player.swing_id
	var stopped := player.pos
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	assert_null(input.handle_input(click, _center()))
	assert_eq(interactions, [NPC_ID])
	assert_true(hud.get_merchant_panel().is_shown())
	assert_null(player.command)
	assert_true(player.path.is_empty())
	assert_eq(player.path_index, 0)
	assert_eq(player.path_goal, Vector2.INF)
	assert_eq(player.swing_id, swing_id)
	assert_false(player.swing_phase.is_empty())
	for i in range(10):
		sim.step(sim.tick_length)
	assert_eq(player.pos, stopped)
	hud.get_merchant_panel().close()
	assert_false(hud.get_merchant_panel().is_shown())
	enemy.pos = Vector2(2.5, 2.5)
	for i in range(30):
		sim.step(sim.tick_length)
	assert_eq(player.pos, stopped)
	assert_true(player.swing_phase.is_empty())
	assert_null(player.command)
	enemy.pos = Vector2(3.5, 2.5)
	for i in range(50):
		sim.step(sim.tick_length)
	assert_eq(player.pos, stopped)
	assert_null(player.command)
	var starts := 0
	var strikes := 0
	for event: Dictionary in sim.drain_events():
		if event.get("entity") != player.id:
			continue
		if event.get("type") == "swing_start":
			starts += 1
		if event.get("type") == "swing_strike":
			strikes += 1
			assert_eq(event.get("swing_id"), swing_id)
			assert_true(event.get("hit"))
	assert_eq(starts, 1)
	assert_eq(strikes, 1)


func test_overlapping_player_npc_and_enemy_keep_input_priority() -> void:
	var sim := _sim()
	var player := _player(sim, _center())
	var enemy := sim.spawn("enemy", NPC_TILE, 0.0)
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var events: Array[Dictionary] = []
	design.sync_player(player, sim, events, 0.0)
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, _registry)
	watch_signals(input)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	assert_null(input.handle_input(click, _center()))
	assert_signal_emitted_with_parameters(input, "npc_interact", [NPC_ID])
	assert_eq(sim._command_queue.size(), 0)
	input.attack_target_mode = true
	var command := input.handle_input(click, _center())
	assert_true(command is Commands.AttackTarget)
	assert_eq((command as Commands.AttackTarget).target_id, enemy.id)
	assert_eq(sim._command_queue.size(), 1)
	assert_null(input.handle_process(0.1, _center()))
	assert_eq(sim._command_queue.size(), 1)
	assert_eq(player.pos, _center())


func test_out_of_range_overlapping_npc_and_enemy_walks_to_ground() -> void:
	var sim := _sim()
	var player := _player(sim, Vector2(1.5, 1.5))
	sim.spawn("enemy", NPC_TILE, 0.0)
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, _registry)
	watch_signals(input)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	var command := input.handle_input(click, _center())
	assert_signal_not_emitted(input, "npc_interact")
	assert_true(command is Commands.MoveTo)
	assert_eq(sim._command_queue.size(), 1)


func test_tavi_ledger_atomic_quest_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("ledger", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "ledger"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.ledger_commit = main._commit_ledger
	panel.open_for({"id": "floor1_city_merchant"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.ledger_label.text.contains("southern town road"))
	assert_true(panel.quest_button.visible)
	store.fail_write = true
	panel.ledger_button.pressed.emit()
	assert_false(state.flags.has("q03_ledger.state"))
	assert_true(panel.ledger_label.text.contains("try again"))
	store.fail_write = false
	panel.ledger_button.pressed.emit()
	assert_eq(state.flags.get("q03_ledger.state"), "active")
	store.fail_write = true
	assert_false(main._commit_ledger("collect", owner))
	assert_eq(state.inventory.items_of(owner).size(), 0)
	store.fail_write = false
	assert_true(main._commit_ledger("collect", owner))
	var ledger := state.inventory.items_of(owner)[0]
	assert_eq(state.inventory.def_id_of(ledger), "q03_ledger")
	assert_false(main._commit_ledger("collect", owner))
	var saved: WorldState = store.load_world("ledger").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [ledger])
	panel.refresh()
	store.fail_write = true
	panel.ledger_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [ledger])
	assert_eq(state.flags.get("q03_ledger.state"), "active")
	saved = store.load_world("ledger").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [ledger])
	store.fail_write = false
	panel.ledger_button.pressed.emit()
	assert_eq(state.flags.get("q03_ledger.state"), "completed")
	assert_true(state.inventory.is_consumed(ledger))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	panel.ledger_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), rewards)
	saved = store.load_world("ledger").get("value")
	assert_eq(saved.flags.get("q03_ledger.state"), "completed")
	assert_true(saved.inventory.is_consumed(ledger))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)


func test_tavi_ledger_ground_ownership_prevents_replacement() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_ledger.state"] = "active"
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var ledger := state.inventory.create("q03_ledger", "ground:floor1")
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "ledger_ground"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	assert_false(main._commit_ledger("collect", owner))
	assert_true(state.inventory.pickup(ledger, owner))
	assert_eq(state.inventory.items_of(owner), [ledger])


func test_orrin_tool_atomic_quest_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("tool", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "tool"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.tool_commit = main._commit_tool
	panel.open_for({"id": "floor1_smith"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.tool_label.text.contains("paving south and west"))
	assert_false(panel.ledger_button.visible)
	assert_false(state.flags.has("q03_ledger.state"))
	store.fail_write = true
	panel.tool_button.pressed.emit()
	assert_false(state.flags.has("q03_tool.state"))
	assert_true(panel.tool_label.text.contains("try again"))
	store.fail_write = false
	panel.tool_button.pressed.emit()
	assert_eq(state.flags.get("q03_tool.state"), "active")
	store.fail_write = true
	assert_false(main._commit_tool("collect", owner))
	assert_eq(state.inventory.items_of(owner).size(), 0)
	store.fail_write = false
	assert_true(main._commit_tool("collect", owner))
	var tool := state.inventory.items_of(owner)[0]
	assert_eq(state.inventory.def_id_of(tool), "q03_tool")
	assert_false(main._commit_tool("collect", owner))
	var saved: WorldState = store.load_world("tool").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [tool])
	panel.refresh()
	store.fail_write = true
	panel.tool_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [tool])
	assert_eq(state.flags.get("q03_tool.state"), "active")
	saved = store.load_world("tool").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [tool])
	store.fail_write = false
	panel.tool_button.pressed.emit()
	assert_eq(state.flags.get("q03_tool.state"), "completed")
	assert_true(state.inventory.is_consumed(tool))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	panel.tool_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), rewards)
	saved = store.load_world("tool").get("value")
	assert_eq(saved.flags.get("q03_tool.state"), "completed")
	assert_true(saved.inventory.is_consumed(tool))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)


func test_orrin_tool_ground_ownership_prevents_replacement() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_tool.state"] = "active"
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var tool := state.inventory.create("q03_tool", "ground:floor1")
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "tool_ground"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	assert_false(main._commit_tool("collect", owner))
	assert_true(state.inventory.pickup(tool, owner))
	assert_eq(state.inventory.items_of(owner), [tool])


func test_elowen_herb_atomic_quest_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("herb", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "herb"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.herb_commit = main._commit_herb
	panel.open_for({"id": "floor1_apothecary"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.herb_label.text.contains("southwest of the ruin"))
	assert_false(panel.ledger_button.visible)
	assert_false(state.flags.has("q03_ledger.state"))
	store.fail_write = true
	panel.herb_button.pressed.emit()
	assert_false(state.flags.has("q03_herb.state"))
	assert_true(panel.herb_label.text.contains("try again"))
	store.fail_write = false
	panel.herb_button.pressed.emit()
	assert_eq(state.flags.get("q03_herb.state"), "active")
	store.fail_write = true
	assert_false(main._commit_herb("collect", owner))
	assert_eq(state.inventory.items_of(owner).size(), 0)
	store.fail_write = false
	assert_true(main._commit_herb("collect", owner))
	var herb := state.inventory.items_of(owner)[0]
	assert_eq(state.inventory.def_id_of(herb), "q03_herb")
	assert_false(main._commit_herb("collect", owner))
	var saved: WorldState = store.load_world("herb").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [herb])
	panel.refresh()
	store.fail_write = true
	panel.herb_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [herb])
	assert_eq(state.flags.get("q03_herb.state"), "active")
	saved = store.load_world("herb").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [herb])
	store.fail_write = false
	panel.herb_button.pressed.emit()
	assert_eq(state.flags.get("q03_herb.state"), "completed")
	assert_true(state.inventory.is_consumed(herb))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	panel.herb_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), rewards)
	saved = store.load_world("herb").get("value")
	assert_eq(saved.flags.get("q03_herb.state"), "completed")
	assert_true(saved.inventory.is_consumed(herb))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)


func test_elowen_herb_ground_ownership_prevents_replacement() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_herb.state"] = "active"
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var herb := state.inventory.create("q03_herb", "ground:floor1")
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "herb_ground"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	assert_false(main._commit_herb("collect", owner))
	assert_true(state.inventory.pickup(herb, owner))
	assert_eq(state.inventory.items_of(owner), [herb])


func test_neris_marker_atomic_quest_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("marker", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "marker"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.marker_commit = main._commit_marker
	panel.open_for({"id": "floor1_cartographer"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.marker_label.text.contains("southeast of the ruin"))
	assert_false(panel.ledger_button.visible)
	assert_false(state.flags.has("q03_ledger.state"))
	store.fail_write = true
	panel.marker_button.pressed.emit()
	assert_false(state.flags.has("q03_marker.state"))
	assert_true(panel.marker_label.text.contains("try again"))
	store.fail_write = false
	panel.marker_button.pressed.emit()
	assert_eq(state.flags.get("q03_marker.state"), "active")
	store.fail_write = true
	assert_false(main._commit_marker("collect", owner))
	assert_eq(state.inventory.items_of(owner).size(), 0)
	store.fail_write = false
	assert_true(main._commit_marker("collect", owner))
	var marker := state.inventory.items_of(owner)[0]
	assert_eq(state.inventory.def_id_of(marker), "q03_marker")
	assert_false(main._commit_marker("collect", owner))
	var saved: WorldState = store.load_world("marker").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [marker])
	panel.refresh()
	store.fail_write = true
	panel.marker_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [marker])
	assert_eq(state.flags.get("q03_marker.state"), "active")
	saved = store.load_world("marker").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [marker])
	store.fail_write = false
	panel.marker_button.pressed.emit()
	assert_eq(state.flags.get("q03_marker.state"), "completed")
	assert_true(state.inventory.is_consumed(marker))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	panel.marker_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), rewards)
	saved = store.load_world("marker").get("value")
	assert_eq(saved.flags.get("q03_marker.state"), "completed")
	assert_true(saved.inventory.is_consumed(marker))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)


func test_neris_marker_ground_ownership_prevents_replacement() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_marker.state"] = "active"
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var marker := state.inventory.create("q03_marker", "ground:floor1")
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "marker_ground"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	assert_false(main._commit_marker("collect", owner))
	assert_true(state.inventory.pickup(marker, owner))
	assert_eq(state.inventory.items_of(owner), [marker])


func test_watchkeeper_slime_quest_atomic_progress_and_reward() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("slime", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "slime"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	sim.quest_flags = state.flags
	sim.slime_defeat_commit = main._commit_slime_quest
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.slime_commit = main._commit_slime_quest
	panel.bat_commit = main._commit_bat_quest
	panel.open_for({"id": "floor1_watchkeeper"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.slime_label.text.contains("0/3"))
	assert_false(panel.quest_button.visible)
	panel.bat_button.pressed.emit()
	assert_eq(state.flags.get("q13_bat.state"), "active")
	assert_true(panel.slime_button.visible)
	var before := sim.spawn_enemy("bog_slime", Vector2i(2, 2))
	sim.apply_damage(player.id, before, 1000.0)
	assert_false(state.flags.has("q12_slime.count"))
	store.fail_write = true
	panel.slime_button.pressed.emit()
	assert_false(state.flags.has("q12_slime.state"))
	assert_true(panel.slime_label.text.contains("try again"))
	store.fail_write = false
	panel.slime_button.pressed.emit()
	assert_eq(state.flags.get("q12_slime.state"), "active")
	var other := sim.spawn_enemy("ash_stalker", Vector2i(2, 2))
	sim.apply_damage(player.id, other, 1000.0)
	var slime := sim.spawn_enemy("bog_slime", Vector2i(2, 2))
	sim.apply_damage(other.id, slime, 1000.0)
	assert_eq(state.flags.get("q12_slime.count"), 0)
	var despawned := sim.spawn_enemy("bog_slime", Vector2i(2, 2))
	sim._entity_chunks[despawned.id] = "old_chunk"
	sim._drop_chunk_entities("old_chunk")
	assert_eq(state.flags.get("q12_slime.count"), 0)
	var first := sim.spawn_enemy("bog_slime", Vector2i(2, 2))
	store.fail_write = true
	sim.apply_damage(player.id, first, 1000.0)
	assert_false(first.dead)
	assert_eq(state.flags.get("q12_slime.count"), 0)
	var saved: WorldState = store.load_world("slime").get("value")
	assert_eq(saved.flags.get("q12_slime.count"), 0)
	store.fail_write = false
	var rng := RandomNumberGenerator.new()
	var drop_seed := 0
	for seed_value in range(512):
		rng.seed = seed_value
		if rng.randf() < 0.15:
			drop_seed = seed_value
			break
	rng.seed = drop_seed
	sim.rng = rng
	sim.apply_damage(player.id, first, 1000.0)
	sim.apply_damage(player.id, first, 1000.0)
	assert_eq(state.flags.get("q12_slime.count"), 1)
	var drops := state.inventory.items_of("ground:floor1")
	assert_eq(drops.size(), 1)
	if not drops.is_empty():
		assert_eq(state.inventory.def_id_of(drops[0]), "trail_vest")
	for i in range(3):
		var next := sim.spawn_enemy("bog_slime", Vector2i(2, 2))
		sim.apply_damage(player.id, next, 1000.0)
	assert_eq(state.flags.get("q12_slime.count"), 3)
	saved = store.load_world("slime").get("value")
	assert_eq(saved.flags.get("q12_slime.count"), 3)
	panel.refresh()
	assert_false(panel.slime_button.disabled)
	store.fail_write = true
	panel.slime_button.pressed.emit()
	assert_eq(state.flags.get("q12_slime.state"), "active")
	assert_eq(state.inventory.items_of(owner).size(), 0)
	store.fail_write = false
	panel.slime_button.pressed.emit()
	assert_eq(state.flags.get("q12_slime.state"), "completed")
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	assert_false(main._commit_slime_quest("hand_in", owner))
	saved = store.load_world("slime").get("value")
	assert_eq(saved.flags.get("q12_slime.state"), "completed")
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)


func test_watchkeeper_bat_quest_atomic_progress_and_reward() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("bat", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "bat"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	sim.quest_flags = state.flags
	sim.bat_defeat_commit = main._commit_bat_quest
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.bat_commit = main._commit_bat_quest
	panel.slime_commit = main._commit_slime_quest
	sim.slime_defeat_commit = main._commit_slime_quest
	panel.open_for({"id": "floor1_watchkeeper"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.bat_label.text.contains("0/3"))
	assert_false(panel.quest_button.visible)
	assert_true(panel.slime_button.visible)
	assert_true(panel.bat_button.visible)
	panel.slime_button.pressed.emit()
	assert_eq(state.flags.get("q12_slime.state"), "active")
	var before := sim.spawn_enemy("cinder_bat", Vector2i(2, 2))
	sim.apply_damage(player.id, before, 1000.0)
	assert_false(state.flags.has("q13_bat.count"))
	store.fail_write = true
	panel.bat_button.pressed.emit()
	assert_false(state.flags.has("q13_bat.state"))
	assert_true(panel.bat_label.text.contains("try again"))
	store.fail_write = false
	panel.bat_button.pressed.emit()
	assert_eq(state.flags.get("q13_bat.state"), "active")
	var other := sim.spawn_enemy("ash_stalker", Vector2i(2, 2))
	sim.apply_damage(player.id, other, 1000.0)
	var bat := sim.spawn_enemy("cinder_bat", Vector2i(2, 2))
	sim.apply_damage(other.id, bat, 1000.0)
	assert_eq(state.flags.get("q13_bat.count"), 0)
	var despawned := sim.spawn_enemy("cinder_bat", Vector2i(2, 2))
	sim._entity_chunks[despawned.id] = "old_chunk"
	sim._drop_chunk_entities("old_chunk")
	assert_eq(state.flags.get("q13_bat.count"), 0)
	var first := sim.spawn_enemy("cinder_bat", Vector2i(2, 2))
	store.fail_write = true
	sim.apply_damage(player.id, first, 1000.0)
	assert_false(first.dead)
	assert_eq(state.flags.get("q13_bat.count"), 0)
	var saved: WorldState = store.load_world("bat").get("value")
	assert_eq(saved.flags.get("q13_bat.count"), 0)
	store.fail_write = false
	sim.apply_damage(player.id, first, 1000.0)
	sim.apply_damage(player.id, first, 1000.0)
	assert_eq(state.flags.get("q13_bat.count"), 1)
	for i in range(3):
		var next := sim.spawn_enemy("cinder_bat", Vector2i(2, 2))
		sim.apply_damage(player.id, next, 1000.0)
	assert_eq(state.flags.get("q13_bat.count"), 3)
	saved = store.load_world("bat").get("value")
	assert_eq(saved.flags.get("q13_bat.count"), 3)
	panel.refresh()
	assert_false(panel.bat_button.disabled)
	store.fail_write = true
	panel.bat_button.pressed.emit()
	assert_eq(state.flags.get("q13_bat.state"), "active")
	assert_eq(state.inventory.items_of(owner).size(), 0)
	store.fail_write = false
	panel.bat_button.pressed.emit()
	assert_eq(state.flags.get("q13_bat.state"), "completed")
	assert_eq(state.flags.get("q12_slime.state"), "active")
	assert_eq(state.flags.get("q12_slime.count"), 0)
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	assert_false(main._commit_bat_quest("hand_in", owner))
	saved = store.load_world("bat").get("value")
	assert_eq(saved.flags.get("q13_bat.state"), "completed")
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)


func test_tavi_note_delivery_atomic_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("note", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "note"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.note_commit = main._commit_tavi_note
	panel.open_for({"id": "floor1_city_merchant"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.quest_button.visible)
	assert_true(panel.ledger_button.visible)
	assert_true(panel.note_label.text.contains("Orrin"))
	store.fail_write = true
	panel.note_button.pressed.emit()
	assert_false(state.flags.has("q03_tavi_note.state"))
	assert_eq(state.inventory.items_of(owner), [])
	assert_true(panel.note_label.text.contains("try again"))
	store.fail_write = false
	panel.note_button.pressed.emit()
	assert_eq(state.flags.get("q03_tavi_note.state"), "active")
	var note: int = state.inventory.items_of(owner)[0]
	assert_eq(state.inventory.def_id_of(note), "q03_tavi_note")
	var saved: WorldState = store.load_world("note").get("value")
	assert_eq(saved.flags.get("q03_tavi_note.state"), "active")
	assert_eq(saved.inventory.items_of("character:char_1"), [note])
	assert_false(main._commit_tavi_note("accept", owner))
	assert_false(main._commit_tavi_note("hand_in", "character:999"))
	panel.open_for({"id": "floor1_smith"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.tool_button.visible)
	assert_true(panel.note_button.visible)
	store.fail_write = true
	panel.note_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [note])
	assert_eq(state.flags.get("q03_tavi_note.state"), "active")
	saved = store.load_world("note").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [note])
	store.fail_write = false
	panel.note_button.pressed.emit()
	assert_eq(state.flags.get("q03_tavi_note.state"), "completed")
	assert_true(state.inventory.is_consumed(note))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	assert_false(main._commit_tavi_note("hand_in", owner))
	saved = store.load_world("note").get("value")
	assert_true(saved.inventory.is_consumed(note))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)
	assert_eq(saved.flags.get("q03_tavi_note.state"), "completed")


func test_tavi_note_ground_and_recovery_prevent_replacement() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var note := state.inventory.create("q03_tavi_note", "ground:floor1")
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "note_ground"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	assert_false(main._commit_tavi_note("accept", owner))
	assert_true(state.inventory.pickup(note, owner))
	assert_false(main._commit_tavi_note("accept", owner))
	assert_true(state.inventory.transfer(note, "merchant:floor1_city_merchant"))
	assert_false(main._commit_tavi_note("accept", owner))
	assert_eq(state.inventory.items_of("merchant:floor1_city_merchant"), [note])


func test_supply_request_delivery_atomic_and_retry() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("supply", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "supply"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	add_child_autofree(panel)
	panel.supply_commit = main._commit_supply_request
	panel.quest_commit = main._commit_merchant_quest
	panel.open_for({"id": "floor1_apothecary"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.herb_button.visible)
	assert_true(panel.supply_label.text.contains("Tavi"))
	store.fail_write = true
	panel.supply_button.pressed.emit()
	assert_false(state.flags.has("q03_supply_request.state"))
	assert_eq(state.inventory.items_of(owner), [])
	assert_true(panel.supply_label.text.contains("try again"))
	store.fail_write = false
	panel.supply_button.pressed.emit()
	assert_eq(state.flags.get("q03_supply_request.state"), "active")
	var request: int = state.inventory.items_of(owner)[0]
	assert_eq(state.inventory.def_id_of(request), "q03_supply_request")
	var saved: WorldState = store.load_world("supply").get("value")
	assert_eq(saved.flags.get("q03_supply_request.state"), "active")
	assert_eq(saved.inventory.items_of("character:char_1"), [request])
	assert_false(main._commit_supply_request("accept", owner))
	assert_false(main._commit_supply_request("hand_in", "character:999"))
	panel.open_for({"id": "floor1_city_merchant"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.quest_button.visible)
	assert_true(panel.ledger_button.visible)
	assert_true(panel.note_button.visible)
	assert_true(panel.supply_button.visible)
	store.fail_write = true
	panel.supply_button.pressed.emit()
	assert_eq(state.inventory.items_of(owner), [request])
	assert_eq(state.flags.get("q03_supply_request.state"), "active")
	saved = store.load_world("supply").get("value")
	assert_eq(saved.inventory.items_of("character:char_1"), [request])
	store.fail_write = false
	panel.supply_button.pressed.emit()
	assert_eq(state.flags.get("q03_supply_request.state"), "completed")
	assert_true(state.inventory.is_consumed(request))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	assert_false(main._commit_supply_request("hand_in", owner))
	assert_eq(state.flags.get("diamond_quest", "not_started"), "not_started")
	panel.quest_button.pressed.emit()
	assert_eq(state.flags.get("diamond_quest"), "seeking")
	saved = store.load_world("supply").get("value")
	assert_true(saved.inventory.is_consumed(request))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)
	assert_eq(saved.flags.get("q03_supply_request.state"), "completed")


func test_supply_request_ground_and_recovery_prevent_replacement() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var request := state.inventory.create("q03_supply_request", "ground:floor1")
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "supply_ground"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	assert_false(main._commit_supply_request("accept", owner))
	assert_true(state.inventory.pickup(request, owner))
	assert_false(main._commit_supply_request("accept", owner))
	assert_true(state.inventory.transfer(request, "merchant:floor1_city_merchant"))
	assert_false(main._commit_supply_request("accept", owner))
	assert_eq(state.inventory.items_of("merchant:floor1_city_merchant"), [request])


func test_field_tonic_bundle_claim_failure_retry_and_reload() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_herb.state"] = "completed"
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("tonic", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "tonic"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	main.character_state.name = "Hero"
	var panel := MerchantPanel.new()
	autofree(panel)
	watch_signals(panel)
	panel.field_tonic_commit = main._claim_field_tonic
	panel.open_for({"id": "floor1_apothecary"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.field_tonic_button.visible)
	assert_true(panel.field_tonic_button.text.contains("2"))
	store.fail_write = true
	panel._on_field_tonic_pressed()
	assert_signal_not_emitted(panel, "items_acquired")
	assert_true(panel.field_tonic_label.text.contains("Could not save"))
	assert_false(state.flags.has("i14_field_tonic.claimed"))
	assert_eq(state.inventory.items_of(owner).size(), 0)
	var saved: WorldState = store.load_world("tonic").get("value")
	assert_false(saved.flags.has("i14_field_tonic.claimed"))
	assert_eq(saved.inventory.items_of("character:char_1").size(), 0)
	store.fail_write = false
	panel._on_field_tonic_pressed()
	assert_signal_emitted(panel, "items_acquired")
	assert_eq(get_signal_parameters(panel, "items_acquired")[0], ["field_tonic", "field_tonic"])
	assert_true(state.flags.get("i14_field_tonic.claimed", false))
	assert_true(panel.field_tonic_label.text.contains("Completed"))
	assert_false(panel.field_tonic_button.visible)
	panel._on_field_tonic_pressed()
	var items := state.inventory.items_of(owner)
	assert_eq(items.size(), 2)
	for uid: int in items:
		assert_eq(state.inventory.def_id_of(uid), "field_tonic")
	saved = store.load_world("tonic").get("value")
	assert_true(saved.flags.get("i14_field_tonic.claimed", false))
	assert_eq(saved.flags.get("q03_herb.state"), "completed")
	assert_eq(saved.inventory.items_of("character:char_1"), items)
	assert_false(main._claim_field_tonic(owner))
	player.hp = 20.0
	assert_eq(main._use_field_tonic(items[0], 0.0), "used")
	assert_eq(main._use_field_tonic(items[0], 0.0), "failed")
	assert_eq(player.hp, 35.0)
	saved = store.load_world("tonic").get("value")
	assert_true(saved.inventory.is_consumed(items[0]))
	assert_eq(saved.inventory.items_of("character:char_1"), [items[1]])
	var saved_character: CharacterState = store.load_character("tonic", "char_1").get("value")
	assert_eq(saved_character.hp, 35.0)
	saved.flags["unrelated"] = true
	saved_character.hp = 30.0
	assert_true(store.save_world("tonic", saved).get("ok", false))
	assert_true(store.save_character("tonic", saved_character).get("ok", false))
	var reloaded_world: WorldState = store.load_world("tonic").get("value")
	var reloaded_character: CharacterState = store.load_character("tonic", "char_1").get("value")
	assert_true(reloaded_world.flags.get("unrelated", false))
	assert_true(reloaded_world.inventory.is_consumed(items[0]))
	assert_eq(reloaded_character.hp, 30.0)


func test_field_tonic_use_save_failures_and_recovery() -> void:
	for failure: String in ["item_use.json", "char_1.json", "world.json", ""]:
		var slot := "tonic_" + (failure.get_basename() if not failure.is_empty() else "success")
		var state := WorldState.new()
		state.inventory = Inventory.new(_item_db)
		var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
		var player := _player(sim, _center())
		player.hp = 20.0
		var owner := "character:%d" % player.id
		var uid := state.inventory.create("field_tonic", owner)
		var store := FailingItemUseStore.new(TEST_ROOT, _item_db)
		var main := MainView.new()
		autofree(main)
		main.world_state = state
		main.inventory = state.inventory
		main.item_db = _item_db
		main.player = player
		main.save_store = store
		main.save_slot = slot
		main.character_state = CharacterState.new()
		main.character_state.id = "char_1"
		main.character_state.name = "Hero"
		var hud := HUD.new()
		autofree(hud)
		hud.setup(null, sim, player, state.inventory, _item_db, _registry)
		hud.field_tonic_use = main._use_field_tonic
		main.hud = hud
		hud.open_inventory()
		assert_true(main.save_now().get("ok", false))
		store.fail_target = failure
		hud._on_inventory_item_activated(uid)
		if failure == "item_use.json":
			assert_string_contains(hud.inventory_feedback.text, "Could not use")
			assert_eq(player.hp, 20.0)
			assert_false(state.inventory.is_consumed(uid))
			assert_eq(state.inventory.owner_of(uid), owner)
		else:
			if failure.is_empty():
				assert_eq(hud.inventory_feedback.text, "")
			else:
				assert_string_contains(hud.inventory_feedback.text, "Item used")
				assert_string_contains(hud.inventory_feedback.text, "recovery")
				assert_false(hud.inventory_feedback.text.contains("try again"))
			assert_eq(player.hp, 35.0)
			assert_true(state.inventory.is_consumed(uid))
			assert_eq(main._use_field_tonic(uid, 100.0), "failed")
			assert_eq(player.hp, 35.0)
			if not failure.is_empty():
				var journal := store._read_json_file(store.get_slot_dir(slot).path_join("item_use.json"))
				assert_true(journal.get("ok", false))
				assert_eq(int(journal.get("value", {}).get("version", -1)), SaveStore.SAVE_VERSION)
				assert_false(store.load_world(slot).get("ok", true))
				assert_false(store.save_character(slot, main.character_state).get("ok", true))
		var reloaded := SaveStore.new(TEST_ROOT, _item_db)
		var saved_world: WorldState = reloaded.load_world(slot).get("value")
		var saved_character: CharacterState = reloaded.load_character(slot, "char_1").get("value")
		var committed := failure != "item_use.json"
		assert_eq(saved_world.inventory.is_consumed(uid), committed)
		assert_eq(saved_character.hp, 35.0 if committed else 20.0)
		assert_true(reloaded.load_world(slot).get("ok", false))
		assert_eq(reloaded.load_character(slot, "char_1").get("value").hp, saved_character.hp)
		assert_false(FileAccess.file_exists(reloaded.get_slot_dir(slot).path_join("item_use.json")))
		saved_character.hp = 25.0
		saved_world.flags["unrelated"] = true
		assert_true(reloaded.save_character(slot, saved_character).get("ok", false))
		assert_true(reloaded.save_world(slot, saved_world).get("ok", false))
		assert_eq(reloaded.load_character(slot, "char_1").get("value").hp, 25.0)
		assert_true(reloaded.load_world(slot).get("value").flags.get("unrelated", false))


func test_wardens_edge_requires_recorded_defeat() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = FailingQuestStore.new(TEST_ROOT, _item_db)
	main.save_slot = "warden_locked"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.wardens_edge_commit = main._claim_wardens_edge
	panel.open_for({"id": "floor1_watchkeeper"}, state.inventory, _item_db, owner, state.flags, state.bosses_defeated)
	assert_true(panel.wardens_edge_label.text.contains("Defeat the Thornback Warden"))
	assert_false(panel.wardens_edge_button.visible)
	assert_false(main._claim_wardens_edge(owner))
	assert_true(state.inventory.items_of(owner).is_empty())
	assert_false(state.flags.has("i11_wardens_edge.claimed"))
	panel.open_for({"id": "floor1_smith"}, state.inventory, _item_db, owner, state.flags, state.bosses_defeated)
	assert_false(panel.wardens_edge_label.visible)


func test_wardens_edge_legacy_claim_failure_retry_and_reload() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_tool.state"] = "completed"
	state.bosses_defeated.append("floor1_warden")
	state = WorldState.from_dict(state.to_dict(), _item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var existing := state.inventory.create("iron_sword", owner)
	assert_true(state.inventory.equip(owner, existing))
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "warden"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	main.character_state.name = "Hero"
	assert_true(main._commit_merchant_quest(owner))
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.wardens_edge_commit = main._claim_wardens_edge
	panel.open_for({"id": "floor1_watchkeeper"}, state.inventory, _item_db, owner, state.flags, state.bosses_defeated)
	assert_true(panel.wardens_edge_button.visible)
	assert_eq(panel.wardens_edge_button.text, "Claim Warden's Edge")
	store.fail_write = true
	panel._on_wardens_edge_pressed()
	assert_true(panel.wardens_edge_label.text.contains("Could not save"))
	assert_false(state.flags.has("i11_wardens_edge.claimed"))
	assert_eq(state.inventory.items_of(owner), [existing])
	var saved: WorldState = store.load_world("warden").get("value")
	assert_false(saved.flags.has("i11_wardens_edge.claimed"))
	assert_eq(saved.inventory.items_of("character:char_1"), [existing])
	store.fail_write = false
	panel._on_wardens_edge_pressed()
	assert_true(state.flags.get("i11_wardens_edge.claimed", false))
	assert_eq(state.flags.get("q03_tool.state"), "completed")
	assert_true(panel.wardens_edge_label.text.contains("Completed"))
	assert_false(panel.wardens_edge_button.visible)
	panel._on_wardens_edge_pressed()
	var items := state.inventory.items_of(owner)
	assert_eq(items.size(), 2)
	var sword: int = items[1]
	assert_eq(state.inventory.def_id_of(sword), "wardens_edge")
	assert_true(state.inventory.equip(owner, sword))
	assert_eq(state.inventory.equipped_stats(player.stats, owner).weapon_damage, 9.0)
	assert_true(main._commit_merchant_quest(owner))
	saved = store.load_world("warden").get("value")
	assert_eq(saved.inventory.get_equipped("character:char_1", "weapon"), sword)
	assert_eq(saved.inventory.items_of("character:char_1"), items)
	assert_true(saved.bosses_defeated.has("floor1_warden"))
	assert_eq(saved.inventory.equipped_stats(player.stats, "character:char_1").weapon_damage, 9.0)
	main.world_state = saved
	main.inventory = saved.inventory
	assert_false(main._claim_wardens_edge(owner))
	assert_eq(saved.inventory.items_of("character:char_1"), items)


func test_training_sword_legacy_claim_failure_retry_and_reload() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_tool.state"] = "completed"
	state = WorldState.from_dict(state.to_dict(), _item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var existing := state.inventory.create("iron_sword", owner)
	assert_true(state.inventory.equip(owner, existing))
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "training"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	main.character_state.name = "Hero"
	assert_true(main._commit_merchant_quest(owner))
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.training_sword_commit = main._claim_training_sword
	panel.open_for({"id": "floor1_smith"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.training_sword_button.visible)
	assert_eq(panel.training_sword_button.text, "Claim Training Sword")
	store.fail_write = true
	panel._on_training_sword_pressed()
	assert_true(panel.training_sword_label.text.contains("Could not save"))
	assert_false(state.flags.has("i09_training_sword.claimed"))
	assert_eq(state.inventory.items_of(owner), [existing])
	var saved: WorldState = store.load_world("training").get("value")
	assert_false(saved.flags.has("i09_training_sword.claimed"))
	assert_eq(saved.inventory.items_of("character:char_1"), [existing])
	store.fail_write = false
	panel._on_training_sword_pressed()
	assert_true(state.flags.get("i09_training_sword.claimed", false))
	assert_eq(state.flags.get("q03_tool.state"), "completed")
	assert_true(panel.training_sword_label.text.contains("Completed"))
	assert_false(panel.training_sword_button.visible)
	panel._on_training_sword_pressed()
	var items := state.inventory.items_of(owner)
	assert_eq(items.size(), 2)
	var sword: int = items[1]
	assert_eq(state.inventory.def_id_of(sword), "training_sword")
	assert_true(state.inventory.equip(owner, sword))
	assert_eq(state.inventory.equipped_stats(player.stats, owner).weapon_damage, 6.0)
	assert_true(main._commit_merchant_quest(owner))
	saved = store.load_world("training").get("value")
	assert_eq(saved.inventory.get_equipped("character:char_1", "weapon"), sword)
	assert_eq(saved.inventory.items_of("character:char_1"), items)
	assert_eq(saved.inventory.equipped_stats(player.stats, "character:char_1").weapon_damage, 6.0)
	main.world_state = saved
	main.inventory = saved.inventory
	assert_false(main._claim_training_sword(owner))
	assert_eq(saved.inventory.items_of("character:char_1"), items)


func test_reinforced_vest_legacy_claim_failure_retry_and_reload() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	state.flags["q03_tool.state"] = "completed"
	state = WorldState.from_dict(state.to_dict(), _item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var existing := state.inventory.create("iron_sword", owner)
	assert_true(state.inventory.equip(owner, existing))
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "training"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	main.character_state.name = "Hero"
	assert_true(main._commit_merchant_quest(owner))
	var panel := MerchantPanel.new()
	autofree(panel)
	panel.reinforced_vest_commit = main._claim_reinforced_vest
	panel.open_for({"id": "floor1_city_merchant"}, state.inventory, _item_db, owner, state.flags)
	assert_true(panel.reinforced_vest_button.visible)
	assert_eq(panel.reinforced_vest_button.text, "Claim Reinforced Vest")
	store.fail_write = true
	panel._on_reinforced_vest_pressed()
	assert_true(panel.reinforced_vest_label.text.contains("Could not save"))
	assert_false(state.flags.has("i12_reinforced_vest.claimed"))
	assert_eq(state.inventory.items_of(owner), [existing])
	var saved: WorldState = store.load_world("training").get("value")
	assert_false(saved.flags.has("i12_reinforced_vest.claimed"))
	assert_eq(saved.inventory.items_of("character:char_1"), [existing])
	store.fail_write = false
	panel._on_reinforced_vest_pressed()
	assert_true(state.flags.get("i12_reinforced_vest.claimed", false))
	assert_eq(state.flags.get("q03_tool.state"), "completed")
	assert_true(panel.reinforced_vest_label.text.contains("Completed"))
	assert_false(panel.reinforced_vest_button.visible)
	panel._on_reinforced_vest_pressed()
	var items := state.inventory.items_of(owner)
	assert_eq(items.size(), 2)
	var sword: int = items[1]
	assert_eq(state.inventory.def_id_of(sword), "reinforced_vest")
	assert_true(state.inventory.equip(owner, sword))
	assert_eq(state.inventory.equipped_stats(player.stats, owner).max_hp, player.stats.max_hp + 15.0)
	assert_true(main._commit_merchant_quest(owner))
	saved = store.load_world("training").get("value")
	assert_eq(saved.inventory.get_equipped("character:char_1", "armor"), sword)
	assert_eq(saved.inventory.items_of("character:char_1"), items)
	assert_eq(saved.inventory.equipped_stats(player.stats, "character:char_1").defense, player.stats.defense + 2.0)
	main.world_state = saved
	main.inventory = saved.inventory
	assert_false(main._claim_reinforced_vest(owner))
	assert_eq(saved.inventory.items_of("character:char_1"), items)


func test_supply_cache_atomic_claim_failure_retry_and_death() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	assert_true(store.save_world("cache", state).get("ok", false))
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "cache"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	main.character_state.name = "Hero"
	assert_false(main._claim_supply_cache("character:999"))
	player.dead = true
	assert_false(main._claim_supply_cache(owner))
	player.dead = false
	store.fail_write = true
	assert_false(main._claim_supply_cache(owner))
	assert_false(state.flags.has("q17_supply_cache.claimed"))
	assert_eq(state.inventory.items_of(owner).size(), 0)
	var saved: WorldState = store.load_world("cache").get("value")
	assert_false(saved.flags.has("q17_supply_cache.claimed"))
	assert_eq(saved.inventory.items_of("character:char_1").size(), 0)
	store.fail_write = false
	assert_true(main._claim_supply_cache(owner))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 1)
	assert_eq(state.inventory.def_id_of(rewards[0]), "healing_draught")
	assert_false(main._claim_supply_cache(owner))
	saved = store.load_world("cache").get("value")
	assert_true(saved.flags.get("q17_supply_cache.claimed", false))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)
	assert_true(Lifecycle.on_player_death(saved, main.character_state, "trap", "2026-01-01", store, "cache").get("ok", false))
	var after_death: WorldState = store.load_world("cache").get("value")
	assert_true(after_death.flags.get("q17_supply_cache.claimed", false))
	assert_eq(after_death.inventory.owner_of(rewards[0]), "merchant:floor1_smith")
	main.world_state = after_death
	main.inventory = after_death.inventory
	assert_false(main._claim_supply_cache(owner))
	assert_eq(after_death.inventory.items_of("merchant:floor1_smith"), rewards)
	assert_eq(after_death.inventory.to_dict()["items"].size(), 1)


func test_ruin_cache_claim_is_independent_and_atomic_after_death() -> void:
	var state := WorldState.new()
	state.inventory = Inventory.new(_item_db)
	var sim := WorldSim.new(_zone, _registry, state.inventory, _item_db)
	var player := _player(sim, _center())
	var owner := "character:%d" % player.id
	var store := FailingQuestStore.new(TEST_ROOT, _item_db)
	var main := MainView.new()
	autofree(main)
	main.world_state = state
	main.inventory = state.inventory
	main.item_db = _item_db
	main.player = player
	main.save_store = store
	main.save_slot = "ruin_cache"
	main.character_state = CharacterState.new()
	main.character_state.id = "char_1"
	main.character_state.name = "Hero"
	assert_true(main._claim_supply_cache(owner))
	var before := state.inventory.to_dict()
	var flag := "q18_ruin_cache.claimed"
	assert_false(main._claim_supply_cache("character:999", flag))
	player.dead = true
	assert_false(main._claim_supply_cache(owner, flag))
	player.dead = false
	store.fail_write = true
	assert_false(main._claim_supply_cache(owner, flag))
	assert_eq(state.inventory.to_dict(), before)
	assert_false(state.flags.has(flag))
	var saved: WorldState = store.load_world("ruin_cache").get("value")
	assert_false(saved.flags.has(flag))
	assert_true(saved.flags.get("q17_supply_cache.claimed", false))
	assert_eq(saved.inventory.items_of("character:char_1").size(), 1)
	store.fail_write = false
	assert_true(main._claim_supply_cache(owner, flag))
	assert_false(main._claim_supply_cache(owner, flag))
	var rewards := state.inventory.items_of(owner)
	assert_eq(rewards.size(), 2)
	saved = store.load_world("ruin_cache").get("value")
	assert_true(saved.flags.get(flag, false))
	assert_eq(saved.inventory.items_of("character:char_1"), rewards)
	assert_true(Lifecycle.on_player_death(saved, main.character_state, "trap", "2026-01-01", store, "ruin_cache").get("ok", false))
	var after_death: WorldState = store.load_world("ruin_cache").get("value")
	assert_true(after_death.flags.get(flag, false))
	assert_eq(after_death.inventory.items_of("merchant:floor1_smith"), rewards)
	main.world_state = after_death
	main.inventory = after_death.inventory
	assert_false(main._claim_supply_cache(owner, flag))
	assert_eq(after_death.inventory.to_dict()["items"].size(), 2)


func test_authored_npc_identities_use_profession_figures_at_two_tile_range() -> void:
	var fixtures: Dictionary[String, Array] = {
		"tavi_house": ["floor1_city_merchant", "Merchant Tavi", "tavi"],
		"orrin_workshop": ["floor1_smith", "Smith Orrin", "orrin"],
		"apothecary_house": ["floor1_apothecary", "Apothecary Elowen", "elowen"],
		"watchkeeper_house": ["floor1_watchkeeper", "Watchkeeper Mara", "mara"],
		"cartographer_house": ["floor1_cartographer", "Cartographer Neris", "neris"],
		"floor1": ["floor1_smith", "Smith Orrin", "orrin"],
	}
	assert_eq(_range, 2.0)
	for stem: String in fixtures:
		var expected: Array = fixtures[stem]
		var path := "res://data/zones/floor1/".path_join(stem)
		var zone := Zone.load_files(path + ".map", path + ".json")
		assert_true(zone.is_valid(), stem)
		assert_eq(zone.npcs.size(), 1, stem)
		if zone.npcs.size() != 1:
			continue
		var view := NpcView.new(zone.npcs[0])
		autofree(view)
		assert_eq(view.npc_id, expected[0], stem)
		assert_eq(view.label.text, expected[1], stem)
		assert_eq(view.figure.resource_path, "res://assets/characters/npc/%s.png" % expected[2])
		assert_eq(NpcView.figure_for(view.npc_id, "resident"), view.figure)
		var sim := WorldSim.new(zone, _registry)
		var player := sim.spawn("player", zone.entry, 0.0)
		var center := WorldSim.tile_center(view.tile)
		player.pos = center + Vector2(2.0, 0.0)
		assert_true(sim.npc_in_range(player.id, view.npc_id), stem)
		player.pos = center + Vector2(2.01, 0.0)
		assert_false(sim.npc_in_range(player.id, view.npc_id), stem)


func test_fallback_figures_keep_town_and_field_names_and_tiles() -> void:
	var kinds: Dictionary[String, Texture2D] = {
		"merchant": NpcView.MERCHANT_FIGURE,
		"resident": NpcView.RESIDENT_FIGURE,
		"": NpcView.RESIDENT_FIGURE,
	}
	assert_ne(NpcView.MERCHANT_FIGURE, NpcView.RESIDENT_FIGURE)
	var zone_view := ZoneView.new()
	autofree(zone_view)
	zone_view.tile_px = 48
	for visual: String in ["town", ""]:
		for kind: String in kinds:
			var fixture: Dictionary = {
				"id": "unknown_npc", "kind": kind, "name": "  A Name With Many Letters  ",
				"tile": Vector2i(3, 2), "visual": visual,
			}
			var view := NpcView.new(fixture)
			autofree(view)
			view.place(zone_view)
			assert_eq(view.town_visual, visual == "town")
			assert_eq(view.figure, kinds[kind])
			assert_eq(view.label.text, "A Name With Many Letters")
			assert_eq(view.position, Vector2(168, 120))
			assert_eq(view.label.position.y, NpcView.LABEL_Y)
			assert_gte(view.label.size.x, view.label.get_combined_minimum_size().x)


func test_idle_figure_sources_have_distinct_footed_pixel_silhouettes() -> void:
	var bounds: Dictionary[String, Rect2i] = {
		"tavi": Rect2i(34, 27, 59, 93),
		"orrin": Rect2i(13, 32, 83, 88),
		"elowen": Rect2i(27, 29, 62, 91),
		"mara": Rect2i(36, 24, 72, 96),
		"neris": Rect2i(26, 27, 66, 93),
		"merchant": Rect2i(33, 29, 59, 91),
		"resident": Rect2i(35, 32, 56, 88),
	}
	var silhouettes: Array[PackedByteArray] = []
	for figure_name: String in bounds:
		var path := "res://assets/characters/npc/%s.png" % figure_name
		var texture: Texture2D = load(path)
		assert_not_null(texture, path)
		assert_eq(texture.get_size(), Vector2(128, 128), path)
		var source := Image.new()
		var error := source.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
		assert_eq(error, OK, path)
		if error != OK:
			continue
		assert_eq(source.get_size(), Vector2i(128, 128), path)
		var used := source.get_used_rect()
		assert_eq(used, bounds[figure_name], path)
		assert_eq(used.end.y, 120, path)
		assert_eq(source.get_pixel(64, 119).a, 0.0, path)
		var pixels := source.get_data()
		var mask := PackedByteArray()
		var colors: Dictionary[int, bool] = {}
		var hard_alpha := true
		for index: int in range(0, pixels.size(), 4):
			var alpha := pixels[index + 3]
			mask.append(alpha)
			hard_alpha = hard_alpha and (alpha == 0 or alpha == 255)
			if alpha == 255:
				var rgb := (pixels[index] << 16) | (pixels[index + 1] << 8) | pixels[index + 2]
				colors[rgb] = true
		assert_true(hard_alpha, path)
		assert_gte(colors.size(), 15, path)
		assert_false(silhouettes.has(mask), path)
		silhouettes.append(mask)
		var sole := source.get_region(Rect2i(0, 119, 128, 1))
		assert_lt(sole.get_used_rect().position.x, 64, path)
		assert_gt(sole.get_used_rect().end.x, 64, path)


func _assert_town_figure_bounds(merchant: Texture2D, resident: Texture2D) -> void:
	var merchant_art := Image.new()
	var resident_art := Image.new()
	assert_eq(merchant_art.load_png_from_buffer(FileAccess.get_file_as_bytes(merchant.resource_path)), OK)
	assert_eq(resident_art.load_png_from_buffer(FileAccess.get_file_as_bytes(resident.resource_path)), OK)
	var merchant_bounds := merchant_art.get_used_rect()
	var resident_bounds := resident_art.get_used_rect()
	assert_gt(merchant_bounds.size.x, resident_bounds.size.x)
	for bounds: Rect2i in [merchant_bounds, resident_bounds]:
		assert_gt(bounds.size.y, 0)
		assert_eq(NpcView.FIGURE_RECT.position.y + bounds.end.y * NpcView.WORLD_SCALE, 0.0)
