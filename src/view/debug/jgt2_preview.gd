extends Node2D

const Args = preload("res://src/view/debug/screenshot_runner.gd")
const Art = preload("res://src/view/debug/jgt1_art.gd")
const Meadow = preload("res://src/view/debug/jgt1_meadow.gd")
const Replay = preload("res://src/view/debug/jgt1_replay.gd")
const CurrentPlayer = preload("res://src/view/player_design_sprite.gd")
const StagedPlayer = preload("res://src/view/debug/jgt2_art.gd")
const ZONES_DIR := "res://data/zones/floor1"
const SITES := {
	"meadow": [Replay.CHUNK, Vector2(20.5, 16.5), "grass"],
	"town": ["floor1_x4_y2", Vector2(6.5, 12.5), "town_floor"],
}
const ROUTES := ["south", "north", "east", "west", "east-west"]
const TURN_ROUTE := "east-west"
const FIRST_WALK_TICK := 37
const WALK_TICKS := 41
const SETTLE_TICKS := 8

var registry := DataRegistry.new()
var replay: Replay
var floor_map: ChunkedWorld
var world: WorldSim
var entity: Entity
var camera: GameCamera
var marker: Node2D
var current: CurrentPlayer
var prototype: Art
var staged: StagedPlayer
var center: Vector2


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := Args.parse_args(OS.get_cmdline_user_args())
	var mode: Variant = args.get("jgt2-mode")
	var site: Variant = args.get("jgt2-site")
	var output: Variant = args.get("jgt2-output")
	if mode not in ["current", "prototype", "staged"] or not SITES.has(site):
		_fail("Choose an art mode and site with tools/capture_jgt2.sh")
		return
	if not Args.is_valid_screenshot_value(output) or not str(output).is_absolute_path():
		_fail("Choose an absolute external capture directory")
		return
	if DisplayServer.get_name() == "headless" or get_viewport_rect().size != Vector2(Replay.SIZE):
		_fail("Expected a native 1280×720 viewport with a display")
		return
	registry.load_dir("res://data")
	replay = Replay.new(registry)
	if not _build_stage(str(site)) or not _add_player(str(mode)):
		_fail("Could not load the terrain or the player layers")
		return
	var traces := {}
	for route: String in ROUTES:
		var folder := str(output).path_join(route)
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			_fail("Cannot create %s" % folder)
			return
		var trace: Array = await _capture_route(route, folder, str(SITES[site][2]))
		if trace.is_empty():
			return
		traces[route] = trace
	var manifest := FileAccess.open(str(output).path_join("manifest.json"), FileAccess.WRITE)
	if manifest == null:
		_fail("Cannot write capture manifest")
		return
	manifest.store_string(JSON.stringify({
		"site": site, "mode": mode, "viewport": [Replay.SIZE.x, Replay.SIZE.y],
		"zoom": camera.zoom.x, "tile_px": Replay.TILE_PX, "tick_hz": replay.tick_hz,
		"camera_center": _point(center * Replay.TILE_PX), "routes": traces,
	}, "\t"))
	manifest.close()
	get_tree().quit()


func _build_stage(site: String) -> bool:
	var chunk: String = SITES[site][0]
	floor_map = ChunkedWorld.load_file(ZONES_DIR + "/world.json", ZONES_DIR, chunk)
	var start_zone := floor_map.zone_for(chunk)
	if not floor_map.is_valid() or start_zone == null:
		return false
	center = Vector2(floor_map.chunk_offset(chunk)) + Vector2(SITES[site][1])
	var center_px := center * Replay.TILE_PX
	var coverage := Rect2(center_px - Vector2(800, 520), Vector2(1600, 1040))
	var visible_chunks: Array[String] = []
	for id: String in floor_map.loaded_ids():
		var zone := floor_map.zone_for(id)
		var offset := floor_map.chunk_offset(id)
		var bounds := Rect2(Vector2(offset * Replay.TILE_PX), Vector2(zone.width, zone.height) * Replay.TILE_PX)
		if coverage.intersects(bounds):
			var view := ZoneView.new(registry)
			view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			view.position = bounds.position
			view.build(zone, _tile_type.bind(offset))
			add_child(view)
			visible_chunks.append(id)
	if site == "meadow":
		var meadow := Meadow.new()
		if not meadow.setup(floor_map, visible_chunks):
			meadow.free()
			return false
		add_child(meadow)
	world = WorldSim.new(start_zone, registry)
	camera = GameCamera.new(registry)
	camera.zoom = Vector2.ONE
	add_child(camera)
	camera.pin_to(center_px)
	camera.make_current()
	camera.force_update_scroll()
	return true


func _add_player(mode: String) -> bool:
	marker = Node2D.new()
	add_child(marker)
	current = CurrentPlayer.new()
	marker.add_child(current)
	current.visible = mode == "current"
	if not current.setup():
		return false
	if mode == "current":
		var shadow := Polygon2D.new()
		shadow.polygon = PackedVector2Array([Vector2(-12, 0), Vector2(-8, -3), Vector2(8, -3),
			Vector2(12, 0), Vector2(8, 3), Vector2(-8, 3)])
		shadow.color = Color(0, 0, 0, 0.3)
		marker.add_child(shadow)
		marker.move_child(shadow, 0)
		return true
	if mode == "prototype":
		var shadow := Art.make_sprite(Art.ROOT + "shadow.png")
		if shadow == null:
			return false
		shadow.scale = Vector2.ONE * float(Art.SCALES["b"])
		shadow.position = -Art.ANCHOR * shadow.scale
		marker.add_child(shadow)
		prototype = Art.new()
		marker.add_child(prototype)
		return prototype.setup("b")
	staged = StagedPlayer.new()
	marker.add_child(staged)
	return staged.setup()


func _begin_route(route: String) -> void:
	entity = Entity.new(0, "player", center, replay.walk_speed, 1.0)
	current.reset_design()
	current.idle_time = 0.0
	current.facing = Replay.BASELINE_DIRECTIONS["east" if route == TURN_ROUTE else route]


func _capture_route(route: String, folder: String, terrain: String) -> Array:
	_begin_route(route)
	var walk_end := FIRST_WALK_TICK + WALK_TICKS
	if route == TURN_ROUTE:
		walk_end += WALK_TICKS
	var trace := []
	for tick in range(walk_end + SETTLE_TICKS):
		var sample := _apply_tick(route, tick, walk_end)
		if sample.is_empty():
			return []
		if _tile_type(Vector2i(entity.pos.floor()), Vector2i.ZERO) != terrain:
			_fail("%s leaves %s at tick %d" % [route, terrain, tick])
			return []
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path := folder.path_join("%03d.png" % tick)
		if image == null or image.get_size() != Replay.SIZE or image.save_png(path) != OK:
			_fail("Cannot write native frame %s" % path)
			return []
		sample["player_screen"] = _point(marker.get_global_transform_with_canvas().origin)
		trace.append(sample)
	return trace


func _apply_tick(route: String, tick: int, walk_end: int) -> Dictionary:
	world.tick_count = tick
	var moving := tick >= FIRST_WALK_TICK and tick < walk_end
	var heading := route
	if route == TURN_ROUTE:
		heading = "east" if tick < FIRST_WALK_TICK + WALK_TICKS else "west"
	if moving:
		entity.walking_direction = Replay.DIRECTIONS[heading]
		var step := replay.walk_speed * world.tick_length
		entity.pos += entity.walking_direction * step
		entity.walking_distance += step
		entity.walking_tick = tick
	marker.position = entity.pos * Replay.TILE_PX
	current.sync_player(entity, world, [], 0.0 if tick == 0 else world.tick_length)
	var direction := str(CurrentPlayer.DIRECTIONS.get(current.current_dir, ""))
	var frame: int = current.current_frame
	var action: String = current.current_anim
	var expected_action := "walk" if moving else "idle"
	if action != expected_action or direction != heading or frame < 0 or frame >= int(StagedPlayer.FRAME_COUNTS[expected_action]):
		_fail("%s tick %d expected %s/%s but got %s/%s frame %d" % [
			route, tick, heading, expected_action, direction, action, frame,
		])
		return {}
	var sample := {"tick": tick, "direction": direction, "action": action, "current_frame": frame,
		"distance_tiles": entity.walking_distance, "player_world": _point(marker.position)}
	if prototype != null:
		prototype.pose(direction, action, frame)
	if staged != null:
		if action == "walk":
			frame = staged.walk_frame(direction, entity.walking_distance * Replay.TILE_PX)
		var pose := staged.draw_pose(direction, action, frame)
		if pose.is_empty():
			_fail("%s tick %d has no staged pose for %s/%s frame %d" % [route, tick, direction, action, frame])
			return {}
		sample["pose"] = pose
	sample["frame"] = frame
	return sample


func _tile_type(tile: Vector2i, offset: Vector2i) -> String:
	var world_tile := tile + offset
	var zone := floor_map.zone_at(world_tile)
	return zone.tile_type(floor_map.local_tile_at(world_tile)) if zone != null else ""


func _point(pixel: Vector2) -> Array:
	return [pixel.x, pixel.y]


func _fail(message: String) -> void:
	push_error("JGT-2: " + message)
	get_tree().quit(1)
