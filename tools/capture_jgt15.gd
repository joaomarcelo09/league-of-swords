extends SceneTree

const SIZE := Vector2i(1280, 720)
const TICK_HZ := 30
const LAST_TICK := 42
const SITES := {
	"town": ["floor1", Vector2i(12, 9), Vector2(19.0, 10.5)],
	"meadow": ["chunk_x6_y2", Vector2i(15, 16), Vector2(15.5, 16.0)],
}
const SOURCES := {
	"normal": "player_design",
	"character-128": "player_design_128",
	"legacy": "placeholder",
	"legacy-row": "placeholder",
	"diamond": "none",
	"diamond-no-appearance": "none",
	"enemy-missing": "player_design",
	"outfits": "player_design_128",
}

class CaptureView extends MainView:
	func _ready() -> void:
		pass

var view: CaptureView
var enemy: Entity
var enemy_view: EntityView
var center: Vector2
var output: String
var mode: String
var trace: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or not SOURCES.has(args[1]) or DisplayServer.get_name() == "headless":
		_fail("Pass an empty external output directory and a capture mode on a native display")
		return
	output = args[0].simplify_path()
	mode = args[1]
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
	file.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "mode": mode, "tick_hz": TICK_HZ, "frames": trace}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _build_stage(site: String) -> bool:
	view = CaptureView.new()
	root.add_child(view)
	view.set_process(false)
	view.registry = DataRegistry.new()
	view.registry.load_dir(MainView.DATA_DIR)
	view.zone = view._load_travel_zone(SITES[site][0])
	if not view.zone.is_valid():
		return false
	view.zone_view = ZoneView.new(view.registry)
	view.add_child(view.zone_view)
	view.zone_view.build(view.zone)
	if site == "meadow":
		for direction: int in [-1, 1]:
			var zone := view._load_travel_zone("chunk_x%d_y2" % (6 + direction))
			if not zone.is_valid():
				return false
			var neighbor := ZoneView.new(view.registry)
			view.add_child(neighbor)
			neighbor.position.x = direction * view.zone.width * view.zone_view.tile_px
			neighbor.build(zone)
	view.session = GameSession.new(view.zone, view.registry)
	view.world = view.session.world
	view.character_state = CharacterState.new()
	var tile: Vector2i = SITES[site][1]
	view.player = view.session.spawn_player(tile)
	if mode == "enemy-missing":
		view.registry.get_entry("enemies", "bog_slime").erase("appearance")
	enemy = view.world.spawn_enemy("bog_slime", tile, 80.0)
	if view.player == null or enemy == null or view.player.dead or enemy.dead:
		return false
	center = WorldSim.tile_center(tile)
	view.player.pos = center + _motion(0) / 32.0
	enemy.pos = center
	view.entities_root = Node2D.new()
	view.entities_root.y_sort_enabled = true
	view.add_child(view.entities_root)
	view._create_player_marker()
	view._create_entity_layer()
	view._create_npc_views()
	view.entity_layer.floating_texts_root.hide()
	enemy_view = view.entity_layer.get_entity_view(enemy.id)
	view.camera = GameCamera.new(view.registry)
	view.add_child(view.camera)
	view.camera.make_current()
	view.camera.pin_to(view.zone_view.entity_to_world(SITES[site][2]))
	view.camera.shake_amplitude_px = 0.0
	return view.player_sprite_source == SOURCES[mode] and enemy_view != null \
		and enemy_view.has_sprite() == (mode != "enemy-missing") and view.zone_view.tile_px == 32 \
		and view.camera.zoom == Vector2.ONE and is_equal_approx(view.world.tick_length, 1.0 / TICK_HZ)


func _motion(tick: int) -> Vector2:
	if tick <= 13:
		return Vector2(-24 + mini(tick, 8) * 3, -4)
	if tick <= 23:
		return Vector2(0, -4 + mini(tick - 13, 6) * 2)
	if tick <= 28:
		return Vector2(-(tick - 23) * 3, 8)
	return Vector2(-15, 8 - mini(tick - 28, 5) * 3)


func _advance(tick: int) -> void:
	var dt := view.world.tick_length
	if view.player_sprite != null:
		view.player_sprite.set_process(false)
		view.player_sprite.advance(dt)
	if enemy_view.sprite != null:
		enemy_view.sprite.set_process(false)
		enemy_view.sprite.advance(dt)
	if view.player_flash != null:
		view.player_flash.advance(dt)
	enemy_view.flash.advance(dt)
	view.world.tick_count = tick
	var position := center + _motion(tick) / 32.0
	var movement := position - view.player.pos
	if not movement.is_zero_approx():
		view.player.walking_tick = tick
		view.player.walking_distance += movement.length()
		view.player.walking_direction = movement.normalized()
	view.player.pos = position
	if tick == 8 or tick == 24:
		view.world.apply_damage(enemy.id, view.player, 4.0)
		view.world.apply_damage(view.player.id, enemy, 12.0)
	if mode == "outfits" and (tick == 9 or tick == 25):
		view.character_state.selected_outfit = "wayfarer" if tick == 9 else "default"
		view._apply_player_outfit()
	view._update_views()
	if view.player_sprite != null:
		view.player_sprite.set_process(false)
	if view.player_flash != null:
		view.player_flash.set_process(false)
	enemy_view.flash.set_process(false)


func _capture_site(site: String) -> bool:
	if not _build_stage(site):
		return _fail("Cannot build " + site + " in " + mode)
	for tick in range(LAST_TICK + 1):
		_advance(tick)
		var sprite := view.player_sprite
		var wanted: String = SOURCES[mode]
		if mode == "outfits" and tick >= 9 and tick < 25:
			wanted = "player_design"
		if view.player_sprite_source != wanted:
			return _fail("Unexpected renderer at tick %d" % tick)
		var shadow := view.player_marker.get_node("Shadow") as Polygon2D
		if shadow.visible == (wanted == "player_design_128"):
			return _fail("Unexpected ground shadow at tick %d" % tick)
		var player_hit := view.player_flash != null and view.player_flash.active
		if tick in [8, 9, 24, 25] and (not player_hit or not enemy_view.flash.active):
			return _fail("Damage flash is inactive at tick %d" % tick)
		if view.player_marker.get_parent() != view.entities_root or enemy_view.get_parent() != view.entities_root:
			return _fail("Actors left the shared Y-sort space")
		if not view.entities_root.y_sort_enabled or view.player_marker.position != view.zone_view.entity_to_world(view.player.pos):
			return _fail("Unexpected player sort origin")
		var name := "%s-%03d.png" % [site, tick]
		view.camera.force_update_scroll()
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.get_size() != SIZE or view.camera.zoom != Vector2.ONE:
			return _fail("Expected native 1280×720 at zoom 1")
		if image.save_png(output.path_join(name)) != OK:
			return _fail("Cannot save " + name)
		trace.append({
			"site": site, "image": name, "tick": view.world.tick_count, "zoom": view.camera.zoom.x,
			"camera": _point(view.camera.get_screen_center_position()),
			"player_feet": _point(view.player_marker.get_global_transform_with_canvas().origin),
			"enemy_feet": _point(enemy_view.get_global_transform_with_canvas().origin),
			"player_hp": view.entity_layer.player_hp_bar.ratio, "enemy_hp": enemy_view.hp_ratio,
			"player_flash": player_hit, "enemy_flash": enemy_view.flash.active,
			"source": view.player_sprite_source, "outfit": view.character_state.selected_outfit,
			"pose": [sprite.current_anim, sprite.current_dir, sprite.current_frame] if sprite != null else [],
			"enemy_sprite": enemy_view.has_sprite(),
		})
	return true


func _point(point: Vector2) -> Array[float]:
	return [point.x, point.y]


func _fail(message: String) -> bool:
	push_error("JGT-15 capture: " + message)
	quit(1)
	return false
