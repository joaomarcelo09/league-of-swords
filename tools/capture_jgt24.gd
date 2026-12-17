extends "res://tools/capture_jgt11.gd"

const MARKERS := {
	"fork": Vector2i(201, 66),
	"fork-upper": Vector2i(201, 66),
	"fork-south": Vector2i(201, 66),
	"north": Vector2i(216, 66),
	"south": Vector2i(231, 66),
	"beacon": Vector2i(280, 75),
}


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
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty() or DirAccess.dir_exists_absolute("user://saves"):
		_fail("Use empty capture and user data directories")
		return
	atlas_path = TilesetData.DEFAULT_ATLAS if args[1] == "fallback" else "res://assets/tiles/floor1_tiles.png"
	candidate = args[2] == "after"
	for site: String in MARKERS:
		if not await _capture_marker(site, MARKERS[site]):
			return
		view.free()
	if not _write_json("trace.json", {"size": [SIZE.x, SIZE.y], "atlas": atlas_path, "tick_hz": TICK_HZ, "frames": frames}):
		return
	quit(OK)


func _capture_marker(site: String, focus: Vector2i) -> bool:
	var row := -2 if site == "fork-upper" else 0
	var start := focus + Vector2i(-3, row)
	var target := focus + Vector2i(3, row)
	if site == "fork-south":
		start = focus + Vector2i(1, 0)
		target = focus + Vector2i(1, 5)
	if not _build_stage(site, start) or not view.zone.is_walkable(target):
		return _fail("Cannot build route for " + site)
	var id := view.chunked_world.chunk_at(focus)
	var chunk := view.chunk_views.get(id) as ZoneView
	if chunk == null or chunk.tileset.atlas_path != atlas_path:
		return _fail("Unexpected atlas for " + site)
	if view.player_sprite_source != "player_design_128":
		return _fail("Expected the 128px player for " + site)
	view.camera.pin_to(Vector2(focus * 32))
	for tick in range(361):
		if tick == 1:
			view.world.submit(Commands.move_to(view.player.id, target))
		elif tick == 181:
			if view.player.pos.distance_to(WorldSim.tile_center(target)) > view.world.arrival_epsilon:
				return _fail("Passage timed out at " + site)
			view.world.submit(Commands.move_to(view.player.id, start))
		if tick > 0:
			view.session.step(1.0 / TICK_HZ)
			view._update_views()
		if not view.zone.is_walkable(view.player.tile()):
			return _fail("Player left walkable ground at " + site)
		if candidate and site in ["fork", "fork-upper", "fork-south"] and not _label_clears_player(chunk):
			return _fail("Fork label overlaps the player at %s tick %d" % [site, tick])
		if tick % 6 == 0 and not await _save_frame(site, "route", tick):
			return false
	if view.player.pos.distance_to(WorldSim.tile_center(start)) > view.world.arrival_epsilon:
		return _fail("Return timed out at " + site)
	return true


func _label_clears_player(chunk: ZoneView) -> bool:
	if chunk.fork_labels.size() != 1:
		return false
	var label := chunk.fork_labels[0]
	var label_rect := Rect2(label.global_position, label.get_combined_minimum_size())
	var hero_rect := Rect2(view.player_marker.global_position + Vector2(-40, -75), Vector2(80, 80))
	return not label_rect.intersects(hero_rect)
