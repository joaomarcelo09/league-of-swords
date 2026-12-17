extends "res://tools/capture_jgt11.gd"

const ENTRANCE := Vector2i(239, 78)
const APPROACH := Vector2i(239, 81)


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[1] not in ["configured", "fallback"] or args[2] not in ["before", "after"] or DisplayServer.get_name() == "headless":
		_fail("Expected output directory, atlas mode and revision on a native display")
		return
	output = args[0].simplify_path()
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output == project or output.begins_with(project + "/") or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty():
		_fail("Use an empty output directory")
		return
	atlas_path = TilesetData.DEFAULT_ATLAS if args[1] == "fallback" else "res://assets/tiles/floor1_tiles.png"
	if not _build_stage("ruin", APPROACH):
		_fail("Cannot build ruin stage")
		return
	view.session.zone_loader = Callable(view, "_load_travel_zone")
	view._create_entity_layer()
	view.vfx_layer = VfxLayer.create(view.entities_root, view.world, view.zone_view, view.registry)
	view.event_emitted.connect(view.vfx_layer.handle_event)
	view.camera.pin_to(Vector2(ENTRANCE * 32))
	view.world.submit(Commands.move_to(view.player.id, ENTRANCE))
	var reached := false
	for tick in range(150):
		if tick > 0:
			view.world.step(view.world.tick_length)
			view._update_views()
		if tick % 3 == 0 and not await _save_frame("approach", "walk", tick):
			return
		if view.player.tile() == ENTRANCE:
			reached = true
			break
	if not reached or not await _save_frame("entrance", "standing", 0):
		_fail("Player did not reach entrance")
		return
	var travel := view.session.check_world_travel(view.player.id)
	if not travel.get("ok", false) or view.session.zone_id != "guardian_room":
		_fail("Guardian entrance did not travel")
		return
	view._handle_travel(travel)
	view.camera.pin_to(Vector2(10 * 32, 9 * 32))
	view._update_views()
	if view.player.tile() != Vector2i(10, 13) or not await _save_frame("room", "entry", 0):
		_fail("Unexpected guardian room entry")
		return
	var guardian: Entity = null
	for entity: Entity in view.world.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			guardian = entity
	if guardian == null:
		_fail("Guardian did not spawn")
		return
	view.player.hp = 100000.0
	guardian.hp = 100000.0
	view.world.submit(Commands.attack_target(view.player.id, guardian.id))
	for tick in range(181):
		if tick > 0:
			view.session.step(view.world.tick_length)
			view._update_views()
		if tick % 3 == 0 and not await _save_frame("room", "combat", tick):
			return
	if view.session.zone_id != "guardian_room" or view.player.dead:
		_fail("Combat left the chamber")
		return
	view.world.submit(Commands.move_to(view.player.id, Vector2i(10, 14)))
	var returned := false
	for tick in range(300):
		view.session.step(view.world.tick_length)
		view._update_views()
		if view.session.in_chunked_world():
			returned = true
			view.camera.pin_to(Vector2(ENTRANCE * 32))
			if not await _save_frame("return", "outside", tick):
				return
			break
		if tick % 3 == 0 and not await _save_frame("return", "walk", tick):
			return
	if not returned or view.player.tile() != Vector2i(239, 80):
		_fail("Return link did not lead outside")
		return
	if not _write_json("trace.json", {"size": [SIZE.x, SIZE.y], "atlas": atlas_path, "tick_hz": TICK_HZ, "frames": frames}):
		return
	view.free()
	quit(OK)
