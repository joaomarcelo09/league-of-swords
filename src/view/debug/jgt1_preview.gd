extends Node2D

const Args = preload("res://src/view/debug/screenshot_runner.gd")
const Art = preload("res://src/view/debug/jgt1_art.gd")
const Meadow = preload("res://src/view/debug/jgt1_meadow.gd")
const Replay = preload("res://src/view/debug/jgt1_replay.gd")
const CurrentPlayer = preload("res://src/view/player_design_sprite.gd")
const ZONES_DIR := "res://data/zones/floor1"

var registry := DataRegistry.new()
var replay: Replay
var camera: GameCamera
var baseline: CurrentPlayer
var hero: Art
var player_anchor: Node2D
var player_shadow: Sprite2D
var enemy_shadow: Sprite2D
var enemy: Sprite2D
var warning: TelegraphView
var world_offset: Vector2


func _ready() -> void:
	_capture.call_deferred()


static func capture_mode(args: Dictionary) -> String:
	if not Args.is_valid_screenshot_value(args.get("jgt1-output")):
		return ""
	var output: String = args["jgt1-output"]
	var mode: Variant = args.get("jgt1-mode")
	if output.is_absolute_path() and mode in ["baseline", "a", "b"]:
		return str(mode)
	return ""


func _capture() -> void:
	var args := Args.parse_args(OS.get_cmdline_user_args())
	var mode := capture_mode(args)
	if mode.is_empty() or DisplayServer.get_name() == "headless":
		_fail("Use tools/capture_jgt1.sh with a display and an external output directory")
		return
	var output: String = args["jgt1-output"]
	registry.load_dir("res://data")
	replay = Replay.new(registry)
	if not _build_stage() or not _add_actors(mode):
		_fail("Stage assets or native viewport configuration unavailable")
		return
	var heights := _standing_heights(mode)
	if heights.is_empty():
		_fail("Standing body measurement unavailable")
		return
	var trace: Array[Dictionary] = []
	for direction: String in Art.FACINGS:
		var folder := output.path_join(direction)
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			_fail("Cannot create %s" % folder)
			return
		for tick in range(Replay.LAST_TICK + 1):
			var sample := _apply_sample(direction, tick)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			if image == null or image.get_size() != Replay.SIZE:
				_fail("Expected an unscaled 1280×720 capture")
				return
			var path := folder.path_join("%03d.png" % tick)
			if image.save_png(path) != OK:
				_fail("Cannot write %s" % path)
				return
			var screen := player_anchor.get_global_transform_with_canvas().origin
			trace.append(_trace_frame(sample, direction, tick, screen))
	var manifest := FileAccess.open(output.path_join("manifest.json"), FileAccess.WRITE)
	if manifest == null:
		_fail("Cannot write capture manifest")
		return
	manifest.store_string(JSON.stringify({
		"mode": mode,
		"viewport": [Replay.SIZE.x, Replay.SIZE.y],
		"zoom": camera.zoom.x,
		"tile_px": Replay.TILE_PX,
		"tick_hz": replay.tick_hz,
		"stills": replay.stills(),
		"standing_heights": heights,
		"frames": trace,
	}, "\t"))
	manifest.close()
	get_tree().quit()


func _build_stage() -> bool:
	var floor_map := ChunkedWorld.load_file(ZONES_DIR + "/world.json", ZONES_DIR, Replay.CHUNK)
	if not floor_map.is_valid() or floor_map.zone_for(Replay.CHUNK) == null:
		return false
	world_offset = Vector2(floor_map.chunk_offset(Replay.CHUNK))
	var center := (world_offset + Replay.CONTACT_POSITION) * Replay.TILE_PX
	var coverage := Rect2(center - Vector2(800, 520), Vector2(1600, 1040))
	var visible_chunks: Array[String] = []
	for chunk: String in floor_map.loaded_ids():
		var zone := floor_map.zone_for(chunk)
		var offset := floor_map.chunk_offset(chunk)
		var chunk_rect := Rect2(Vector2(offset), Vector2(zone.width, zone.height))
		chunk_rect = Rect2(chunk_rect.position * Replay.TILE_PX, chunk_rect.size * Replay.TILE_PX)
		if not coverage.intersects(chunk_rect):
			continue
		var view := ZoneView.new(registry)
		view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		view.position = chunk_rect.position
		view.build(zone, _neighbor_type.bind(floor_map, offset))
		add_child(view)
		visible_chunks.append(chunk)
	var meadow := Meadow.new()
	if not meadow.setup(floor_map, visible_chunks):
		meadow.free()
		return false
	add_child(meadow)
	camera = GameCamera.new(registry)
	add_child(camera)
	camera.set_map_bounds(GameCamera.bounds_for(
		Vector2(floor_map.world_width(), floor_map.world_height()), Replay.TILE_PX
	))
	camera.make_current()
	return camera.zoom == Vector2.ONE and get_viewport_rect().size == Vector2(Replay.SIZE)


func _neighbor_type(tile: Vector2i, floor_map: ChunkedWorld, offset: Vector2i) -> String:
	var world_tile := offset + tile
	var zone := floor_map.zone_at(world_tile)
	return zone.tile_type(floor_map.local_tile_at(world_tile)) if zone != null else ""


func _add_actors(mode: String) -> bool:
	warning = TelegraphView.new()
	add_child(warning)
	var shadows := Node2D.new()
	add_child(shadows)
	player_shadow = Art.make_sprite(Art.ROOT + "shadow.png")
	if player_shadow == null:
		return false
	enemy_shadow = player_shadow.duplicate() as Sprite2D
	for shadow: Sprite2D in [player_shadow, enemy_shadow]:
		shadow.scale = Vector2(0.5, 0.5)
		shadow.offset = -Art.ANCHOR
		shadows.add_child(shadow)
	var actors := Node2D.new()
	actors.y_sort_enabled = true
	add_child(actors)
	var enemy_anchor := Node2D.new()
	enemy_anchor.name = "AshStalker"
	actors.add_child(enemy_anchor)
	enemy = Art.make_sprite(Art.ROOT + "ash_stalker.png")
	if enemy == null:
		return false
	enemy_anchor.add_child(enemy)
	enemy.scale = Vector2(0.5, 0.5)
	enemy.position = -Art.ANCHOR * enemy.scale
	player_anchor = Node2D.new()
	player_anchor.name = "Hero"
	actors.add_child(player_anchor)
	if mode == "baseline":
		baseline = CurrentPlayer.new()
		player_anchor.add_child(baseline)
		return baseline.setup()
	hero = Art.new()
	player_anchor.add_child(hero)
	return hero.setup(mode)


func _apply_sample(direction: String, tick: int) -> Dictionary:
	var sample := replay.sample(direction, tick)
	var player_tile: Vector2 = sample["player"] + world_offset
	var enemy_tile: Vector2 = sample["enemy"] + world_offset
	player_anchor.position = player_tile * Replay.TILE_PX
	player_shadow.position = player_anchor.position
	var enemy_anchor := enemy.get_parent() as Node2D
	enemy_anchor.position = enemy_tile * Replay.TILE_PX
	enemy_shadow.position = enemy_anchor.position
	var aim: Vector2 = sample["direction"]
	var enemy_facing := str(Replay.DIRECTIONS.find_key(-aim))
	enemy.region_rect.position.x = Art.FACINGS.find(enemy_facing) * Art.FRAME_SIZE.x
	if tick == 0:
		var attack: Dictionary = registry.get_entry("enemies", "ash_stalker")["attack"]
		warning.setup({
			"origin": enemy_tile, "dir": -aim, "shape": attack["shape"],
			"range": attack["range"], "angle_deg": attack["angle_deg"],
			"duration_ticks": replay.warning_ticks,
		}, Replay.TILE_PX, registry, 1.0 / replay.tick_hz)
	warning.visible = sample["warning"]
	warning.progress = sample["warning_progress"]
	warning.queue_redraw()
	if baseline != null:
		baseline._draw_pose(sample["action"], Replay.BASELINE_DIRECTIONS[direction], sample["frame"])
	else:
		hero.pose(direction, sample["action"], sample["frame"])
	camera.follow(player_anchor.position)
	camera.force_update_scroll()
	return sample


func _standing_heights(mode: String) -> Dictionary:
	var heights := {}
	var body: Image
	if mode != "baseline":
		body = CharacterAppearance.load_image(Art.BODY_PATH)
		if body == null:
			return {}
	for facing: String in Art.FACINGS:
		var standing: Image
		var anchor := Art.ANCHOR
		var draw_scale := float(Art.SCALES.get(mode, 1.0))
		if baseline != null:
			baseline._draw_pose("idle", Replay.BASELINE_DIRECTIONS[facing], 0)
			var sprite := baseline.body
			standing = sprite.texture.get_image().get_region(Rect2i(sprite.region_rect))
			anchor = baseline.ground_anchor
		else:
			standing = body.get_region(Art.frame_region(facing, "idle", 0))
		var bounds := standing.get_used_rect()
		heights[facing] = {
			"source_rows": bounds.size.y,
			"bottom": bounds.end.y,
			"screen_px": Art.sampled_height(standing, anchor, draw_scale),
		}
	return heights


func _trace_frame(sample: Dictionary, facing: String, tick: int, screen: Vector2) -> Dictionary:
	var follow := camera.get_screen_center_position()
	var world := player_anchor.position
	var enemy_world := (enemy.get_parent() as Node2D).position
	return {
		"direction": facing, "tick": tick, "action": sample["action"], "frame": sample["frame"],
		"player_world": [world.x, world.y], "player_screen": [screen.x, screen.y],
		"enemy_world": [enemy_world.x, enemy_world.y],
		"camera_center": [follow.x, follow.y], "warning": sample["warning"],
		"warning_progress": sample["warning_progress"],
	}


func _fail(message: String) -> void:
	push_error("JGT-1: " + message)
	get_tree().quit(1)
