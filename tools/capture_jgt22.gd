extends "res://tools/capture_jgt20.gd"

const Candidate = preload("res://src/view/player_design_candidate.gd")
const MISSING := {
	"missing-weapon": Candidate.WEAPON_ROOT + "hunting_bow.png",
	"missing-outfit": Candidate.ROOT + "workshop/candidate/death/tee.png",
}
const COMBINATIONS := [
	["claim", "wayfarer", "iron_sword", "leather_vest"],
	["claim_workshop", "workshop", "stalker_fang", "trail_vest"],
	["claim_surveyor", "surveyor", "hunting_bow", "iron_plate"],
]

var fixture := ""
var layered_launch := false
var requested_weapon := ""
var requested_armor := ""
var audit: Array[Dictionary] = []


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3 or args.size() > 4 or args[1] not in ["before", "after"] or DisplayServer.get_name() == "headless":
		_fail("Expected native output directory, revision, fixture and optional launch flag")
		return
	if args.size() == 4 and args[3] not in ["--character-128", "--character-legacy"]:
		_fail("Unexpected launch flag")
		return
	output = args[0].simplify_path()
	fixture = args[2]
	after = args[1] == "after"
	layered_launch = args.has("--character-128") or (after and not args.has("--character-legacy"))
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var folder := DirAccess.open(output)
	if not output.is_absolute_path() or output.begins_with(project + "/") or output == project or folder == null:
		_fail("Use an existing output directory outside the project")
		return
	if not folder.get_files().is_empty() or not folder.get_directories().is_empty() or DirAccess.dir_exists_absolute("user://saves"):
		_fail("Use empty capture and user data directories")
		return
	if not _check_disk() or not await _open_title(true):
		return
	_frame_here()
	if not await _sample("new-game") or not await _reload() or not await _sample("continue-default"):
		return
	_frame_fountain()
	for combo: Array in COMBINATIONS:
		if not _apply_combination(combo) or not await _sample("live-" + combo[1]):
			return
		if not await _reload() or not await _sample("continue-" + combo[1]):
			return
	if not await _walk_sequence() or not await _guardian_lifecycle():
		return
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		_fail("Could not write trace")
		return
	file.store_string(JSON.stringify({"frames": frames, "audit": audit}, "\t") + "\n")
	var error := file.get_error()
	file.close()
	quit(error)


func _check_disk() -> bool:
	if fixture != "normal" and not MISSING.has(fixture):
		return _fail("Unknown fixture " + fixture)
	for name: String in MISSING:
		var path: String = MISSING[name]
		var expected := fixture != name
		if FileAccess.file_exists(path) != expected or ResourceLoader.exists(path, "Texture2D") != expected:
			return _fail("Disk/import state disagrees with fixture at " + path)
	return true


func _open_title(new_game: bool) -> bool:
	if change_scene_to_file("res://scenes/title.tscn") != OK:
		return _fail("Could not open title scene")
	await scene_changed
	var title := current_scene as TitleMenu
	if title == null:
		return _fail("Title scene did not load")
	if new_game:
		title.new_world_button.pressed.emit()
		if LaunchRequest.mode != "new":
			return _fail("Title did not request New Game")
	else:
		if title.continue_button.disabled:
			return _fail("Title Continue is disabled")
		title.continue_button.pressed.emit()
		if LaunchRequest.mode != "continue":
			return _fail("Title did not request Continue")
	await scene_changed
	view = current_scene as MainView
	if view == null or view.player == null or not view.load_error.is_empty() or _design() == null:
		return _fail("Could not initialize MainView")
	view.set_process(false)
	view.camera.zoom = Vector2.ONE
	view.camera.base_offset = Vector2.ZERO
	view.camera.offset = Vector2.ZERO
	return true


func _reload() -> bool:
	var id := view.character_state.id
	var outfit := view.character_state.selected_outfit
	var pos := view.player.pos
	var weapon_uid := _equipped_uid()
	var armor_uid := view.inventory.get_equipped(_owner(), "armor")
	if not view.save_now().get("ok", false):
		return _fail("Could not save before Title Continue")
	if not await _open_title(false):
		return false
	if view.character_state.id != id or view.character_state.selected_outfit != outfit or not view.player.pos.is_equal_approx(pos):
		return _fail("Title Continue changed character, outfit or position")
	if _equipped_uid() != weapon_uid or view.inventory.get_equipped(_owner(), "armor") != armor_uid:
		return _fail("Title Continue changed equipped items")
	_frame_here()
	return true


func _frame_here() -> void:
	view.camera.pin_to(view.zone_view.entity_to_world(view.player.pos))
	_rest("down")


func _check_weapon(id: String) -> bool:
	var design := _design() as Candidate
	if design == null:
		return true
	var expected := "default" if id.is_empty() or (fixture == "missing-weapon" and id == "hunting_bow") else id
	return design.weapon_id == expected


func _apply_combination(combo: Array) -> bool:
	if not view._commit_outfit(combo[0], _owner()) or not view._commit_outfit(combo[1], _owner()):
		return _fail("Could not grant and select " + combo[1])
	requested_weapon = combo[2]
	requested_armor = combo[3]
	ids[requested_weapon] = view.inventory.create(requested_weapon, _owner())
	var armor := view.inventory.create(requested_armor, _owner())
	if not _equip(requested_weapon) or not view.inventory.equip(_owner(), armor):
		return _fail("Could not equip saved appearance for " + combo[1])
	view._apply_player_armor()
	return true


func _walk_sequence() -> bool:
	var feet := view.player.pos
	for index in range(8):
		view.player.pos = feet + Vector2.RIGHT * (index * 0.125)
		view.player.walking_tick = view.world.tick_count + 1
		view.player.walking_direction = Vector2.RIGHT
		view.player.walking_distance = index * 0.4 + 0.01
		_step([])
		if not await _sample("walk-%02d" % index):
			return false
		if index == 3:
			requested_weapon = "iron_sword"
			ids[requested_weapon] = view.inventory.create(requested_weapon, _owner())
			if not _equip(requested_weapon) or not await _sample("walk-sword"):
				return false
			requested_weapon = "hunting_bow"
			ids[requested_weapon] = view.inventory.create(requested_weapon, _owner())
			if not _equip(requested_weapon) or not await _sample("walk-bow"):
				return false
	return true


func _guardian_lifecycle() -> bool:
	var entrance := view.chunked_world.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 14))
	var previous_id := view.player.id
	var weapon_uid := _equipped_uid()
	var armor_uid := view.inventory.get_equipped(_owner(), "armor")
	if not _travel(entrance, "guardian_room") or view.player.id == previous_id:
		return _fail("Guardian travel did not remap the player")
	if _equipped_uid() != weapon_uid or view.inventory.get_equipped(_owner(), "armor") != armor_uid:
		return _fail("Guardian travel lost equipment from the remapped player")
	audit.append({"from": previous_id, "to": view.player.id, "weapon": weapon_uid, "armor": armor_uid})
	_frame_here()
	if not await _sample("guardian-arrival"):
		return false
	var guardian: Entity
	for entity: Entity in view.world.entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			guardian = entity
			break
	if guardian == null:
		return _fail("Guardian missing from actual travel world")
	var owner_id := view.player.id
	var strike: Array[Dictionary] = [{"type": "swing_strike", "entity": owner_id, "swing_id": 1,
		"facing": "up", "tick": view.world.tick_count}]
	view.player.swing_phase = "attack"
	view.player.swing_facing = "up"
	view.player.swing_start_tick = view.world.tick_count
	view.world.apply_damage(guardian.id, view.player, 1.0)
	view._update_views()
	_sync(strike, 0.0)
	if view.player_flash == null or not view.player_flash.active or _design().extra_slashes.size() != 1:
		return _fail("Missing active hit or strike effect")
	view.player_flash.set_process(false)
	if not await _sample("guardian-hit"):
		return false
	if not view._commit_outfit("default", _owner()) or not await _sample("guardian-live-outfit"):
		return false
	if not view._commit_outfit("surveyor", _owner()) or not await _sample("guardian-live-restore"):
		return false
	if view.player_flash.target != _design() or not view.player_flash.active or _design().extra_slashes.size() != 1:
		return _fail("Live outfit refresh lost hit or strike effect")
	view.player_flash.advance(view.player_flash.duration_s)
	view.world.apply_damage(guardian.id, view.player, view.player.hp + 1.0)
	view._update_views()
	if not view.player.dead or not view._death_persisted or _equipped_uid() != 0:
		return _fail("Death did not persist and transfer equipment")
	view.player_flash.set_process(false)
	for index in range(4):
		if not await _sample("death-%02d" % index):
			return false
		view.player_flash.advance(view.player_flash.duration_s / 4.0)
	view.player_flash.advance(view.player_flash.duration_s)
	view._update_views()
	if not view.death_screen.is_open():
		return _fail("Death screen did not open after hit feedback")
	var dead_id := view.character_state.id
	view.death_screen.name_input.text = "Rook"
	view.death_screen.start_button.pressed.emit()
	if view.player.dead or view.character_state.id == dead_id or view.character_state.selected_outfit != "default":
		return _fail("Death screen did not create the default successor")
	requested_weapon = ""
	requested_armor = ""
	_frame_here()
	if not await _sample("successor") or not await _reload():
		return false
	return await _sample("continue-successor")


func _sample(name: String) -> bool:
	if view.camera.zoom != Vector2.ONE or not is_equal_approx(view.world.tick_length, 1.0 / HZ):
		return _fail("Unexpected zoom or tick rate at " + name)
	var design := _design()
	var candidate := design as Candidate
	var outfit := view.character_state.selected_outfit
	var layered := layered_launch and not (fixture == "missing-outfit" and outfit == "workshop")
	var expected_source := "player_design_128" if layered else "player_design"
	if view.player_sprite_source != expected_source or (candidate != null) != layered:
		return _fail("Unexpected renderer at " + name)
	var shadow := view.player_marker.get_node("Shadow") as Polygon2D
	var bar := view.entity_layer.player_hp_bar
	if shadow.visible == layered or bar == null or bar.y_offset != -64.0:
		return _fail("Unexpected shadow or HP offset at " + name)
	if design.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST or not _check_weapon(requested_weapon):
		return _fail("Unexpected sampling or weapon at " + name)
	var visual := {"source": expected_source, "scale": _point(design.scale), "anchor": _point(design.ground_anchor)}
	if candidate != null:
		if candidate.armor_id != requested_armor or candidate.scale != Vector2(0.625, 0.625) or candidate.ground_anchor != Vector2(64, 120):
			return _fail("Unexpected armor, scale or anchor at " + name)
		if not (candidate.pose_layers["shadow"] as Sprite2D).visible:
			return _fail("Missing authored shadow at " + name)
		visual["weapon"] = candidate.weapon_id
		visual["armor"] = candidate.armor_id
		visual["armor_detail"] = candidate.armor_outfit
		var layers := {}
		for layer: String in candidate.pose_layers:
			var sprite: Sprite2D = candidate.pose_layers[layer]
			if sprite.visible:
				layers[layer] = [sprite.texture.resource_path, str(sprite.region_rect), sprite.get_index()]
		visual["layers"] = layers
	elif outfit != "default" and design.outfit_textures.size() != 20:
		return _fail("Previous renderer has incomplete outfit at " + name)
	view.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or image.save_png(output.path_join(name + ".png")) != OK:
		return _fail("Could not write 1280x720 frame " + name)
	var tint := design.modulate
	var flash := view.player_flash
	frames.append({
		"image": name + ".png", "tick": view.world.tick_count, "zone": view.session.zone_id, "player_id": view.player.id,
		"outfit": outfit, "feet": _point(view.player_marker.position),
		"camera": _point(view.camera.get_screen_center_position()), "zoom": _point(view.camera.zoom),
		"pose": [design.pose_action, design.current_dir, design.current_frame], "hp": view.player.hp,
		"flash": flash != null and flash.active, "tint": [tint.r, tint.g, tint.b, tint.a],
		"strike": design.extra_slashes.size(), "dead": view.player.dead,
		"equipped": [_equipped_uid(), view.inventory.get_equipped(_owner(), "armor")], "visual": visual,
	})
	return true


func _point(point: Vector2) -> Array[float]:
	return [point.x, point.y]


func _fail(message: String) -> bool:
	printerr("JGT-22 capture: " + message)
	quit(1)
	return false
