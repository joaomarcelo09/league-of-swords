extends SceneTree

const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")
const SIZE := Vector2i(1280, 720)
const HZ := 30
const FRAME_TILE := Vector2i(91, 59)
const FOUNTAIN := Vector2i(93, 60)
const OUTFITS := ["default", "wayfarer", "workshop", "surveyor"]
const CLAIMS := ["claim", "claim_workshop", "claim_surveyor"]
const ARMORS := ["", "leather_vest", "trail_vest", "reinforced_vest", "iron_plate"]

var view: MainView
var output: String
var after := false
var ids := {}
var frames: Array[Dictionary] = []


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[1] not in ["before", "after"] or args[2] != "--character-128" or DisplayServer.get_name() == "headless":
		_fail("Expected an external output directory, before or after, and --character-128")
		return
	output = args[0].simplify_path()
	after = args[1] == "after"
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/") or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty() or DirAccess.dir_exists_absolute("user://saves"):
		_fail("Use empty capture and user data directories")
		return
	LaunchRequest.reset()
	LaunchRequest.mode = "new"
	if change_scene_to_file("res://scenes/main.tscn") != OK:
		_fail("Could not open the game")
		return
	await scene_changed
	if not _bind_view():
		return
	if not await _matrix():
		return
	if not await _lifecycle():
		return
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Cannot write capture trace")
		return
	file.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "tick_hz": HZ,
		"fountain": [FOUNTAIN.x, FOUNTAIN.y], "frame_tile": [FRAME_TILE.x, FRAME_TILE.y],
		"frames": frames}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _bind_view() -> bool:
	view = current_scene as MainView
	if view == null or not view.load_error.is_empty() or view.player == null or view.player_sprite_source != "player_design_128":
		return _fail("Could not initialize the 128 px candidate")
	view.set_process(false)
	view.camera.zoom = Vector2.ONE
	view.camera.base_offset = Vector2.ZERO
	view.camera.offset = Vector2.ZERO
	return true


func _owner() -> String:
	return "character:%d" % view.player.id


func _design() -> PlayerDesignSprite:
	return view.player_sprite as PlayerDesignSprite


func _frame_fountain() -> void:
	view.player.pos = WorldSim.tile_center(FRAME_TILE)
	view.camera.pin_to(view.zone_view.entity_to_world(view.player.pos))
	view._update_views()


func _matrix() -> bool:
	_frame_fountain()
	for armor: String in ARMORS:
		if not armor.is_empty():
			ids[armor] = view.inventory.create(armor, _owner())
	for claim: String in CLAIMS:
		if not view._commit_outfit(claim, _owner()):
			return _fail("Could not grant outfit using " + claim)
	for outfit: String in OUTFITS:
		if not view._commit_outfit(outfit, _owner()):
			return _fail("Could not select " + outfit)
		if outfit != "default" and (_equipped_uid() != ids["iron_plate"] or not _check_armor("iron_plate")):
			return _fail("Outfit change did not retain equipped armor")
		for armor: String in ARMORS:
			if not _equip(armor):
				return false
			if not await _poses("%s-%s" % [outfit, "unarmored" if armor.is_empty() else armor], armor):
				return false
	return true


func _equipped_uid() -> int:
	return view.inventory.get_equipped(_owner(), "armor")


func _press(uid: int) -> bool:
	var button := view.hud.inventory_items_vbox.get_node_or_null("ItemBtn_%d" % uid) as Button
	if button == null:
		return _fail("Could not find HUD inventory button")
	button.pressed.emit()
	return true


func _equip(armor: String, close_inventory: bool = true) -> bool:
	view.hud.open_inventory()
	var uid := int(ids.get(armor, 0))
	var equipped := _equipped_uid()
	if equipped != uid:
		var pressed := uid if uid > 0 else equipped
		if not _press(pressed):
			return false
	if close_inventory:
		view.hud.close_inventory()
	var snapshot := view.inventory.to_dict()
	view._update_views()
	if view.inventory.to_dict() != snapshot or _equipped_uid() != uid:
		return _fail("Inventory changed during the view update for " + armor)
	return _check_armor(armor)


func _check_armor(armor: String) -> bool:
	if not after:
		return true
	var design := _design()
	var sprite := design.get("armor_sprite") as Sprite2D
	if design.get("armor_id") != armor or (sprite != null and sprite.visible) != (not armor.is_empty()):
		return _fail("Unexpected rendered armor: " + armor)
	return true


func _rest(direction: String) -> void:
	var design := _design()
	design.reset_design()
	design.idle_time = 0.0
	design.facing = direction
	view.player.walking_tick = -1
	view.player.swing_phase = ""
	view.world._accumulator = 0.0
	var events: Array[Dictionary] = []
	_sync(events, 0.0)


func _poses(prefix: String, armor: String) -> bool:
	_frame_fountain()
	for direction: String in ["down", "up", "right", "left"]:
		_rest(direction)
		if not await _frame("%s-idle-%s" % [prefix, direction], "idle", armor):
			return false
	if not await _walk(prefix, armor, Vector2.RIGHT) or not await _walk(prefix, armor, Vector2.LEFT):
		return false
	_frame_fountain()
	_rest("right")
	if not await _swing(prefix, armor) or not await _skill(prefix, armor):
		return false
	_rest("left")
	var hp := view.player.hp
	view.player.hp = 0.0
	view.player.dead = true
	for step in range(4):
		_step([])
		if not await _frame("%s-death-%02d" % [prefix, step], "death", armor):
			return false
	view.player.dead = false
	view.player.hp = hp
	_rest("down")
	return true


func _walk(prefix: String, armor: String, direction: Vector2) -> bool:
	var name := "east" if direction == Vector2.RIGHT else "west"
	var start := WorldSim.tile_center(FRAME_TILE)
	_rest("right" if direction == Vector2.RIGHT else "left")
	for frame in range(8):
		view.player.pos = start + direction * (float(frame) * 0.1)
		view.player.walking_tick = view.world.tick_count + 1
		view.player.walking_direction = direction
		view.player.walking_distance = float(frame) * 0.4 + 0.01
		_step([])
		if not await _frame("%s-%s-walk-%02d" % [prefix, name, frame], "walk", armor):
			return false
	return true


func _swing(prefix: String, armor: String) -> bool:
	var tick_s := view.world.tick_length
	var attack := view.world._swing_attack_s
	var recovery := view.world._swing_recovery_s
	var contact_step := ceili(view.world._swing_strike_s / tick_s)
	view.player.swing_facing = "right"
	view.player.swing_start_tick = view.world.tick_count + 1
	for step in range(ceili((attack + recovery) / tick_s)):
		var elapsed := float(view.world.tick_count + 1) * tick_s - float(view.player.swing_start_tick) * tick_s
		var action := "attack" if elapsed < attack else "recovery"
		view.player.swing_phase = action
		var events: Array[Dictionary] = []
		if step == contact_step:
			events.append({"type": "swing_strike", "entity": view.player.id, "swing_id": 1, "facing": "right"})
		_step(events)
		if not await _frame("%s-swing-%02d" % [prefix, step], action, armor, step == contact_step):
			return false
	view.player.swing_phase = ""
	return true


func _skill(prefix: String, armor: String) -> bool:
	_rest("left")
	for step in range(5):
		var events: Array[Dictionary] = []
		if step == 0:
			events.append({"type": "skill_cast", "source": view.player.id})
		_step(events)
		var action := "skill" if step < 4 else "idle"
		if not await _frame("%s-skill-%02d" % [prefix, step], action, armor):
			return false
	return true


func _travel(tile: Vector2i, destination: String) -> bool:
	if view.in_chunked_mode():
		view.session.update_chunks(tile)
	view.player.pos = WorldSim.tile_center(tile)
	var result := view.session.check_world_travel(view.player.id)
	view._handle_travel(result)
	view._update_views()
	return result.get("ok", false) and view.session.zone_id == destination


func _continue_character() -> bool:
	var id := view.character_state.id
	if not view.save_now().get("ok", false) or change_scene_to_file("res://scenes/title.tscn") != OK:
		return _fail("Could not save and open the title")
	await scene_changed
	var title := current_scene as TitleMenu
	if title == null or title.continue_button.disabled:
		return _fail("Continue was unavailable")
	title.continue_button.pressed.emit()
	if LaunchRequest.mode != "continue":
		return _fail("Title did not request Continue")
	await scene_changed
	if not _bind_view():
		return false
	if view.character_state.id != id or view.character_state.selected_outfit != "surveyor" or view.player.tile() != FRAME_TILE:
		return _fail("Continue changed character, outfit or fountain tile")
	return true


func _live_change() -> bool:
	_frame_fountain()
	_rest("right")
	var design := _design()
	var world := view.world
	var player := view.player
	var elapsed := world._swing_attack_s * 0.6
	var ticks := floori(elapsed / world.tick_length)
	player.swing_phase = "attack"
	player.swing_facing = "right"
	player.swing_start_tick = world.tick_count - ticks
	world._accumulator = elapsed - ticks * world.tick_length
	var events: Array[Dictionary] = [{"type": "swing_strike", "entity": player.id, "swing_id": 2, "facing": "right"}]
	_sync(events, 0.0)
	var phase := design.current_frame
	var strike: Sprite2D = design.extra_slashes[0]["sprite"]
	var flash := HitFlash.attach(view.player_marker, design, view.registry)
	flash.duration_s = 0.2
	flash.tint = Color(1.6, 1.4, 1.2)
	flash.trigger()
	flash.set_process(false)
	flash.advance(0.05)
	var tint := design.modulate
	if not await _frame("live-before-replacement", "attack", "iron_plate", true):
		return false
	if not _equip("reinforced_vest", false):
		return false
	if design != _design() or design.current_frame != phase or design.extra_slashes[0]["sprite"] != strike or design.modulate != tint:
		return _fail("Live armor replacement reset phase, slash or flash")
	var effective := world.effective_stats(player)
	if effective.max_hp != player.stats.max_hp + 15.0 or effective.defense != player.stats.defense + 2.0:
		return _fail("Reinforced vest lost its equipment stats")
	if not await _frame("live-reinforced-inventory", "attack", "reinforced_vest"):
		return false
	view.hud.close_inventory()
	flash.stop()
	_rest("down")
	return true


func _lifecycle() -> bool:
	if not await _live_change():
		return false
	var door := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 17))
	if not _travel(door, "cartographer_house") or _equipped_uid() != ids["reinforced_vest"]:
		return _fail("Could not travel into Neris's house with armor")
	if not _check_armor("reinforced_vest"):
		return false
	if not _travel(Vector2i(5, 6), "floor1") or _equipped_uid() != ids["reinforced_vest"]:
		return _fail("Could not return to town with armor")
	_frame_fountain()
	_rest("down")
	if not await _frame("travel-return", "idle", "reinforced_vest") or not await _continue_character():
		return false
	if _equipped_uid() != ids["reinforced_vest"] or not _check_armor("reinforced_vest"):
		return _fail("Continue did not restore equipped armor")
	_frame_fountain()
	_rest("down")
	if not await _frame("continued", "idle", "reinforced_vest"):
		return false
	var old_id := view.character_state.id
	view.player.dead = true
	view.player.hp = 0.0
	view._on_event_emitted({"type": "death", "target": view.player.id, "cause": "capture fixture"})
	if not view._death_persisted or _equipped_uid() != 0:
		return _fail("Death did not persist and transfer the armor")
	_step([])
	if not await _frame("persisted-death", "death", "reinforced_vest"):
		return false
	view.death_screen.new_character_requested.emit("Armor Successor")
	if view.character_state.id == old_id or view.player.dead or _equipped_uid() != 0:
		return _fail("Successor did not start with an empty armor slot")
	_frame_fountain()
	_rest("down")
	return await _frame("successor", "idle", "")


func _step(events: Array[Dictionary]) -> void:
	view.world.tick_count += 1
	_sync(events, 1.0 / HZ)


func _sync(events: Array[Dictionary], delta: float) -> void:
	view.player_marker.position = view.zone_view.entity_to_world(view.player.pos)
	view.entity_layer.sync()
	_design().sync_player(view.player, view.world, events, delta)
	view.hud.update_view()


func _frame(name: String, action: String, armor: String, contact: bool = false) -> bool:
	var design := _design()
	if design.pose_action != action or view.camera.zoom != Vector2.ONE or not is_equal_approx(view.world.tick_length, 1.0 / HZ):
		return _fail("Unexpected pose, tick rate or zoom in " + name)
	if not _check_armor(armor):
		return false
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or image.save_png(output.path_join(name + ".png")) != OK:
		return _fail("Could not write native frame " + name)
	var center := view.camera.get_screen_center_position()
	var feet := view.player_marker.position
	var effective := view.world.effective_stats(view.player)
	var tint := design.modulate
	frames.append({
		"image": name + ".png", "zone": view.session.zone_id, "tick": view.world.tick_count,
		"zoom": view.camera.zoom.x, "camera": [center.x, center.y], "feet": [feet.x, feet.y],
		"pose": [design.pose_action, design.current_dir, design.current_frame],
		"outfit": view.character_state.selected_outfit, "armor": armor, "equipped_uid": _equipped_uid(),
		"rendered_armor": armor if after else "", "strike": design.extra_slashes.size(), "contact": contact,
		"skill": design.skill_cue_active, "hp": view.player.hp, "max_hp": effective.max_hp,
		"defense": effective.defense, "inventory_open": view.hud.is_inventory_open(),
		"inventory_totals": view.hud.inventory_stats.text if view.hud.is_inventory_open() else "",
		"tint": [tint.r, tint.g, tint.b, tint.a],
	})
	return true


func _fail(message: String) -> bool:
	push_error("JGT-19 capture: " + message)
	quit(1)
	return false
