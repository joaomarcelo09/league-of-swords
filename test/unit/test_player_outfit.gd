extends GutTest
## JGT-105: player outfit (long coat over clothes, hair, sword). Checks the player_default
## layers point at our own placeholder sheets, the draw order, and that every layer loads.

const LAYOUT_PATH: String = "res://data/sprites/layout.json"
const APPEARANCES_PATH: String = "res://data/appearances.json"
const SHEET_DIR: String = "res://assets/characters/placeholder/"
const OUTFIT_LAYERS: Array[String] = ["body", "clothes", "armor", "hair", "weapon"]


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
	var view: MainView = autofree(MainView.new())
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	assert_eq(view.player_sprite_source, "player_design_128")
	var candidate = view.player_sprite
	var cached: Texture2D = candidate.pose_layers["tee"].texture
	var world := WorldSim.new(null, null)
	var player := Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	player.swing_phase = "attack"
	player.swing_facing = "left"
	var events: Array[Dictionary] = [{"type": "swing_strike", "entity": 1, "swing_id": 14, "facing": "left"}]
	candidate.sync_player(player, world, events, 0.0)
	var strike: Sprite2D = candidate.extra_slashes[0]["sprite"]
	var strike_origin: Vector2 = strike.position * candidate.scale
	var strike_scale: Vector2 = strike.scale * candidate.scale
	var marker := view.player_marker
	var shadow := marker.get_node("Shadow") as Polygon2D
	assert_false(shadow.visible)
	for outfit: String in ["wayfarer", "default", "workshop", "default", "surveyor", "default"]:
		view.character_state.selected_outfit = outfit
		view._apply_player_outfit()
		var design = view.player_sprite
		assert_eq(view.player_marker, marker)
		assert_eq(design.current_anim, "attack")
		assert_eq(design.current_dir, "left")
		assert_eq(design.current_frame, 0)
		assert_eq(design.extra_slashes[0]["sprite"], strike)
		assert_eq(strike.position * design.scale, strike_origin)
		assert_eq(strike.scale * design.scale, strike_scale)
		design.sync_player(player, world, events, 0.0)
		assert_eq(design.extra_slashes.size(), 1)
		if outfit == "default":
			assert_eq(view.player_sprite_source, "player_design_128")
			assert_eq(design.textures[design.data["idle"]["south"]["paths"]["tee"]], cached)
			assert_false(shadow.visible)
		else:
			assert_eq(view.player_sprite_source, "player_design")
			var appearance: Dictionary = CharacterAppearance.load_json(APPEARANCES_PATH)["player_" + outfit]
			var sheet: String = appearance["sheet_root"] + "/action/attack/west.png"
			assert_eq(design.body.texture, design.textures[sheet])
			assert_true(shadow.visible)
		view._apply_player_outfit()
		assert_eq(view.player_sprite, design)
