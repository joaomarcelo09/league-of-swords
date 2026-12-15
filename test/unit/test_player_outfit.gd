extends GutTest
## JGT-105: player outfit (long coat over clothes, hair, sword). Checks the player_default
## layers point at our own placeholder sheets, the draw order, and that every layer loads.

const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")
const PlayerDesignCandidate = preload("res://src/view/player_design_candidate.gd")
const LAYOUT_PATH: String = "res://data/sprites/layout.json"
const APPEARANCES_PATH: String = "res://data/appearances.json"
const SHEET_DIR: String = "res://assets/characters/placeholder/"
const OUTFIT_LAYERS: Array[String] = ["body", "clothes", "armor", "hair", "weapon"]


class UnsupportedOutfitView extends MainView:
	func _player_outfit_entry(outfit: String) -> Dictionary:
		if outfit == "unsupported":
			return {}
		return super._player_outfit_entry(outfit)


func _layout() -> Dictionary:
	return CharacterAppearance.load_json(LAYOUT_PATH)


func _player() -> Dictionary:
	return CharacterAppearance.get_appearance(CharacterAppearance.load_json(APPEARANCES_PATH), "player_default")


func test_player_default_has_outfit_layers() -> void:
	var layers: Dictionary = _player().get("layers", {})
	for layer_name: String in OUTFIT_LAYERS:
		assert_true(layers.has(layer_name), "player_default must have layer " + layer_name)
	for layer_name: Variant in layers.keys():
		var path := str(layers[layer_name])
		assert_true(path.begins_with(SHEET_DIR), "%s must use an own placeholder sheet: %s" % [layer_name, path])
		assert_true(CharacterAppearance.file_exists(path), "sheet exists: " + path)


func test_every_player_layer_is_in_draw_order() -> void:
	var order: Array = _layout().get("layer_draw_order", [])
	for layer_name: Variant in (_player()["layers"] as Dictionary).keys():
		assert_true(order.has(layer_name), "layer_draw_order must list " + str(layer_name))
	# Back to front: body < shirt < coat < hair < weapon.
	var last := -1
	for layer_name: String in OUTFIT_LAYERS:
		var idx := order.find(layer_name)
		assert_gt(idx, last, "%s must draw after the previous outfit layer" % layer_name)
		last = idx


func test_player_default_builds_every_layer() -> void:
	var res := CharacterAppearance.build_textures(_player(), _layout())
	assert_eq(res["source"], CharacterAppearance.SOURCE_PLACEHOLDER)
	var layers: Dictionary = res["layers"]
	for layer_name: String in OUTFIT_LAYERS:
		assert_true(layers.get(layer_name) is Texture2D, "outfit layer %s loads" % layer_name)


func test_layered_sprite_draws_outfit_in_order() -> void:
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var res := CharacterAppearance.build_textures(_player(), sprite.layout)
	sprite.set_layer_textures(res["layers"])
	var names: Array[String] = []
	for i in range(sprite.get_child_count()):
		names.append(sprite.get_child(i).name)
	assert_eq(names, OUTFIT_LAYERS, "children follow layer_draw_order")
	assert_eq(sprite.modulate, Color.WHITE, "node modulate stays free for hit flashes")


func test_flagged_outfit_swaps_keep_pose_and_in_flight_strike() -> void:
	var view: MainView = autofree(UnsupportedOutfitView.new())
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	var appearances := CharacterAppearance.load_json(APPEARANCES_PATH)
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	assert_eq(view.player_sprite_source, "player_design_128")
	var candidate := view.player_sprite as PlayerDesignCandidate
	assert_not_null(candidate)
	if candidate == null:
		return
	var authored_shadow: Texture2D = candidate.textures[candidate.data["attack"]["west"]["paths"]["shadow"]]
	var world := WorldSim.new(null, null)
	world.tick_count = 10
	var player := Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	player.swing_phase = "attack"
	player.swing_facing = "left"
	var elapsed := world._swing_attack_s * 0.6
	var swing_ticks := floori(elapsed / world.tick_length)
	player.swing_start_tick = world.tick_count - swing_ticks
	world._accumulator = elapsed - swing_ticks * world.tick_length
	var events: Array[Dictionary] = [{"type": "swing_strike", "entity": 1, "swing_id": 14, "facing": "left"}]
	candidate.sync_player(player, world, events, elapsed)
	assert_eq(candidate.extra_slashes.size(), 1)
	if candidate.extra_slashes.is_empty():
		return
	var strike: Sprite2D = candidate.extra_slashes[0]["sprite"]
	var strike_until: float = candidate.extra_slashes[0]["until"]
	var strike_origin: Vector2 = strike.position * candidate.scale
	var strike_scale: Vector2 = strike.scale * candidate.scale
	var marker := view.player_marker
	marker.position = Vector2(200, 140)
	var marker_position := marker.position
	var shadow := marker.get_node("Shadow") as Polygon2D
	assert_false(shadow.visible)
	view.player_flash = HitFlash.attach(marker, candidate, null)
	view.player_flash.duration_s = 0.2
	view.player_flash.tint = Color(1.6, 1.4, 1.2)
	view.player_flash.trigger()
	view.player_flash.advance(0.05)
	var tint := candidate.modulate
	var previous_slots := {}
	var previous_design := view.player_sprite
	var outfits := ["wayfarer", "default", "workshop", "default", "surveyor", "default",
		"wayfarer", "workshop", "surveyor", "unsupported", "default"]
	for outfit: String in outfits:
		view.character_state.selected_outfit = outfit
		view._apply_player_outfit()
		var design := view.player_sprite as PlayerDesignSprite
		assert_not_null(design)
		if design == null:
			return
		assert_ne(design, previous_design)
		assert_eq(view.player_rendered_outfit, outfit)
		assert_eq(marker.get_child_count(), 2)
		assert_eq(view.player_marker, marker)
		assert_eq(marker.position, marker_position)
		assert_eq(design.pose_action, "attack")
		assert_eq(design.current_anim, "attack")
		assert_eq(design.current_dir, "left")
		assert_eq(design.current_frame, 3)
		assert_eq(design.idle_time, elapsed)
		assert_eq(design.facing, "left")
		assert_eq(player.swing_phase, "attack")
		assert_eq(design.last_strike_id, 14)
		assert_eq(design.extra_slashes.size(), 1)
		if design.extra_slashes.is_empty():
			return
		assert_eq(design.extra_slashes[0]["sprite"], strike)
		assert_eq(strike.get_parent(), design)
		assert_eq(design.extra_slashes[0]["until"], strike_until)
		assert_eq(strike.position * design.scale, strike_origin)
		assert_eq(strike.scale * design.scale, strike_scale)
		assert_eq(view.player_flash.target, design)
		assert_true(view.player_flash.active)
		assert_eq(view.player_flash.elapsed, 0.05)
		assert_eq(design.modulate, tint)
		design.sync_player(player, world, events, 0.0)
		assert_eq(design.extra_slashes.size(), 1)
		previous_design = design
		if outfit == "unsupported":
			assert_false(view._player_outfit_entry(outfit).has("candidate_128"))
			assert_eq(view.player_sprite_source, "player_design")
			var sheet: String = design.data["attack"]["west"]["sheet"]
			assert_eq(design.body.texture, design.textures[sheet])
			assert_true(shadow.visible)
			previous_slots.clear()
			view._apply_player_outfit()
			assert_eq(view.player_sprite, design)
			continue
		var appearance: Dictionary = appearances["player_" + outfit]
		var layered := design as PlayerDesignCandidate
		assert_not_null(layered)
		if layered == null:
			return
		assert_eq(view.player_sprite_source, "player_design_128")
		assert_eq(design.scale, Vector2(0.625, 0.625))
		assert_false(shadow.visible)
		var sprite_shadow: Sprite2D = layered.pose_layers["shadow"]
		assert_true(sprite_shadow.visible)
		assert_eq(sprite_shadow.texture, authored_shadow)
		assert_eq(sprite_shadow.get_index(), 0)
		for name: String in ["right_arm", "sword", "grip"]:
			var layer: Sprite2D = layered.pose_layers[name]
			var shared: String = layered.data["attack"]["west"]["paths"][name]
			assert_eq(layer.texture, candidate.textures[shared])
			assert_eq(layer.position, Vector2(-64, -120))
			assert_eq(layer.region_rect, Rect2(384, 384, 128, 128))
			assert_lt(layer.get_index(), layered.pose_layers["tee"].get_index())
		for slot: String in ["tee", "pants"]:
			var path: String = appearance["candidate_128"]["action"].get_base_dir().path_join(slot + ".png")
			if outfit != "default":
				path = appearance["candidate_128"]["slots"][slot]["action"]
			var layer: Sprite2D = layered.pose_layers[slot]
			assert_eq(layer.texture, design.textures[path])
			if previous_slots.has(slot):
				assert_ne(layer.texture, previous_slots[slot])
			previous_slots[slot] = layer.texture
			var original_path: String = appearances["player_default"]["candidate_128"]["action"].get_base_dir().path_join(slot + ".png")
			if outfit == "default":
				assert_eq(layer.texture, design.textures[original_path])
			else:
				assert_ne(layer.texture, design.textures[original_path])
			assert_eq(layer.region_rect, Rect2(384, 384, 128, 128))
		view._apply_player_outfit()
		assert_eq(view.player_sprite, design)
	view.player_flash.advance(0.2)
	assert_false(view.player_flash.active)
	assert_eq(view.player_sprite.modulate, Color.WHITE)
