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


class ArmorInventorySpy extends Inventory:
	var owner_scans := 0
	var definition_reads := 0

	func items_of(owner: String) -> Array[int]:
		owner_scans += 1
		return super.items_of(owner)

	func def_id_of(uid: int) -> String:
		definition_reads += 1
		return super.def_id_of(uid)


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


func test_hud_armor_changes_preserve_active_attack_and_flash() -> void:
	var view := MainView.new()
	autofree(view)
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	view.registry = DataRegistry.new()
	view.registry.load_dir("res://data")
	view.item_db = ItemDB.new(view.registry)
	view.inventory = Inventory.new(view.item_db)
	view.world = WorldSim.new(null, view.registry, view.inventory, view.item_db)
	view.player = view.world.spawn("player", Vector2i.ZERO, 1.0)
	view.zone_view = ZoneView.new()
	view.add_child(view.zone_view)
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	var design := view.player_sprite as PlayerDesignCandidate
	assert_not_null(design)
	if design == null:
		return

	view.hud = HUD.new()
	view.add_child(view.hud)
	view.hud.setup(null, view.world, view.player, view.inventory, view.item_db, view.registry)
	var owner := "character:%d" % view.player.id
	var vest := view.inventory.create("reinforced_vest", owner)
	var plate := view.inventory.create("iron_plate", owner)
	view.hud.open_inventory()
	view.world.tick_count = 10
	view.player.swing_phase = "attack"
	view.player.swing_facing = "right"
	var elapsed := view.world._swing_attack_s * 0.6
	var ticks := floori(elapsed / view.world.tick_length)
	view.player.swing_start_tick = view.world.tick_count - ticks
	view.world._accumulator = elapsed - ticks * view.world.tick_length
	var events: Array[Dictionary] = [{"type": "swing_strike", "entity": view.player.id, "swing_id": 31, "facing": "right"}]
	design.sync_player(view.player, view.world, events, 0.0)
	var strike: Sprite2D = design.extra_slashes[0]["sprite"]
	view.player_flash = HitFlash.attach(view.player_marker, design, null)
	view.player_flash.duration_s = 0.2
	view.player_flash.tint = Color(1.6, 1.4, 1.2)
	view.player_flash.trigger()
	view.player_flash.advance(0.05)
	var tint := design.modulate

	for change: Array in [[vest, "reinforced_vest", vest, 15.0], [plate, "iron_plate", plate, 0.0], [plate, "", 0, 0.0]]:
		var button := view.hud.inventory_items_vbox.get_node_or_null("ItemBtn_%d" % change[0]) as Button
		assert_not_null(button)
		if button == null:
			return
		button.pressed.emit()
		var snapshot := view.inventory.to_dict()
		view._update_views()
		assert_eq(view.inventory.get_equipped(owner, "armor"), change[2])
		assert_eq(view.inventory.to_dict(), snapshot)
		assert_eq(view.world.effective_stats(view.player).max_hp, view.player.stats.max_hp + float(change[3]))
		assert_eq(view.player_sprite, design)
		assert_eq(design.armor_id, change[1])
		assert_eq(design.pose_action, "attack")
		assert_eq(design.current_dir, "right")
		assert_eq(design.current_frame, 3)
		assert_eq(design.extra_slashes[0]["sprite"], strike)
		assert_eq(view.player_flash.target, design)
		assert_eq(view.player_flash.elapsed, 0.05)
		assert_eq(design.modulate, tint)

	assert_not_null(design.armor_sprite)
	if design.armor_sprite == null:
		return
	var cache_size := design.armor_atlases.size()
	view._update_views()
	assert_eq(design.armor_atlases.size(), cache_size)
	assert_false(design.armor_sprite.visible)
	var original := view.player
	assert_true(view.inventory.equip(owner, vest))
	view._update_views()
	assert_eq(design.armor_id, "reinforced_vest")
	view.inventory._equipment[owner]["armor"] = 99999
	var stale := view.inventory.to_dict()
	view._update_views()
	assert_eq(design.armor_id, "")
	assert_eq(view.inventory.to_dict(), stale)
	assert_true(view.inventory.equip(owner, vest))
	view._update_views()
	assert_true(design.armor_sprite.visible)
	view.player = Entity.new(original.id + 1, "player", Vector2.ZERO, 0.0, 100.0)
	view._apply_player_armor()
	assert_eq(design.armor_id, "")
	assert_false(design.armor_sprite.visible)
	view.player = original
	view.character_128_candidate = false
	view.force_previous_player_renderer = true
	view._install_player_sprite(view._build_player_sprite())
	assert_false(view.player_sprite is PlayerDesignCandidate)
	assert_eq(view.inventory.get_equipped(owner, "armor"), vest)


func test_armor_resolution_caches_stable_slots_and_rebinds_inventory() -> void:
	var view := MainView.new()
	autofree(view)
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var original := ArmorInventorySpy.new()
	original.item_db = db
	view.inventory = original
	view.player = Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	var owner := "character:1"
	var uid := original.create("leather_vest", owner)
	assert_true(original.equip(owner, uid))
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()

	var design := view.player_sprite as PlayerDesignCandidate
	assert_not_null(design)
	if design == null:
		return
	assert_eq(design.armor_id, "leather_vest")
	assert_eq(original.changed.get_connections().size(), 1)
	_assert_stable_armor_reads(view, original, 1, 1)

	var snapshot := original.to_dict()
	snapshot["items"][uid]["def_id"] = "reinforced_vest"
	original.restore(snapshot)
	view._apply_player_armor()
	assert_eq(original.get_equipped(owner, "armor"), uid)
	assert_eq(design.armor_id, "reinforced_vest")
	_assert_stable_armor_reads(view, original, 2, 2)

	view.character_state.selected_outfit = "wayfarer"
	view._apply_player_outfit()
	var replacement_design := view.player_sprite as PlayerDesignCandidate
	assert_not_null(replacement_design)
	if replacement_design == null:
		return
	assert_ne(replacement_design, design)
	assert_eq(replacement_design.armor_id, "reinforced_vest")
	assert_eq(replacement_design.armor_outfit, "wayfarer")
	_assert_stable_armor_reads(view, original, 2, 2)

	var replacement := ArmorInventorySpy.new()
	replacement.item_db = db
	var replacement_uid := replacement.create("iron_plate", owner)
	assert_eq(replacement_uid, uid)
	assert_true(replacement.equip(owner, replacement_uid))
	view.inventory = replacement
	assert_eq(original.changed.get_connections().size(), 0)
	view._apply_player_armor()
	assert_eq(replacement_design.armor_id, "iron_plate")
	assert_eq(replacement.changed.get_connections().size(), 1)
	view.inventory = replacement
	original.restore(snapshot)
	_assert_stable_armor_reads(view, replacement, 1, 1)
	assert_eq(replacement.changed.get_connections().size(), 1)

	var replacement_snapshot := replacement.to_dict()
	replacement_snapshot["items"][uid]["def_id"] = "trail_vest"
	replacement_snapshot["equipment"]["character:2"] = {"armor": uid}
	replacement.restore(replacement_snapshot)
	view._apply_player_armor()
	assert_eq(replacement_design.armor_id, "trail_vest")
	_assert_stable_armor_reads(view, replacement, 2, 2)

	view.player = Entity.new(2, "player", Vector2.ZERO, 0.0, 100.0)
	view._apply_player_armor()
	assert_eq(replacement_design.armor_id, "")
	_assert_stable_armor_reads(view, replacement, 3, 2)
	view.inventory = null
	view._apply_player_armor()
	assert_eq(replacement.changed.get_connections().size(), 0)
	assert_eq(replacement_design.armor_id, "")


func _assert_stable_armor_reads(view: MainView, spy: ArmorInventorySpy, scans: int, definitions: int) -> void:
	for _frame in range(600):
		view._apply_player_armor()
	assert_eq(spy.owner_scans, scans, "ownership scans after 600 unchanged frames")
	assert_eq(spy.definition_reads, definitions, "definition reads after 600 unchanged frames")


func test_partial_outfit_layer_switches_to_complete_previous_outfit() -> void:
	var view: MainView = autofree(MainView.new())
	view.character_state = CharacterState.new()
	view.character_state.selected_outfit = "workshop"
	var path := PlayerDesignCandidate.ROOT + "workshop/candidate/death/tee.png"
	var image := Image.create(128, 512, false, Image.FORMAT_RGBA8)
	image.set_pixel(64, 64, Color.WHITE)
	view.player_design_textures[path] = ImageTexture.create_from_image(image)
	for flagged: bool in [false, true]:
		view.character_128_candidate = flagged
		var design := autofree(view._build_player_sprite()) as PlayerDesignSprite
		assert_eq(view.player_sprite_source, "player_design")
		assert_not_null(design)
		if design == null:
			return
		assert_eq(design.outfit_textures.size(), 20)
		assert_eq(view.character_state.selected_outfit, "workshop")
	assert_eq(view._player_appearance_warnings.size(), 1)
	assert_string_contains(str(view._player_appearance_warnings.keys()[0]), path)
	var previous_path := "assets/characters/player_design/action/death/west.png"
	var blank := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	view.player_design_textures[previous_path] = ImageTexture.create_from_image(blank)
	var stacked := autofree(view._build_player_sprite()) as LayeredSprite
	assert_eq(view.player_sprite_source, CharacterAppearance.SOURCE_PLACEHOLDER)
	assert_not_null(stacked)
	if stacked == null:
		return
	assert_not_null(stacked.get_layer_sprite("body"))
	assert_eq(view._player_appearance_warnings.size(), 2)
