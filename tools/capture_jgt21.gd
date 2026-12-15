extends "res://tools/capture_jgt20.gd"

const BOW := "hunting_bow"
const FACINGS := ["down", "up", "right", "left"]

var live_events: Array[Dictionary] = []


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
		if not await _frame(id + "-control", id):
			return
	ids[BOW] = view.inventory.create(BOW, _owner())
	if not _equip(BOW):
		return
	for direction: String in FACINGS:
		_rest(direction)
		if not await _frame("standing-" + direction, BOW):
			return
	if not await _walk_profile("right", Vector2.RIGHT) or not await _walk_profile("left", Vector2.LEFT):
		return
	if not await _adjacent_encounter() or not await _bow_lifecycle():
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


func _check_weapon(id: String) -> bool:
	var expected := "default" if id == BOW and not after else id
	return _design().get("weapon_id") == expected


func _frame(name: String, weapon: String, contact: bool = false) -> bool:
	if not await super._frame(name, weapon, contact):
		return false
	var frame: Dictionary = frames.back()
	frame["rendered_weapon"] = _design().get("weapon_id")
	frame["live_events"] = live_events.duplicate(true)
	var effects := []
	for effect: Dictionary in _design().extra_slashes:
		var sprite: Sprite2D = effect["sprite"]
		effects.append([sprite.texture.resource_path, str(sprite.position), str(sprite.scale), str(sprite.region_rect)])
	frame["effect_geometry"] = effects
	frame["swing_phase"] = view.player.swing_phase
	return true


func _walk_profile(direction: String, motion: Vector2) -> bool:
	_frame_fountain()
	_rest(direction)
	var feet := WorldSim.tile_center(TILE)
	for index in range(8):
		view.player.pos = feet + motion * (index * 0.1)
		view.player.walking_tick = view.world.tick_count + 1
		view.player.walking_direction = motion
		view.player.walking_distance = index * 0.4 + 0.01
		_step([])
		if not await _frame("walk-%s-%02d" % [direction, index], BOW):
			return false
		if direction == "right" and index == 3:
			if not _equip("iron_sword") or not await _frame("walk-sword-replacement", "iron_sword"):
				return false
			if not _equip("default") or not await _frame("walk-unequipped", "default"):
				return false
			if not _equip(BOW) or not await _frame("walk-reequipped", BOW):
				return false
	return true


func _spawn_adjacent() -> Entity:
	for offset: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		var tile := TILE + offset
		if view.world.zone.is_walkable(tile):
			var stats := Stats.new(1000.0, 0.0, 0.0, 1.0, 1.0, 0.0)
			return view.world.spawn_enemy("bog_slime", tile, 1000.0, stats)
	return null


func _adjacent_encounter() -> bool:
	_frame_fountain()
	_rest("right")
	var target := _spawn_adjacent()
	var feet := view.player.pos
	if target == null or target.dead or target.hp <= 0.0 or not is_equal_approx(feet.distance_to(target.pos), 1.0):
		return _fail("No live adjacent slime by the fountain")
	view.world.submit(Commands.attack_target(view.player.id, target.id))
	var hits := 0
	var steps := ceili((view.world._swing_attack_s + view.world._swing_recovery_s) / view.world.tick_length)
	for index in range(steps + 1):
		_live_step()
		var contact := false
		for event: Dictionary in live_events:
			if event.get("type") == "swing_strike" and event.get("entity") == view.player.id:
				contact = bool(event.get("hit")) and event.get("target") == target.id
			if event.get("type") == "damage" and event.get("source") == view.player.id and event.get("target") == target.id:
				hits += 1
		var name := "adjacent-swing-%02d" % index
		if contact:
			if not await _swap_at_contact(name, BOW, "iron_sword") or not _equip(BOW):
				return false
		elif not await _frame(name, BOW):
			return false
	if hits != 1 or target.hp >= 1000.0 or target.dead or view.player.pos != feet:
		return _fail("Adjacent melee encounter did not produce exactly one hit from stationary feet")
	view.player.command = null
	_rest(_design().facing)
	var cue: Array[Dictionary] = [{"type": "skill_cast", "source": view.player.id, "tick": view.world.tick_count}]
	_sync(cue, 0.0)
	live_events.clear()
	if not await _frame("skill-cue", BOW):
		return false
	_rest(_design().facing)
	view.world.apply_damage(target.id, view.player, 1.0)
	_live_step(false)
	if not await _frame("hurt", BOW):
		return false
	live_events.clear()
	return true


func _live_step(advance: bool = true) -> void:
	if advance:
		view.world.step(view.world.tick_length)
	view.player_marker.position = view.zone_view.entity_to_world(view.player.pos)
	view.entity_layer.sync()
	live_events.assign(view.entity_layer.last_events)
	view._apply_player_armor()
	_design().sync_player(view.player, view.world, live_events, view.world.tick_length if advance else 0.0)
	view.hud.update_view()


func _bow_lifecycle() -> bool:
	if not view._commit_outfit("claim", _owner()) or not view._commit_outfit("wayfarer", _owner()):
		return _fail("Could not claim and select Wayfarer")
	var armor := view.inventory.create("iron_plate", _owner())
	if not view.inventory.equip(_owner(), armor):
		return _fail("Could not equip iron plate")
	var bow_uid := int(ids[BOW])
	var door := view.chunked_world.map.chunk_to_world("floor1_x1_y1", Vector2i(28, 17))
	if not _travel(door, "cartographer_house") or _equipped_uid() != bow_uid or not _check_weapon(BOW):
		return _fail("Door travel lost the bow")
	if not _travel(Vector2i(5, 6), "floor1") or _equipped_uid() != bow_uid:
		return _fail("Return travel lost the bow")
	_frame_fountain()
	_rest("down")
	if not await _frame("travel-return", BOW) or not await _continue_character():
		return false
	if _equipped_uid() != bow_uid or view.inventory.get_equipped(_owner(), "armor") != armor:
		return _fail("Title Continue lost the bow or iron plate")
	_frame_fountain()
	_rest("down")
	if not await _frame("continued", BOW):
		return false
	var target := _spawn_adjacent()
	if target == null:
		return _fail("No live source for death event")
	var old_id := view.character_state.id
	view.world.apply_damage(target.id, view.player, view.player.hp + 1.0)
	_live_step(false)
	if not view.player.dead or not view._death_persisted or _equipped_uid() != 0:
		return _fail("Death did not persist and transfer the bow")
	for index in range(4):
		if not await _frame("held-death-%02d" % index, BOW):
			return false
		_live_step()
	view.death_screen.new_character_requested.emit("Bow Successor")
	if view.character_state.id == old_id or view.player.dead or _equipped_uid() != 0:
		return _fail("Successor did not start with an empty weapon slot")
	_frame_fountain()
	_rest("down")
	live_events.clear()
	return await _frame("successor", "default")


func _fail(message: String) -> bool:
	printerr("JGT-21 capture: " + message)
	quit(1)
	return false
