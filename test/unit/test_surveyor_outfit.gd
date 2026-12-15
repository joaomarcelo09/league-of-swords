extends GutTest

const DESIGN = preload("res://src/view/player_design_sprite.gd")
const PlayerDesignCandidate = preload("res://src/view/player_design_candidate.gd")
const ROOT := "assets/characters/player_design/surveyor"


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
	data["selected_outfit"] = "surveyor"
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
	assert_false(view._commit_outfit("claim_surveyor", "character:1"))
	assert_true(view.character_state.unlocked_outfits.is_empty())
	store.reject = false
	assert_true(view._commit_outfit("claim_surveyor", "character:1"))
	assert_false(view._commit_outfit("claim_surveyor", "character:1"))
	assert_eq(view.character_state.selected_outfit, "default")
	assert_true(view._commit_outfit("surveyor", "character:1"))
	var reloaded := CharacterState.from_dict(store.saved)
	assert_eq(reloaded.selected_outfit, "surveyor")
	assert_eq(reloaded.unlocked_outfits, ["surveyor"])
	assert_true(reloaded.unlocked_skills.has("piercing_point"))
	assert_eq(reloaded.skill_loadout["Q"], "piercing_point")
	assert_eq(reloaded.appearance, appearance)
	assert_eq(view.player.stats.to_dict(), stats)
	assert_eq(view.player.hp, 70.0)
	assert_eq(view.inventory.to_dict(), inventory_before)
	store.reject = true
	assert_false(view._commit_outfit("default", "character:1"))
	assert_eq(view.character_state.selected_outfit, "surveyor")
	store.reject = false
	assert_true(view._commit_outfit("default", "character:1"))
	assert_eq(CharacterState.from_dict(store.saved).selected_outfit, "default")
	assert_eq(view.inventory.to_dict(), inventory_before)


func test_all_sheets_and_renderer_fallback() -> void:
	var sprite = autofree(DESIGN.new())
	assert_true(sprite.setup())
	var original = sprite.body.texture
	assert_true(sprite.select_outfit("surveyor", ROOT))
	for action: String in ["idle", "walk", "attack", "recovery", "death"]:
		for direction: String in ["up", "down", "left", "right"]:
			var entry: Dictionary = sprite.data[action][sprite.DIRECTIONS[direction]]
			for frame in range(int(entry["frame_count"])):
				sprite._draw_pose(action, direction, frame)
				assert_ne(sprite.body.texture, sprite.textures[str(entry["sheet"])])
				assert_eq(sprite.body.region_rect, Rect2(frame * 64, 0, 64, 64))
				assert_eq(sprite.body.position, Vector2(-32, -60))
	assert_false(sprite.select_outfit("surveyor", "missing"))
	sprite._draw_pose("idle", "down", 0)
	assert_eq(sprite.body.texture, original)
	assert_true(sprite.select_outfit("surveyor", ROOT))
	assert_true(sprite.select_outfit("default"))
	sprite._draw_pose("idle", "down", 0)
	assert_eq(sprite.body.texture, original)


func test_neris_claim_and_tavi_selector() -> void:
	var panel: MerchantPanel = autofree(MerchantPanel.new())
	panel.outfit_character = _character()
	panel.open_for({"id": "floor1_cartographer"}, null, null, "character:1")
	assert_eq((panel.outfit_box.get_child(1) as Button).text, "Claim Surveyor outfit")
	panel.outfit_character.unlocked_outfits.append("surveyor")
	panel.refresh()
	assert_eq(panel.outfit_box.get_child_count(), 1)
	assert_true((panel.outfit_box.get_child(0) as Label).text.contains("Completed"))
	panel.open_for({"id": "floor1_city_merchant"}, null, null, "character:1")
	var row := panel.outfit_box.get_child(1)
	assert_eq((row.get_child(2) as Button).text, "Wear Surveyor")


func test_sheets_preserve_silhouette_and_change_every_frame() -> void:
	for action: String in ["idle", "walk", "attack", "recovery", "death"]:
		var group := "locomotion" if action in ["idle", "walk"] else "action"
		for direction: String in ["north", "south", "east", "west"]:
			var suffix := group.path_join(action).path_join(direction + ".png")
			var original := CharacterAppearance.load_image("res://assets/characters/player_design/wayfarer/" + suffix)
			var surveyor := CharacterAppearance.load_image("res://" + ROOT.path_join(suffix))
			assert_eq(surveyor.get_size(), original.get_size())
			for frame in range(original.get_width() / 64):
				var changed := false
				for y in range(64):
					for x in range(frame * 64, (frame + 1) * 64):
						var before := original.get_pixel(x, y)
						var after := surveyor.get_pixel(x, y)
						assert_eq(after.a, before.a)
						if before.a > 0.0 and before != after:
							changed = true
				assert_true(changed, suffix + " frame " + str(frame))


func test_combat_frames_keep_surveyor_clothing_and_attachment_pixels() -> void:
	for action: String in ["attack", "recovery"]:
		for direction: String in ["north", "south", "east", "west"]:
			var suffix := "action".path_join(action).path_join(direction + ".png")
			var original := CharacterAppearance.load_image("res://assets/characters/player_design/wayfarer/" + suffix)
			var surveyor := CharacterAppearance.load_image("res://" + ROOT.path_join(suffix))
			for frame in range(original.get_width() / 64):
				var mantle := 0
				var tunic := 0
				for y in range(64):
					for x in range(frame * 64, (frame + 1) * 64):
						var before := original.get_pixel(x, y)
						var after := surveyor.get_pixel(x, y)
						assert_eq(after.a, before.a)
						var clothing := y >= 28 and y < 58 and before.a > 0.0 and before.g > before.r * 1.05 and before.g > before.b * 1.05
						if before.a > 0.0 and not clothing:
							assert_eq(after, before)
						if y >= 28 and y < 44:
							if after == Color8(111, 52, 39) or after == Color8(183, 92, 56):
								mantle += 1
							if after == Color8(210, 190, 151) or after == Color8(235, 218, 180):
								tunic += 1
				assert_gt(mantle, 0, suffix + " mantle frame " + str(frame))
				assert_gt(tunic, 0, suffix + " tunic frame " + str(frame))


func test_committed_surveyor_refreshes_selected_candidate() -> void:
	var view: MainView = autofree(MainView.new())
	var store := OutfitStore.new()
	view.save_store = store
	view.save_slot = "slot_1"
	view.character_128_candidate = true
	view.character_state = _character()
	view.player = Entity.new(1, "player", Vector2.ZERO, 0.0, 70.0, view.character_state.stats.duplicate())
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	var original := view.player_sprite
	assert_true(view._commit_outfit("claim_surveyor", "character:1"))
	assert_eq(view.player_sprite, original)
	assert_true(view._commit_outfit("surveyor", "character:1"))
	var design := view.player_sprite as PlayerDesignCandidate
	assert_not_null(design)
	if design == null:
		return
	assert_ne(design, original)
	assert_eq(view.player_rendered_outfit, "surveyor")
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var slots: Dictionary = appearances["player_surveyor"]["candidate_128"]["slots"]
	for slot: String in PlayerDesignCandidate.CLOTHING_SLOTS:
		assert_eq(design.pose_layers[slot].texture, design.textures[slots[slot]["locomotion"]])
	assert_eq(CharacterState.from_dict(store.saved).selected_outfit, "surveyor")
	store.reject = true
	assert_false(view._commit_outfit("default", "character:1"))
	assert_eq(view.player_sprite, design)
	assert_eq(view.player_rendered_outfit, "surveyor")
	store.reject = false
	assert_true(view._commit_outfit("default", "character:1"))
	assert_ne(view.player_sprite, design)
	assert_eq(view.player_rendered_outfit, "default")
