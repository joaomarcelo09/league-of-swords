extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const SITES := {
	"town-fountain": [Vector2i(91, 59), Vector2i(94, 60), Vector2i(93, 60), "fountain"],
	"tower": [Vector2i(91, 59), Vector2i(96, 63), Vector2i(95, 63), "tower", Vector2i(102, 59)],
	"supply-lane": [Vector2i(50, 58), Vector2i(57, 59), Vector2i(64, 59), "crate", Vector2i(58, 59)],
	"southeast-court": [Vector2i(121, 88), Vector2i(127, 87), Vector2i(142, 91), "torch", Vector2i(126, 88)],
	"rubble": [Vector2i(229, 19), Vector2i(229, 19), Vector2i(225, 17), "rubble"],
	"boss-gate": [Vector2i(166, 123), Vector2i(166, 123), Vector2i(166, 127), "gate", Vector2i(166, 125)],
	"classic-fountain": [Vector2i(7, 8), Vector2i(9, 8), Vector2i(8, 7), "fountain"],
	"classic-arena": [Vector2i(42, 31), Vector2i(45, 32), Vector2i(42, 30), "bones"],
	"isolated": [Vector2i(2, 1), Vector2i(2, 1), Vector2i(1, 1), "fountain"],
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
	if args.size() != 2 or args[1] not in ["configured", "fallback"] or DisplayServer.get_name() == "headless":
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
	var atlas := TilesetData.DEFAULT_ATLAS if args[1] == "fallback" else "res://assets/tiles/floor1_tiles.png"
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
	if site.begins_with("classic-"):
		var stem := MainView.ZONES_DIR.path_join("floor1")
		view.zone = Zone.load_files(stem + ".map", stem + ".json")
		if not view.zone.is_valid():
			return false
		view.zone_view.build(view.zone)
	elif site == "isolated":
		view.zone = Zone.load_from_strings(".....\n.f.t.\n.....", {
			"legend": {
				".": {"type": "floor", "walkable": true},
				"f": {"type": "floor", "walkable": false, "decor": "fountain"},
				"t": {"type": "floor", "walkable": false, "decor": "tower"},
			},
			"entry": [2, 1],
		})
		if not view.zone.is_valid():
			return false
		view.zone_view.tileset_path = "res://data/tilesets/isolated_fixture.json"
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
	rng.seed = 13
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
	if not _build_stage(site, start, atlas):
		return _fail("Cannot build " + site)
	var role := view.zone.tile_type(landmark) if site == "boss-gate" else view.zone.decor_at(landmark)
	if role != route[3]:
		return _fail("Cannot frame " + site)
	var center := view.zone_view.tile_to_world(focus)
	var travel := Vector2(256, 192) if site == "tower" else Vector2.ZERO
	view.camera.pin_to(center - travel * 0.5)
	if not await _save_frame(site):
		return false
	if route.size() == 4:
		return true
	var approach: Vector2i = route[4]
	if view.zone.find_path(start, approach).is_empty():
		return _fail("Approach is unreachable for " + site)
	view.world.submit(Commands.move_to(view.player.id, approach))
	for tick in range(1, 61):
		view.session.step(1.0 / TICK_HZ)
		view._update_views()
		view.camera.pin_to(center + travel * (float(tick) / 60.0 - 0.5))
		if view.world.tick_count != tick or view.session.zone_id != "floor1" or not view.zone.is_walkable(view.player.tile()):
			return _fail("Simulation changed during " + site)
		if tick % 6 == 0 and not await _save_frame(site):
			return false
	if site == "tower":
		return await _capture_tower_streaming(center)
	return true


func _capture_tower_streaming(center: Vector2) -> bool:
	view.camera.pin_to(center)
	var chunked := view.chunked_world
	if not await _save_frame("tower-full"):
		return false
	var radius := chunked.map.load_radius
	_set_loaded(Vector2i(93, 58), 0)
	if view.chunk_views.size() != 1 or not view.chunk_views.has("floor1_x2_y1"):
		return _fail("Expected only the northwest tower chunk")
	if not await _save_frame("tower-partial"):
		return false
	_set_loaded(Vector2i(220, 88), 0)
	if view.chunk_views.size() != 1 or view.chunk_views.has("floor1_x2_y1"):
		return _fail("Expected all tower chunks to unload")
	if not await _save_frame("tower-unloaded"):
		return false
	_set_loaded(Vector2i(99, 70), radius)
	if not view.chunk_views.has("floor1_x2_y1") or not view.chunk_views.has("floor1_x3_y2"):
		return _fail("Expected the tower chunks to reload from the other side")
	return await _save_frame("tower-reloaded")


func _set_loaded(tile: Vector2i, radius: int) -> void:
	view.chunked_world.map.load_radius = radius
	view.chunked_world.update(tile)
	(view.zone as ChunkedZone).refresh()
	view._sync_chunk_views()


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
	var loaded := view.chunk_views.keys()
	loaded.sort()
	trace.append({
		"chunks": loaded, "site": site, "image": name, "tick": view.world.tick_count, "zoom": view.camera.zoom.x,
		"camera": [camera.x, camera.y], "player": [player.x, player.y],
		"pose": [view.player_sprite.current_anim, view.player_sprite.current_dir, view.player_sprite.current_frame],
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-13 capture: " + message)
	quit(1)
	return false
