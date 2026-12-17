extends GutTest
## JGT-72: player drawn as a layered character (appearance loading, stacked sheets,
## idle/death rows, missing-sheet handling, animation picking).
## Synthetic sheets live under user://.

const LAYOUT_PATH: String = "res://data/sprites/layout.json"
const APPEARANCES_PATH: String = "res://data/appearances.json"
const TMP_DIR: String = "user://test_character_appearance"
const FS: int = 64

# One colour per source row (up/left/down/right) so blits can be traced.
const ROW_COLORS: Array[Color] = [Color(1, 0, 0, 1), Color(0, 1, 0, 1), Color(0, 0, 1, 1), Color(1, 1, 0, 1)]
const IDLE_COLOR: Color = Color(1, 0, 1, 1)


func _layout() -> Dictionary:
	return CharacterAppearance.load_json(LAYOUT_PATH)


## Builds an image of `cols` frames x `rows` rows, each row filled with ROW_COLORS[row]
## (or `solid` if given).
func _anim_image(cols: int, rows: int, solid: Variant = null) -> Image:
	var img := Image.create_empty(cols * FS, rows * FS, false, Image.FORMAT_RGBA8)
	for r in range(rows):
		var c: Color = solid if solid is Color else ROW_COLORS[r]
		img.fill_rect(Rect2i(0, r * FS, cols * FS, FS), c)
	return img


func _write_png(img: Image, name: String) -> String:
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	var path := TMP_DIR.path_join(name)
	assert_eq(img.save_png(path), OK, "temp png must save: " + path)
	return path


func after_all() -> void:
	var dir := DirAccess.open(TMP_DIR)
	if dir != null:
		for f in dir.get_files():
			dir.remove(f)
		DirAccess.remove_absolute(TMP_DIR)


# --- layout -------------------------------------------------------------------------

func test_layout_defines_idle_and_death() -> void:
	var layout := _layout()
	var anims: Dictionary = layout["animations"]
	assert_true(anims.has("idle"), "layout must define idle")
	assert_true(anims.has("death"), "layout must define death")

	var idle: Dictionary = anims["idle"]
	assert_true(bool(idle["loop"]), "idle loops")
	assert_eq(str(idle["fallback"]["anim"]), "walk", "idle falls back to walk")
	assert_eq(int(idle["fallback"]["frame"]), 0, "idle falls back to walk frame 0")

	var death: Dictionary = anims["death"]
	assert_false(bool(death["loop"]), "death must not loop")
	assert_eq(str(death["source_anim"]), "hurt", "death uses the hurt art")
	assert_eq(death["rows"], anims["hurt"]["rows"], "death uses the hurt row")
	assert_eq(int(death["frame_count"]), int(anims["hurt"]["frame_count"]))

	assert_true(layout.has("sprite_offset"), "offset must be tunable in JSON")
	assert_true(layout.has("sprite_scale"), "scale must be tunable in JSON")
	assert_true((layout["layer_draw_order"] as Array).has("armor"), "armor layer must be drawable")


func test_region_for_idle_and_death_rows() -> void:
	var layout := _layout()
	var idle_rows: Dictionary = layout["animations"]["idle"]["rows"]
	for dir_name: String in ["up", "left", "down", "right"]:
		var r := LayeredSprite.region_for(layout, "idle", dir_name, 0)
		assert_eq(r.position.y, float(int(idle_rows[dir_name]) * FS), "idle %s row" % dir_name)
	var death_last := LayeredSprite.region_for(layout, "death", "left", 5)
	assert_eq(death_last, Rect2(5 * FS, 20 * FS, FS, FS), "death last frame = hurt row 20, frame 5")


func test_offset_and_scale_helpers() -> void:
	assert_eq(LayeredSprite.offset_from_layout({"sprite_offset": [2, -30]}), Vector2(2, -30))
	assert_eq(LayeredSprite.offset_from_layout({}), Vector2.ZERO, "missing offset defaults to zero")
	assert_eq(LayeredSprite.scale_from_layout({"sprite_scale": 1.5}), 1.5)
	assert_eq(LayeredSprite.scale_from_layout({"sprite_scale": 0}), 1.0, "non-positive scale ignored")
	assert_eq(LayeredSprite.scale_from_layout({}), 1.0)


# --- sheet extension ---------------------------------------------------------------

func test_extend_stacked_placeholder_gets_idle_rows() -> void:
	var layout := _layout()
	var anims: Dictionary = layout["animations"]
	# Stacked sheet without idle rows: 13 x 21 frames, walk rows coloured per direction.
	var sheet := Image.create_empty(13 * FS, 21 * FS, false, Image.FORMAT_RGBA8)
	var dirs := ["up", "left", "down", "right"]
	for i in range(4):
		sheet.fill_rect(Rect2i(0, int(anims["walk"]["rows"][dirs[i]]) * FS, FS, FS), ROW_COLORS[i])
	var out := CharacterAppearance.extend_stacked(sheet, layout)
	assert_eq(out.get_width(), 13 * FS, "keeps sheet width")
	assert_eq(out.get_height(), CharacterAppearance.stacked_grid(layout).y * FS, "grows to hold idle rows")
	for i in range(4):
		var idle_row: int = int(anims["idle"]["rows"][dirs[i]])
		assert_eq(out.get_pixel(5, idle_row * FS + 5), ROW_COLORS[i], "idle %s frame 0 = walk frame 0" % dirs[i])
		assert_eq(out.get_pixel(FS + 5, idle_row * FS + 5), ROW_COLORS[i], "idle %s frame 1 = walk frame 0" % dirs[i])


func test_extend_stacked_keeps_idle_rows_inside_sheet() -> void:
	var layout := _layout()
	var grid := CharacterAppearance.stacked_grid(layout)
	var sheet := Image.create_empty(13 * FS, grid.y * FS, false, Image.FORMAT_RGBA8)
	var idle_down: int = int(layout["animations"]["idle"]["rows"]["down"])
	sheet.fill_rect(Rect2i(0, idle_down * FS, 2 * FS, FS), IDLE_COLOR)
	var out := CharacterAppearance.extend_stacked(sheet, layout)
	assert_eq(out.get_pixel(FS + 5, idle_down * FS + 5), IDLE_COLOR, "idle art in the sheet is kept")


# --- appearance resolution ----------------------------------------------------------------

func test_appearances_json_player_default() -> void:
	var entry := CharacterAppearance.get_appearance(CharacterAppearance.load_json(APPEARANCES_PATH), "player_default")
	assert_false(entry.is_empty(), "player_default must exist")
	var layers: Dictionary = entry["layers"]
	assert_true(layers.has("body"), "body layer")
	for layer_name: Variant in layers.keys():
		var path := str(layers[layer_name])
		assert_true(path.begins_with("res://assets/characters/placeholder/"), "%s uses our own sheet: %s" % [layer_name, path])
		assert_true(CharacterAppearance.file_exists(path), "sheet exists: " + path)


func test_build_images_loads_every_sheet() -> void:
	var layout := _layout()
	var sheet := Image.create_empty(13 * FS, 21 * FS, false, Image.FORMAT_RGBA8)
	sheet.fill_rect(Rect2i(0, int(layout["animations"]["walk"]["rows"]["down"]) * FS, FS, FS), ROW_COLORS[2])
	var path := _write_png(sheet, "body.png")
	var res := CharacterAppearance.build_images({"layers": {"body": path, "hair": path}}, layout)
	assert_eq(res["source"], CharacterAppearance.SOURCE_PLACEHOLDER)
	var layers: Dictionary = res["layers"]
	assert_eq(layers.size(), 2)
	var body: Image = layers["body"]
	var idle_down: int = int(layout["animations"]["idle"]["rows"]["down"])
	assert_eq(body.get_pixel(5, idle_down * FS + 5), ROW_COLORS[2], "idle falls back to walk down frame 0")


func test_build_images_skips_missing_sheet() -> void:
	var layout := _layout()
	var entry := {"layers": {
		"body": "res://assets/characters/placeholder/body.png",
		"hair": TMP_DIR.path_join("missing_hair.png"),
	}}
	var res := CharacterAppearance.build_images(entry, layout)
	assert_eq(res["source"], CharacterAppearance.SOURCE_PLACEHOLDER)
	var layers: Dictionary = res["layers"]
	assert_true(layers.has("body"))
	assert_false(layers.has("hair"), "missing sheet is skipped")
	var body: Image = layers["body"]
	assert_eq(body.get_height(), CharacterAppearance.stacked_grid(layout).y * FS, "sheet extended with idle rows")


func test_build_images_none_when_nothing_loads() -> void:
	var res := CharacterAppearance.build_images({"layers": {"body": "res://does/not/exist.png"}}, _layout())
	assert_eq(res["source"], CharacterAppearance.SOURCE_NONE)
	assert_true((res["layers"] as Dictionary).is_empty())
	var empty := CharacterAppearance.build_images({}, _layout())
	assert_eq(empty["source"], CharacterAppearance.SOURCE_NONE)


func test_player_default_resolves_to_placeholder_sheets() -> void:
	var layout := _layout()
	var entry := CharacterAppearance.get_appearance(CharacterAppearance.load_json(APPEARANCES_PATH), "player_default")
	var res := CharacterAppearance.build_textures(entry, layout)
	assert_eq(res["source"], CharacterAppearance.SOURCE_PLACEHOLDER)
	assert_eq((res["layers"] as Dictionary).size(), (entry["layers"] as Dictionary).size(), "every layer loads")
	for tex: Variant in (res["layers"] as Dictionary).values():
		assert_true(tex is Texture2D)


# --- LayeredSprite with composed textures -----------------------------------------------

func test_set_layer_textures_applies_offset_and_holds_death() -> void:
	var layout := _layout()
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var tex := ImageTexture.create_from_image(CharacterAppearance.extend_stacked(_anim_image(9, 21, IDLE_COLOR), layout))
	sprite.set_layer_textures({"hair": tex, "body": tex})
	assert_eq(sprite.get_child_count(), 2)
	assert_eq(sprite.get_child(0).name, "body", "draw order body first")
	assert_eq(sprite.get_child(1).name, "hair")
	var body := sprite.get_layer_sprite("body")
	assert_eq(body.offset, LayeredSprite.offset_from_layout(layout), "offset from layout JSON")
	var scl := LayeredSprite.scale_from_layout(layout)
	assert_eq(body.scale, Vector2(scl, scl), "scale from layout JSON")

	sprite.play("death", "down")
	sprite.advance(10.0)
	assert_eq(sprite.current_frame, int(layout["animations"]["death"]["frame_count"]) - 1, "death holds last frame")
	assert_false(sprite.is_playing)
	sprite.advance(1.0)
	assert_eq(sprite.current_frame, int(layout["animations"]["death"]["frame_count"]) - 1, "still held")

	sprite.set_layer_textures({"body": tex})
	assert_false(sprite.get_layer_sprite("hair").visible, "layer without texture is hidden")


# --- animator ---------------------------------------------------------------------------

func test_facing_from_vector() -> void:
	assert_eq(CharacterAnimator.facing_from_vector(Vector2(1, 0.2)), "right")
	assert_eq(CharacterAnimator.facing_from_vector(Vector2(-1, 0.5)), "left")
	assert_eq(CharacterAnimator.facing_from_vector(Vector2(0.1, 1)), "down")
	assert_eq(CharacterAnimator.facing_from_vector(Vector2(0.1, -1)), "up")
	assert_eq(CharacterAnimator.facing_from_vector(Vector2.ZERO, "left"), "left", "zero keeps fallback")


func test_animator_drives_sprite() -> void:
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var anim := CharacterAnimator.new()
	anim.reset(Vector2(1, 1))
	anim.update(sprite, Vector2(1, 1), false)
	assert_eq(sprite.current_anim, "idle")
	anim.update(sprite, Vector2(1.2, 1), false)
	assert_eq(sprite.current_anim, "walk")
	assert_eq(sprite.current_dir, "right")
	anim.update(sprite, Vector2(1.2, 1), false, Vector2(0, -1))
	assert_eq(sprite.current_anim, "slash")
	assert_eq(sprite.current_dir, "up")
	anim.update(sprite, Vector2(1.2, 1), true)
	assert_eq(sprite.current_anim, "death")
	anim.update(sprite, Vector2(1.2, 1), true)
	assert_eq(sprite.current_anim, "death", "death is not restarted")


# --- main view ----------------------------------------------------------------------------

func test_main_view_player_is_layered_sprite() -> void:
	var view := MainView.new()
	var save_root := "user://test_saves/jgt72_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	view.save_root = save_root
	view.save_slot = "jgt72_slot"
	add_child(view)
	assert_not_null(view.player_marker, "PlayerMarker exists")
	assert_not_null(view.player_sprite, "player drawn by LayeredSprite")
	assert_eq(view.player_sprite_source, "player_design_128")
	assert_eq(view.player_sprite.get_parent(), view.player_marker)
	assert_eq(view.player_sprite.current_anim, "idle", "player starts idle")
	assert_not_null(view.player_marker.get_node_or_null("PlayerHPBar"), "HP bar still attached")
	remove_child(view)
	view.free()
	_remove_tree(save_root)


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for d in dir.get_directories():
		_remove_tree(path.path_join(d))
	for f in dir.get_files():
		dir.remove(f)
	DirAccess.remove_absolute(path)


func test_player_design_clears_effects_for_travel_and_respawn() -> void:
	var view := MainView.new()
	var save_root := "user://test_saves/jgt166_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	view.save_root = save_root
	view.save_slot = "jgt166_slot"
	add_child(view)
	var design = view.player_sprite
	var strike: Array[Dictionary] = [{"type": "swing_strike", "entity": view.player.id, "swing_id": 10, "tick": view.world.tick_count, "facing": "left"}]
	design.sync_player(view.player, view.world, strike, 0.0)
	assert_eq(design.extra_slashes.size(), 1)
	view._handle_travel({"kind": "none"})
	assert_eq(design.extra_slashes.size(), 0)
	design.sync_player(view.player, view.world, strike, 0.0)
	assert_eq(design.extra_slashes.size(), 1)
	view._respawn_new_character()
	assert_eq(design.extra_slashes.size(), 0)
	assert_eq(view.player.swing_phase, "")
	remove_child(view)
	view.free()
	_remove_tree(save_root)


class InvalidCandidateView extends MainView:
	func _player_outfit_entry(outfit: String) -> Dictionary:
		var entry := super._player_outfit_entry(outfit)
		entry["candidate_128"]["slots"]["tee"].erase("death")
		return entry


func test_invalid_configured_candidate_uses_complete_legacy_appearance() -> void:
	var view: MainView = autofree(InvalidCandidateView.new())
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	view.character_state.selected_outfit = "surveyor"
	var sprite = autofree(view._build_player_sprite())
	assert_eq(view.player_sprite_source, "player_design")
	assert_eq(sprite.outfit_textures.size(), 20)
	for direction: String in sprite.DIRECTIONS.values():
		for action: String in ["idle", "walk", "attack", "recovery", "death"]:
			var sheet: String = sprite.data[action][direction]["sheet"]
			assert_true(sprite.outfit_textures[sheet] is Texture2D)


func test_legacy_row_fallback_keeps_authored_neighbors_for_every_layer() -> void:
	var layout := _layout()
	var entry := CharacterAppearance.get_appearance(CharacterAppearance.load_json(APPEARANCES_PATH), "player_default")
	var idle: Dictionary = layout["animations"]["idle"]["rows"]
	var walk: Dictionary = layout["animations"]["walk"]["rows"]
	for layer: String in entry["layers"]:
		var sheet := Image.new()
		assert_eq(sheet.load_png_from_buffer(FileAccess.get_file_as_bytes(entry["layers"][layer])), OK, layer)
		for missing: String in idle:
			var partial := sheet.duplicate() as Image
			var missing_row := Rect2i(0, int(idle[missing]) * FS, sheet.get_width(), FS)
			partial.fill_rect(missing_row, Color.TRANSPARENT)
			var repaired := CharacterAppearance.extend_stacked(partial, layout)
			for dir: String in idle:
				var source_row := int(walk[dir]) if dir == missing else int(idle[dir])
				for f in range(2):
					var destination := Rect2i(f * FS, int(idle[dir]) * FS, FS, FS)
					var source := Rect2i(0 if dir == missing else f * FS, source_row * FS, FS, FS)
					assert_eq(repaired.get_region(destination).get_data(), sheet.get_region(source).get_data(),
						"%s %s with %s missing, frame %d" % [layer, dir, missing, f])
		var short_sheet := sheet.get_region(Rect2i(0, 0, sheet.get_width(), 23 * FS))
		var repaired := CharacterAppearance.extend_stacked(short_sheet, layout)
		var left_idle := Rect2i(0, int(idle["left"]) * FS, 2 * FS, FS)
		assert_eq(repaired.get_region(left_idle).get_data(), sheet.get_region(left_idle).get_data(), layer)


func test_legacy_player_uses_loaded_optional_layers_and_requires_body() -> void:
	var view: MainView = autofree(MainView.new())
	var entry := view._player_outfit_entry("default")
	var layers: Dictionary = entry["layers"]
	layers.erase("armor")
	var sprite := view._build_legacy_player_sprite(entry)
	assert_not_null(sprite)
	if sprite != null:
		autofree(sprite)
		assert_eq(view.player_sprite_source, CharacterAppearance.SOURCE_PLACEHOLDER)
		assert_eq(sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_eq(sprite.get_layer_sprite("body").offset, Vector2(0, -30))
		assert_null(sprite.get_layer_sprite("armor"))
		assert_not_null(sprite.get_layer_sprite("hair"))
	layers.erase("body")
	assert_null(view._build_legacy_player_sprite(entry))
	assert_eq(view.player_sprite_source, CharacterAppearance.SOURCE_NONE)


class InvalidStackedBodyView extends MainView:
	var body_path := ""

	func _ready() -> void:
		pass

	func _player_outfit_entry(outfit: String) -> Dictionary:
		var entry := super._player_outfit_entry(outfit)
		entry.erase("candidate_128")
		entry["layers"]["body"] = body_path
		return entry


func test_stacked_body_validation_and_marker_fallback() -> void:
	var layout := _layout()
	var entry := CharacterAppearance.get_appearance(CharacterAppearance.load_json(APPEARANCES_PATH), "player_default")
	var body := CharacterAppearance.load_image(entry["layers"]["body"])
	assert_eq(CharacterAppearance.invalid_body_frame(body, CharacterAppearance.extend_stacked(body, layout), layout), "")
	var blank := Image.create_empty(body.get_width(), body.get_height(), false, Image.FORMAT_RGBA8)
	assert_ne(CharacterAppearance.invalid_body_frame(blank, CharacterAppearance.extend_stacked(blank, layout), layout), "")
	var truncated := body.get_region(Rect2i(0, 0, body.get_width(), 20 * FS))
	assert_ne(CharacterAppearance.invalid_body_frame(truncated, CharacterAppearance.extend_stacked(truncated, layout), layout), "")
	var narrow := body.get_region(Rect2i(0, 0, 8 * FS + 1, body.get_height()))
	assert_ne(CharacterAppearance.invalid_body_frame(narrow, CharacterAppearance.extend_stacked(narrow, layout), layout), "")
	var missing_frame := body.duplicate() as Image
	missing_frame.fill_rect(Rect2i(4 * FS, 10 * FS, FS, FS), Color.TRANSPARENT)
	assert_ne(CharacterAppearance.invalid_body_frame(missing_frame, CharacterAppearance.extend_stacked(missing_frame, layout), layout), "")
	var fallback := body.get_region(Rect2i(0, 0, body.get_width(), 21 * FS))
	assert_eq(CharacterAppearance.invalid_body_frame(fallback, CharacterAppearance.extend_stacked(fallback, layout), layout), "")
	var empty_idle := body.duplicate() as Image
	empty_idle.fill_rect(Rect2i(0, 23 * FS, body.get_width(), FS), Color.TRANSPARENT)
	assert_eq(CharacterAppearance.invalid_body_frame(empty_idle, CharacterAppearance.extend_stacked(empty_idle, layout), layout), "")
	var partial_idle := body.duplicate() as Image
	partial_idle.fill_rect(Rect2i(FS, 23 * FS, FS, FS), Color.TRANSPARENT)
	assert_ne(CharacterAppearance.invalid_body_frame(partial_idle, CharacterAppearance.extend_stacked(partial_idle, layout), layout), "")
	var view := InvalidStackedBodyView.new()
	add_child_autofree(view)
	view.character_state = CharacterState.new()
	view.body_path = _write_png(blank, "blank_player_body.png")
	view.player_design_textures["assets/characters/player_design/locomotion/idle/north.png"] = null
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	assert_null(view.player_sprite)
	assert_eq(view.player_sprite_source, CharacterAppearance.SOURCE_NONE)
	assert_not_null(view.player_marker.get_node_or_null("Diamond"))
	view.body_path = TMP_DIR.path_join("missing_player_body.png")
	assert_null(view._build_player_sprite())
	assert_eq(view.player_sprite_source, CharacterAppearance.SOURCE_NONE)
	assert_not_null(view.player_marker.get_node_or_null("Diamond"))


class LegacyOutfitView extends MainView:
	func _ready() -> void:
		pass

	func _build_player_sprite() -> LayeredSprite:
		player_rendered_outfit = character_state.selected_outfit
		var entry := _player_outfit_entry("default")
		if player_rendered_outfit == "wayfarer":
			entry["layers"].erase("armor")
		return _build_legacy_player_sprite(entry)


func test_legacy_outfit_swap_keeps_walk_phase_and_retargets_active_flash() -> void:
	var view := LegacyOutfitView.new()
	add_child_autofree(view)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.character_state = CharacterState.new()
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	var marker := view.player_marker
	var previous := view.player_sprite
	previous.play("walk", "left")
	previous.set_frame(4)
	previous.advance(0.05)
	view.pending_player_hit_feedback = 1
	view._advance_player_hit_feedback()
	assert_eq(view.player_flash.target, previous)
	assert_true(view.player_flash.active)
	view.character_state.selected_outfit = "wayfarer"
	view._apply_player_outfit()
	var replacement := view.player_sprite
	assert_ne(replacement, previous)
	assert_eq(view.player_marker, marker)
	assert_null(replacement.get_layer_sprite("armor"))
	assert_not_null(replacement.get_layer_sprite("body"))
	assert_eq(replacement.current_anim, "walk")
	assert_eq(replacement.current_dir, "left")
	assert_eq(replacement.current_frame, 4)
	assert_almost_eq(replacement.frame_timer, 0.05, 0.0001)
	assert_eq(view.player_flash.target, replacement)
	assert_true(view.player_flash.active)
	assert_eq(previous.modulate, Color.WHITE)
	assert_gt(replacement.modulate.r, 1.0)
	view.player_flash.advance(view.player_flash.duration_s)
	assert_eq(replacement.modulate, Color.WHITE)
