extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const CONFIGURED_ATLAS := "res://assets/tiles/floor1_tiles.png"
const FALLBACK_ATLAS := "res://assets/tiles/world_tiles.png"
const SEAM_START_CENTER := Vector2(6096, 2576)
const SAMPLING_CENTER := Vector2(224.0 * 32, 80.5 * 32)
const INTEGER_OFFSETS := [-33.0, -16.0, -4.0, -1.0, 0.0, 1.0, 4.0, 16.0, 33.0]
const FRACTIONAL_OFFSETS := [0.0, 0.10, 0.24, 0.26, 0.49, 0.51, 0.74, 0.76, 0.9, 1.0, 4.27, 8.53, 12.8, 17.07, 21.33, 25.6]
const TIE_OFFSETS := [-1.5, -0.5, 0.5, 1.5]

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var frames: Array[Dictionary] = []
var output: String
var expected_atlas: String
var sampling_layers: int = 0


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [2, 3] or args[1] not in ["configured", "fallback"] or DisplayServer.get_name() == "headless":
		_fail("Pass an external output directory and configured or fallback on a native display")
		return
	if args.size() == 3 and args[2] != "sampling":
		_fail("The optional third argument must be sampling")
		return
	output = args[0].simplify_path()
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/"):
		_fail("Output must be outside the project")
		return
	expected_atlas = CONFIGURED_ATLAS if args[1] == "configured" else FALLBACK_ATLAS
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		_fail("Cannot create the capture directory")
		return
	var folder := DirAccess.open(output)
	if folder == null or not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Use an empty capture directory")
		return
	if args.size() == 3:
		if await _capture_sampling():
			_write_manifest()
		return
	if not _build_stage(Vector2i(190, 80)):
		_fail("Could not build the production seam fixture with " + expected_atlas)
		return
	view.camera.follow(Vector2.ZERO)
	if view.camera.position != Vector2(SIZE) / 2.0:
		_fail("The northwest camera clamp differs from the native viewport midpoint")
		return
	if not await _save_frame("edge", 0):
		return
	view._update_views()
	if not await _walk_seam():
		return
	view.free()
	if not _build_stage(Vector2i(78, 42)):
		_fail("Could not build the production door fixture")
		return
	if not await _enter_workshop():
		return
	_write_manifest()


func _write_manifest() -> void:
	var manifest := FileAccess.open(output.path_join("manifest.json"), FileAccess.WRITE)
	if manifest == null:
		_fail("Cannot write the capture manifest")
		return
	manifest.store_string(JSON.stringify({
		"viewport": [SIZE.x, SIZE.y],
		"zoom": 1.0,
		"tile_px": 32,
		"tick_hz": TICK_HZ,
		"atlas": expected_atlas,
		"sampling_layers": sampling_layers,
		"frames": frames,
	}, "\t"))
	manifest.close()
	quit()


func _build_stage(start: Vector2i) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.chunked_world = ChunkedWorld.load_file(MainView.WORLD_PATH, MainView.ZONES_DIR, MainView.START_CHUNK)
	if not view.chunked_world.is_valid():
		return false
	view.zone = ChunkedZone.new(view.chunked_world)
	if not view.zone.is_walkable(start):
		return false
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	view._ensure_chunks_root()
	view._sync_chunk_views()
	if view.chunk_views.size() != view.chunked_world.loaded_ids().size():
		return false
	for chunk: ZoneView in view.chunk_views.values():
		var source := chunk.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
		if source == null or source.texture.resource_path != expected_atlas:
			return false
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	view.session = GameSession.new(view.zone, view.registry, null, null, rng)
	view.session.zone_loader = view._load_travel_zone
	view.world = view.session.world
	view.player = view.session.spawn_player(start)
	if view.player == null or not is_equal_approx(view.world.tick_length, 1.0 / TICK_HZ):
		return false
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	view._create_npc_views()
	view.camera = GameCamera.new(view.registry)
	view.add_child(view.camera)
	view.camera.make_current()
	view._update_camera_bounds()
	view._update_views()
	return view.player_sprite != null and view.zone_view.tile_px == 32 and view.camera.zoom == Vector2.ONE


func _walk_seam() -> bool:
	var start_chunk := view.chunked_world.chunk_at(view.player.tile())
	var target := Vector2i(194, 80)
	var end_chunk := view.chunked_world.chunk_at(target)
	if start_chunk != "floor1_x5_y2" or end_chunk != "floor1_x6_y2":
		return _fail("The seam fixture no longer straddles the expected chunks")
	view.world.submit(Commands.move_to(view.player.id, target))
	var crossed := false
	for tick in range(73):
		if tick > 0:
			_step()
		if view.chunked_world.chunk_at(view.player.tile()) == end_chunk:
			crossed = true
		if not await _save_frame("seam", tick):
			return false
	if not crossed or view.player.tile() != target:
		return _fail("The player did not walk across the real chunk seam")
	return true


func _capture_sampling() -> bool:
	if not _build_stage(Vector2i(224, 80)):
		return _fail("Could not build the production sampling fixture")
	view.entities_root.hide()
	var layers: Array[TileMapLayer] = []
	for chunk: ZoneView in view.chunk_views.values():
		for child: Node in chunk.get_children():
			if child is TileMapLayer:
				if child.material is ShaderMaterial:
					layers.append(child as TileMapLayer)
			elif child is CanvasItem:
				child.hide()
		for label: Label in chunk.fork_labels:
			label.hide()
	sampling_layers = layers.size()
	view.camera.pin_to(SAMPLING_CENTER)
	if not await _save_frame("reference", 0):
		return false
	for axis: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
		if not await _sample_axis(axis, "integer", INTEGER_OFFSETS):
			return false
		if not await _sample_axis(axis, "fractional", FRACTIONAL_OFFSETS):
			return false
		if not await _sample_axis(axis, "tie", TIE_OFFSETS):
			return false
	view.camera.zoom = Vector2.ONE * 1.25
	view.camera.pin_to(SAMPLING_CENTER + Vector2(0.49, 0.51))
	if not await _save_frame("guard-on", 0):
		return false
	for layer: TileMapLayer in layers:
		layer.material = null
	return await _save_frame("guard-off", 0)


func _sample_axis(axis: Vector2i, group: String, offsets: Array) -> bool:
	var sequence := "%s-%d%d" % [group, axis.x, axis.y]
	for index in range(offsets.size()):
		view.camera.pin_to(SAMPLING_CENTER + Vector2(axis) * float(offsets[index]))
		if not await _save_frame(sequence, index):
			return false
	return true


func _enter_workshop() -> bool:
	view.world.submit(Commands.move_to(view.player.id, Vector2i(78, 41)))
	for tick in range(25):
		if tick > 0:
			_step()
		if not await _save_frame("door", tick):
			return false
	if view.session.zone_id != "orrin_workshop" or view.in_chunked_mode() or not view.chunk_views.is_empty():
		return _fail("The production door did not replace the floor with Orrin's Workshop")
	var source := view.zone_view.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	if source == null or source.texture.resource_path != expected_atlas:
		return _fail("The workshop used an unexpected base atlas")
	if view.camera.position != view.camera.map_bounds.get_center():
		return _fail("The small workshop did not center within its camera bounds")
	return true


func _step() -> void:
	view.session.step(1.0 / TICK_HZ)
	view._update_views()


func _save_frame(sequence: String, tick: int) -> bool:
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	if sequence == "seam" and tick == 0:
		var screen_position := view.player_marker.get_global_transform_with_canvas().origin
		if view.camera.position != SEAM_START_CENTER or not Rect2(Vector2.ZERO, Vector2(SIZE)).has_point(screen_position):
			return _fail("seam-000 requires camera %s and a visible player, got camera %s, player screen %s" % [
				SEAM_START_CENTER, view.camera.position, screen_position
			])
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE:
		return _fail("Expected a native 1280×720 frame")
	var name := "%s-%03d.png" % [sequence, tick]
	if image.save_png(output.path_join(name)) != OK:
		return _fail("Cannot write " + name)
	var pos := view.player.pos
	var camera := view.camera.position
	frames.append({
		"image": name,
		"sequence_tick": tick,
		"world_tick": view.world.tick_count,
		"zone": view.session.zone_id,
		"player": [pos.x, pos.y],
		"camera": [camera.x, camera.y],
		"zoom": view.camera.zoom.x,
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-3 capture: " + message)
	quit(1)
	return false
