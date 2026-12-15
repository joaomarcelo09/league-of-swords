extends Node2D

const Args = preload("res://src/view/debug/screenshot_runner.gd")
const Field = preload("res://src/view/debug/jgt1_replay.gd")
const CurrentPlayer = preload("res://src/view/player_design_sprite.gd")
const StagedPlayer = preload("res://src/view/debug/jgt5_art.gd")
const ZONES_DIR := "res://data/zones/floor1"
const SCENARIOS := {"action": 36, "swing_death": 13, "walk_death": 11}
const MODES := ["current", "staged"]

var registry := DataRegistry.new()
var floor_map: ChunkedWorld
var field_zone: Zone
var field_offset: Vector2i
var camera: GameCamera
var world: WorldSim
var player: Entity
var target: Entity
var marker := Node2D.new()
var current := CurrentPlayer.new()
var staged := StagedPlayer.new()
var shadow := Polygon2D.new()


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := Args.parse_args(OS.get_cmdline_user_args())
	var value: Variant = args.get("jgt5-output")
	if not Args.is_valid_screenshot_value(value) or not str(value).is_absolute_path():
		_fail("Choose an absolute external capture directory")
		return
	var output := str(value).simplify_path().trim_suffix("/")
	var project_root := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if output.is_empty() or output == project_root or output.begins_with(project_root + "/"):
		_fail("Capture output must be outside the project")
		return
	if DisplayServer.get_name() == "headless" or get_viewport_rect().size != Vector2(Field.SIZE):
		_fail("Expected a native 1280×720 viewport with a display")
		return
	registry.load_dir("res://data")
	if not _build_field() or not _add_player():
		_fail("Could not load the field or the player layers")
		return
	var routes := {}
	for direction: String in Field.DIRECTIONS:
		routes[direction] = {}
		for scenario: String in SCENARIOS:
			var trace: Array = await _capture_route(output, direction, scenario)
			if trace.is_empty():
				return
			routes[direction][scenario] = trace
	var manifest := FileAccess.open(output.path_join("manifest.json"), FileAccess.WRITE)
	if manifest == null:
		_fail("Cannot write capture manifest")
		return
	manifest.store_string(JSON.stringify({
		"viewport": [Field.SIZE.x, Field.SIZE.y], "zoom": camera.zoom.x,
		"camera": _point(camera.get_screen_center_position()), "chunk": Field.CHUNK,
		"tile_px": Field.TILE_PX, "tick_hz": 1.0 / world.tick_length, "routes": routes,
	}, "\t"))
	manifest.close()
	get_tree().quit()


func _build_field() -> bool:
	floor_map = ChunkedWorld.load_file(ZONES_DIR + "/world.json", ZONES_DIR, Field.CHUNK)
	if not floor_map.is_valid():
		return false
	field_zone = floor_map.zone_for(Field.CHUNK)
	if field_zone == null:
		return false
	field_offset = floor_map.chunk_offset(Field.CHUNK)
	var center := (Vector2(field_offset) + Vector2(11.0, 16.5)) * Field.TILE_PX
	var coverage := Rect2(center - Vector2(672, 392), Vector2(1344, 784))
	for id: String in floor_map.loaded_ids():
		var zone := floor_map.zone_for(id)
		var offset := floor_map.chunk_offset(id)
		var bounds := Rect2(Vector2(offset * Field.TILE_PX), Vector2(zone.width, zone.height) * Field.TILE_PX)
		if not coverage.intersects(bounds):
			continue
		var view := ZoneView.new(registry)
		view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		view.position = bounds.position
		view.build(zone, _tile_type.bind(offset), offset)
		add_child(view)
	camera = GameCamera.new(registry)
	camera.zoom = Vector2.ONE
	add_child(camera)
	camera.pin_to(center)
	camera.make_current()
	camera.force_update_scroll()
	return true


func _add_player() -> bool:
	add_child(marker)
	shadow.polygon = PackedVector2Array([Vector2(-12, 0), Vector2(-8, -3), Vector2(8, -3),
		Vector2(12, 0), Vector2(8, 3), Vector2(-8, 3)])
	shadow.color = Color(0, 0, 0, 0.3)
	marker.add_child(shadow)
	marker.add_child(current)
	marker.add_child(staged)
	return current.setup() and staged.setup()


func _begin_route(direction: String, scenario: String) -> bool:
	world = WorldSim.new(field_zone, registry)
	var start := Vector2i(11 if direction == "west" else 10, 16)
	var heading: Vector2 = Field.DIRECTIONS[direction]
	var speed := float(registry.get_balance("player.move_speed_tiles_per_s"))
	player = world.spawn("player", start, speed, 100.0)
	var target_tile := start + Vector2i(heading)
	if scenario == "walk_death":
		target_tile = start + Vector2i(0, 1)
	target = world.spawn("enemy", target_tile, 0.0, 1000.0)
	if player == null or target == null:
		return false
	current.reset_design()
	current.idle_time = 16.0 * world.tick_length if scenario == "action" else 0.0
	current.facing = Field.BASELINE_DIRECTIONS[direction]
	return true


func _capture_route(output: String, direction: String, scenario: String) -> Array:
	if not _begin_route(direction, scenario):
		_fail("Could not start %s/%s" % [direction, scenario])
		return []
	var folders := {}
	for mode: String in MODES:
		var folder := output.path_join(mode).path_join(direction).path_join(scenario)
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			_fail("Cannot create %s" % folder)
			return []
		folders[mode] = folder
	var trace := []
	for tick in range(int(SCENARIOS[scenario])):
		var sample := _apply_tick(tick, direction, scenario)
		if sample.is_empty():
			return []
		for mode: String in MODES:
			current.visible = mode == "current"
			shadow.visible = current.visible
			staged.visible = mode == "staged"
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			var path := str(folders[mode]).path_join("%03d.png" % tick)
			if image == null or image.get_size() != Field.SIZE or image.save_png(path) != OK:
				_fail("Cannot write native frame %s" % path)
				return []
		sample["player_screen"] = _point(marker.get_global_transform_with_canvas().origin)
		trace.append(sample)
	return trace


func _step_world(tick: int, direction: String, scenario: String) -> void:
	if tick == 1:
		if scenario == "walk_death":
			var heading: Vector2 = Field.DIRECTIONS[direction]
			world.submit(Commands.move_to(player.id, player.tile() + Vector2i(heading)))
		else:
			world.submit(Commands.attack_target(player.id, target.id))
	if scenario == "action" and tick == 27:
		world.submit(Commands.cast_skill(player.id, "R", target.pos))
	if tick > 0:
		world.step(world.tick_length)
	if tick == 1 and scenario != "walk_death":
		world.stop_movement(player.id)
	if (scenario == "walk_death" and tick == 4) or (scenario == "swing_death" and tick == 7):
		world.apply_damage(target.id, player, 1000.0)
	if scenario == "action" and tick == 22:
		world.apply_damage(target.id, player, 10.0)


func _apply_tick(tick: int, direction: String, scenario: String) -> Dictionary:
	_step_world(tick, direction, scenario)
	var events: Array[Dictionary] = world.drain_events()
	current.sync_player(player, world, events, world.tick_length if tick > 0 else 0.0)
	var actual_direction := str(CurrentPlayer.DIRECTIONS[current.current_dir])
	var terrain := field_zone.tile_type(player.tile())
	if actual_direction != direction or world.tick_count != tick or terrain != "path":
		_fail("%s/%s tick %d got direction %s, tick %d, terrain %s" % [
			direction, scenario, tick, actual_direction, world.tick_count, terrain,
		])
		return {}
	marker.position = (Vector2(field_offset) + player.pos) * Field.TILE_PX
	var action: String = current.current_anim
	var frame: int = current.current_frame
	var now := tick * world.tick_length
	var cue := current.body.modulate != Color.WHITE
	var hurt := action == "recovery" and player.swing_phase.is_empty() and now < current.hurt_until
	var strike := not current.extra_slashes.is_empty()
	if cue or hurt:
		action = "skill" if cue else "hurt"
		frame = 0
	if action == "walk":
		frame = staged.locomotion.walk_frame(direction, player.walking_distance * Field.TILE_PX)
	var pose := staged.draw_pose(direction, action, frame, strike)
	if pose.is_empty():
		_fail("Missing %s/%s frame %d" % [direction, action, frame])
		return {}
	var event_trace := []
	for event: Dictionary in events:
		var entry := {"type": event["type"], "tick": event["tick"]}
		for key: String in ["entity", "target", "source", "facing", "swing_id", "hit", "skill"]:
			if event.has(key):
				entry[key] = event[key]
		event_trace.append(entry)
	return {
		"tick": tick, "direction": actual_direction, "terrain": terrain, "action": action,
		"phase": player.swing_phase, "dead": player.dead, "slash": strike, "cue": cue,
		"current_action": current.current_anim, "current_frame": current.current_frame,
		"staged_frame": frame, "staged_slash": staged.slash.visible, "events": event_trace,
		"grip": pose["grip"], "player_world": _point(marker.position),
	}


func _tile_type(tile: Vector2i, offset: Vector2i) -> String:
	var world_tile := tile + offset
	var zone := floor_map.zone_at(world_tile)
	return zone.tile_type(floor_map.local_tile_at(world_tile)) if zone != null else ""


func _point(pixel: Vector2) -> Array:
	return [pixel.x, pixel.y]


func _fail(message: String) -> void:
	push_error("JGT-5: " + message)
	get_tree().quit(1)
