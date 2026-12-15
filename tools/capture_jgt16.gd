extends SceneTree

const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")
const SIZE := Vector2i(1280, 720)
const HZ := 30
const TAVI := "floor1_city_merchant"
const MEADOW := Vector2i(20, 14)

var view: MainView
var output: String
var wayfarer_renderer: String
var frames: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or DisplayServer.get_name() == "headless":
		_fail("Provide an external output directory and the expected Wayfarer renderer")
		return
	output = args[0].simplify_path()
	wayfarer_renderer = args[1]
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/") or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Output directory must be empty")
		return
	LaunchRequest.reset()
	LaunchRequest.mode = "new"
	view = MainView.new()
	view.save_root = output.path_join("save")
	view.save_slot = "capture"
	view.character_128_candidate = true
	root.add_child(view)
	view.set_process(false)
	if not view.load_error.is_empty() or view.player_sprite_source != "player_design_128":
		_fail("Could not initialize the default 128px player")
		return
	if not await _tavi():
		return
	if not await _meadow():
		return
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Cannot write the capture trace")
		return
	file.store_string(JSON.stringify({
		"size": [SIZE.x, SIZE.y], "tick_hz": HZ, "frames": frames,
	}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	view.free()
	quit(error)


func _travel(tile: Vector2i, destination: String) -> bool:
	if view.in_chunked_mode():
		view.session.update_chunks(tile)
	view.player.pos = WorldSim.tile_center(tile)
	var travel := view.session.check_world_travel(view.player.id)
	view._handle_travel(travel)
	return travel.get("ok", false) and view.session.zone_id == destination


func _tavi() -> bool:
	var door := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(30, 25))
	if not _travel(door, "tavi_house"):
		return _fail("Could not enter Tavi's house")
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var npc := view.world.get_npc(TAVI)
	var npc_position := WorldSim.npc_center(npc)
	view.camera.pin_to(view.zone_view.entity_to_world(npc_position))
	_reset_idle()
	if not await _frame("tavi-default", "idle"):
		return false
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, npc_position)
	var panel := view.hud.get_merchant_panel()
	if not panel.is_shown() or panel.merchant_id != TAVI or not _press(panel, "Claim Wayfarer outfit"):
		return _fail("Could not claim Wayfarer from Tavi")
	if not await _frame("tavi-choose", "idle"):
		return false
	if not _press(panel, "Wear Wayfarer") or view.character_state.selected_outfit != "wayfarer":
		return _fail("Could not select Wayfarer from Tavi")
	if view.player_sprite_source != wayfarer_renderer:
		return _fail("Unexpected Wayfarer renderer " + view.player_sprite_source)
	var saved: Dictionary = view.save_store.load_character("capture", view.character_state.id)
	if not saved.get("ok", false) or saved["value"].selected_outfit != "wayfarer":
		return _fail("Tavi's selection did not persist")
	if not await _frame("tavi-selected", "idle"):
		return false
	panel.close()
	return await _frame("tavi-wayfarer", "idle")


func _press(panel: MerchantPanel, label: String) -> bool:
	if panel.outfit_box.get_child_count() < 2:
		return false
	for node: Node in panel.outfit_box.get_child(1).get_children():
		var button := node as Button
		if button != null and button.text == label and not button.disabled:
			button.pressed.emit()
			return panel.outfit_error.is_empty()
	return false


func _reset_idle() -> void:
	var design := view.player_sprite as PlayerDesignSprite
	design.reset_design()
	design.idle_time = 0.0
	design.facing = "up"
	view.player.walking_tick = -1
	var events: Array[Dictionary] = []
	_sync(events, 0.0)


func _meadow() -> bool:
	if not _travel(Vector2i(5, 6), "floor1"):
		return _fail("Could not leave Tavi's house")
	var start := WorldSim.tile_center(MEADOW)
	if not view.zone.is_walkable(MEADOW) or not view.zone.is_walkable(MEADOW + Vector2i(3, 0)):
		return _fail("Meadow route is unavailable")
	view.player.pos = start
	view._update_views()
	view.camera.pin_to(view.zone_view.entity_to_world(start + Vector2(1.5, 0)))
	view.world.tick_count = 0
	_reset_idle()
	var events: Array[Dictionary] = []
	for step: int in range(16):
		view.world.tick_count += 1
		view.player.pos = start + Vector2(float(step + 1) * 0.2, 0)
		view.player.walking_tick = view.world.tick_count
		view.player.walking_direction = Vector2.RIGHT
		view.player.walking_distance = float(step) * 0.2 + 0.01
		_sync(events)
		if not await _frame("stride-%02d" % step, "walk"):
			return false
	if not await _swing():
		return false
	return await _hurt_and_die()


func _swing() -> bool:
	var tick_s := view.world.tick_length
	var attack := view.world._swing_attack_s
	var recovery := view.world._swing_recovery_s
	var strike := ceili(view.world._swing_strike_s / tick_s)
	view.player.swing_facing = "up"
	view.player.swing_phase = "attack"
	view.player.swing_start_tick = view.world.tick_count + 1
	for step: int in range(ceili((attack + recovery) / tick_s)):
		view.world.tick_count += 1
		var events: Array[Dictionary] = []
		if step == strike:
			events.append({"type": "swing_strike", "entity": view.player.id, "swing_id": 1, "facing": "up"})
		var action := "attack" if step * tick_s < attack else "recovery"
		view.player.swing_phase = action
		_sync(events)
		if not await _frame("north-swing-%02d" % step, action):
			return false
	view.player.swing_phase = ""
	return true


func _hurt_and_die() -> bool:
	var flash := HitFlash.attach(view.player_marker, view.player_sprite, view.registry)
	flash.trigger()
	flash.set_process(false)
	view.player.hp *= 0.75
	for step: int in range(6):
		view.world.tick_count += 1
		var events: Array[Dictionary] = []
		if step == 0:
			events.append({"type": "damage", "target": view.player.id})
		_sync(events)
		var action := "hurt" if float(step) * view.world.tick_length < 0.12 else "idle"
		if not await _frame("hurt-%02d" % step, action):
			return false
		flash.advance(1.0 / HZ)
	view.player.hp = 0.0
	view.player.dead = true
	for step: int in range(8):
		view.world.tick_count += 1
		var events: Array[Dictionary] = []
		_sync(events)
		if not await _frame("held-death-%02d" % step, "death"):
			return false
	return true


func _sync(events: Array[Dictionary], delta: float = 1.0 / HZ) -> void:
	view.player_marker.position = view.zone_view.entity_to_world(view.player.pos)
	view.entity_layer.sync()
	var design := view.player_sprite as PlayerDesignSprite
	design.sync_player(view.player, view.world, events, delta)


func _frame(name: String, action: String) -> bool:
	var design := view.player_sprite as PlayerDesignSprite
	if design.pose_action != action or view.camera.zoom != Vector2.ONE or not is_equal_approx(view.world.tick_length, 1.0 / HZ):
		return _fail("Unexpected pose, tick rate or zoom in " + name)
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or image.save_png(output.path_join(name + ".png")) != OK:
		return _fail("Could not save native frame " + name)
	var center := view.camera.get_screen_center_position()
	var feet := view.player_marker.position
	frames.append({
		"image": name + ".png", "zone": view.session.zone_id, "tick": view.world.tick_count,
		"camera": [center.x, center.y], "zoom": view.camera.zoom.x, "feet": [feet.x, feet.y],
		"pose": [design.pose_action, design.current_dir, design.current_frame],
		"renderer": view.player_sprite_source, "outfit": view.character_state.selected_outfit,
		"hp": view.player.hp, "strike_count": design.extra_slashes.size(), "tint": design.modulate.to_html(),
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-16 capture: " + message)
	quit(1)
	return false
