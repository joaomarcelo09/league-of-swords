extends SceneTree

const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")
const SIZE := Vector2i(1280, 720)
const HZ := 30
const NERIS := "floor1_cartographer"
const TAVI := "floor1_city_merchant"
const MEADOW := Vector2i(20, 14)
const FORK_SIGN := Vector2i(6, 2) * 32 + Vector2i(9, 2)

var view: MainView
var output: String
var surveyor_renderer: String
var frames: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[2] != "--character-128" or DisplayServer.get_name() == "headless":
		_fail("Provide an external output directory, the expected Surveyor renderer and --character-128")
		return
	output = args[0].simplify_path()
	surveyor_renderer = args[1]
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/") or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Output directory must be empty")
		return
	if DirAccess.dir_exists_absolute("user://saves"):
		_fail("Capture needs a fresh user data directory")
		return
	LaunchRequest.reset()
	LaunchRequest.mode = "new"
	if change_scene_to_file("res://scenes/main.tscn") != OK:
		_fail("Could not open the game scene")
		return
	await scene_changed
	if not _bind_view("default", "player_design_128"):
		return
	if not await _neris("neris", true):
		return
	if not await _tavi():
		return
	if not await _neris("neris-return"):
		return
	if not await _continue():
		return
	if not await _cross_fork():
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
	quit(error)


func _travel(tile: Vector2i, destination: String) -> bool:
	if view.in_chunked_mode():
		view.session.update_chunks(tile)
	view.player.pos = WorldSim.tile_center(tile)
	var travel := view.session.check_world_travel(view.player.id)
	view._handle_travel(travel)
	return travel.get("ok", false) and view.session.zone_id == destination


func _bind_view(outfit: String, renderer: String) -> bool:
	view = current_scene as MainView
	if view == null or not view.load_error.is_empty() or view.player == null:
		return _fail("Could not initialize the player")
	view.set_process(false)
	if view.character_state.selected_outfit != outfit or view.player_sprite_source != renderer:
		return _fail("Unexpected outfit or renderer after loading the game")
	return true


func _neris(prefix: String, claim: bool = false) -> bool:
	var door := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 17))
	if not _travel(door, "cartographer_house"):
		return _fail("Could not enter Neris's house")
	var npc_position := _merchant_pose(NERIS)
	if not await _frame(prefix + "-room", "idle"):
		return false
	var panel := _open_merchant(NERIS, npc_position)
	if panel == null:
		return false
	if claim:
		if not await _frame(prefix + "-offer", "idle"):
			return false
		if not _press(panel.outfit_box, panel, "Claim Surveyor outfit"):
			return _fail("Could not claim Surveyor from Neris")
		if view.character_state.unlocked_outfits != ["surveyor"] or view.character_state.selected_outfit != "default":
			return _fail("Neris did not grant Surveyor without equipping it")
	var status := panel.outfit_box.get_child(0) as Label
	if status == null or not status.text.contains("Completed"):
		return _fail("Surveyor grant not reflected by Neris's menu")
	if not await _frame(prefix + "-claimed", "idle"):
		return false
	panel.close()
	return true


func _tavi() -> bool:
	var door := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(30, 25))
	if not _travel(Vector2i(5, 6), "floor1") or not _travel(door, "tavi_house"):
		return _fail("Could not reach Tavi's house from Neris's house")
	var npc_position := _merchant_pose(TAVI)
	var panel := _open_merchant(TAVI, npc_position)
	if panel == null:
		return false
	if not await _frame("tavi-choose", "idle"):
		return false
	if not _press(panel.outfit_box.get_child(1), panel, "Wear Surveyor"):
		return _fail("Could not equip Surveyor from Tavi")
	if view.character_state.selected_outfit != "surveyor" or view.player_sprite_source != surveyor_renderer:
		return _fail("Tavi did not equip the expected Surveyor renderer")
	var saved := view.save_store.load_character(view.save_slot, view.character_state.id)
	if not saved.get("ok", false) or saved["value"].selected_outfit != "surveyor":
		return _fail("Tavi's selection did not persist")
	if not await _frame("tavi-selected", "idle"):
		return false
	panel.close()
	if not await _frame("tavi-surveyor", "idle"):
		return false
	if not _travel(Vector2i(5, 6), "floor1"):
		return _fail("Could not leave Tavi's house")
	return true


func _merchant_pose(id: String) -> Vector2:
	view.player.pos = WorldSim.tile_center(Vector2i(5, 3))
	var npc_position := WorldSim.npc_center(view.world.get_npc(id))
	view.camera.pin_to(view.zone_view.entity_to_world(npc_position))
	_reset_idle("down")
	return npc_position


func _open_merchant(id: String, npc_position: Vector2) -> MerchantPanel:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, npc_position)
	var panel := view.hud.get_merchant_panel()
	if not panel.is_shown() or panel.merchant_id != id:
		_fail("Could not right-click merchant " + id)
		return null
	return panel


func _press(container: Node, panel: MerchantPanel, label: String) -> bool:
	for node: Node in container.get_children():
		var button := node as Button
		if button != null and button.text == label and not button.disabled:
			button.pressed.emit()
			return panel.outfit_error.is_empty()
	return false


func _continue() -> bool:
	var character_id := view.character_state.id
	if not view.save_now().get("ok", false):
		return _fail("Could not save inside Neris's house")
	if change_scene_to_file("res://scenes/title.tscn") != OK:
		return _fail("Could not open the title screen")
	await scene_changed
	var title := current_scene as TitleMenu
	if title == null or title.continue_button.disabled:
		return _fail("Continue was unavailable")
	title.continue_button.pressed.emit()
	if LaunchRequest.mode != "continue":
		return _fail("Title did not request Continue")
	await scene_changed
	if not _bind_view("surveyor", surveyor_renderer):
		return false
	var return_tile := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 18))
	if view.character_state.id != character_id or view.character_state.unlocked_outfits != ["surveyor"]:
		return _fail("Continue did not restore the same Surveyor character")
	if view.session.zone_id != "floor1" or view.player.tile() != return_tile:
		return _fail("Continue did not resume at Neris's exterior return tile")
	view.camera.pin_to(view.zone_view.entity_to_world(view.player.pos))
	_reset_idle("down")
	if not await _frame("continue-outside", "idle"):
		return false
	return await _neris("continue-neris")


func _reset_idle(direction: String = "up") -> void:
	var design := view.player_sprite as PlayerDesignSprite
	design.reset_design()
	design.idle_time = 0.0
	design.facing = direction
	view.player.walking_tick = -1
	var events: Array[Dictionary] = []
	_sync(events, 0.0)


func _cross_fork() -> bool:
	if not _travel(Vector2i(5, 6), "floor1"):
		return _fail("Could not leave Neris's house")
	var start := FORK_SIGN + Vector2i(-2, -2)
	var finish := FORK_SIGN + Vector2i(4, -2)
	view.session.update_chunks(start)
	view._sync_chunk_views()
	view._create_npc_views(true)
	view.player.pos = WorldSim.tile_center(start)
	view.camera.pin_to(view.zone_view.entity_to_world(WorldSim.tile_center(FORK_SIGN)))
	_reset_idle("right")
	if not await _frame("fork-west", "idle"):
		return false
	view.world.submit(Commands.move_to(view.player.id, finish))
	var events: Array[Dictionary] = []
	for step: int in range(180):
		view.session.step(view.world.tick_length)
		_sync(events)
		if view.player.tile() == finish:
			return await _frame("fork-east", "walk")
		if step in [8, 16, 24]:
			if not await _frame("fork-cross-%02d" % step, "walk"):
				return false
	return _fail("Player could not cross the eastern fork")


func _meadow() -> bool:
	view.session.update_chunks(MEADOW)
	view._sync_chunk_views()
	view._create_npc_views(true)
	var start := WorldSim.tile_center(MEADOW)
	if not view.zone.is_walkable(MEADOW) or not view.zone.is_walkable(MEADOW + Vector2i(3, 0)):
		return _fail("Meadow route is unavailable")
	view.player.pos = start
	view._update_views()
	view.camera.pin_to(view.zone_view.entity_to_world(start + Vector2(1.5, 0)))
	view.world.tick_count = 0
	view.world._accumulator = 0.0
	_reset_idle()
	if not await _walk(start, Vector2.RIGHT, "east-walk"):
		return false
	if not await _walk(start + Vector2(3.2, 0), Vector2.LEFT, "west-walk"):
		return false
	if not await _swing("down", "south-swing", 1):
		return false
	if not await _swing("up", "north-swing", 2):
		return false
	if not await _skill():
		return false
	return await _hurt_and_die()


func _skill() -> bool:
	for step: int in range(5):
		view.world.tick_count += 1
		var events: Array[Dictionary] = []
		if step == 0:
			events.append({"type": "skill_cast", "source": view.player.id})
		_sync(events)
		var action := "skill" if step < 4 else "idle"
		if not await _frame("skill-%02d" % step, action):
			return false
	return true


func _walk(start: Vector2, direction: Vector2, label: String) -> bool:
	var events: Array[Dictionary] = []
	for step: int in range(16):
		view.world.tick_count += 1
		view.player.pos = start + direction * (float(step + 1) * 0.2)
		view.player.walking_tick = view.world.tick_count
		view.player.walking_direction = direction
		view.player.walking_distance = float(step) * 0.2 + 0.01
		_sync(events)
		if not await _frame("%s-%02d" % [label, step], "walk"):
			return false
	return true


func _swing(direction: String, label: String, id: int) -> bool:
	var tick_s := view.world.tick_length
	var attack := view.world._swing_attack_s
	var recovery := view.world._swing_recovery_s
	var strike := ceili(view.world._swing_strike_s / tick_s)
	view.player.swing_facing = direction
	view.player.swing_phase = "attack"
	view.player.swing_start_tick = view.world.tick_count + 1
	for step: int in range(ceili((attack + recovery) / tick_s)):
		view.world.tick_count += 1
		var events: Array[Dictionary] = []
		var contact := step == strike
		if contact:
			events.append({"type": "swing_strike", "entity": view.player.id, "swing_id": id, "facing": direction})
		var elapsed := float(view.world.tick_count) * tick_s - float(view.player.swing_start_tick) * tick_s
		var action := "attack" if elapsed < attack else "recovery"
		view.player.swing_phase = action
		_sync(events)
		if not await _frame("%s-%02d" % [label, step], action, contact):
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


func _frame(name: String, action: String, contact: bool = false) -> bool:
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
	var tint := design.modulate
	frames.append({
		"image": name + ".png", "zone": view.session.zone_id, "tick": view.world.tick_count,
		"camera": [center.x, center.y], "zoom": view.camera.zoom.x, "feet": [feet.x, feet.y],
		"pose": [design.pose_action, design.current_dir, design.current_frame],
		"renderer": view.player_sprite_source, "outfit": view.character_state.selected_outfit,
		"hp": view.player.hp, "strike_count": design.extra_slashes.size(), "strike_contact": contact,
		"skill_cue": design.skill_cue_active, "tint": [tint.r, tint.g, tint.b, tint.a], "unlocked": view.character_state.unlocked_outfits.duplicate(),
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-18 capture: " + message)
	quit(1)
	return false
