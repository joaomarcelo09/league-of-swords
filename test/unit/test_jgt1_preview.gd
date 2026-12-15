extends GutTest

const Art = preload("res://src/view/debug/jgt1_art.gd")
const Meadow = preload("res://src/view/debug/jgt1_meadow.gd")
const Replay = preload("res://src/view/debug/jgt1_replay.gd")
const PREVIEW_PATH := "res://scenes/jgt1_preview.tscn"


func test_standing_body_at_both_scales() -> void:
	var body := CharacterAppearance.load_image(Art.BODY_PATH)
	assert_not_null(body)
	if body == null:
		return
	for facing: String in Art.FACINGS:
		for frame in range(Art.FRAME_COUNTS["idle"]):
			var standing := body.get_region(Art.frame_region(facing, "idle", frame))
			var bounds := standing.get_used_rect()
			assert_eq(bounds.position.y, 32, facing)
			assert_eq(bounds.end.y, int(Art.ANCHOR.y), facing)
			assert_eq(bounds.size.y, 88, facing)
			assert_eq(Art.sampled_height(standing, Art.ANCHOR, Art.SCALES["a"]), 44, facing)
			assert_eq(Art.sampled_height(standing, Art.ANCHOR, Art.SCALES["b"]), 55, facing)


func test_layer_sheets_agree_on_frames_and_anatomical_right_grip() -> void:
	var sheets := {}
	for layer: String in Art.LAYERS:
		var sheet := CharacterAppearance.load_image(Art.ROOT + layer + ".png")
		assert_not_null(sheet, layer)
		if sheet == null:
			return
		assert_eq(sheet.get_size(), Vector2i(2816, 512), layer)
		sheets[layer] = sheet
	for facing: String in Art.FACINGS:
		var far := facing in ["north", "west"]
		for action: String in Art.FRAME_COUNTS:
			for frame in range(Art.FRAME_COUNTS[action]):
				var region := Art.frame_region(facing, action, frame)
				assert_eq(region.size, Vector2i(128, 128))
				var ground := (sheets["body"] as Image).get_region(region).get_used_rect().end.y
				assert_eq(ground, int(Art.ANCHOR.y), facing)
				var far_blade := (sheets["far_sword"] as Image).get_region(region)
				var near_blade := (sheets["near_sword"] as Image).get_region(region)
				assert_eq(far_blade.get_used_rect().has_area(), far, facing)
				assert_eq(near_blade.get_used_rect().has_area(), not far, facing)
				var grip := (sheets["grip"] as Image).get_region(region).get_used_rect()
				assert_true(grip.has_area(), facing)
				var blade := far_blade if far else near_blade
				assert_true(blade.get_region(grip).get_used_rect().has_area(), facing)
				if not far:
					assert_eq(grip.size, Vector2i(11, 9), facing)
				if action == "idle":
					var hand_left := facing in ["south", "west"]
					assert_eq(grip.get_center().x < Art.ANCHOR.x, hand_left, facing)


func test_grip_respects_limb_depth_during_anticipation() -> void:
	var body := CharacterAppearance.load_image(Art.BODY_PATH)
	var grip := CharacterAppearance.load_image(Art.ROOT + "grip.png")
	var blade := CharacterAppearance.load_image(Art.ROOT + "far_sword.png")
	assert_not_null(body)
	assert_not_null(grip)
	assert_not_null(blade)
	if body == null or grip == null or blade == null:
		return
	for facing: String in ["west", "north"]:
		var origin := Art.frame_region(facing, "attack", 1).position
		var covered := origin + (Vector2i(61, 63) if facing == "west" else Vector2i(74, 63))
		var exposed := origin + (Vector2i(58, 63) if facing == "west" else Vector2i(75, 63))
		assert_eq(body.get_pixelv(covered).to_html(false), "171c27", facing)
		assert_eq(grip.get_pixelv(covered).a, 0.0, facing)
		assert_eq(grip.get_pixelv(exposed).to_html(false), "a76252", facing)
		assert_eq(blade.get_pixelv(exposed).a, 1.0, facing)
	for facing: String in ["south", "east"]:
		var origin := Art.frame_region(facing, "attack", 1).position
		var highlight := origin + Vector2i(52 if facing == "south" else 67, 61)
		assert_eq(grip.get_pixelv(highlight).to_html(false), "f2bb8c", facing)


func test_both_heroes_share_layer_order_nearest_sampling_and_foot_origin() -> void:
	for mode: String in Art.SCALES:
		var hero := Art.new()
		add_child_autofree(hero)
		assert_true(hero.setup(mode))
		hero.pose("north", "attack", 2)
		for index in range(Art.LAYERS.size()):
			var sprite := hero.get_child(index) as Sprite2D
			assert_eq(str(sprite.name), Art.LAYERS[index])
			assert_eq(sprite.region_rect, Rect2(Art.frame_region("north", "attack", 2)))
			assert_eq(sprite.to_global(Art.ANCHOR), hero.global_position)
			assert_eq(sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_eq(hero.scale, Vector2.ONE * float(Art.SCALES[mode]))


func test_capture_stage_uses_real_path_and_native_dimensions() -> void:
	assert_eq(Replay.SIZE, Vector2i(1280, 720))
	assert_eq(ProjectSettings.get_setting("display/window/size/viewport_width"), Replay.SIZE.x)
	assert_eq(ProjectSettings.get_setting("display/window/size/viewport_height"), Replay.SIZE.y)
	var world := ChunkedWorld.load_file("res://data/zones/floor1/world.json", "res://data/zones/floor1", Replay.CHUNK)
	assert_true(world.is_valid())
	var tile := world.chunk_offset(Replay.CHUNK) + Vector2i(10, 16)
	var zone := world.zone_for(Replay.CHUNK)
	assert_eq(zone.tile_type(Vector2i(10, 16)), "path")
	assert_eq(Meadow.path_cell(world, tile).x, 8, "West edge borders grass")
	assert_eq(Meadow.path_cell(world, tile + Vector2i.RIGHT).x, 2, "East edge borders grass")
	var meadow := CharacterAppearance.load_image(Meadow.ATLAS_PATH)
	var stalker := CharacterAppearance.load_image(Art.ROOT + "ash_stalker.png")
	var shadow := CharacterAppearance.load_image(Art.ROOT + "shadow.png")
	assert_eq(meadow.get_size(), Vector2i(16, 3) * Meadow.CELL_SIZE)
	assert_eq(stalker.get_size(), Art.FRAME_SIZE * Vector2i(4, 1))
	assert_eq(shadow.get_size(), Art.FRAME_SIZE)


func test_replay_covers_consecutive_ticks_and_combat_for_each_facing() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var replay := Replay.new(registry)
	var stills := replay.stills()
	assert_eq(replay.contact_tick, 35)
	assert_eq(replay.recovery_tick, 44)
	assert_eq(replay.settled_tick, 50)
	for facing: String in Art.FACINGS:
		var previous := replay.sample(facing, 0)
		var walk_frames := {}
		for tick in range(1, Replay.LAST_TICK + 1):
			var sample := replay.sample(facing, tick)
			var player: Vector2 = sample["player"]
			var step := player - Vector2(previous["player"])
			if sample["action"] == "walk":
				walk_frames[sample["frame"]] = true
				assert_almost_eq(step.length(), 4.0 / 30.0, 0.00001, facing)
				assert_true(step.normalized().is_equal_approx(Replay.DIRECTIONS[facing]), facing)
			else:
				assert_eq(step, Vector2.ZERO, facing)
			assert_eq(sample["enemy"], previous["enemy"], facing)
			assert_between(int(sample["frame"]), 0, int(Art.FRAME_COUNTS[sample["action"]]) - 1)
			previous = sample
		assert_eq(walk_frames.size(), 8, facing)
		for name: String in ["idle", "contact", "recovery"]:
			var sample := replay.sample(facing, stills[name])
			assert_true(sample["warning"], facing)
			assert_eq(sample["player"], Replay.CONTACT_POSITION, facing)
			assert_almost_eq(sample["player"].distance_to(sample["enemy"]), Replay.ENEMY_DISTANCE, 0.00001)
		assert_eq(replay.sample(facing, stills["contact"])["frame"], 2, facing)
		assert_eq(replay.sample(facing, stills["recovery"])["action"], "recovery", facing)


func test_preview_is_an_explicit_separate_scene() -> void:
	var startup := str(ProjectSettings.get_setting("application/run/main_scene"))
	assert_eq(startup, "res://scenes/title.tscn")
	var preview := load(PREVIEW_PATH) as PackedScene
	assert_not_null(preview)
	assert_ne(startup, preview.resource_path)
	var normal := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	assert_true(normal is MainView)
	assert_null(normal.get_node_or_null("Jgt1Preview"))
	normal.free()
