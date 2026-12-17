extends GutTest
## JGT-124: every enemy in data/enemies.json must point at its own appearance and the
## layer sheets behind it must exist. The three Floor 1 regulars use distinct art, and
## that art covers every animation the layout plays (walk, slash, hurt, idle fallback).

const ENEMIES_PATH: String = "res://data/enemies.json"
const APPEARANCES_PATH: String = "res://data/appearances.json"
const REGULAR_IDS: Array[String] = ["ash_stalker", "bog_slime", "cinder_bat"]
const BOSS_ID: String = "thornback_warden"
const SHEET_DIR: String = "res://assets/characters/"

var _enemies: Dictionary = {}
var _appearances: Dictionary = {}


func before_each() -> void:
	_enemies = CharacterAppearance.load_json(ENEMIES_PATH)
	_appearances = CharacterAppearance.load_json(APPEARANCES_PATH)


func test_every_enemy_has_an_existing_appearance_with_existing_sheets() -> void:
	assert_gt(_enemies.size(), 0, "enemies.json must not be empty")
	for enemy_id: Variant in _enemies.keys():
		var enemy: Dictionary = _enemies[enemy_id]
		var appearance_id := str(enemy.get("appearance", "")).strip_edges()
		assert_false(appearance_id.is_empty(), "%s must name an appearance" % enemy_id)

		var appearance := CharacterAppearance.get_appearance(_appearances, appearance_id)
		assert_false(appearance.is_empty(), "%s appearance '%s' missing" % [enemy_id, appearance_id])
		var layers: Dictionary = appearance.get("layers", {})
		assert_gt(layers.size(), 0, "%s appearance needs at least one layer" % enemy_id)
		for layer_name: Variant in layers.keys():
			var path := str(layers[layer_name])
			assert_true(path.begins_with(SHEET_DIR), "%s %s sheet is own art: %s" % [enemy_id, layer_name, path])
			assert_true(CharacterAppearance.file_exists(path), "%s sheet exists: %s" % [enemy_id, path])

		var layout_path := EntityView.layout_path_for(str(enemy.get("layout", "")))
		assert_true(FileAccess.file_exists(layout_path), "%s layout exists: %s" % [enemy_id, layout_path])


func test_floor1_regulars_use_three_distinct_appearances() -> void:
	var appearance_ids: Dictionary = {}
	var sheet_sets: Dictionary = {}
	for enemy_id: String in REGULAR_IDS:
		var enemy: Dictionary = _enemies[enemy_id]
		var appearance_id := str(enemy.get("appearance", ""))
		assert_eq(appearance_id, enemy_id, "%s uses its own appearance" % enemy_id)
		appearance_ids[appearance_id] = true

		var layers: Dictionary = CharacterAppearance.get_appearance(_appearances, appearance_id).get("layers", {})
		var paths: Array[String] = []
		for layer_name: Variant in layers.keys():
			paths.append(str(layers[layer_name]))
		paths.sort()
		assert_gt(paths.size(), 0, "%s appearance has sheets" % enemy_id)
		sheet_sets[str(paths)] = true
		for path: String in paths:
			assert_true(path.begins_with(SHEET_DIR + enemy_id + "/"), "%s draws its own sheet: %s" % [enemy_id, path])

	assert_eq(appearance_ids.size(), REGULAR_IDS.size(), "the three regulars use three different appearances")
	assert_eq(sheet_sets.size(), REGULAR_IDS.size(), "the three regulars use three different sheet sets")


func test_regular_appearances_build_every_animation() -> void:
	for enemy_id: String in REGULAR_IDS:
		var enemy: Dictionary = _enemies[enemy_id]
		var appearance := CharacterAppearance.get_appearance(_appearances, str(enemy.get("appearance", "")))
		var layout := CharacterAppearance.load_json(EntityView.layout_path_for(str(enemy.get("layout", ""))))
		assert_false(layout.is_empty(), "%s layout loads" % enemy_id)

		var built := CharacterAppearance.build_images(appearance, layout)
		var images: Dictionary = built.get("layers", {})
		var sheet: Image = images.get("body", null)
		assert_not_null(sheet, "%s body sheet builds" % enemy_id)
		if sheet == null:
			continue

		var fs := CharacterAppearance.frame_size(layout)
		for anim in [AnimState.ANIM_WALK, AnimState.ANIM_SLASH, AnimState.ANIM_HURT, AnimState.ANIM_IDLE]:
			var info: Dictionary = (layout.get("animations", {}) as Dictionary).get(anim, {})
			assert_false(info.is_empty(), "%s layout defines %s" % [enemy_id, anim])
			var rows: Dictionary = info.get("rows", {})
			for dir_name: Variant in rows.keys():
				var frame := sheet.get_region(Rect2i(0, int(rows[dir_name]) * fs.y, fs.x, fs.y))
				assert_true(_has_art(frame), "%s %s %s frame has art" % [enemy_id, anim, dir_name])


func test_boss_has_own_appearance_with_separate_weapon_layer() -> void:
	var boss: Dictionary = _enemies.get(BOSS_ID, {})
	assert_false(boss.is_empty(), "boss entry exists")
	assert_eq(str(boss.get("name", "")), "Gorvak the Ashen Warden", "boss display name")
	assert_eq(str(boss.get("appearance", "")), BOSS_ID, "boss uses its own appearance")
	assert_eq(str(boss.get("layout", "")), BOSS_ID, "boss uses its own layout")

	var appearance := CharacterAppearance.get_appearance(_appearances, BOSS_ID)
	var layers: Dictionary = appearance.get("layers", {})
	assert_true(layers.has("body"), "boss has a body sheet")
	assert_true(layers.has("weapon"), "boss draws the phase 1 weapon as its own layer")
	assert_true(layers.has("weapon_phase2"), "boss draws the phase 2 cleaver as its own layer")
	for layer_name: Variant in layers.keys():
		var path := str(layers[layer_name])
		assert_true(path.begins_with(SHEET_DIR + BOSS_ID + "/"), "boss layer is own art: %s" % path)
		assert_true(CharacterAppearance.file_exists(path), "boss sheet exists: %s" % path)

	var layout := CharacterAppearance.load_json(EntityView.layout_path_for(str(boss.get("layout", ""))))
	assert_false(layout.is_empty(), "boss layout loads")
	assert_eq(CharacterAppearance.frame_size(layout), Vector2i(96, 96), "boss uses the bigger 96px frame")

	var built := CharacterAppearance.build_images(appearance, layout)
	var images: Dictionary = built.get("layers", {})
	var fs := CharacterAppearance.frame_size(layout)
	for layer_name: String in ["body", "weapon", "weapon_phase2"]:
		var sheet: Image = images.get(layer_name, null)
		assert_not_null(sheet, "boss %s sheet builds" % layer_name)
		if sheet == null:
			continue
		for anim in [AnimState.ANIM_WALK, AnimState.ANIM_SLASH, AnimState.ANIM_HURT, AnimState.ANIM_IDLE]:
			var info: Dictionary = (layout.get("animations", {}) as Dictionary).get(anim, {})
			assert_false(info.is_empty(), "boss layout defines %s" % anim)
			var rows: Dictionary = info.get("rows", {})
			for dir_name: Variant in rows.keys():
				var frame := sheet.get_region(Rect2i(0, int(rows[dir_name]) * fs.y, fs.x, fs.y))
				assert_true(_has_art(frame), "boss %s %s %s frame has art" % [layer_name, anim, dir_name])


func test_boss_phase2_block_names_an_existing_layer_below_a_valid_threshold() -> void:
	var boss: Dictionary = _enemies.get(BOSS_ID, {})
	var phase2_val: Variant = boss.get("phase2", null)
	assert_true(phase2_val is Dictionary, "boss has a phase2 view block")
	if not (phase2_val is Dictionary):
		return
	var phase2: Dictionary = phase2_val

	var threshold: Variant = phase2.get("hp_ratio_below", null)
	assert_true(threshold is float or threshold is int, "phase2 threshold is a number")
	if threshold is float or threshold is int:
		assert_gt(float(threshold), 0.0, "phase2 threshold is above 0")
		assert_lt(float(threshold), 1.0, "phase2 threshold is below full HP")

	var layer_name := str(phase2.get("weapon_layer", "")).strip_edges()
	assert_false(layer_name.is_empty(), "phase2 names the weapon layer to swap to")
	var layers: Dictionary = CharacterAppearance.get_appearance(_appearances, str(boss.get("appearance", ""))).get("layers", {})
	assert_true(layers.has(layer_name), "appearance holds the phase 2 layer '%s'" % layer_name)
	assert_ne(layer_name, "weapon", "phase 2 does not reuse the phase 1 sheet")
	var phase2_path := str(layers.get(layer_name, ""))
	assert_true(CharacterAppearance.file_exists(phase2_path), "phase 2 sheet exists: " + phase2_path)
	assert_ne(phase2_path, str(layers.get("weapon", "")), "phase 2 draws its own sheet")


## True when the frame holds at least one non-transparent pixel.
func _has_art(frame: Image) -> bool:
	var data := frame.get_data()
	for i in range(3, data.size(), 4):
		if data[i] > 0:
			return true
	return false

func test_guardian_uses_original_complete_directional_art() -> void:
	var enemy: Dictionary = _enemies.get("ruin_guardian", {})
	assert_eq(str(enemy.get("appearance", "")), "ruin_guardian")
	assert_eq(str(enemy.get("layout", "")), "ruin_guardian")
	assert_almost_eq(float(enemy.get("view_scale", 0.0)), 1.25, 0.001)
	var appearance := CharacterAppearance.get_appearance(_appearances, "ruin_guardian")
	var layers: Dictionary = appearance.get("layers", {})
	assert_eq(layers.size(), 1)
	assert_eq(str(layers.get("body", "")), SHEET_DIR + "ruin_guardian/body.png")
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("ruin_guardian"))
	assert_eq(CharacterAppearance.frame_size(layout), Vector2i(192, 192))
	var sheet: Image = CharacterAppearance.load_image(str(layers.get("body", "")))
	assert_not_null(sheet)
	if sheet == null:
		return
	var animations: Dictionary = layout.get("animations", {})
	for anim: String in ["idle", "walk", "windup", "slash", "hurt", "death"]:
		var info: Dictionary = animations.get(anim, {})
		var rows: Dictionary = info.get("rows", {})
		assert_gt(int(info.get("frame_count", 0)), 0, anim)
		for direction: String in ["up", "left", "down", "right"]:
			assert_true(rows.has(direction), "%s %s row" % [anim, direction])
			if not rows.has(direction):
				continue
			for frame_index: int in range(int(info.get("frame_count", 0))):
				var rect := Rect2i(frame_index * 192, int(rows[direction]) * 192, 192, 192)
				assert_lte(rect.end.x, sheet.get_width())
				assert_lte(rect.end.y, sheet.get_height())
				if rect.end.x > sheet.get_width() or rect.end.y > sheet.get_height():
					continue
				var frame := sheet.get_region(rect)
				assert_true(_has_art(frame), "%s %s %d has art" % [anim, direction, frame_index])
				assert_false(_has_art(frame.get_region(Rect2i(0, 0, 192, 1))), "top edge clear")
				assert_false(_has_art(frame.get_region(Rect2i(0, 191, 192, 1))), "bottom edge clear")
				assert_false(_has_art(frame.get_region(Rect2i(0, 0, 1, 192))), "left edge clear")
				assert_false(_has_art(frame.get_region(Rect2i(191, 0, 1, 192))), "right edge clear")
	var idle_rows: Dictionary = animations["idle"]["rows"]
	var slash_rows: Dictionary = animations["slash"]["rows"]
	for direction: String in ["up", "left", "down", "right"]:
		var idle := sheet.get_region(Rect2i(0, int(idle_rows[direction]) * 192, 192, 192))
		var strike := sheet.get_region(Rect2i(3 * 192, int(slash_rows[direction]) * 192, 192, 192))
		var extended_pixels := 0
		for y: int in 192:
			for x: int in 192:
				if idle.get_pixel(x, y).a == 0.0 and strike.get_pixel(x, y).a > 0.0:
					extended_pixels += 1
		assert_gt(extended_pixels, 240, "%s strike extends beyond idle" % direction)


func test_bog_slime_sheet_has_authored_directional_frames() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("bog_slime"))
	var sheet := CharacterAppearance.load_image(SHEET_DIR + "bog_slime/body.png")
	assert_eq(CharacterAppearance.frame_size(layout), Vector2i(128, 128))
	assert_not_null(sheet)
	if sheet == null:
		return
	assert_eq(sheet.get_size(), Vector2i(1664, 4096))
	var frame_counts := {"idle": 2, "walk": 9, "slash": 6, "hurt": 6, "death": 6}
	var animations: Dictionary = layout.get("animations", {})
	for anim: String in frame_counts:
		var info: Dictionary = animations.get(anim, {})
		assert_eq(int(info.get("frame_count", 0)), frame_counts[anim], anim)
		var direction_poses: Array[PackedByteArray] = []
		for direction: String in ["up", "left", "down", "right"]:
			var previous := PackedByteArray()
			for index: int in range(frame_counts[anim]):
				var pose := sheet.get_region(Rect2i(LayeredSprite.region_for(layout, anim, direction, index)))
				var label := "%s %s %d" % [anim, direction, index]
				assert_true(_has_art(pose), label)
				assert_ne(pose.get_data(), previous, label)
				previous = pose.get_data()
				if index == 0:
					assert_false(direction_poses.has(previous), label)
					direction_poses.append(previous)


func test_ash_stalker_sheet_has_complete_directional_poses() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("ash_stalker"))
	var sheet := CharacterAppearance.load_image(SHEET_DIR + "ash_stalker/body.png")
	assert_not_null(sheet)
	if sheet == null:
		return
	assert_eq(sheet.get_size(), Vector2i(1152, 2560))
	var frame_size := CharacterAppearance.frame_size(layout)
	assert_eq(frame_size, Vector2i(128, 128))
	var grid := CharacterAppearance.stacked_grid(layout)
	assert_eq(sheet.get_size(), grid * frame_size)
	var active_cells: Dictionary = {}
	var animations: Dictionary = layout["animations"]
	for anim: String in animations:
		var first_poses: Array[PackedByteArray] = []
		for direction: String in ["up", "left", "down", "right"]:
			var previous := PackedByteArray()
			for index: int in range(int(animations[anim]["frame_count"])):
				var rect := Rect2i(LayeredSprite.region_for(layout, anim, direction, index))
				var pose := sheet.get_region(rect)
				var label := "%s %s %d" % [anim, direction, index]
				assert_false(active_cells.has(rect.position), "Duplicate cell for " + label)
				active_cells[rect.position] = true
				assert_true(_has_art(pose), label)
				var pixels := pose.get_data()
				assert_ne(pixels, previous, label)
				previous = pixels
				if index == 0:
					assert_false(first_poses.has(pixels), label)
					first_poses.append(pixels)
				var bounds := pose.get_used_rect()
				assert_true(Rect2i(2, 2, 124, 125).encloses(bounds), label)
				assert_almost_eq(pose.get_pixel(64, 126).a, 106.0 / 255.0, 0.01, label)
				var top := float(bounds.position.y - 124) * 0.5
				if anim != "death":
					assert_gt(top, float(layout["hp_bar_y_offset"]) + 5.0, label)
	assert_eq(active_cells.size(), 116)
	for y: int in range(grid.y):
		for x: int in range(grid.x):
			var origin := Vector2i(x, y) * frame_size
			if not active_cells.has(origin):
				var padding := sheet.get_region(Rect2i(origin, frame_size))
				assert_false(_has_art(padding), "Unused cell (%d, %d) must be transparent" % [x, y])


func test_cinder_bat_sheet_has_complete_directional_poses() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("cinder_bat"))
	var sheet := CharacterAppearance.load_image(SHEET_DIR + "cinder_bat/body.png")
	assert_not_null(sheet)
	if sheet == null:
		return
	var frame_size := CharacterAppearance.frame_size(layout)
	var grid := CharacterAppearance.stacked_grid(layout)
	assert_eq(frame_size, Vector2i(128, 128))
	assert_eq(sheet.get_size(), Vector2i(1152, 2560))
	assert_eq(sheet.get_size(), frame_size * grid)
	var active_cells: Dictionary = {}
	var animations: Dictionary = layout["animations"]
	for anim: String in animations:
		var info: Dictionary = animations[anim]
		assert_false(info.has("fallback"), anim)
		assert_false(info.has("source_anim"), anim)
		var first_poses: Array[PackedByteArray] = []
		for direction: String in ["up", "left", "down", "right"]:
			assert_true(info["rows"].has(direction), anim)
			var previous := PackedByteArray()
			for index: int in range(int(info["frame_count"])):
				var rect := Rect2i(LayeredSprite.region_for(layout, anim, direction, index))
				var label := "%s %s %d" % [anim, direction, index]
				assert_true(Rect2i(Vector2i.ZERO, sheet.get_size()).encloses(rect), label)
				assert_false(active_cells.has(rect.position), label)
				active_cells[rect.position] = true
				var pose := sheet.get_region(rect)
				var pixels := pose.get_data()
				assert_true(Rect2i(2, 2, 124, 124).encloses(pose.get_used_rect()), label)
				var opaque := 0
				for i: int in range(3, pixels.size(), 4):
					opaque += int(pixels[i] == 255)
				assert_gt(opaque, 100, "Opaque artwork for " + label)
				assert_ne(pixels, previous, label)
				previous = pixels
				if index == 0:
					assert_false(first_poses.has(pixels), label)
					first_poses.append(pixels)
				if anim == "death" and index == 5:
					assert_eq(pose.get_pixel(64, 120).a, 1.0, label)
	assert_eq(active_cells.size(), 116)
	for row: int in range(grid.y):
		for col: int in range(grid.x):
			var origin := Vector2i(col, row) * frame_size
			if not active_cells.has(origin):
				assert_eq(sheet.get_region(Rect2i(origin, frame_size)).get_used_rect(), Rect2i(), str(origin))


func _cinder_bat_wing_rib_top(pose: Image) -> int:
	for y: int in range(pose.get_height()):
		for x: int in range(pose.get_width()):
			if x >= 48 and x <= 80:
				continue
			var pixel := pose.get_pixel(x, y)
			if pixel.a > 0.0 and pixel.r8 == 230 and pixel.g8 == 108 and pixel.b8 == 68:
				return y
	return -1


func test_cinder_bat_hover_and_flight_have_distinct_wing_spans() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("cinder_bat"))
	var sheet := CharacterAppearance.load_image(SHEET_DIR + "cinder_bat/body.png")
	assert_not_null(sheet)
	if sheet == null:
		return
	for direction: String in ["up", "left", "down", "right"]:
		for anim: String in ["idle", "walk"]:
			var open := Rect2i(LayeredSprite.region_for(layout, anim, direction, 0))
			var folded_index := 1 if anim == "idle" else 2
			var folded := Rect2i(LayeredSprite.region_for(layout, anim, direction, folded_index))
			open.size.y = 110
			folded.size.y = 110
			var open_pose := sheet.get_region(open)
			var folded_pose := sheet.get_region(folded)
			var wide := open_pose.get_used_rect()
			var narrow := folded_pose.get_used_rect()
			var label := "%s %s" % [anim, direction]
			assert_gt(wide.size.x - narrow.size.x, 18, label)
			var open_rib := _cinder_bat_wing_rib_top(open_pose)
			var folded_rib := _cinder_bat_wing_rib_top(folded_pose)
			assert_gte(open_rib, 0, "Visible open wing rib for " + label)
			assert_gte(folded_rib, 0, "Visible folded wing rib for " + label)
			if open_rib >= 0 and folded_rib >= 0:
				var minimum_lift := 6 if anim == "idle" else 19
				assert_gte(open_rib - folded_rib, minimum_lift, "Wing lift for " + label)


func test_guardian_directional_silhouettes_differ() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("ruin_guardian"))
	var sheet := CharacterAppearance.load_image(SHEET_DIR + "ruin_guardian/body.png")
	assert_not_null(sheet)
	if sheet == null:
		return
	var directions: Array[String] = ["up", "left", "down", "right"]
	for anim: String in ["idle", "walk", "windup", "slash", "hurt", "death"]:
		var info: Dictionary = layout["animations"][anim]
		for frame_index: int in range(int(info["frame_count"])):
			var silhouettes: Array[PackedByteArray] = []
			for direction: String in directions:
				var rect := Rect2i(LayeredSprite.region_for(layout, anim, direction, frame_index))
				silhouettes.append(sheet.get_region(rect).get_data())
			for first: int in directions.size():
				for second: int in range(first + 1, directions.size()):
					var different_pixels := 0
					for pixel: int in range(3, silhouettes[first].size(), 4):
						if (silhouettes[first][pixel] > 0) != (silhouettes[second][pixel] > 0):
							different_pixels += 1
					assert_gt(different_pixels, 50, "%s %d %s vs %s silhouette" % [anim, frame_index, directions[first], directions[second]])
