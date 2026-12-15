extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const LAST_TICK := 61
const SITES: Dictionary[String, Array] = {
	"tavi_house": ["floor1_city_merchant", "Merchant Tavi"],
	"orrin_workshop": ["floor1_smith", "Smith Orrin"],
	"apothecary_house": ["floor1_apothecary", "Apothecary Elowen"],
	"watchkeeper_house": ["floor1_watchkeeper", "Watchkeeper Mara"],
	"cartographer_house": ["floor1_cartographer", "Cartographer Neris"],
	"floor1": ["floor1_smith", "Smith Orrin"],
	"sandbox-town-merchant": ["fixture_merchant", "Traveling Merchant"],
	"sandbox-town-resident": ["fixture_resident", "Unknown Resident"],
	"sandbox-field-merchant": ["fixture_merchant", "Traveling Merchant"],
	"sandbox-field-resident": ["fixture_resident", "Unknown Resident"],
}
const SORT_TICKS: Array[int] = [26, 28, 30]
const BAR_TICKS: Array[int] = [33, 34, 35]
const HERO_TICK := 46
const LABEL_TICKS: Array[int] = [26, 28, 30, 33, 34, 35, HERO_TICK]
const SANDBOX := "...........\n...........\n...........\n...........\n...........\n...........\n..........."

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var npc: NpcView
var output: String
var renderer: String
var trace: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless":
		_fail("Pass an empty external output directory on a native display")
		return
	renderer = "player_design_128" if args.has("--character-128") else "player_design"
	output = args[0].simplify_path()
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/") or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Output directory must be empty")
		return
	for site: String in SITES:
		if not await _capture_site(site):
			return
		view.free()
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Cannot write capture trace")
		return
	file.store_string(JSON.stringify({
		"size": [SIZE.x, SIZE.y], "tick_hz": TICK_HZ, "renderer": renderer, "frames": trace,
	}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _load_zone(site: String) -> Zone:
	if not site.begins_with("sandbox-"):
		return view._load_travel_zone(site)
	var kind := site.get_slice("-", 2)
	var town := site.get_slice("-", 1) == "town"
	var tile_type := "floor" if town else "grass"
	return Zone.load_from_strings(SANDBOX, {
		"legend": {".": {"type": tile_type, "walkable": true}},
		"entry": [4, 3],
		"npcs": [{
			"id": SITES[site][0], "kind": kind, "name": SITES[site][1],
			"tile": [5, 3], "visual": "town" if town else "",
		}],
	})


func _build_stage(site: String) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.zone = _load_zone(site)
	if not view.zone.is_valid() or view.zone.npcs.size() != 1:
		return false
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	view.zone_view.build(view.zone)
	var rng := RandomNumberGenerator.new()
	rng.seed = 14
	view.session = GameSession.new(view.zone, view.registry, null, null, rng)
	view.world = view.session.world
	view.player = view.session.spawn_player()
	if view.player == null or not is_equal_approx(view.world.tick_length, 1.0 / TICK_HZ):
		return false
	view.entities_root = Node2D.new()
	view.entities_root.y_sort_enabled = true
	view.add_child(view.entities_root)
	view._create_player_marker()
	view._create_entity_layer()
	view._create_npc_views()
	npc = view.npc_views[0]
	view.camera = GameCamera.new(view.registry)
	view.add_child(view.camera)
	view.camera.make_current()
	view.camera.pin_to(npc.position)
	return view.player_sprite_source == renderer and npc.npc_id == SITES[site][0] \
		and npc.label.text == SITES[site][1] and view.zone_view.tile_px == 32 and view.camera.zoom == Vector2.ONE


func _offset(tick: int) -> Vector2:
	if tick <= 16:
		return Vector2(-32 + tick * 2, 24)
	if tick <= HERO_TICK:
		return Vector2(0, 56 - tick * 2)
	return Vector2(mini(32, (tick - HERO_TICK) * 3), -36)


func _set_pose(tick: int) -> void:
	var position := WorldSim.tile_center(npc.tile) + _offset(tick) / float(view.zone_view.tile_px)
	if tick > 0:
		var movement := position - view.player.pos
		if not movement.is_zero_approx():
			view.player.walking_tick = tick
			view.player.walking_distance += movement.length()
			view.player.walking_direction = movement.normalized()
	view.player.pos = position
	view._update_views()


func _capture_site(site: String) -> bool:
	if not _build_stage(site):
		return _fail("Cannot build " + site)
	for tick: int in range(LAST_TICK + 1):
		if tick > 0:
			view.world.step(1.0 / TICK_HZ)
		_set_pose(tick)
		if tick != view.world.tick_count or view.player_marker.position != npc.position + _offset(tick):
			return _fail("Unexpected feet or tick in " + site)
		var frame := "%s-%03d" % [site, tick]
		if not await _save_frame(frame):
			return false
		var camera := view.camera.get_screen_center_position()
		var label_position := npc.label.get_global_transform_with_canvas().origin
		trace.append({
			"site": site, "image": frame + ".png", "tick": tick, "zoom": view.camera.zoom.x,
			"camera": [camera.x, camera.y], "npc": [npc.position.x, npc.position.y],
			"tile": [npc.tile.x, npc.tile.y], "npc_id": npc.npc_id, "name": npc.label.text,
			"kind": npc.kind, "town": npc.town_visual,
			"player": [view.player.pos.x, view.player.pos.y],
			"player_feet": [view.player_marker.position.x, view.player_marker.position.y],
			"pose": [view.player_sprite.current_anim, view.player_sprite.current_dir, view.player_sprite.current_frame],
			"label": [label_position.x, label_position.y, npc.label.size.x, npc.label.size.y],
		})
		if tick in LABEL_TICKS and not await _probe_label(frame):
			return false
		if tick in SORT_TICKS and not await _probe_sort(frame):
			return false
		if tick in BAR_TICKS and not await _probe_bar_label_intersection(frame):
			return false
		if tick == HERO_TICK:
			if not await _probe_hero_label_intersection(frame):
				return false
			if not await _probe_label_clearance(frame):
				return false
	return true


func _probe_label(frame: String) -> bool:
	var saved := npc.label.z_index
	npc.label.z_index = 100
	var captured := await _save_frame(frame + "-label-front")
	npc.label.z_index = saved
	if not captured:
		return false
	npc.label.hide()
	captured = await _save_frame(frame + "-actors")
	npc.label.show()
	return captured


func _probe_sort(frame: String) -> bool:
	npc.label.hide()
	view.player_marker.z_index = 1
	if not await _save_frame(frame + "-hero-front"):
		return false
	view.player_marker.z_index = 0
	npc.z_index = 1
	if not await _save_frame(frame + "-npc-front"):
		return false
	npc.z_index = 0
	npc.label.show()
	return true


func _probe_bar_label_intersection(frame: String) -> bool:
	var bar := view.entity_layer.player_hp_bar
	var saved_bar_depth := bar.z_index
	var saved_label_depth := npc.label.z_index
	bar.z_index = 50
	if not await _save_frame(frame + "-bar-over-label"):
		return false
	npc.label.z_index = 100
	var captured := await _save_frame(frame + "-label-over-bar")
	npc.label.z_index = saved_label_depth
	bar.z_index = saved_bar_depth
	return captured


func _probe_hero_label_intersection(frame: String) -> bool:
	var saved_depth := npc.label.z_index
	var saved_tint := npc.self_modulate
	npc.self_modulate = Color.TRANSPARENT
	view.entity_layer.player_hp_bar.hide()
	view.player_marker.z_index = 1
	npc.label.z_index = 0
	if not await _save_frame(frame + "-hero-over-label"):
		return false
	npc.label.z_index = 100
	if not await _save_frame(frame + "-label-over-hero"):
		return false
	npc.label.z_index = saved_depth
	npc.self_modulate = saved_tint
	view.player_marker.z_index = 0
	view.entity_layer.player_hp_bar.show()
	return true


func _probe_label_clearance(frame: String) -> bool:
	var saved_tint := npc.self_modulate
	view.player_marker.hide()
	npc.label.hide()
	if not await _save_frame(frame + "-figure-only"):
		return false
	npc.self_modulate = Color.TRANSPARENT
	if not await _save_frame(frame + "-background"):
		return false
	npc.label.show()
	var captured := await _save_frame(frame + "-label-only")
	npc.self_modulate = saved_tint
	view.player_marker.show()
	return captured


func _save_frame(name: String) -> bool:
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or view.camera.zoom != Vector2.ONE:
		return _fail("Expected a native 1280×720 frame at zoom 1")
	if image.save_png(output.path_join(name + ".png")) != OK:
		return _fail("Cannot save " + name)
	return true


func _fail(message: String) -> bool:
	push_error("JGT-14 capture: " + message)
	quit(1)
	return false
