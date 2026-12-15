extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const LAST_TICK := 150
const CLEAR := Color(0, 1, 1)
const ROUTES := {
	"east_exit": [Vector2i(153, 64), Vector2i(160, 64)],
	"seam_corner": [Vector2i(156, 61), Vector2i(156, 65)],
	"x6_y2_fork": [Vector2i(199, 65), Vector2i(202, 65), Vector2i(202, 68)],
}
const LANDMARKS := {
	"east_exit": {
		Vector2i(156, 64): "road", Vector2i(157, 64): "path",
		Vector2i(159, 64): "path", Vector2i(160, 64): "path",
	},
	"seam_corner": {
		Vector2i(156, 63): "road", Vector2i(157, 63): "grass",
		Vector2i(156, 64): "road", Vector2i(157, 64): "path",
		Vector2i(156, 66): "road", Vector2i(157, 66): "grass",
	},
	"x6_y2_fork": {
		Vector2i(200, 65): "path", Vector2i(202, 64): "path",
		Vector2i(202, 65): "path", Vector2i(202, 66): "path",
		Vector2i(203, 66): "path", Vector2i(204, 66): "grass",
	},
}
const PAN_CENTER := Vector2(5024, 2048)
const FORK_PAN_CENTER := Vector2(6480, 2048)
const PATH_MASKS := {
	"east_exit": {Vector2i(157, 64): 1, Vector2i(159, 64): 1, Vector2i(160, 64): 1},
	"seam_corner": {Vector2i(157, 64): 1},
	"x6_y2_fork": {Vector2i(200, 65): 4, Vector2i(202, 64): 1, Vector2i(202, 65): 0,
		Vector2i(202, 66): 8, Vector2i(203, 66): 2},
}
const PAN_AXES := [Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]
const PAN_OFFSETS := {
	"integer": [-4.0, -1.0, 1.0, 4.0],
	"fractional": [-4.27, -0.76, -0.24, 0.24, 0.49, 0.51, 0.76, 4.27],
	"tie": [-1.5, -0.5, 0.5, 1.5],
}

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var output: String
var atlas_path: String
var candidate: bool
var frames: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[1] not in ["configured", "fallback"] or args[2] not in ["before", "after"] or DisplayServer.get_name() == "headless":
		_fail("Pass an external output directory, atlas mode and revision on a native display")
		return
	output = args[0].simplify_path()
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/"):
		_fail("Output must be outside the project")
		return
	var folder := DirAccess.open(output)
	if folder == null or not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Use an existing empty output directory")
		return
	atlas_path = TilesetData.DEFAULT_ATLAS if args[1] == "fallback" else "res://assets/tiles/floor1_tiles.png"
	candidate = args[2] == "after"
	RenderingServer.set_default_clear_color(CLEAR)
	for site: String in ROUTES:
		if not await _walk(site):
			return
		view.free()
	if not await _pan():
		return
	view.free()
	if not await _fork_pan():
		return
	view.free()
	var trace := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if trace == null:
		_fail("Cannot open the capture trace")
		return
	trace.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "atlas": atlas_path,
		"tick_hz": TICK_HZ, "frames": frames}, "\t") + "\n")
	var error := trace.get_error()
	trace.close()
	quit(OK if error == OK else 1)


func _build_stage(start: Vector2i) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	var chunk_id := _chunk_id(start)
	view.chunked_world = ChunkedWorld.load_file(MainView.WORLD_PATH, MainView.ZONES_DIR, chunk_id)
	if not view.chunked_world.is_valid():
		return false
	view.zone = ChunkedZone.new(view.chunked_world)
	view._ensure_chunks_root()
	view._sync_chunk_views()
	if view.chunk_views.size() != view.chunked_world.loaded_ids().size():
		return false
	for chunk: ZoneView in view.chunk_views.values():
		if not _matches_atlas(chunk):
			return false
	if not view.zone.is_walkable(start):
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	view.session = GameSession.new(view.zone, view.registry, null, null, rng)
	view.world = view.session.world
	view.player = view.session.spawn_player(start)
	if view.player == null or not is_equal_approx(view.world.tick_length, 1.0 / TICK_HZ):
		return false
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	view.camera = GameCamera.new(view.registry)
	view.add_child(view.camera)
	view.camera.make_current()
	view._update_camera_bounds()
	view._update_views()
	return view.player_sprite != null and view.zone_view.tile_px == 32 and view.camera.zoom == Vector2.ONE


func _matches_atlas(chunk: ZoneView) -> bool:
	if not chunk.tile_set.has_source(ZoneView.ATLAS_SOURCE_ID):
		return false
	var source := chunk.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	return source != null and source.texture.resource_path == atlas_path \
		and chunk.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST


func _chunk_id(world_tile: Vector2i) -> String:
	var cell := (Vector2(world_tile) / 32.0).floor()
	return "floor1_x%d_y%d" % [cell.x, cell.y]


func _verify_landmarks(site: String) -> bool:
	var landmarks: Dictionary = LANDMARKS[site]
	for world_tile: Vector2i in landmarks:
		var chunk_id := view.chunked_world.chunk_at(world_tile)
		var expected_id := _chunk_id(world_tile)
		var chunk := view.chunk_views.get(chunk_id) as ZoneView
		var cell := world_tile - view.chunked_world.chunk_offset(chunk_id)
		var kind: String = landmarks[world_tile]
		if chunk_id != expected_id or chunk == null or chunk.current_zone.tile_type(cell) != kind:
			return _fail("Unexpected terrain at %s %s" % [site, world_tile])
		if chunk.position != Vector2(view.chunked_world.chunk_offset(chunk_id) * 32):
			return _fail("Unexpected chunk registration at " + chunk_id)
		if candidate or kind == "grass":
			var layer := chunk.get_node_or_null("Terrain_" + kind) as TileMapLayer
			if layer == null or layer.get_cell_source_id(cell) != ZoneView.ATLAS_SOURCE_ID:
				return _fail("Missing native terrain at " + str(world_tile))
			var atlas := layer.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
			if atlas.texture_region_size != Vector2i(64, 64) or layer.scale != Vector2(0.5, 0.5):
				return _fail("Unexpected native sampling at " + str(world_tile))
			if candidate and kind == "path" and not _verify_path_shoulder(chunk, world_tile, cell, site):
				return false
	return true


func _verify_path_shoulder(chunk: ZoneView, world_tile: Vector2i, cell: Vector2i, site: String) -> bool:
	var masks: Dictionary = PATH_MASKS[site]
	var mask: int = masks[world_tile]
	var shoulder := chunk.get_node_or_null("PathShoulders") as TileMapLayer
	if mask == 0:
		if shoulder != null and shoulder.get_cell_source_id(cell) != -1:
			return _fail("Unexpected shoulder inside the fork at " + str(world_tile))
		return true
	var expected := Vector2i(mask - 1, 1 + TilesetData.variant_index(world_tile, 4))
	if shoulder == null or shoulder.get_cell_atlas_coords(cell) != expected:
		return _fail("Incorrect grass-facing shoulder at " + str(world_tile))
	if shoulder.scale != Vector2(0.5, 0.5) or shoulder.tile_set.tile_size != Vector2i(64, 64):
		return _fail("Shoulder sampling mismatch at " + str(world_tile))
	return true


func _walk(site: String) -> bool:
	var route: Array = ROUTES[site]
	if not _build_stage(route[0]):
		return _fail("Cannot build " + site)
	if not _verify_landmarks(site):
		return false
	for target: Vector2i in route:
		if not view.zone.is_walkable(target):
			return _fail("Route endpoint is blocked at " + str(target))
	var leg := 1
	for tick in range(LAST_TICK + 1):
		if tick > 0:
			view.session.step(1.0 / TICK_HZ)
			view._update_views()
		if view.world.tick_count != tick or view.camera.pinned or view.camera.zoom != Vector2.ONE:
			return _fail("Tick or camera mismatch at %s %d" % [site, tick])
		if not await _save_frame(site, tick):
			return false
		if leg < route.size() and _at_waypoint(route[leg - 1]):
			view.world.submit(Commands.move_to(view.player.id, route[leg]))
			leg += 1
	if not _at_waypoint(route.back()):
		return _fail("Player did not finish the route at " + site)
	return true


func _at_waypoint(cell: Vector2i) -> bool:
	return view.player.pos.distance_to(WorldSim.tile_center(cell)) <= view.world.arrival_epsilon


func _pan() -> bool:
	if not _build_stage(Vector2i(156, 63)):
		return _fail("Cannot build the chunk seam pan")
	if not _verify_landmarks("seam_corner"):
		return false
	var north := view.chunk_views["floor1_x4_y1"] as ZoneView
	var south := view.chunk_views["floor1_x4_y2"] as ZoneView
	var edge := north.road_edge_layers[1]
	if edge == null or edge.get_cell_atlas_coords(Vector2i(28, 31)) != Vector2i.RIGHT:
		return _fail("Missing right edge beside the grass at (156, 63)")
	if south.road_edge_layers[1].get_cell_source_id(Vector2i(28, 0)) != -1:
		return _fail("Unexpected edge across the connecting path at (156, 64)")
	if candidate and (edge.scale != Vector2(0.5, 0.5) or edge.tile_set.tile_size != Vector2i(64, 64)):
		return _fail("Unexpected road edge sampling at the seam")
	return await _pan_at("pan", PAN_CENTER)


func _fork_pan() -> bool:
	if not _build_stage(Vector2i(202, 65)):
		return _fail("Cannot build the fork seam pan")
	if not _verify_landmarks("x6_y2_fork"):
		return false
	for chunk: ZoneView in view.chunk_views.values():
		for label: Label in chunk.fork_labels:
			label.hide()
	return await _pan_at("pan-fork", FORK_PAN_CENTER)


func _pan_at(sequence: String, center: Vector2) -> bool:
	view.entities_root.hide()
	view.camera.pin_to(center)
	if not await _save_frame(sequence + "-reference", 0):
		return false
	for group: String in PAN_OFFSETS:
		var offsets: Array = PAN_OFFSETS[group]
		for axis: Vector2 in PAN_AXES:
			for index in range(offsets.size()):
				view.camera.pin_to(center + axis * float(offsets[index]))
				if not await _save_frame("%s-%s-%d%d" % [sequence, group, int(axis.x), int(axis.y)], index):
					return false
	return true


func _save_frame(site: String, tick: int) -> bool:
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var screen := view.player_marker.get_global_transform_with_canvas().origin
	if not site.begins_with("pan-") and not Rect2(Vector2.ZERO, Vector2(SIZE)).has_point(screen):
		return _fail("Player left the frame at " + site)
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE:
		return _fail("Expected a native 1280x720 frame")
	var name := "%s-%03d.png" % [site, tick]
	if image.save_png(output.path_join(name)) != OK:
		return _fail("Cannot write " + name)
	var player := view.player.pos
	var camera := view.camera.get_screen_center_position()
	frames.append({
		"image": name, "world_tick": view.world.tick_count, "player": [player.x, player.y],
		"camera": [camera.x, camera.y], "zoom": view.camera.zoom.x,
		"pose": [view.player_sprite.current_anim, view.player_sprite.current_dir, view.player_sprite.current_frame],
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-7 capture: " + message)
	quit(1)
	return false
