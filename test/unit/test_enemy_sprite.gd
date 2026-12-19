extends GutTest
## JGT-74: enemies with an "appearance" render as a layered sprite driven by
## CharacterAnimator; without appearance/art they keep the hexagon fallback.
## Animation and death-linger tests use synthetic sheets under user://.

const MAP_PATH := "res://data/zones/floor1/test_arena.map"
const JSON_PATH := "res://data/zones/floor1/test_arena.json"
const DATA_DIR := "res://data"
const TMP_DIR := "user://test_enemy_sprite"
const ENEMY_ID := "ash_stalker"
const BOSS_ID := "thornback_warden"

var _registry: DataRegistry = null
var _zone: Zone = null
var _zone_view: ZoneView = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(MAP_PATH, JSON_PATH)
	_zone_view = ZoneView.new()
	_zone_view.setup(_registry)
	_zone_view.build(_zone)
	autofree(_zone_view)


func after_all() -> void:
	var dir := DirAccess.open(TMP_DIR)
	if dir != null:
		for f in dir.get_files():
			dir.remove(f)
		DirAccess.remove_absolute(TMP_DIR)


func _layout() -> Dictionary:
	return CharacterAppearance.load_json(EntityView.layout_path_for("ash_stalker"))


func _write_png(size: Vector2i, name: String) -> String:
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.8, 0.8, 0.7, 1.0))
	var path := TMP_DIR.path_join(name)
	assert_eq(img.save_png(path), OK, "temp png must save: " + path)
	return path


## Points the in-memory ash_stalker appearance at synthetic sheets (art-independent).
func _use_synthetic_art() -> void:
	var layout := _layout()
	var size := CharacterAppearance.stacked_grid(layout) * CharacterAppearance.frame_size(layout)
	var sheet := _write_png(size, "body.png")
	var entry := _registry.get_entry("appearances", ENEMY_ID)
	entry["layers"] = {"body": sheet, "armor": sheet}


func _new_view(session: GameSession, enemy: Entity) -> EntityView:
	var view := EntityView.new()
	add_child_autofree(view)
	view.tick_length = session.world.tick_length
	view.setup(enemy, _zone_view, _registry)
	return view


# --- data ---------------------------------------------------------------------------

func test_enemy_appearance_uses_own_sheets() -> void:
	var enemy := _registry.get_entry("enemies", ENEMY_ID)
	var appearance_id := str(enemy.get("appearance", ""))
	assert_eq(appearance_id, ENEMY_ID, "ash_stalker must name its appearance")
	assert_true(FileAccess.file_exists(EntityView.layout_path_for(str(enemy.get("layout", "")))), "enemy layout must exist")

	var appearance := _registry.get_entry("appearances", appearance_id)
	var layers: Dictionary = appearance.get("layers", {})
	assert_true(layers.has("body"), "enemy needs a body layer")
	for layer_name: Variant in layers.keys():
		var path := str(layers[layer_name])
		assert_true(path.begins_with("res://assets/characters/ash_stalker/"), "%s uses the stalker sheet: %s" % [layer_name, path])
		assert_true(CharacterAppearance.file_exists(path), "sheet exists: " + path)


func test_layout_path_and_death_seconds_helpers() -> void:
	assert_eq(EntityView.layout_path_for(""), LayeredSprite.DEFAULT_LAYOUT_PATH)
	assert_eq(EntityView.layout_path_for("default"), LayeredSprite.DEFAULT_LAYOUT_PATH)
	assert_eq(EntityView.layout_path_for("tall"), "res://data/sprites/layout_tall.json")
	assert_eq(EntityView.layout_path_for("res://x/y.json"), "res://x/y.json")

	var layout := CharacterAppearance.load_json(LayeredSprite.DEFAULT_LAYOUT_PATH)
	var death: Dictionary = layout["animations"]["death"]
	assert_almost_eq(EntityView.death_seconds_from_layout(layout), float(death["frame_count"]) / float(death["fps"]), 0.0001)
	assert_eq(EntityView.death_seconds_from_layout({}), 0.0, "no death anim -> no linger")
	assert_eq(EntityView.death_seconds_from_layout({"animations": {"death": {"fps": 0, "frame_count": 6}}}), 0.0)


# --- sprite vs hexagon --------------------------------------------------------------

func test_real_art_builds_sprite() -> void:
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_true(view.has_sprite(), "placeholder sheets -> layered sprite")
	assert_eq(view.sprite_source, CharacterAppearance.SOURCE_PLACEHOLDER)
	assert_true(view.sprite.get_parent() == view, "sprite is a child of the view")
	assert_eq(view.sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(view.position, _zone_view.entity_to_world(enemy.pos))
	var body := view.sprite.get_layer_sprite("body")
	assert_eq(body.offset + Vector2(0, 124 - 64), Vector2.ZERO)
	assert_eq(view.sprite.scale * body.scale, Vector2(0.5, 0.5))
	assert_almost_eq(view.hp_bar_y_offset, float(_layout()["hp_bar_y_offset"]), 0.001, "HP bar uses layout offset")


func test_gorvak_sprite_uses_nearest_filter_at_its_existing_scale() -> void:
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy(BOSS_ID, Vector2i(4, 10))
	assert_not_null(enemy, "Gorvak spawns")
	if enemy == null:
		return
	var view := _new_view(session, enemy)
	assert_true(view.has_sprite(), "Gorvak builds its layered sprite")
	if not view.has_sprite():
		return
	assert_eq(view.sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(view.sprite.scale, Vector2(1.5, 1.5))


func test_missing_art_falls_back_to_hexagon() -> void:
	_registry.get_entry("appearances", ENEMY_ID)["layers"] = {"body": "res://nope/body.png"}
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_false(view.has_sprite(), "missing art -> hexagon")
	assert_eq(view.death_seconds(), 0.0, "hexagon views do not linger")
	view.notify_hurt(0, session.world.tick_length)  # no crash without sprite
	view.notify_attack(Vector2.LEFT)
	view.sync()
	assert_true(view.is_hp_bar_visible())


func test_enemy_without_appearance_uses_hexagon() -> void:
	_registry.get_entry("enemies", ENEMY_ID).erase("appearance")
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_false(view.has_sprite())

	_registry.get_entry("enemies", ENEMY_ID)["appearance"] = "no_such_appearance"
	var enemy2 := session.world.spawn_enemy(ENEMY_ID, Vector2i(6, 10))
	var view2 := _new_view(session, enemy2)
	assert_false(view2.has_sprite(), "unknown appearance id -> hexagon")


func test_synthetic_art_builds_sprite_with_layout_offsets() -> void:
	_use_synthetic_art()
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_true(view.has_sprite())
	var layout := _layout()
	var body := view.sprite.get_layer_sprite("body")
	assert_not_null(body)
	assert_eq(body.offset, LayeredSprite.offset_from_layout(layout))
	assert_true(view.sprite.show_behind_parent, "HP bar drawn above the sprite")
	assert_almost_eq(view.hp_bar_y_offset, float(layout["hp_bar_y_offset"]), 0.001)
	assert_eq(view.sprite.current_anim, AnimState.ANIM_IDLE)


# --- animation ----------------------------------------------------------------------

func test_animation_walk_slash_hurt_death() -> void:
	_use_synthetic_art()
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var view := _new_view(session, enemy)
	var spr := view.sprite

	enemy.pos += Vector2(1.0, 0.0)
	view.sync()
	assert_eq(spr.current_anim, AnimState.ANIM_WALK, "moving -> walk")
	assert_eq(spr.current_dir, AnimState.DIR_RIGHT)

	view.notify_attack(Vector2(0.0, -1.0))
	view.sync()
	assert_eq(spr.current_anim, AnimState.ANIM_SLASH, "telegraph_start -> slash")
	assert_eq(spr.current_dir, AnimState.DIR_UP, "slash faces the attack direction")

	view.now_tick = 100
	view.notify_hurt(100, session.world.tick_length)
	view.sync()
	assert_eq(spr.current_anim, AnimState.ANIM_HURT, "damage -> hurt")

	enemy.dead = true
	view.sync()
	assert_eq(spr.current_anim, AnimState.ANIM_DEATH, "dead -> death")
	assert_false(view.is_hp_bar_visible(), "HP bar hides once dead")


func test_layer_routes_sim_events_to_enemy_sprite() -> void:
	_use_synthetic_art()
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var view := layer.get_entity_view(enemy.id)
	assert_true(view.has_sprite())

	session.world.record_event({"type": "telegraph_start", "tick": session.world.tick_count, "source": enemy.id,
		"shape": "cone", "dir": Vector2.LEFT, "origin": enemy.pos, "duration_s": 0.5, "duration_ticks": 10})
	layer.sync()
	assert_eq(view.sprite.current_anim, AnimState.ANIM_SLASH)
	assert_eq(view.sprite.current_dir, AnimState.DIR_LEFT)

	session.world.apply_damage(player.id, enemy, 1.0)
	layer.sync()
	assert_eq(view.sprite.current_anim, AnimState.ANIM_HURT)


# --- death linger -------------------------------------------------------------------

func test_dead_sprite_view_lingers_for_death_animation_then_frees() -> void:
	_use_synthetic_art()
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var view := layer.get_entity_view(enemy.id)
	assert_true(view.has_sprite())

	session.world.apply_damage(player.id, enemy, 99999.0)
	layer.sync()
	assert_true(layer.has_entity_view(enemy.id), "dead sprite view lingers")
	assert_false(view.is_queued_for_deletion())
	assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH)
	assert_false(view.is_hp_bar_visible())

	var tick_len := session.world.tick_length
	var expected := CharacterAnimator.hurt_ticks_for(EntityView.death_seconds_from_layout(_layout()), tick_len)
	assert_gt(expected, 0)
	var steps := 0
	while layer.has_entity_view(enemy.id) and steps < 1000:
		session.step(tick_len)
		layer.sync()
		steps += 1
	assert_false(layer.has_entity_view(enemy.id), "view freed after the death animation")
	assert_true(view.is_queued_for_deletion())
	assert_almost_eq(steps, expected, 1, "lingers about frame_count / fps seconds")


func test_regular_enemy_death_frames_fade_and_hold() -> void:
	var enemy_types: Array[String] = ["ash_stalker", "bog_slime", "cinder_bat"]
	for enemy_type: String in enemy_types:
		var session := GameSession.new(_zone, _registry)
		var enemy := session.world.spawn_enemy(enemy_type, Vector2i(4, 10))
		var view := _new_view(session, enemy)
		assert_true(view.has_sprite(), enemy_type)
		if not view.has_sprite():
			continue
		view.notify_hurt(0, session.world.tick_length)
		enemy.dead = true
		view.sync()
		assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH, enemy_type)
		assert_almost_eq(view.sprite.modulate.a, 1.0, 0.001)
		var duration := view.death_seconds()
		view.sprite.advance(duration * 0.75)
		view.sync()
		assert_between(view.sprite.modulate.a, 0.0, 1.0, enemy_type)
		assert_lt(view.sprite.modulate.a, 1.0, enemy_type)
		view.sprite.advance(duration)
		view.sync()
		var last_frame := view.sprite.current_frame
		assert_false(view.sprite.is_playing, enemy_type)
		assert_almost_eq(view.sprite.modulate.a, 0.0, 0.001)
		view.sync()
		assert_eq(view.sprite.current_frame, last_frame, enemy_type)
		assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH, enemy_type)


func test_boss_scream_layout_rows_exist_in_the_generated_sheet() -> void:
	var layout := CharacterAppearance.load_json("res://data/sprites/layout_thornback_warden.json")
	var scream: Dictionary = layout.get("animations", {}).get("scream", {})
	assert_false(scream.is_empty(), "the boss layout has a scream animation")
	assert_eq(int(scream.get("frame_count", 0)), 6)
	assert_true(bool(scream.get("loop", false)), "the scream loops while the charge lasts")
	var body := load("res://assets/characters/thornback_warden/body.png") as Texture2D
	assert_not_null(body, "the boss body sheet loads")
	var rows: Dictionary = scream.get("rows", {})
	for dir: String in ["up", "left", "down", "right"]:
		var row := int(rows.get(dir, -1))
		assert_true(row >= 0, "scream has a %s row" % dir)
		assert_true((row + 1) * 192 <= body.get_height(), "scream %s row is inside the sheet" % dir)
		var rect := LayeredSprite.region_for(layout, "scream", dir, 5)
		assert_eq(rect.size, Vector2(192, 192), "scream frames are 192px")


func test_dead_hexagon_view_frees_immediately() -> void:
	_registry.get_entry("enemies", ENEMY_ID).erase("appearance")
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy(ENEMY_ID, Vector2i(4, 10))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var view := layer.get_entity_view(enemy.id)
	session.world.apply_damage(player.id, enemy, 99999.0)
	layer.sync()
	assert_false(layer.has_entity_view(enemy.id))
	assert_true(view.is_queued_for_deletion())


func test_comparison_includes_guardian_and_both_boss_phases_at_both_scales() -> void:
	var scene = load("res://scenes/debug/enemy_sprites.tscn").instantiate()
	add_child_autofree(scene)
	assert_eq(scene.ENEMY_IDS.count("ruin_guardian"), 1)
	assert_eq(scene.ENEMY_IDS.count("thornback_warden"), 2)
	assert_eq(scene.ROW_WEAPON_LAYERS[scene.ROW_WEAPON_LAYERS.size() - 1], "weapon_phase2")
	assert_gt(scene._comparison_sprites.size(), 0)
	scene.set_gameplay_scale(false)
	for sprite: LayeredSprite in scene._comparison_sprites:
		assert_eq(sprite.scale, Vector2.ONE)
	scene.set_gameplay_scale(true)
	for i: int in scene._comparison_sprites.size():
		var expected: float = scene._comparison_scales[i]
		assert_eq(scene._comparison_sprites[i].scale, Vector2(expected, expected))
	assert_true(scene._comparison_scales.has(1.25))
	assert_true(scene._comparison_scales.has(1.5))
	for enabled: bool in [false, true]:
		scene.set_gameplay_scale(enabled)
		var bounds: Array[Rect2] = []
		for sprite: LayeredSprite in scene._comparison_sprites:
			var frame_size := Vector2(CharacterAppearance.frame_size(sprite.layout)) * sprite.scale * LayeredSprite.scale_from_layout(sprite.layout)
			var offset := LayeredSprite.offset_from_layout(sprite.layout) * sprite.scale * LayeredSprite.scale_from_layout(sprite.layout)
			var world_rect := Rect2(sprite.position + offset - frame_size / 2.0, frame_size)
			assert_true(Rect2(Vector2.ZERO, Vector2(scene.FLOOR_SIZE * scene.TILE_PX)).encloses(world_rect))
			var screen_rect := Rect2(Vector2(640, 360) + (world_rect.position - scene.CAMERA_TILE * scene.TILE_PX) * scene.CAMERA_ZOOM, world_rect.size * scene.CAMERA_ZOOM)
			assert_true(Rect2(0, 0, 1280, 720).encloses(screen_rect))
			for previous: Rect2 in bounds:
				assert_false(screen_rect.intersects(previous), "comparison frames must not overlap")
			bounds.append(screen_rect)
		var labels: Array[Node] = scene.get_node("Labels").get_children()
		for row: int in scene.ENEMY_IDS.size():
			var label: Label = labels[1 + scene.COLUMN_ANIMS.size() + row]
			var label_rect := Rect2(label.position, label.get_combined_minimum_size())
			assert_true(Rect2(0, 0, 1280, 720).encloses(label_rect))
			for sprite_rect: Rect2 in bounds:
				assert_false(label_rect.intersects(sprite_rect), "row labels must not overlap sprites")


func test_bog_slime_contact_scale_and_hp_bar_clearance() -> void:
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy("bog_slime", Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_true(view.has_sprite())
	if not view.has_sprite():
		return
	var body := view.sprite.get_layer_sprite("body")
	assert_eq(view.position, _zone_view.entity_to_world(enemy.pos))
	assert_eq(body.offset + Vector2(0, 124 - 64), Vector2.ZERO)
	assert_eq(view.sprite.scale * body.scale, Vector2(0.5, 0.5))
	assert_eq(view.sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	var texture := body.texture.get_image()
	var animations: Dictionary = view.sprite.layout["animations"]
	for anim: String in animations:
		var rows: Dictionary = animations[anim]["rows"]
		for direction: String in rows:
			view.sprite.play(anim, direction)
			for index: int in range(int(animations[anim]["frame_count"])):
				view.sprite.set_frame(index)
				var pose := texture.get_region(Rect2i(body.region_rect))
				var label := "%s %s %d" % [anim, direction, index]
				assert_almost_eq(pose.get_pixel(64, 126).a, 0.4, 0.01, label)
				assert_almost_eq(pose.get_pixel(64, 123).a, 1.0, 0.01, label)
				var bounds := pose.get_used_rect()
				assert_lte(float(bounds.size.x) * body.scale.x, 45.0, label)
				if anim != AnimState.ANIM_DEATH:
					var top := (bounds.position.y - pose.get_height() * 0.5 + body.offset.y) * body.scale.y
					assert_gt(top, view.hp_bar_y_offset + view.hp_bar_height + 1.0, label)


func _shadow_pixels_match(actual: PackedByteArray, expected: PackedByteArray) -> bool:
	if actual.size() != expected.size():
		return false
	for i: int in range(0, expected.size(), 4):
		if actual[i + 3] == 0 and expected[i + 3] == 0:
			continue
		if actual.decode_u32(i) != expected.decode_u32(i):
			return false
	return true


func test_cinder_bat_preserves_ground_anchor_and_hp_bar_clearance() -> void:
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy("cinder_bat", Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_true(view.has_sprite())
	if not view.has_sprite():
		return
	var body := view.sprite.get_layer_sprite("body")
	assert_eq(view.position, _zone_view.entity_to_world(enemy.pos))
	assert_eq(body.offset + Vector2(0, 120 - 64), Vector2.ZERO)
	assert_eq(view.sprite.scale * body.scale, Vector2(0.5, 0.5))
	assert_eq(view.sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	var sheet := body.texture.get_image()
	var expected_shadow := sheet.get_region(Rect2i(0, 112, 128, 16)).get_data()
	var animations: Dictionary = view.sprite.layout["animations"]
	for anim: String in animations:
		var rows: Dictionary = animations[anim]["rows"]
		for direction: String in rows:
			view.sprite.play(anim, direction)
			for index: int in range(int(animations[anim]["frame_count"])):
				view.sprite.set_frame(index)
				var pose := sheet.get_region(Rect2i(body.region_rect))
				var label := "%s %s %d" % [anim, direction, index]
				var top := (pose.get_used_rect().position.y - 64 + body.offset.y) * body.scale.y
				assert_eq(view.position, _zone_view.entity_to_world(enemy.pos), label)
				assert_eq(view.sprite.position + body.position, Vector2.ZERO, label)
				assert_almost_eq(pose.get_pixel(44, 120).a, 110.0 / 255.0, 0.01, label)
				assert_almost_eq(pose.get_pixel(84, 120).a, 110.0 / 255.0, 0.01, label)
				if anim != AnimState.ANIM_DEATH:
					var shadow := pose.get_region(Rect2i(0, 112, 128, 16)).get_data()
					assert_true(_shadow_pixels_match(shadow, expected_shadow), "Shadow band for " + label)
					assert_gt(top, view.hp_bar_y_offset + view.hp_bar_height + 1.0, label)


func test_guardian_directional_art_anchor_and_rune_mask() -> void:
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy("ruin_guardian", Vector2i(4, 10))
	var view := _new_view(session, enemy)
	assert_true(view.has_sprite())
	if not view.has_sprite():
		return
	var body := view.sprite.get_layer_sprite("body")
	var material := body.material as ShaderMaterial
	var mask_texture := material.get_shader_parameter("rune_mask") as Texture2D
	assert_not_null(mask_texture)
	if mask_texture == null:
		return
	assert_eq(view.sprite.scale, Vector2(1.25, 1.25))
	assert_eq(body.scale, Vector2(0.5, 0.5))
	assert_eq(body.offset, Vector2(0, -80))
	assert_eq(view.sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	var sheet := body.texture.get_image()
	var mask := mask_texture.get_image()
	assert_eq(sheet.get_size(), Vector2i(1728, 3840))
	assert_eq(mask.get_size(), sheet.get_size())
	var animations: Dictionary = view.sprite.layout["animations"]
	for anim: String in animations:
		for direction: String in ["up", "left", "down", "right"]:
			view.sprite.play(anim, direction)
			for index: int in int(animations[anim]["frame_count"]):
				view.sprite.set_frame(index)
				var rect := Rect2i(body.region_rect)
				var pose := sheet.get_region(rect)
				var rune := mask.get_region(rect)
				var bounds := pose.get_used_rect()
				var label := "%s %s %d" % [anim, direction, index]
				assert_gt(bounds.position.x, 0, label)
				assert_gt(bounds.position.y, 0, label)
				assert_lt(bounds.end.x, 192, label)
				assert_lt(bounds.end.y, 192, label)
				assert_almost_eq(pose.get_pixel(96, 182).a, 92.0 / 255.0, 0.01, label)
				var top := (float(bounds.position.y) - 96.0 + body.offset.y) * body.scale.y * view.sprite.scale.y
				assert_gt(top, view.hp_bar_y_offset + view.hp_bar_height + 1.0, label)
				var pixels := pose.get_data()
				var mask_pixels := rune.get_data()
				var rune_count := 0
				var mismatches := 0
				for p in range(0, pixels.size(), 4):
					var is_rune := pixels[p] == 36 and pixels[p + 1] == 179 and pixels[p + 2] == 184 and pixels[p + 3] == 255
					var selected := mask_pixels[p + 3] == 255
					if is_rune != selected:
						mismatches += 1
					if selected:
						rune_count += 1
				assert_eq(mismatches, 0, label)
				assert_gt(rune_count, 50, label)


func _guardian_alpha(image: Image, rect: Rect2i) -> PackedByteArray:
	var pixels := image.get_region(rect).get_data()
	var alpha := PackedByteArray()
	for i in range(3, pixels.size(), 4):
		alpha.append(pixels[i])
	return alpha


func test_guardian_profiles_stride_and_grounded_collapse() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("ruin_guardian"))
	var sheet := CharacterAppearance.load_image("res://assets/characters/ruin_guardian/body.png")
	assert_not_null(sheet)
	if sheet == null:
		return
	var front := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "idle", "down", 0)))
	var back := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "idle", "up", 0)))
	var left := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "idle", "left", 0)))
	var right := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "idle", "right", 0)))
	var silhouette := Rect2i(30, 45, 132, 120)
	assert_ne(_guardian_alpha(front, silhouette), _guardian_alpha(left, silhouette))
	assert_ne(_guardian_alpha(front, silhouette), _guardian_alpha(right, silhouette))
	assert_ne(_guardian_alpha(left, silhouette), _guardian_alpha(right, silhouette))
	assert_ne(front.get_pixel(96, 106), back.get_pixel(96, 106))
	for direction: String in ["up", "left", "down", "right"]:
		var walk_a := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "walk", direction, 2)))
		var walk_b := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "walk", direction, 6)))
		assert_ne(_guardian_alpha(walk_a, Rect2i(30, 135, 132, 42)), _guardian_alpha(walk_b, Rect2i(30, 135, 132, 42)), direction)
		var raised := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "windup", direction, 2)))
		var strike := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "slash", direction, 3)))
		assert_ne(_guardian_alpha(raised, silhouette), _guardian_alpha(strike, silhouette), direction)
		var fallen := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, "death", direction, 5)))
		assert_gt(fallen.get_used_rect().position.y, 100, direction)
		assert_almost_eq(fallen.get_pixel(96, 182).a, 92.0 / 255.0, 0.01, direction)
