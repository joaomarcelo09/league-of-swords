extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const LAST_TICK := 105
const CLEAR := Color(0, 1, 1)
const SITES := {
	"x0_y0": [Vector2i(20, 14), Vector2i(24, 14)],
	"x6_y2": [Vector2i(218, 77), Vector2i(222, 77)],
	"x7_y2": [Vector2i(240, 81), Vector2i(240, 85)],
	"props": [Vector2i(23, 16), Vector2i(29, 16)],
}
const PAN_CENTER := Vector2(7168, 2576)
const PAN_OFFSETS := [0.0, 0.24, 0.76, 4.27, 8.53]
const PROP_CELLS := {"tree": Vector2i(25, 15), "grass_tuft": Vector2i(26, 16), "rock": Vector2i(27, 17)}

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var output: String
var mode: String
var fixture_tileset: TilesetData
var atlas_path: String
var frames: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[1] not in ["configured", "fallback"] or DisplayServer.get_name() == "headless":
		_fail("Pass an external output directory and configured or fallback on a native display")
		return
	output = args[0].simplify_path()
	mode = args[1]
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/"):
		_fail("Output must be outside the project")
		return
	var folder := DirAccess.open(output)
	if folder == null or not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Use an existing empty output directory")
		return
	atlas_path = TilesetData.DEFAULT_ATLAS if mode == "fallback" else "res://assets/tiles/floor1_tiles.png"
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[2]))
	if not document is Dictionary:
		_fail("Cannot read the authored fixture tileset")
		return
	fixture_tileset = TilesetData.from_dict(document)
	if fixture_tileset == null:
		_fail("The authored tileset is required for the isolated prop fixture")
		return
	RenderingServer.set_default_clear_color(CLEAR)
	for site: String in SITES:
		if not await _walk(site):
			return
		view.free()
	if not await _pan():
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


func _build_stage(site: String, start: Vector2i) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	if site == "props":
		if not _build_props():
			return false
	else:
		var chunk_id := "floor1_" + site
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
	return source != null and source.texture.resource_path == atlas_path 		and chunk.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST


func _build_props() -> bool:
	var rows := PackedStringArray()
	for y in range(36):
		var row := ".".repeat(52)
		for prop: String in PROP_CELLS:
			var cell: Vector2i = PROP_CELLS[prop]
			if cell.y == y:
				row = row.substr(0, cell.x) + prop[0] + row.substr(cell.x + 1)
		rows.append(row)
	view.zone = Zone.load_from_strings("\n".join(rows), {
		"legend": {
			".": {"type": "grass", "walkable": true},
			"t": {"type": "grass", "walkable": false, "decor": "tree"},
			"g": {"type": "grass", "walkable": true, "decor": "grass_tuft"},
			"r": {"type": "grass", "walkable": false, "decor": "rock"},
		},
		"entry": [23, 16],
	})
	if not view.zone.is_valid():
		return false
	if mode == "fallback":
		fixture_tileset.atlas_path = atlas_path
		fixture_tileset.terrain_sources.clear()
		view.zone_view.tileset_path = "res://data/tilesets/floor1-capture.json"
	view.zone_view.tileset = fixture_tileset
	view.zone_view.build(view.zone)
	var decor := view.zone_view.decor_layer
	var foliage := decor.get_node_or_null("Foliage") as TileMapLayer
	for prop: String in PROP_CELLS:
		var layer := decor
		var source_id := ZoneView.ATLAS_SOURCE_ID
		if mode == "configured" and prop != "rock":
			source_id = ZoneView.FOLIAGE_SOURCE_ID
		if foliage != null:
			layer = foliage
			source_id = ZoneView.FOLIAGE_SOURCE_ID
		if layer.get_cell_source_id(PROP_CELLS[prop]) != source_id:
			return false
	return _matches_atlas(view.zone_view) and view.zone_view.get_index() == 0


func _walk(site: String) -> bool:
	var start: Vector2i = SITES[site][0]
	var target: Vector2i = SITES[site][1]
	if not _build_stage(site, start) or not view.zone.is_walkable(target):
		return _fail("Cannot build the walk at " + site)
	if not _has_meadow_and_flowers(site):
		return _fail("The starting frame needs meadow and flowers at " + site)
	if site != "props" and view.chunked_world.chunk_at(start) != "floor1_" + site:
		return _fail("The walk starts outside " + site)
	if view.entities_root.get_index() <= view.zone_view.get_index():
		return _fail("Actors must draw above terrain and decor")
	view.world.submit(Commands.move_to(view.player.id, target))
	for tick in range(LAST_TICK + 1):
		if tick > 0:
			view.session.step(1.0 / TICK_HZ)
			view._update_views()
		if view.world.tick_count != tick:
			return _fail("Simulation tick mismatch at %s %d" % [site, tick])
		if not await _save_frame(site, tick):
			return false
	if view.player.tile() != target:
		return _fail("Player did not finish the walk at " + site)
	return true


func _has_meadow_and_flowers(site: String) -> bool:
	var layers: Array = [view.zone_view] if site == "props" else view.chunk_views.values()
	var frame := Rect2(view.camera.position - Vector2(SIZE) / 2.0, Vector2(SIZE))
	var plain := false
	var flowers := false
	for chunk: ZoneView in layers:
		var meadow := chunk.get_node_or_null("Terrain_grass") as TileMapLayer
		var ground := meadow if meadow != null else chunk
		for cell: Vector2i in ground.get_used_cells():
			if not frame.has_point(chunk.position + chunk.tile_to_world(cell)):
				continue
			var coord := ground.get_cell_atlas_coords(cell)
			if meadow != null:
				plain = plain or coord.x < 3
				flowers = flowers or coord.x >= 3
			else:
				plain = plain or coord == Vector2i(2, 0)
				flowers = flowers or coord == Vector2i(1, 1)
	return plain and flowers


func _pan() -> bool:
	if not _build_stage("x6_y2", Vector2i(222, 80)):
		return _fail("Cannot build the chunk seam pan")
	view.entities_root.hide()
	for index in range(PAN_OFFSETS.size()):
		view.camera.pin_to(PAN_CENTER + Vector2(float(PAN_OFFSETS[index]), 0))
		if not await _save_frame("seam", index):
			return false
	return true


func _save_frame(site: String, tick: int) -> bool:
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var screen := view.player_marker.get_global_transform_with_canvas().origin
	if site != "seam" and not Rect2(Vector2.ZERO, Vector2(SIZE)).has_point(screen):
		return _fail("Player left the frame at " + site)
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE:
		return _fail("Expected a native 1280x720 frame")
	for x in range(SIZE.x):
		if image.get_pixel(x, 0) == CLEAR or image.get_pixel(x, SIZE.y - 1) == CLEAR:
			return _fail("Uncovered horizontal edge at " + site)
	for y in range(SIZE.y):
		if image.get_pixel(0, y) == CLEAR or image.get_pixel(SIZE.x - 1, y) == CLEAR:
			return _fail("Uncovered vertical edge at " + site)
	var name := "%s-%03d.png" % [site, tick]
	if image.save_png(output.path_join(name)) != OK:
		return _fail("Cannot write " + name)
	var player := view.player.pos
	var camera := view.camera.position
	frames.append({
		"image": name, "world_tick": view.world.tick_count, "player": [player.x, player.y],
		"camera": [camera.x, camera.y], "zoom": view.camera.zoom.x,
		"pose": [view.player_sprite.current_anim, view.player_sprite.current_dir, view.player_sprite.current_frame],
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-6 capture: " + message)
	quit(1)
	return false
