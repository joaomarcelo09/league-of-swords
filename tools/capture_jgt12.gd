extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const APPROACH := Vector2i(62, 58)
const SITES := {
	"red-house": [Vector2i(60, 50), Vector2i(61, 47), Vector2i(58, 45), "house_a_ridge_l"],
	"slate-house": [APPROACH, Vector2i(61, 55), Vector2i(58, 53), "house_b_ridge_l"],
	"workshop-street": [Vector2i(81, 42), Vector2i(81, 40), Vector2i(75, 37), "shop_parapet_l"],
	"standalone": [Vector2i(7, 3), Vector2i(8, 5), Vector2i(3, 2), "house"],
	"tavi-approach": [Vector2i(62, 61), Vector2i(62, 55), Vector2i(62, 56), "shop_parapet_m"],
}

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var output: String
var trace: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[1] not in ["configured", "legacy"] or DisplayServer.get_name() == "headless":
		_fail("Pass an empty external output directory and atlas mode on a native display")
		return
	output = args[0].simplify_path()
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/") or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Output directory must be empty")
		return
	var atlas := TilesetData.DEFAULT_ATLAS if args[1] == "legacy" else "res://assets/tiles/floor1_tiles.png"
	for site: String in SITES:
		if not await _capture_site(site, atlas):
			return
		view.free()
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Cannot write capture trace")
		return
	file.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "tick_hz": TICK_HZ, "atlas": atlas, "frames": trace}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _build_stage(site: String, start: Vector2i, atlas: String) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	if view.zone_view.load_tileset().atlas_path != atlas:
		return false
	if site == "standalone":
		var stem := MainView.ZONES_DIR.path_join("floor1")
		view.zone = Zone.load_files(stem + ".map", stem + ".json")
		if not view.zone.is_valid():
			return false
		view.zone_view.build(view.zone)
	else:
		var chunk := Vector2i(Vector2(start) / 32.0)
		var id := "floor1_x%d_y%d" % [chunk.x, chunk.y]
		view.chunked_world = ChunkedWorld.load_file(MainView.WORLD_PATH, MainView.ZONES_DIR, id)
		if not view.chunked_world.is_valid():
			return false
		view.zone = ChunkedZone.new(view.chunked_world)
		view._ensure_chunks_root()
		view._sync_chunk_views()
		if view.chunk_views.size() != view.chunked_world.loaded_ids().size():
			return false
		for chunk_view: ZoneView in view.chunk_views.values():
			if chunk_view.tileset.atlas_path != atlas:
				return false
	if not view.zone.is_walkable(start):
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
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
	view._update_views()
	return view.player_sprite != null and view.zone_view.tile_px == 32 and view.camera.zoom == Vector2.ONE


func _capture_site(site: String, atlas: String) -> bool:
	var route: Array = SITES[site]
	var start: Vector2i = route[0]
	var focus: Vector2i = route[1]
	var landmark: Vector2i = route[2]
	if not _build_stage(site, start, atlas) or view.zone.decor_at(landmark) != route[3]:
		return _fail("Cannot frame " + site)
	view.camera.pin_to(view.zone_view.tile_to_world(focus))
	if site != "tavi-approach":
		view.entities_root.hide()
		return await _save_frame(site)
	var entrance := APPROACH + Vector2i.UP
	if view.zone.decor_at(entrance) != "house_b_door" or not view.zone.is_walkable(entrance):
		return _fail("Tavi's door moved")
	if view.zone.find_path(start, APPROACH).is_empty() or view.zone.find_path(APPROACH, entrance).is_empty():
		return _fail("Tavi's door is unreachable")
	if not await _save_frame(site):
		return false
	view.world.submit(Commands.move_to(view.player.id, APPROACH))
	for tick in range(1, 61):
		view.session.step(1.0 / TICK_HZ)
		view._update_views()
		if view.world.tick_count != tick or view.session.zone_id != "floor1" or not view.zone.is_walkable(view.player.tile()):
			return _fail("Simulation changed during Tavi's approach")
		if tick % 3 == 0 and not await _save_frame(site):
			return false
	if view.player.pos.distance_to(WorldSim.tile_center(APPROACH)) > view.world.arrival_epsilon:
		return _fail("Hero did not stop directly in front of Tavi's door")
	return true


func _save_frame(site: String) -> bool:
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or view.camera.zoom != Vector2.ONE:
		return _fail("Expected a native 1280×720 frame at zoom 1")
	var name := "%s-%03d.png" % [site, view.world.tick_count]
	if image.save_png(output.path_join(name)) != OK:
		return _fail("Cannot save " + name)
	var camera := view.camera.get_screen_center_position()
	var player := view.player.pos
	trace.append({
		"site": site, "image": name, "tick": view.world.tick_count, "zoom": view.camera.zoom.x,
		"camera": [camera.x, camera.y], "player": [player.x, player.y],
		"pose": [view.player_sprite.current_anim, view.player_sprite.current_dir, view.player_sprite.current_frame],
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-12 capture: " + message)
	quit(1)
	return false
