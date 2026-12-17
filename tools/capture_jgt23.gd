extends "res://tools/capture_jgt20.gd"

const ROOMS := [
	["tavi_house", "floor1_x1_y1", Vector2i(30, 25)],
	["orrin_workshop", "floor1_x2_y1", Vector2i(14, 9)],
	["apothecary_house", "floor1_x2_y1", Vector2i(20, 9)],
	["watchkeeper_house", "floor1_x1_y1", Vector2i(19, 17)],
	["cartographer_house", "floor1_x1_y1", Vector2i(28, 17)],
]


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[1] not in ["before", "after"] or args[2] != "--character-128" or DisplayServer.get_name() == "headless":
		_fail("Expected an external output directory, revision, and --character-128")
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
	for room: Array in ROOMS:
		var id: String = room[0]
		var door := view.chunked_world.map.chunk_to_world(room[1], room[2])
		var approach: Vector2i = door + Vector2i.DOWN
		var start: Vector2i = approach + Vector2i.DOWN
		view.session.update_chunks(start)
		if not view.world.zone.is_walkable(start) or not view.world.zone.is_walkable(approach) or not view.world.zone.is_safe(approach):
			_fail("Unsafe approach to " + id)
			return
		view.player.pos = WorldSim.tile_center(start)
		view._update_views()
		view.camera.pin_to(view.zone_view.entity_to_world(WorldSim.tile_center(approach)))
		_rest("up")
		if not await _walk_to(approach, "floor1", id + "-approach"):
			return
		if not await _frame(id + "-outside", "default"):
			return
		if not await _walk_to(door, id, id + "-enter"):
			return
		view.camera.pin_to(view.zone_view.entity_to_world(view.player.pos))
		_rest("up")
		if not await _frame(id + "-entry", "default"):
			return
		if not await _walk_to(Vector2i(5, 3), id, id + "-merchant-walk"):
			return
		if not await _merchant(id):
			return
		if not await _read_object(id):
			return
		if not await _walk_to(Vector2i(5, 6), "floor1", id + "-exit"):
			return
		if view.player.tile() != approach:
			_fail("Wrong return position for " + id)
			return
		if not await _frame(id + "-returned", "default"):
			return
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Cannot write capture trace")
		return
	file.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "tick_hz": HZ, "frames": frames}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _walk_to(target: Vector2i, destination: String, label: String) -> bool:
	view.world.submit(Commands.move_to(view.player.id, target))
	for tick in range(240):
		view.session.step(view.world.tick_length)
		view._update_views()
		if not view.world.zone.is_safe(view.player.tile()) or not view.world.zone.is_walkable(view.player.tile()):
			return _fail("Unsafe walking position in " + label)
		var arrived := view.session.zone_id == destination and (destination != "floor1" or view.player.pos.distance_to(WorldSim.tile_center(target)) < 0.08)
		if destination == "floor1" and target == Vector2i(5, 6):
			arrived = view.session.zone_id == "floor1"
		if destination != "floor1" and view.session.zone_id == destination and target != Vector2i(5, 6):
			arrived = view.player.pos.distance_to(WorldSim.tile_center(target)) < 0.08 or label.ends_with("-enter")
		if tick % 6 == 0 or arrived:
			if not await _frame("%s-%03d" % [label, tick], "default"):
				return false
		if arrived:
			return true
	return _fail("Walking timed out: " + label)


func _merchant(room: String) -> bool:
	var ids := {"tavi_house": "floor1_city_merchant", "orrin_workshop": "floor1_smith", "apothecary_house": "floor1_apothecary", "watchkeeper_house": "floor1_watchkeeper", "cartographer_house": "floor1_cartographer"}
	var id: String = ids[room]
	var npc := view.world.get_npc(id)
	if npc.is_empty():
		return _fail("Missing merchant " + id)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, WorldSim.npc_center(npc))
	var panel := view.hud.get_merchant_panel()
	if not panel.is_shown() or panel.merchant_id != id:
		return _fail("Could not interact with " + id)
	if not await _frame(room + "-merchant", "default"):
		return false
	panel.close()
	return true


func _read_object(room: String) -> bool:
	if room not in ["watchkeeper_house", "cartographer_house"]:
		return true
	var player_tile := Vector2i(7, 1) if room == "watchkeeper_house" else Vector2i(3, 2)
	var object_pos := Vector2(7.5, 0.5) if room == "watchkeeper_house" else Vector2(3.5, 1.5)
	if not await _walk_to(player_tile, room, room + "-read-walk"):
		return false
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	view.player_input.handle_input(click, object_pos)
	var panel: Variant = view.hud.safety_notice_panel if room == "watchkeeper_house" else view.hud.route_notes_panel
	if not panel.visible:
		return _fail("Could not read object in " + room)
	if not await _frame(room + "-read", "default"):
		return false
	panel.close()
	return true
