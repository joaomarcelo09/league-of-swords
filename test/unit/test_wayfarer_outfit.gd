extends GutTest

const DESIGN = preload("res://src/view/player_design_sprite.gd")
const CANDIDATE = preload("res://src/view/player_design_candidate.gd")
const ROOT := "assets/characters/player_design/wayfarer"


var resume_root := ""


class OutfitStore extends SaveStore:
	var reject := false
	var saved: Dictionary = {}

	func save_character(_slot: String, character: CharacterState) -> Dictionary:
		if reject:
			return {"ok": false}
		saved = character.to_dict()
		return {"ok": true}


func _character() -> CharacterState:
	var character := CharacterState.new()
	character.id = "hero"
	character.name = "Hero"
	character.appearance = {"hair": "original", "custom": {"color": "blue"}}
	character.stats = Stats.new(100.0, 10.0, 4.0, 1.5, 1.0, 8.0)
	character.hp = 70.0
	character.zone = "floor1"
	return character


func test_legacy_and_invalid_selection_fall_back() -> void:
	var data := _character().to_dict()
	data.erase("unlocked_outfits")
	data.erase("selected_outfit")
	var legacy := CharacterState.from_dict(data)
	assert_eq(legacy.selected_outfit, "default")
	assert_true(legacy.unlocked_outfits.is_empty())
	assert_eq(legacy.appearance, data["appearance"])
	data["selected_outfit"] = "wayfarer"
	data["unlocked_outfits"] = ["unknown"]
	assert_eq(CharacterState.from_dict(data).selected_outfit, "default")


func test_claim_selection_and_failed_save_are_atomic() -> void:
	var view: MainView = autofree(MainView.new())
	var store := OutfitStore.new()
	view.save_store = store
	view.save_slot = "slot_1"
	view.character_state = _character()
	view.character_state.unlocked_skills.append("piercing_point")
	view.character_state.skill_loadout["Q"] = "piercing_point"
	view.player = Entity.new(1, "player", Vector2.ZERO, 0.0, 70.0, view.character_state.stats.duplicate())
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	view.inventory = Inventory.new(db)
	var uid := view.inventory.create("iron_sword", "character:1")
	assert_true(view.inventory.equip("character:1", uid))
	var inventory_before := view.inventory.to_dict().duplicate(true)
	var appearance := view.character_state.appearance.duplicate(true)
	var stats := view.player.stats.to_dict()
	store.reject = true
	assert_false(view._commit_outfit("claim", "character:1"))
	assert_true(view.character_state.unlocked_outfits.is_empty())
	store.reject = false
	assert_true(view._commit_outfit("claim", "character:1"))
	assert_false(view._commit_outfit("claim", "character:1"))
	assert_eq(view.character_state.selected_outfit, "default")
	assert_true(view._commit_outfit("wayfarer", "character:1"))
	var reloaded := CharacterState.from_dict(store.saved)
	assert_eq(reloaded.selected_outfit, "wayfarer")
	assert_eq(reloaded.unlocked_outfits, ["wayfarer"])
	assert_true(reloaded.unlocked_skills.has("piercing_point"))
	assert_eq(reloaded.skill_loadout["Q"], "piercing_point")
	assert_eq(reloaded.appearance, appearance)
	assert_eq(view.player.stats.to_dict(), stats)
	assert_eq(view.player.hp, 70.0)
	assert_eq(view.inventory.to_dict(), inventory_before)
	store.reject = true
	assert_false(view._commit_outfit("default", "character:1"))
	assert_eq(view.character_state.selected_outfit, "wayfarer")
	store.reject = false
	assert_true(view._commit_outfit("default", "character:1"))
	assert_eq(CharacterState.from_dict(store.saved).selected_outfit, "default")
	assert_eq(view.inventory.to_dict(), inventory_before)


func test_all_sheets_and_renderer_fallback() -> void:
	var sprite = autofree(DESIGN.new())
	assert_true(sprite.setup())
	var original = sprite.body.texture
	assert_true(sprite.select_outfit("wayfarer", ROOT))
	for action: String in ["idle", "walk", "attack", "recovery", "death"]:
		for direction: String in ["up", "down", "left", "right"]:
			var entry: Dictionary = sprite.data[action][sprite.DIRECTIONS[direction]]
			for frame in range(int(entry["frame_count"])):
				sprite._draw_pose(action, direction, frame)
				assert_ne(sprite.body.texture, sprite.textures[str(entry["sheet"])])
				assert_eq(sprite.body.region_rect, Rect2(frame * 64, 0, 64, 64))
				assert_eq(sprite.body.position, Vector2(-32, -60))
	assert_false(sprite.select_outfit("wayfarer", "missing"))
	sprite._draw_pose("idle", "down", 0)
	assert_eq(sprite.body.texture, original)
	assert_true(sprite.select_outfit("wayfarer", ROOT))
	assert_true(sprite.select_outfit("default"))
	sprite._draw_pose("idle", "down", 0)
	assert_eq(sprite.body.texture, original)


func test_tavi_controls_show_claim_and_selector() -> void:
	var panel: MerchantPanel = autofree(MerchantPanel.new())
	panel.outfit_character = _character()
	panel.open_for({"id": "floor1_city_merchant"}, null, null, "character:1")
	assert_eq(panel.outfit_box.get_child_count(), 2)
	var row := panel.outfit_box.get_child(1)
	assert_eq((row.get_child(0) as Button).text, "Claim Wayfarer outfit")
	panel.outfit_character.unlocked_outfits.append("wayfarer")
	panel.refresh()
	row = panel.outfit_box.get_child(1)
	assert_eq((row.get_child(0) as Button).text, "Wear Default")
	assert_eq((row.get_child(1) as Button).text, "Wear Wayfarer")


func after_each() -> void:
	LaunchRequest.reset()
	if not resume_root.is_empty():
		SaveStore.new(resume_root).delete_slot("slot")
		DirAccess.remove_absolute(resume_root)
		resume_root = ""


func test_tavi_wayfarer_art_persists_on_reentry_and_continue() -> void:
	resume_root = "user://test_wayfarer_resume_%d" % Time.get_ticks_usec()
	LaunchRequest.reset()
	LaunchRequest.mode = "new"
	var view := _resume_view()
	assert_eq(view.load_error, "")
	assert_not_null(view.player)
	if view.player == null:
		return
	assert_gt(view.player.hp, 0.0)
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(30, 25))
	var entered := _travel_to(view, entrance, "tavi_house")
	assert_true(entered)
	if not entered:
		return
	var panel := _open_tavi(view)
	assert_true(panel.is_shown())
	assert_true(_press_outfit(panel, "Claim Wayfarer outfit"))
	assert_true(_press_outfit(panel, "Wear Wayfarer"))
	_assert_candidate_tee(view, "wayfarer")
	assert_true(_press_outfit(panel, "Wear Default"))
	_assert_candidate_tee(view, "default")
	assert_true(_press_outfit(panel, "Wear Wayfarer"))
	panel.close()
	assert_true(_travel_to(view, Vector2i(5, 6), "floor1"))
	entered = _travel_to(view, entrance, "tavi_house")
	assert_true(entered)
	if not entered:
		return
	panel = _open_tavi(view)
	assert_true(panel.is_shown())
	var selected := _outfit_button(panel, "Wear Wayfarer")
	assert_not_null(selected)
	if selected != null:
		assert_true(selected.disabled)
	_assert_candidate_tee(view, "wayfarer")
	panel.close()
	LaunchRequest.mode = "continue"
	LaunchRequest.character_id = view.character_state.id
	var resumed := _resume_view()
	assert_eq(resumed.load_error, "")
	assert_not_null(resumed.character_state)
	if resumed.character_state == null:
		return
	assert_eq(resumed.character_state.id, view.character_state.id)
	assert_eq(resumed.character_state.unlocked_outfits, ["wayfarer"])
	_assert_candidate_tee(resumed, "wayfarer")


func _resume_view() -> MainView:
	var view: MainView = autofree(MainView.new())
	view.save_root = resume_root
	view.save_slot = "slot"
	view.character_128_candidate = true
	view._ready()
	return view


func _travel_to(view: MainView, tile: Vector2i, destination: String) -> bool:
	if view.in_chunked_mode():
		view.session.update_chunks(tile)
	view.player.pos = WorldSim.tile_center(tile)
	var travel := view.session.check_world_travel(view.player.id)
	view._handle_travel(travel)
	return travel.get("ok", false) and view.session.zone_id == destination


func _open_tavi(view: MainView) -> MerchantPanel:
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var npc := view.world.get_npc("floor1_city_merchant")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, WorldSim.npc_center(npc))
	return view.hud.get_merchant_panel()


func _outfit_button(panel: MerchantPanel, label: String) -> Button:
	if panel.outfit_box.get_child_count() < 2:
		return null
	var buttons := panel.outfit_box.get_child(1)
	for node: Node in buttons.get_children():
		var button := node as Button
		if button != null and button.text == label:
			return button
	return null


func _press_outfit(panel: MerchantPanel, label: String) -> bool:
	var button := _outfit_button(panel, label)
	if button == null or button.disabled:
		return false
	button.pressed.emit()
	return panel.outfit_error.is_empty()


func _assert_candidate_tee(view: MainView, outfit: String) -> void:
	assert_eq(view.character_state.selected_outfit, outfit)
	assert_eq(view.player_rendered_outfit, outfit)
	assert_eq(view.player_sprite_source, "player_design_128")
	var design := view.player_sprite as CANDIDATE
	assert_not_null(design)
	if design == null:
		return
	var path := "res://assets/characters/player_design/staged_locomotion/jgt2/tee.png"
	if outfit == "wayfarer":
		path = "res://" + ROOT + "/candidate/locomotion/tee.png"
	assert_eq(design.pose_layers["tee"].texture, load(path))
