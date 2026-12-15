extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const LAST_TICK := 150
const SITES := {
	"hub": [Vector2i(86, 60), Vector2i(90, 60), Vector2i(93, 60), "hub_floor", false],
	"court": [Vector2i(68, 39), Vector2i(72, 39), Vector2i(71, 39), "court_floor", true],
	"wall-corner": [Vector2i(150, 58), Vector2i(153, 58), Vector2i(155, 58), "wall", false],
	"corridor": [Vector2i(26, 14), Vector2i(26, 18), Vector2i(26, 15), "floor", true],
	"unknown": [Vector2i(22, 15), Vector2i(26, 15), Vector2i(24, 15), "mystery_biome", true],
}
const AXES := [Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]
const PAN_OFFSETS := [-4.27, -1.5, -1.0, -0.76, -0.5, -0.24, 0.24, 0.49, 0.5, 0.51, 0.76, 1.0, 1.5, 4.27]

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var output: String
var atlas_path: String
var candidate: bool
var frames: Array[Dictionary] = []
var ground: Dictionary = {}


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
	RenderingServer.set_default_clear_color(Color.CYAN)
	for site: String in SITES:
		if not await _capture_site(site):
			return
		view.free()
	if not _write_json("trace.json", {"size": [SIZE.x, SIZE.y], "atlas": atlas_path, "tick_hz": TICK_HZ, "frames": frames}):
		return
	if not _write_json("ground.json", ground):
		return
	quit(OK)


func _build_stage(site: String, start: Vector2i) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	match site:
		"unknown":
			view.zone = _sandbox()
		"corridor":
			var base := MainView.ZONES_DIR.path_join("floor1")
			view.zone = Zone.load_files(base + ".map", base + ".json")
		_:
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
	if view.chunked_world == null:
		if not view.zone.is_valid():
			return false
		view.zone_view.build(view.zone)
	if not view.zone.is_walkable(start):
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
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


func _sandbox() -> Zone:
	var rows := PackedStringArray()
	var wall := "#".repeat(48)
	rows.append(wall)
	for y in range(1, 29):
		var row := "#%s#" % ".".repeat(46)
		if y == 15:
			row = row.substr(0, 24) + "?" + row.substr(25)
		rows.append(row)
	rows.append(wall)
	return Zone.load_from_strings("\n".join(rows), {"entry": [22, 15], "legend": {
		"#": {"type": "wall", "walkable": false},
		".": {"type": "floor", "walkable": true},
		"?": {"type": "mystery_biome", "walkable": true},
	}})


func _capture_site(site: String) -> bool:
	var route: Array = SITES[site]
	var start: Vector2i = route[0]
	var target: Vector2i = route[1]
	var focus: Vector2i = route[2]
	if not _build_stage(site, start) or not view.zone.is_walkable(target):
		return _fail("Cannot build " + site)
	if view.zone.tile_type(focus) != route[3] or view.zone.is_walkable(focus) != route[4]:
		return _fail("Landmark changed at " + site)
	if not _verify_ground(site, focus, route[3]):
		return false
	for tick in range(LAST_TICK + 1):
		if tick == 1:
			view.world.submit(Commands.move_to(view.player.id, target))
		if tick > 0:
			view.session.step(1.0 / TICK_HZ)
			view._update_views()
		var cell := view.zone_view.world_to_tile(view.zone_view.entity_to_world(view.player.pos))
		if view.world.tick_count != tick or view.camera.pinned or not view.zone.is_walkable(cell):
			return _fail("Tick, camera or collision mismatch at %s tick %d" % [site, tick])
		if tick % 3 == 0 and not await _save_frame(site, "walk", tick):
			return false
	if view.player.pos.distance_to(WorldSim.tile_center(target)) > view.world.arrival_epsilon:
		return _fail("Player did not finish route at " + site)
	view.entities_root.hide()
	var center := Vector2(focus * 32)
	view.camera.pin_to(center)
	if not await _save_frame(site, "pan-reference", 0):
		return false
	for axis_index in range(AXES.size()):
		for index in range(PAN_OFFSETS.size()):
			view.camera.pin_to(center + AXES[axis_index] * PAN_OFFSETS[index])
			if not await _save_frame(site, "pan-%d" % axis_index, index):
				return false
	return true


func _verify_ground(site: String, focus: Vector2i, type_name: String) -> bool:
	var zone_view := view.zone_view
	var local := focus
	if view.chunked_world != null:
		var chunk_id := view.chunked_world.chunk_at(focus)
		zone_view = view.chunk_views.get(chunk_id)
		local -= view.chunked_world.chunk_offset(chunk_id)
	if zone_view == null or zone_view.tileset.atlas_path != atlas_path or zone_view.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		return _fail("Unexpected base atlas at " + site)
	var layers: Array[TileMapLayer] = [zone_view]
	for child: Node in zone_view.get_children():
		if child is TileMapLayer and str(child.name).begins_with("Terrain"):
			layers.append(child as TileMapLayer)
	var owner := zone_view as TileMapLayer
	var coord := zone_view.tileset.coords_for(type_name, local)
	var texture_path := atlas_path
	var source_px := 32
	if candidate:
		var family := "" if site == "unknown" else type_name
		var entry: Dictionary = zone_view.tileset.terrain_sources[family]
		var variants: Array[Vector2i] = entry["variants"]
		coord = variants[TilesetData.variant_index(focus, variants.size())]
		owner = zone_view.get_node_or_null("TerrainFallback" if family.is_empty() else "Terrain_" + family) as TileMapLayer
		texture_path = "res://assets/tiles/stonework.png"
		source_px = 64
	if site == "unknown" and coord != Vector2i(3, 0):
		return _fail("Unknown tile must resolve to (3, 0)")
	if owner == null or owner.get_cell_atlas_coords(local) != coord or owner.get_cell_source_id(local) != ZoneView.ATLAS_SOURCE_ID:
		return _fail("Wrong visible ground cell at " + site)
	for layer: TileMapLayer in layers:
		if layer != owner and layer.get_cell_source_id(local) >= 0:
			return _fail("Duplicate ground cell at " + site)
	var source := owner.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	if source.texture.resource_path != texture_path or source.texture_region_size != Vector2i.ONE * source_px:
		return _fail("Wrong visible atlas at " + site)
	if owner.to_global(owner.map_to_local(local)) != ZoneView.tile_to_world_coords(focus):
		return _fail("Ground moved off the logical grid at " + site)
	ground[site] = {"atlas": texture_path, "coord": [coord.x, coord.y], "source_px": source_px}
	return true


func _save_frame(site: String, sequence: String, index: int) -> bool:
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or view.camera.zoom != Vector2.ONE:
		return _fail("Expected a native 1280x720 frame at zoom 1")
	var name := "%s-%s-%03d.png" % [site, sequence, index]
	if image.save_png(output.path_join(name)) != OK:
		return _fail("Cannot write " + name)
	var camera := view.camera.get_screen_center_position()
	var player := view.player.pos
	frames.append({
		"site": site, "sequence": sequence, "index": index, "image": name,
		"camera": [camera.x, camera.y], "player": [player.x, player.y],
		"tick": view.world.tick_count, "zoom": view.camera.zoom.x,
		"pose": [view.player_sprite.current_anim, view.player_sprite.current_dir, view.player_sprite.current_frame],
	})
	return true


func _write_json(name: String, value: Dictionary) -> bool:
	var file := FileAccess.open(output.path_join(name), FileAccess.WRITE)
	if file == null:
		return _fail("Cannot open " + name)
	file.store_string(JSON.stringify(value, "\t") + "\n")
	var error := file.get_error()
	file.close()
	return error == OK or _fail("Cannot write " + name)


func _fail(message: String) -> bool:
	push_error("JGT-11 capture: " + message)
	quit(1)
	return false
