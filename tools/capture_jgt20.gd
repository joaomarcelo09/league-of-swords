extends SceneTree

const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")
const SIZE := Vector2i(1280, 720)
const HZ := 30
const TILE := Vector2i(91, 59)
const MASK_FEET := Vector2i(64, 80)
const WEAPONS := ["default", "iron_sword", "training_sword", "stalker_fang", "wardens_edge", "ruin_sword"]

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
	_frame_fountain()
	if not await _capture_bar():
		return
	for id: String in WEAPONS:
		if id != "default":
			ids[id] = view.inventory.create(id, _owner())
		if not _equip(id):
			return
		_rest("down")
		if not await _frame(id + "-south-idle", id):
			return
		if not await _swing(id + "-east", "right", id):
			return
	if not view._commit_outfit("claim", _owner()):
		_fail("Could not unlock Wayfarer")
		return
	if not view._commit_outfit("wayfarer", _owner()):
		_fail("Could not select Wayfarer")
		return
	var armor := view.inventory.create("iron_plate", _owner())
	if not view.inventory.equip(_owner(), armor) or not _equip("wardens_edge"):
		_fail("Could not equip Warden's Edge and plate for Wayfarer")
		return
	if not await _swing("wayfarer-north", "up", "wardens_edge") or not await _swing("wayfarer-south", "down", "wardens_edge"):
		return
	if not await _swing("wayfarer-west", "left", "wardens_edge", "stalker_fang"):
		return
	if not await _walk_swap() or not await _lifecycle():
		return
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Cannot write capture trace")
		return
	file.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "tick_hz": HZ, "tile": [TILE.x, TILE.y],
		"mask_feet": [MASK_FEET.x, MASK_FEET.y], "frames": frames}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _bind_view() -> bool:
	view = current_scene as MainView
	if view == null or not view.load_error.is_empty() or view.player == null or view.player_sprite_source != "player_design_128":
		return _fail("Could not initialize the 128px candidate")
	view.set_process(false)
	view.camera.zoom = Vector2.ONE
	view.camera.base_offset = Vector2.ZERO
	view.camera.offset = Vector2.ZERO
	return true


func _capture_bar() -> bool:
	var bar := view.entity_layer.player_hp_bar
	if bar == null or not bar.visible or bar.y_offset != float(_design().layout["hp_bar_y_offset"]):
		return _fail("Missing live player HP bar or layout")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128, 128)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var probe := EntityLayer.PlayerHPBar.new()
	probe.position = Vector2(MASK_FEET)
	probe.width = bar.width
	probe.height = bar.height
	probe.y_offset = bar.y_offset
	probe.bg_color = bar.bg_color
	probe.fill_color = bar.fill_color
	probe.border_color = bar.border_color
	probe.ratio = 1.0
	viewport.add_child(probe)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	if image == null or image.save_png(output.path_join("hp-mask.png")) != OK:
		return _fail("Could not save native HP bar mask")
	return true


func _owner() -> String:
	return "character:%d" % view.player.id


func _design() -> PlayerDesignSprite:
	return view.player_sprite as PlayerDesignSprite


func _frame_fountain() -> void:
	view.player.pos = WorldSim.tile_center(TILE)
	view.camera.pin_to(view.zone_view.entity_to_world(view.player.pos))
	view._update_views()


func _equipped_uid() -> int:
	return view.inventory.get_equipped(_owner(), "weapon")


func _check_weapon(id: String) -> bool:
	return not after or _design().get("weapon_id") == id


func _equip(id: String) -> bool:
	var uid := int(ids.get(id, 0))
	if id != "default" and uid <= 0:
		return _fail("Missing UID for " + id)
	var old_uid := _equipped_uid()
	if uid != old_uid:
		view.hud.open_inventory()
		var pressed := uid if uid > 0 else old_uid
		var button := view.hud.inventory_items_vbox.get_node_or_null("ItemBtn_%d" % pressed) as Button
		if button == null:
			return _fail("Missing inventory button for " + id)
		button.pressed.emit()
		view.hud.close_inventory()
	var snapshot := view.inventory.to_dict()
	view._apply_player_armor()
	if view.inventory.to_dict() != snapshot or _equipped_uid() != uid or not _check_weapon(id):
		return _fail("Unexpected inventory or visual weapon for " + id)
	return true


func _rest(direction: String) -> void:
	var design := _design()
	design.reset_design()
	design.idle_time = 0.0
	design.facing = direction
	view.player.walking_tick = -1
	view.player.swing_phase = ""
	view.world._accumulator = 0.0
	_sync([], 0.0)


func _swing(prefix: String, direction: String, weapon: String, replacement: String = "") -> bool:
	_rest(direction)
	var tick_s := view.world.tick_length
	var attack := view.world._swing_attack_s
	var recovery := view.world._swing_recovery_s
	var contact_step := ceili(view.world._swing_strike_s / tick_s)
	view.player.swing_facing = direction
	view.player.swing_start_tick = view.world.tick_count + 1
	for step in range(ceili((attack + recovery) / tick_s)):
		var elapsed := float(step) * tick_s
		var action := "attack" if elapsed < attack else "recovery"
		view.player.swing_phase = action
		var events: Array[Dictionary] = []
		var contact := step == contact_step
		if contact:
			events.append({"type": "swing_strike", "entity": view.player.id, "swing_id": 1, "facing": direction})
		_step(events)
		var name := "%s-swing-%02d" % [prefix, step]
		if contact and not replacement.is_empty():
			if not await _swap_at_contact(name, weapon, replacement):
				return false
			weapon = replacement
		elif not await _frame(name, weapon, contact):
			return false
	view.player.swing_phase = ""
	return true


func _swap_at_contact(name: String, weapon: String, replacement: String) -> bool:
	var design := _design()
	if design.extra_slashes.size() != 1:
		return _fail("Missing active slash at contact")
	var flash := HitFlash.attach(view.player_marker, design, view.registry)
	flash.duration_s = 0.2
	flash.tint = Color(1.6, 1.4, 1.2)
	flash.trigger()
	flash.set_process(false)
	flash.advance(0.05)
	var pose := design.current_frame
	var strike: Sprite2D = design.extra_slashes[0]["sprite"]
	var tint := design.modulate
	if not await _frame(name, weapon, true) or not _equip(replacement):
		return false
	if design != _design() or design.current_frame != pose or design.extra_slashes[0]["sprite"] != strike or design.modulate != tint:
		return _fail("Weapon replacement changed the active attack, slash or flash")
	var saved := await _frame(name + "-swap", replacement, true)
	flash.stop()
	flash.queue_free()
	return saved


func _walk_swap() -> bool:
	_frame_fountain()
	_rest("right")
	var start := WorldSim.tile_center(TILE)
	var weapon := "stalker_fang"
	for index in range(8):
		view.player.pos = start + Vector2.RIGHT * (index * 0.1)
		view.player.walking_tick = view.world.tick_count + 1
		view.player.walking_direction = Vector2.RIGHT
		view.player.walking_distance = index * 0.4 + 0.01
		_step([])
		if not await _frame("walk-%02d" % index, weapon):
			return false
		if index == 3 or index == 5:
			weapon = "default" if index == 3 else "wardens_edge"
			if not _equip(weapon) or _design().pose_action != "walk" or _design().current_frame != index:
				return _fail("Weapon change reset the walk")
			if not await _frame("walk-%02d-swap" % index, weapon):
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
	if view.character_state.id != id or view.character_state.selected_outfit != "wayfarer" or view.player.tile() != TILE:
		return _fail("Continue changed character, outfit or fountain tile")
	if not view.character_state.unlocked_outfits.has("wayfarer"):
		return _fail("Continue lost the Wayfarer unlock")
	return true


func _lifecycle() -> bool:
	var wardens_uid := int(ids["wardens_edge"])
	var door := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 17))
	if not _travel(door, "cartographer_house") or _equipped_uid() != wardens_uid or not _check_weapon("wardens_edge"):
		return _fail("Door travel lost equipped Warden's Edge")
	if not _travel(Vector2i(5, 6), "floor1") or _equipped_uid() != wardens_uid:
		return _fail("Return travel lost equipped Warden's Edge")
	_frame_fountain()
	_rest("down")
	if not await _frame("travel-return", "wardens_edge") or not await _continue_character():
		return false
	if _equipped_uid() != wardens_uid:
		return _fail("Continue lost equipped Warden's Edge")
	_frame_fountain()
	_rest("down")
	if not await _frame("continued", "wardens_edge"):
		return false
	var old_id := view.character_state.id
	view.player.dead = true
	view.player.hp = 0.0
	view._on_event_emitted({"type": "death", "target": view.player.id, "cause": "capture fixture"})
	if not view._death_persisted or _equipped_uid() != 0:
		return _fail("Death did not persist and transfer Warden's Edge")
	for index in range(4):
		_step([])
		if not await _frame("held-death-%02d" % index, "wardens_edge"):
			return false
	view.death_screen.new_character_requested.emit("Blade Successor")
	if view.character_state.id == old_id or view.player.dead or _equipped_uid() != 0:
		return _fail("Successor did not start with an empty weapon slot")
	_frame_fountain()
	_rest("down")
	return await _frame("successor", "default")


func _step(events: Array[Dictionary]) -> void:
	view.world.tick_count += 1
	_sync(events, 1.0 / HZ)


func _sync(events: Array[Dictionary], delta: float) -> void:
	view.player_marker.position = view.zone_view.entity_to_world(view.player.pos)
	view.entity_layer.sync()
	view._apply_player_armor()
	_design().sync_player(view.player, view.world, events, delta)
	view.hud.update_view()


func _frame(name: String, weapon: String, contact: bool = false) -> bool:
	var design := _design()
	if not _check_weapon(weapon) or view.camera.zoom != Vector2.ONE or not is_equal_approx(view.world.tick_length, 1.0 / HZ):
		return _fail("Unexpected weapon, tick rate or zoom in " + name)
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
		"outfit": view.character_state.selected_outfit, "weapon": weapon, "equipped_uid": _equipped_uid(),
		"armor_uid": view.inventory.get_equipped(_owner(), "armor"),
		"rendered_weapon": weapon if after else "", "strike": design.extra_slashes.size(), "contact": contact,
		"hp": view.player.hp, "weapon_damage": effective.weapon_damage, "atk": effective.atk,
		"attack_s": view.world._swing_attack_s, "strike_s": view.world._swing_strike_s,
		"recovery_s": view.world._swing_recovery_s,
		"tint": [tint.r, tint.g, tint.b, tint.a],
	})
	return true


func _fail(message: String) -> bool:
	printerr("JGT-20 capture: " + message)
	quit(1)
	return false
