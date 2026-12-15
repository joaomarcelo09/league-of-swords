extends SceneTree

const SIZE := Vector2i(1280, 720)
const START := "floor1_x2_y1"
const SLOT := "jgt10"
const PLAYER_ID := "jgt10_hero"

var view: MainView
var output: String
var scenario: String
var frames: Array[Dictionary] = []
var strike_count := 0


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or DisplayServer.get_name() == "headless":
		_fail("Pass an external output directory and scenario on a native display")
		return
	output = args[0]
	scenario = args[1]
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if not output.is_absolute_path() or output.simplify_path() == project or output.simplify_path().begins_with(project + "/"):
		_fail("Output must be outside the scratch project")
		return
	if not _start():
		return
	if not await _frame("town", true):
		return
	var target_tile := view.chunked_world.chunk_offset(START) + Vector2i(22, 26)
	var target := view.world.spawn("enemy", target_tile, 0.0, 1000.0, Stats.new(1000.0))
	if target == null:
		_fail("Cannot create the stationary courtyard target")
		return
	view.world.submit(Commands.attack_target(view.player.id, target.id))
	if not await _fight():
		return
	var door := view.chunked_world.chunk_offset(START) + Vector2i(14, 9)
	view.world.submit(Commands.move_to(view.player.id, door))
	if not await _travel():
		return
	var trace := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if trace == null:
		_fail("Cannot write the capture trace")
		return
	trace.store_string(JSON.stringify(frames, "\t"))
	trace.close()
	quit()


func _start() -> bool:
	var registry := DataRegistry.new()
	registry.load_dir(MainView.DATA_DIR)
	var store := SaveStore.new("user://jgt10", ItemDB.new(registry))
	var character := CharacterState.new()
	character.id = PLAYER_ID
	character.name = "Hero"
	character.zone = "floor1"
	character.chunk = START
	character.position = [29.5, 26.5]
	character.stats = Stats.from_dict(registry.get_balance("player"))
	character.unlocked_outfits.append("wayfarer")
	if scenario in ["unsupported", "legacy-outfit"]:
		character.selected_outfit = "wayfarer"
	if not store.save_character(SLOT, character).get("ok", false):
		return _fail("Cannot write the isolated character fixture")
	var scene := load("res://scenes/main.tscn") as PackedScene
	view = scene.instantiate() as MainView
	view.save_root = "user://jgt10"
	view.save_slot = SLOT
	root.add_child(view)
	view.set_process(false)
	if view.player_sprite == null or view.player == null or not view.load_error.is_empty():
		return _fail("The scene did not initialize with a player renderer")
	if view.character_state.id != PLAYER_ID or view.character_state.selected_outfit != character.selected_outfit:
		return _fail("The scene did not load the saved character and outfit")
	view.camera.zoom = Vector2.ONE
	view._update_views()
	return true


func _fight() -> bool:
	var swapped := false
	for index in range(140):
		_step()
		for event: Dictionary in view.entity_layer.last_events:
			if event.get("type") == "swing_strike" and event.get("entity") == view.player.id:
				if not event.get("hit", false):
					return _fail("Expected the courtyard strike to hit")
				strike_count += 1
		if scenario == "swaps" and strike_count == 1 and not swapped:
			if not _select("wayfarer"):
				return false
			swapped = true
		if scenario == "swaps" and strike_count == 2 and view.character_state.selected_outfit != "default":
			if not _select("default"):
				return false
		if not await _frame("combat", true):
			return false
		if strike_count == 2 and view.player.swing_phase.is_empty():
			return true
	return _fail("Expected two strikes and recovery")


func _select(outfit: String) -> bool:
	var design = view.player_sprite
	var pose := [design.current_anim, design.current_dir, design.current_frame]
	var marker := view.player_marker
	if design.extra_slashes.size() != 1:
		return _fail("Expected one strike at refresh")
	var strike: Sprite2D = design.extra_slashes[0]["sprite"]
	var transform := strike.global_transform
	if not view._commit_outfit(outfit, "character:%d" % view.player.id):
		return _fail("Could not commit " + outfit)
	design = view.player_sprite
	if view.player_marker != marker or [design.current_anim, design.current_dir, design.current_frame] != pose or design.extra_slashes.size() != 1:
		return _fail("Outfit refresh changed pose, marker or live slash")
	if design.extra_slashes[0]["sprite"] != strike or not strike.global_transform.is_equal_approx(transform):
		return _fail("Outfit refresh moved or recreated the slash")
	return true


func _travel() -> bool:
	var original := view.world
	for index in range(360):
		_step()
		var arrived := view.world != original
		if not await _frame("travel", index % 4 == 0 or arrived):
			return false
		if arrived:
			if view.session.zone_id != "orrin_workshop" or not view.player_sprite.get("extra_slashes").is_empty():
				return _fail("Travel did not rebind the player and clear effects")
			for inside in range(8):
				_step()
				if not await _frame("indoors", true):
					return false
			return true
	return _fail("Expected to enter Orrin's Workshop")


func _step() -> void:
	view.session.step(view.world.tick_length)
	view._update_views()


func _frame(phase: String, save: bool) -> bool:
	view.camera.force_update_scroll()
	var filename := ""
	if save:
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.get_size() != SIZE or view.camera.zoom != Vector2.ONE:
			return _fail("Expected a native 1280×720 frame at zoom 1.0")
		filename = "%s-%03d.png" % [phase, frames.size()]
		if image.save_png(output.path_join(filename)) != OK:
			return _fail("Cannot write " + filename)
	var design = view.player_sprite
	var effects: Array[Dictionary] = []
	for entry: Dictionary in design.extra_slashes:
		var sprite: Sprite2D = entry["sprite"]
		effects.append({
			"origin": _point(sprite.position * design.scale),
			"scale": _point(sprite.scale * design.scale),
			"cell_y": sprite.region_rect.position.y if sprite.region_enabled else -1,
		})
	var screen := view.player_marker.get_global_transform_with_canvas().origin
	if not Rect2(Vector2.ZERO, Vector2(SIZE)).has_point(screen):
		return _fail("Player left the frame")
	frames.append({
		"phase": phase, "image": filename, "tick": view.world.tick_count,
		"zone": view.session.zone_id, "player": _point(view.player.pos), "screen": _point(screen),
		"camera": _point(view.camera.get_screen_center_position()), "zoom": view.camera.zoom.x,
		"pose": [design.current_anim, design.current_dir, design.current_frame], "swing": view.player.swing_phase,
		"strikes": strike_count, "effects": effects, "source": view.player_sprite_source,
		"outfit": view.character_state.selected_outfit,
	})
	return true


func _point(point: Vector2) -> Array:
	return [point.x, point.y]


func _fail(message: String) -> bool:
	push_error("JGT-10 capture: " + message)
	quit(1)
	return false
