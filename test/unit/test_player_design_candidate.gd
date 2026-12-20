extends GutTest

const Candidate = preload("res://src/view/player_design_candidate.gd")
const ROOT := "res://assets/characters/player_design/"


func _manifests() -> Dictionary:
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	return appearances["player_default"]["candidate_128"]


func _composite(design: Node2D, include_shadow: bool) -> Image:
	var composite := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for sprite: Sprite2D in design.get_children():
		if sprite.visible and (include_shadow or sprite.name != &"shadow"):
			var region := _sprite_frame(sprite)
			composite.blend_rect(region, Rect2i(0, 0, 128, 128), Vector2i.ZERO)
	return composite


func _sprite_frame(sprite: Sprite2D) -> Image:
	var atlas := sprite.texture.get_image()
	return atlas.get_region(Rect2i(sprite.region_rect))


func test_candidate_loads_every_atlas_at_world_scale() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate(_manifests()))
	assert_eq(design.scale, Vector2(0.625, 0.625))
	assert_eq(design.ground_anchor * design.scale, Vector2(40, 75))
	assert_eq(design.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_false(design.textures.has("assets/characters/player_design/action/slash/south.png"))
	var poses_checked := 0
	var layers_checked := 0
	for manifest: String in _manifests().values():
		var authored := CharacterAppearance.load_json(manifest)
		for direction: String in design.DIRECTIONS:
			var frames: Dictionary = authored["directions"][design.DIRECTIONS[direction]]
			for action: String in frames:
				assert_eq(frames[action].size(), design.FRAME_COUNTS[action])
				for frame in range(frames[action].size()):
					var pose: Dictionary = frames[action][frame]
					var cell: Array = pose["cell"]
					var region := Rect2(Vector2(cell[0], cell[1]) * 128.0, Vector2(128, 128))
					design._draw_pose(action, direction, frame)
					assert_eq(design.current_anim, action)
					assert_eq(design.current_dir, direction)
					assert_eq(design.current_frame, frame)
					var order: Array = []
					for sprite: Sprite2D in design.get_children():
						if sprite.visible:
							var path := manifest.get_base_dir().path_join(authored["sheets"][str(sprite.name)])
							assert_eq(sprite.texture, design.textures[path])
							assert_true(sprite.texture is CompressedTexture2D)
							assert_eq(sprite.region_rect, region)
							assert_eq(sprite.position, Vector2(-64, -120))
							assert_true(sprite.region_filter_clip_enabled)
							order.append(str(sprite.name))
							layers_checked += 1
					assert_eq(order, pose["order"])
					poses_checked += 1
	assert_eq(poses_checked, 100)
	assert_eq(layers_checked, 1004)


func test_candidate_recovery_ends_at_idle() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate(_manifests()))
	for direction: String in design.DIRECTIONS:
		design._draw_pose("idle", direction, 0)
		var idle := _composite(design, true)
		design._draw_pose("recovery", direction, 2)
		assert_true(_composite(design, true).get_data() == idle.get_data(), direction)


func test_candidate_composites_have_hard_alpha_and_ground_padding() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate(_manifests()))
	var locomotion := CharacterAppearance.load_json(_manifests()["locomotion"])
	var death := CharacterAppearance.load_json(_manifests()["death"])
	var checked := 0
	for action: String in design.FRAME_COUNTS:
		for direction: String in design.DIRECTIONS:
			for frame in range(design.FRAME_COUNTS[action]):
				var label := "%s %s %d" % [action, direction, frame]
				design._draw_pose(action, direction, frame)
				var art := _composite(design, false)
				var bounds := art.get_used_rect()
				assert_gt(bounds.position.x, 0, label)
				assert_gt(bounds.position.y, 0, label)
				assert_lt(bounds.end.x, 128, label)
				var shadow_row := 124
				match action:
					"walk":
						var pose: Dictionary = locomotion["directions"][design.DIRECTIONS[direction]]["walk"][frame]
						shadow_row = _check_walk_padding(design, art, pose["feet"], direction, label)
					"death":
						assert_eq(bounds.end.y, 121, label)
						assert_true(art.get_region(Rect2i(0, 121, 128, 7)).is_invisible(), label)
						var contact: Array = death["directions"][design.DIRECTIONS[direction]]["death"][frame]["ground_contact"]
						assert_eq(art.get_pixel(int(contact[0]), 120).a, 1.0, label)
					_:
						assert_eq(bounds.end.y, 120, label)
						assert_true(art.get_region(Rect2i(0, 120, 128, 8)).is_invisible(), label)
				var pixels := art.get_data()
				var hard := true
				for alpha in range(3, pixels.size(), 4):
					var value := pixels[alpha]
					hard = hard and (value == 0 or value == 255)
				assert_true(hard, label)
				var shadow: Sprite2D = design.pose_layers["shadow"]
				var shadow_art := _sprite_frame(shadow)
				assert_true(shadow.visible, label)
				assert_eq(shadow.position, Vector2(-64, -120), label)
				assert_eq(shadow_art.get_used_rect().end.y, shadow_row + 1, label)
				checked += 1
	assert_eq(checked, 100)


func _check_walk_padding(design: Variant, art: Image, feet: Dictionary, direction: String, label: String) -> int:
	var shadow_row := 124
	var boot_row := 0
	for side: String in ["left", "right"]:
		var foot: Dictionary = feet[side]
		var sole: Array = foot["sole"]
		var y := int(sole[1]) - 1
		var boot: Sprite2D = design.pose_layers[side + "_leg"]
		var pixels := _sprite_frame(boot)
		assert_eq(pixels.get_used_rect().end.y, y + 1, label + " " + side)
		assert_eq(pixels.get_pixel(int(sole[0]), y).a, 1.0, label + " " + side)
		boot_row = maxi(boot_row, y)
		var ground_y := int(foot["ground"][1])
		if direction in ["up", "down"] and ground_y > 123 and ground_y - int(sole[1]) <= 5:
			shadow_row = 127
	for sprite: Sprite2D in design.get_children():
		if sprite.visible and sprite.name not in [&"left_leg", &"right_leg", &"shadow"]:
			assert_true(_sprite_frame(sprite).get_region(Rect2i(0, 120, 128, 8)).is_invisible(), label + " " + str(sprite.name))
	assert_between(boot_row, 111, 125, label)
	assert_eq(art.get_used_rect().end.y, boot_row + 1, label)
	assert_true(art.get_region(Rect2i(0, boot_row + 1, 128, 127 - boot_row)).is_invisible(), label)
	return shadow_row


func test_candidate_rejects_malformed_manifests() -> void:
	var design = autofree(Candidate.new())
	var path: String = _manifests()["action"]
	var metadata := CharacterAppearance.load_json(path)
	var root := path.get_base_dir()
	var pose := ["directions", "south", "attack", 0]
	var foot := pose + ["feet", "right"]
	var fields := [
		["canvas"], ["ground_anchor"], ["world_scale"], ["sampling"], ["weapon_hand"], ["sheets"], ["directions"],
		["sheets", "tee"], ["directions", "south"], ["directions", "south", "attack"], pose,
		pose + ["cell"], pose + ["order"], pose + ["grip"], pose + ["shadow_origin"], pose + ["sword_pivot"],
		pose + ["feet"], foot, foot + ["sole"], foot + ["ground"], pose + ["order", 0], pose + ["order", 1],
		["slash"], ["slash", "sheet"], ["slash", "directions"], ["slash", "directions", "south"],
	]
	var checked := 0
	for field: Array in fields:
		for value: Variant in [null, false, true, "", "bad", [], {}, [null]]:
			_assert_bad_manifest(design, root, metadata, field, value)
			checked += 1
	var pairs := [
		["canvas"], ["ground_anchor"], pose + ["cell"], pose + ["grip"],
		pose + ["shadow_origin"], pose + ["sword_pivot"], foot + ["sole"], foot + ["ground"],
	]
	for pair: Array in pairs:
		for index in range(2):
			for value: Variant in [null, false, "", [], {}]:
				_assert_bad_manifest(design, root, metadata, pair + [index], value)
				checked += 1
	var invalid_values := [
		[["slash", "directions", "north"], metadata["slash"]["directions"]["south"]],
		[["slash", "directions", "south"], 4],
		[["slash", "directions", "south"], -1],
		[["slash", "directions", "south"], 0.5],
		[pose + ["cell"], [11, 0]],
		[pose + ["cell"], [0, 4]],
		[pose + ["cell"], [0.5, 0]],
		[foot + ["planted"], null],
		[foot + ["planted"], 1],
		[pose + ["grip"], [-1, 87]],
		[pose + ["grip"], [0.5, 87]],
	]
	for sample: Array in invalid_values:
		_assert_bad_manifest(design, root, metadata, sample[0], sample[1])
		checked += 1
	assert_eq(checked, 299)
	assert_eq(get_errors().size(), 0, "Malformed manifests emitted engine diagnostics")
	assert_eq(design.get_child_count(), 0)
	assert_true(design.data.is_empty())


func _assert_bad_manifest(design: Variant, root: String, metadata: Dictionary, path: Array, value: Variant) -> void:
	var bad := metadata.duplicate(true)
	var parent: Variant = bad
	for index in range(path.size() - 1):
		parent = parent[path[index]]
	parent[path.back()] = value
	var loaded := {"slash": {}}
	var label := "%s = %s" % [str(path), str(value)]
	assert_false(design._load_group(loaded, root, "action", bad), label)
	assert_eq(loaded, {"slash": {}}, label)


func test_candidate_rejects_missing_or_partial_layers() -> void:
	var design = autofree(Candidate.new())
	var path: String = _manifests()["death"]
	var root := path.get_base_dir()
	var metadata := CharacterAppearance.load_json(path)
	var missing := metadata.duplicate(true)
	missing["sheets"]["tee"] = "missing.png"
	assert_false(design._load_group({}, root, "death", missing))
	var partial := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	design.textures[root.path_join("tee.png")] = ImageTexture.create_from_image(partial)
	assert_false(design._load_group({}, root, "death", metadata))
	partial = Image.create(128, 512, false, Image.FORMAT_RGBA8)
	partial.fill_rect(Rect2i(0, 0, 128, 128), Color.WHITE)
	design.textures[root.path_join("tee.png")] = ImageTexture.create_from_image(partial)
	assert_false(design._load_group({}, root, "death", metadata))
	assert_eq(design.get_child_count(), 0)


func test_candidate_applies_only_complete_clothing_and_equipment_slots() -> void:
	var design = autofree(Candidate.new())
	var manifests := _manifests()
	var slots := {"tee": {}, "sword": {}}
	for group: String in design.GROUPS:
		var manifest: String = manifests[group]
		var folder := manifest.get_base_dir()
		for layer: String in slots:
			var texture_path := folder.path_join(layer + ".png")
			var alternate := folder.path_join("alternate_" + layer + ".png")
			var image := CharacterAppearance.load_image(texture_path)
			design.textures[alternate] = ImageTexture.create_from_image(image)
			slots[layer][group] = alternate
	manifests["slots"] = slots.duplicate(true)
	manifests["slots"]["tee"].erase("death")
	assert_false(design.setup_candidate(manifests))
	assert_eq(design.get_child_count(), 0)
	manifests["slots"] = slots
	assert_true(design.setup_candidate(manifests))
	for sample: Array in [["idle", "locomotion"], ["attack", "action"], ["death", "death"]]:
		design._draw_pose(sample[0], "down", 0)
		for layer: String in slots:
			assert_eq(design.pose_layers[layer].texture, design.textures[slots[layer][sample[1]]])


func test_candidate_uses_reaction_and_death_layers_and_deduplicates_world_scale_slashes() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate(_manifests()))
	var world := WorldSim.new(null, null)
	var player := Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	var events: Array[Dictionary] = [{"type": "damage", "target": 1}]
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "hurt")
	events = [{"type": "skill_cast", "source": 1}]
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "skill")
	assert_true(design.pose_layers["accent"].visible)
	events = [
		{"type": "swing_strike", "entity": 1, "swing_id": 1, "facing": "right"},
		{"type": "swing_strike", "entity": 1, "swing_id": 1, "facing": "right"},
		{"type": "swing_strike", "entity": 1, "swing_id": 2, "facing": "left"},
	]
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.extra_slashes.size(), 2)
	for index in range(2):
		var effect: Sprite2D = design.extra_slashes[index]["sprite"]
		assert_eq(effect.position * design.scale, Vector2(-40, -75))
		assert_eq(effect.scale * design.scale, Vector2(0.625, 0.625))
		assert_eq(effect.region_rect, Rect2(0, (index + 2) * 128, 128, 128))
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.extra_slashes.size(), 2)
	player.dead = true
	events.clear()
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "death")
	assert_eq(design.current_frame, 0)
	assert_false(design.pose_layers["accent"].visible)
	assert_true(design.extra_slashes.is_empty())


func test_staged_layers_reproduce_each_candidate_frame() -> void:
	var checked := 0
	for action in ["idle", "walk", "attack", "recovery"]:
		var folder := "staged_locomotion" if action in ["idle", "walk"] else "staged_action"
		var root := ROOT + folder + "/"
		var metadata := CharacterAppearance.load_json(root + "frames.json")
		for direction in ["south", "north", "east", "west"]:
			var entry: Dictionary = metadata["directions"][direction][action]
			var expected := _raw_png(root + str(entry["sheets"]["composite"]))
			if expected == null:
				return
			var sheets := {}
			for frame in range(int(entry["frame_count"])):
				var pose_label := "%s %s %d" % [action, direction, frame]
				var pose: Dictionary = entry["frames"][frame]
				assert_eq(pose["grip"], pose["sword_pivot"])
				var socket: Array = pose["grip"]
				assert_true(int(socket[0]) >= 3 and int(socket[0]) < 125 and int(socket[1]) >= 3 and int(socket[1]) < 125)
				var composite := Image.create(128, 128, false, Image.FORMAT_RGBA8)
				for layer in pose["order"]:
					if not sheets.has(layer):
						var decoded := _raw_png(root + str(entry["sheets"][layer]))
						if decoded == null:
							return
						sheets[layer] = decoded
					var sheet: Image = sheets[layer]
					assert_eq(sheet.get_size(), expected.get_size(), pose_label + " " + str(layer))
					var image := sheet.get_region(Rect2i(frame * 128, 0, 128, 128))
					composite.blend_rect(image, Rect2i(0, 0, 128, 128), Vector2i.ZERO)
					if layer == "hand" or layer == "sword":
						assert_false(image.get_region(Rect2i(int(socket[0]) - 3, int(socket[1]) - 3, 7, 7)).is_invisible(), "%s %s %s %d" % [action, direction, layer, frame])
				var expected_frame := expected.get_region(Rect2i(frame * 128, 0, 128, 128))
				assert_true(composite.get_data() == expected_frame.get_data(), pose_label)
				checked += 1
	assert_eq(checked, 88)


func _raw_png(path: String) -> Image:
	var image := Image.new()
	var result := image.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
	assert_eq(result, OK, path)
	if result != OK:
		return null
	image.convert(Image.FORMAT_RGBA8)
	return image


func test_candidate_view_tracks_simulated_walk_turns_and_stops() -> void:
	var map := "#########\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#########"
	var legend := {"entry": [4, 4], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var world := WorldSim.new(Zone.load_from_strings(map, legend), null)
	var player := world.spawn("player", Vector2i(4, 4), 4.0, 100.0)
	var main: MainView = autofree(MainView.new())
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate(_manifests()))
	main.world = world
	main.player = player
	main.zone_view = autofree(ZoneView.new())
	main.player_sprite = design
	main._update_views()
	var cases := [[Vector2i(6, 4), "right"], [Vector2i(4, 6), "down"], [Vector2i(2, 4), "left"], [Vector2i(4, 2), "up"]]
	for sample: Array in cases:
		world.submit(Commands.move_to(player.id, sample[0]))
		world.step(world.tick_length)
		main._update_views()
		assert_eq(design.current_anim, "walk")
		assert_eq(design.current_dir, sample[1])
		var frame: int = design.current_frame
		assert_eq(frame, int(floor(fposmod(player.walking_distance, 3.2) / 0.4)) % 8)
		main._update_views()
		assert_eq(design.current_anim, "walk")
		assert_eq(design.current_dir, sample[1])
		assert_eq(design.current_frame, frame)
		for tick in range(100):
			if player.command == null:
				break
			world.step(world.tick_length)
			main._update_views()
		assert_null(player.command)
		world.step(world.tick_length)
		main._update_views()
		assert_eq(design.current_anim, "idle")
		assert_eq(design.current_dir, sample[1])
		player.pos = Vector2(4.5, 4.5)
		main._update_views()


func test_candidate_facing_tracks_latest_segment_across_ticks() -> void:
	var world := WorldSim.new(null, null)
	var player := world.spawn("player", Vector2i(4, 4), 0.6 / world.tick_length, 100.0)
	var design = autofree(Candidate.new())
	var events: Array[Dictionary] = []
	assert_true(design.setup_candidate(_manifests()))
	design.sync_player(player, world, events, 0.0)
	player.path = [Vector2i(5, 4), Vector2i(5, 5)]
	player.command = Commands.move_to(player.id, Vector2i(5, 5))
	world.step(world.tick_length * 2.0)
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "walk")
	assert_eq(design.current_dir, "down")
	var frame: int = design.current_frame
	assert_eq(frame, int(floor(fposmod(player.walking_distance, 3.2) / 0.4)) % 8)
	design.sync_player(player, world, events, 0.1)
	assert_eq(design.current_anim, "walk")
	assert_eq(design.current_dir, "down")
	assert_eq(design.current_frame, frame)


func test_candidate_facing_tracks_last_waypoint_segment_in_one_tick() -> void:
	var world := WorldSim.new(null, null)
	var player := world.spawn("player", Vector2i(4, 4), 1.25 / world.tick_length, 100.0)
	var design = autofree(Candidate.new())
	var events: Array[Dictionary] = []
	assert_true(design.setup_candidate(_manifests()))
	design.sync_player(player, world, events, 0.0)
	player.path = [Vector2i(5, 4), Vector2i(5, 5)]
	player.command = Commands.move_to(player.id, Vector2i(5, 5))
	world.step(world.tick_length)
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "walk")
	assert_eq(design.current_dir, "down")
	assert_eq(design.current_frame, int(floor(fposmod(player.walking_distance, 3.2) / 0.4)) % 8)


func test_candidate_keeps_arrival_direction_after_batched_stationary_tick() -> void:
	var world := WorldSim.new(null, null)
	var player := world.spawn("player", Vector2i(4, 4), 2.0 / world.tick_length, 100.0)
	var design = autofree(Candidate.new())
	var events: Array[Dictionary] = []
	assert_true(design.setup_candidate(_manifests()))
	design.sync_player(player, world, events, 0.0)
	player.path = [Vector2i(5, 4), Vector2i(5, 5)]
	player.command = Commands.move_to(player.id, Vector2i(5, 5))
	world.step(world.tick_length * 2.0)
	assert_null(player.command)
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "idle")
	assert_eq(design.current_dir, "down")
	design.sync_player(player, world, events, 0.1)
	assert_eq(design.current_anim, "idle")
	assert_eq(design.current_dir, "down")


func test_wayfarer_clothing_covers_all_candidate_poses() -> void:
	var design = autofree(Candidate.new())
	var base = autofree(Candidate.new())
	var defaults := _manifests()
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var manifests: Dictionary = appearances["player_wayfarer"]["candidate_128"]
	assert_true(base.setup_candidate(defaults))
	var loaded: bool = design.setup_candidate(manifests)
	assert_true(loaded)
	if not loaded or base.data.is_empty():
		return
	assert_eq(design.scale, Vector2(0.625, 0.625))
	assert_eq(design.ground_anchor, Vector2(64, 120))
	assert_eq(design.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	var poses := 0
	for group: String in Candidate.GROUPS:
		assert_eq(manifests[group], defaults[group])
		var metadata := CharacterAppearance.load_json(manifests[group])
		var raw := {}
		for slot: String in Candidate.CLOTHING_SLOTS:
			var path: String = manifests["slots"][slot][group]
			assert_eq(path, ROOT.path_join("wayfarer/candidate/%s/%s.png" % [group, slot]))
			raw[slot] = _raw_png(path)
			if raw[slot] == null:
				return
		for direction: String in Candidate.DIRECTIONS:
			var facing: String = Candidate.DIRECTIONS[direction]
			for action: String in Candidate.GROUPS[group]:
				var frames: Array = metadata["directions"][facing][action]
				assert_eq(frames.size(), Candidate.FRAME_COUNTS[action])
				for index: int in range(frames.size()):
					var label := "%s %s %d" % [action, facing, index]
					var cell: Array = frames[index]["cell"]
					var region := Rect2i(int(cell[0]) * 128, int(cell[1]) * 128, 128, 128)
					design._draw_pose(action, direction, index)
					base._draw_pose(action, direction, index)
					for layer: String in frames[index]["order"]:
						var sprite: Sprite2D = design.pose_layers[layer]
						var original: Sprite2D = base.pose_layers[layer]
						assert_eq(sprite.get_index(), original.get_index(), label + " " + layer)
						assert_eq(Rect2i(sprite.region_rect), region, label + " " + layer)
						assert_eq(sprite.position, Vector2(-64, -120), label + " " + layer)
						if raw.has(layer):
							var imported := _sprite_frame(sprite)
							imported.convert(Image.FORMAT_RGBA8)
							var authored: Image = raw[layer].get_region(region)
							assert_true(_same_visible_ink(authored, imported), label + " " + layer)
							assert_false(_same_visible_ink(authored, _sprite_frame(original)), label + " " + layer)
							assert_true(_same_clothing_coverage(authored, _sprite_frame(original)), label + " " + layer)
						else:
							assert_eq(sprite.texture, original.texture, label + " " + layer)
					assert_eq(design.pose_layers["accent"].visible, action == "skill", label)
					assert_true(_has_travel_kit(_composite(design, false)), label)
					poses += 1
	assert_eq(poses, 100)


func _same_visible_ink(first: Image, second: Image) -> bool:
	var bounds := first.get_used_rect()
	if bounds != second.get_used_rect():
		return false
	for y: int in range(bounds.position.y, bounds.end.y):
		for x: int in range(bounds.position.x, bounds.end.x):
			var pixel := first.get_pixel(x, y)
			var other := second.get_pixel(x, y)
			if pixel.a != other.a or (pixel.a > 0.0 and pixel != other):
				return false
	return true


func _same_clothing_coverage(authored: Image, base: Image) -> bool:
	var bounds := authored.get_used_rect()
	if not bounds.has_area() or bounds != base.get_used_rect():
		return false
	for y: int in range(bounds.position.y, bounds.end.y):
		for x: int in range(bounds.position.x, bounds.end.x):
			if authored.get_pixel(x, y).a != base.get_pixel(x, y).a:
				return false
	return true


func _has_travel_kit(composite: Image) -> bool:
	var travel_colors := [Color("#874a30"), Color("#bb6f3d"), Color("#df9655"), Color("#ad9a72"), Color("#82775b")]
	var pixels := 0
	var bounds := composite.get_used_rect()
	for y: int in range(bounds.position.y, bounds.end.y):
		for x: int in range(bounds.position.x, bounds.end.x):
			if composite.get_pixel(x, y) in travel_colors:
				pixels += 1
				if pixels >= 12:
					return true
	return false


func test_wayfarer_invalid_slot_keeps_current_pose_and_can_recover() -> void:
	var design = autofree(Candidate.new())
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var manifests: Dictionary = appearances["player_wayfarer"]["candidate_128"]
	assert_true(design.setup_candidate(_manifests()))
	if design.data.is_empty():
		return
	design._draw_pose("death", "up", 0)
	var original: Texture2D = design.pose_layers["tee"].texture
	var region: Rect2 = design.pose_layers["tee"].region_rect
	var bad := manifests.duplicate(true)
	bad["slots"]["tee"]["death"] = ROOT.path_join("wayfarer/candidate/death/missing.png")
	assert_false(design.setup_candidate(bad))
	assert_eq(design.pose_layers["tee"].texture, original)
	assert_eq(design.pose_layers["tee"].region_rect, region)
	var loaded: bool = design.setup_candidate(manifests)
	assert_true(loaded)
	if not loaded:
		return
	assert_eq(design.pose_action, "death")
	assert_eq(design.current_dir, "up")
	assert_eq(design.current_frame, 0)
	assert_eq(design.pose_layers["tee"].region_rect, region)
	assert_eq(design.pose_layers["tee"].texture, design.textures[manifests["slots"]["tee"]["death"]])


func test_workshop_clothing_covers_all_candidate_poses() -> void:
	var design = autofree(Candidate.new())
	var base = autofree(Candidate.new())
	var wayfarer = autofree(Candidate.new())
	var defaults := _manifests()
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var manifests: Dictionary = appearances["player_workshop"]["candidate_128"]
	assert_true(base.setup_candidate(defaults))
	assert_true(wayfarer.setup_candidate(appearances["player_wayfarer"]["candidate_128"]))
	assert_true(design.setup_candidate(manifests))
	if base.data.is_empty() or wayfarer.data.is_empty() or design.data.is_empty():
		return
	assert_eq(design.scale, Vector2(0.625, 0.625))
	assert_eq(design.ground_anchor, Vector2(64, 120))
	assert_eq(design.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	var poses := 0
	for group: String in Candidate.GROUPS:
		assert_eq(manifests[group], defaults[group])
		var sheets := {}
		for slot: String in Candidate.CLOTHING_SLOTS:
			var path: String = manifests["slots"][slot][group]
			assert_eq(path, ROOT.path_join("workshop/candidate/%s/%s.png" % [group, slot]))
			sheets[slot] = _raw_png(path)
			if sheets[slot] == null:
				return
		for direction: String in Candidate.DIRECTIONS:
			var label := "%s %s" % [group, direction]
			for action: String in Candidate.GROUPS[group]:
				for frame: int in range(Candidate.FRAME_COUNTS[action]):
					var pose_label := "%s %s %d" % [label, action, frame]
					design._draw_pose(action, direction, frame)
					base._draw_pose(action, direction, frame)
					wayfarer._draw_pose(action, direction, frame)
					_assert_workshop_pose(design, base, wayfarer, sheets, pose_label)
					poses += 1
	assert_eq(poses, 100)

	var tee: Sprite2D = design.pose_layers["tee"]
	var held := _sprite_frame(tee)
	var bad := manifests.duplicate(true)
	bad["slots"]["tee"]["death"] = ROOT.path_join("workshop/candidate/death/missing.png")
	assert_false(design.setup_candidate(bad))
	assert_true(_same_visible_ink(held, _sprite_frame(tee)))
	assert_eq(design.pose_action, "death")
	assert_true(design.setup_candidate(defaults))
	assert_false(_same_visible_ink(held, _sprite_frame(tee)))
	assert_true(design.setup_candidate(manifests))
	assert_true(_same_visible_ink(held, _sprite_frame(tee)))
	assert_eq(design.pose_action, "death")


func _assert_workshop_pose(design: Candidate, base: Candidate, wayfarer: Candidate, sheets: Dictionary, label: String) -> void:
	for layer: String in design.pose_layers:
		var sprite: Sprite2D = design.pose_layers[layer]
		var original: Sprite2D = base.pose_layers[layer]
		var context := "%s %s" % [label, layer]
		assert_eq(sprite.visible, original.visible, context)
		assert_eq(sprite.get_index(), original.get_index(), context)
		assert_eq(sprite.region_rect, original.region_rect, context)
		assert_eq(sprite.position, original.position, context)
		if sheets.has(layer):
			var authored: Image = sheets[layer].get_region(Rect2i(sprite.region_rect))
			var imported := _sprite_frame(sprite)
			imported.convert(Image.FORMAT_RGBA8)
			assert_true(_same_visible_ink(authored, imported), context)
			assert_true(_same_clothing_coverage(authored, _sprite_frame(original)), context)
			assert_false(_same_visible_ink(imported, _sprite_frame(original)), context)
			assert_false(_same_visible_ink(imported, _sprite_frame(wayfarer.pose_layers[layer])), context)
		else:
			assert_eq(sprite.texture, original.texture, context)
	var composite := _composite(design, false)
	assert_false(_same_visible_ink(composite, _composite(base, false)), label + " default")
	assert_false(_same_visible_ink(composite, _composite(wayfarer, false)), label + " Wayfarer")
	var bounds := composite.get_used_rect()
	var leather := [Color("#834d37"), Color("#aa6848")]
	var leather_pixels := 0
	for y: int in range(bounds.position.y, bounds.end.y):
		for x: int in range(bounds.position.x, bounds.end.x):
			if composite.get_pixel(x, y) in leather:
				leather_pixels += 1
	assert_gte(leather_pixels, 30, label + " visible leather")


func test_surveyor_clothing_covers_all_candidate_poses() -> void:
	var base: Candidate = autofree(Candidate.new())
	var design: Candidate = autofree(Candidate.new())
	var defaults := _manifests()
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var manifests: Dictionary = appearances["player_surveyor"]["candidate_128"]
	assert_true(base.setup_candidate(defaults))
	assert_true(design.setup_candidate(manifests))
	if base.data.is_empty() or design.data.is_empty():
		return
	assert_eq(design.ground_anchor, Vector2(64, 120))
	assert_eq(design.scale, Vector2(0.625, 0.625))
	assert_eq(design.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(manifests["slots"].size(), Candidate.CLOTHING_SLOTS.size())
	var poses := 0
	for group: String in Candidate.GROUPS:
		assert_eq(manifests[group], defaults[group])
		var sheets := {}
		for slot: String in Candidate.CLOTHING_SLOTS:
			assert_eq(manifests["slots"][slot].size(), Candidate.GROUPS.size())
			var path: String = manifests["slots"][slot][group]
			assert_eq(path, ROOT.path_join("surveyor/candidate/%s/%s.png" % [group, slot]))
			sheets[slot] = _raw_png(path)
			if sheets[slot] == null:
				return
		for direction: String in Candidate.DIRECTIONS:
			for action: String in Candidate.GROUPS[group]:
				for index: int in range(Candidate.FRAME_COUNTS[action]):
					design._draw_pose(action, direction, index)
					base._draw_pose(action, direction, index)
					_assert_surveyor_pose(design, base, sheets, "%s %s %d" % [action, direction, index])
					poses += 1
	assert_eq(poses, 100)
	design._draw_pose("attack", "left", 3)
	var tee: Sprite2D = design.pose_layers["tee"]
	var texture := tee.texture
	var bad := manifests.duplicate(true)
	bad["slots"]["tee"].erase("death")
	assert_false(design.setup_candidate(bad))
	bad = manifests.duplicate(true)
	bad["slots"]["tee"]["death"] = 42
	assert_false(design.setup_candidate(bad))
	assert_eq(design.pose_action, "attack")
	assert_eq(design.current_dir, "left")
	assert_eq(design.current_frame, 3)
	assert_eq(tee.texture, texture)


func _assert_surveyor_pose(design: Candidate, base: Candidate, sheets: Dictionary, label: String) -> void:
	for layer: String in design.pose_layers:
		var sprite: Sprite2D = design.pose_layers[layer]
		var original: Sprite2D = base.pose_layers[layer]
		var context := "%s %s" % [label, layer]
		assert_eq(sprite.visible, original.visible, context)
		assert_eq(sprite.get_index(), original.get_index(), context)
		assert_eq(sprite.region_rect, original.region_rect, context)
		assert_eq(sprite.position, original.position, context)
		if sheets.has(layer):
			var authored: Image = sheets[layer].get_region(Rect2i(sprite.region_rect))
			var imported := _sprite_frame(sprite)
			imported.convert(Image.FORMAT_RGBA8)
			assert_true(_same_visible_ink(authored, imported), context)
			assert_true(_same_clothing_coverage(authored, _sprite_frame(original)), context)
			assert_false(_same_visible_ink(imported, _sprite_frame(original)), context)
		else:
			assert_eq(sprite.texture, original.texture, context)
	var art := _composite(design, false)
	var original_art := _composite(base, false)
	assert_true(_same_clothing_coverage(art, original_art), label + " composite alpha")
	assert_false(_same_visible_ink(art, original_art), label + " composite ink")


func test_armor_and_outfit_matrix_uses_all_pose_cells_in_authored_order() -> void:
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var cache := {}
	var checked := {}
	var combinations := 0
	for outfit: String in ["default", "wayfarer", "workshop", "surveyor"]:
		var design := Candidate.new()
		design.armor_atlases = cache
		autofree(design)
		var loaded := design.setup_candidate(appearances["player_" + outfit]["candidate_128"])
		assert_true(loaded, outfit)
		if not loaded:
			return
		for id: String in ["leather_vest", "trail_vest", "reinforced_vest", "iron_plate"]:
			design.select_armor(id, outfit)
			var armor := design.armor_sprite
			assert_not_null(armor, id)
			if armor == null:
				return
			assert_not_null(armor.texture, id)
			if armor.texture == null:
				return
			assert_eq(armor.texture, cache[id], id)
			assert_eq(armor.position, Vector2(-64, -120))
			assert_true(armor.region_filter_clip_enabled)
			assert_eq(design.outfit_detail_sprite.visible, outfit != "default")
			_assert_armor_source(id, armor.texture, checked)
			if design.outfit_detail_sprite.visible:
				_assert_armor_source(outfit, design.outfit_detail_sprite.texture, checked)
			var poses := 0
			for group: String in Candidate.GROUPS:
				poses += _assert_armor_pose_group(design, group, outfit + " " + id)
			assert_eq(poses, 100)
			combinations += 1
		design._draw_pose("death", "right", 0)
		design.select_armor("", outfit)
		assert_false(design.armor_sprite.visible)
		assert_false(design.outfit_detail_sprite.visible)
		assert_eq(design.pose_action, "death")
	assert_eq(combinations, 16)
	assert_eq(checked.size(), 7)


func _assert_armor_source(id: String, texture: Texture2D, checked: Dictionary) -> void:
	if checked.has(id):
		return
	var source := _raw_png(Candidate.ARMOR_ROOT + id + ".png")
	if source == null:
		return
	var imported := texture.get_image()
	imported.convert(Image.FORMAT_RGBA8)
	for row in range(4):
		for column in range(25):
			var region := Rect2i(column * 128, row * 128, 128, 128)
			assert_true(_same_visible_ink(source.get_region(region), imported.get_region(region)),
				"%s cell (%d, %d)" % [id, column, row])
	checked[id] = true


func _assert_armor_pose_group(design: Candidate, group: String, label: String) -> int:
	var count := 0
	var tee: Sprite2D = design.pose_layers["tee"]
	var armor := design.armor_sprite
	var detail := design.outfit_detail_sprite
	var offset := Vector2(Candidate.ARMOR_COLUMNS[group] * 128, 0)
	for action: String in Candidate.GROUPS[group]:
		for direction: String in Candidate.DIRECTIONS:
			var poses: Array = design.data[action][Candidate.DIRECTIONS[direction]]["frames"]
			for frame in range(poses.size()):
				design._draw_pose(action, direction, frame)
				var context := "%s %s %s %d" % [label, action, direction, frame]
				var order: Array[String] = []
				for sprite: Sprite2D in design.get_children():
					if sprite.visible and sprite != armor and sprite != detail:
						order.append(str(sprite.name))
				assert_eq(order, poses[frame]["order"], context)
				assert_eq(armor.region_rect.position, tee.region_rect.position + offset, context)
				assert_eq(armor.get_index(), tee.get_index() + 1, context)
				if detail.visible:
					assert_eq(detail.get_index(), armor.get_index() + 1, context)
					assert_eq(detail.region_rect, armor.region_rect, context)
				count += 1
	return count


func test_invalid_armor_art_clears_active_overlay_and_caches_failure() -> void:
	var design := Candidate.new()
	autofree(design)
	assert_true(design.setup_candidate())
	design._draw_pose("attack", "left", 4)
	var unarmored := _composite(design, true)
	design.select_armor("leather_vest", "default")
	assert_not_null(design.armor_sprite)
	if design.armor_sprite == null:
		return
	assert_true(design.armor_sprite.visible)
	assert_false(_same_visible_ink(unarmored, _composite(design, true)))
	var path := Candidate.ARMOR_ROOT + "iron_plate.png"
	design.textures[path] = ImageTexture.create_from_image(Image.create(128, 128, false, Image.FORMAT_RGBA8))
	design.select_armor("iron_plate", "default")
	assert_null(design.armor_atlases["iron_plate"])
	assert_false(design.armor_sprite.visible)
	assert_true(_same_visible_ink(unarmored, _composite(design, true)))
	design.textures.erase(path)
	design.select_armor("trail_vest", "default")
	assert_true(design.armor_sprite.visible)
	design.select_armor("iron_plate", "default")
	assert_false(design.armor_sprite.visible)
	var incomplete := Image.create(25 * 128, 4 * 128, false, Image.FORMAT_RGBA8)
	incomplete.set_pixel(64, 64, Color.WHITE)
	design.textures[Candidate.ARMOR_ROOT + "reinforced_vest.png"] = ImageTexture.create_from_image(incomplete)
	design.select_armor("reinforced_vest", "default")
	assert_null(design.armor_atlases["reinforced_vest"])
	assert_false(design.armor_sprite.visible)
	design.armor_atlases["wayfarer"] = null
	design.select_armor("leather_vest", "wayfarer")
	assert_false(design.armor_sprite.visible)
	assert_false(design.outfit_detail_sprite.visible)
	assert_eq(design.pose_action, "attack")
	assert_eq(design.current_frame, 4)


class WeaponInventorySpy extends Inventory:
	var owner_scans := 0
	var definition_reads := 0

	func items_of(owner: String) -> Array[int]:
		owner_scans += 1
		return super.items_of(owner)

	func def_id_of(uid: int) -> String:
		definition_reads += 1
		return super.def_id_of(uid)


func test_weapon_outfit_and_armor_matrix_preserves_grip_and_layer_order() -> void:
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var atlas_cache := {}
	var texture_cache := {}
	var count := 0
	for outfit: String in ["default", "wayfarer", "workshop", "surveyor"]:
		var design := Candidate.new()
		autofree(design)
		design.weapon_atlases = atlas_cache
		design.textures = texture_cache
		var loaded := design.setup_candidate(appearances["player_" + outfit]["candidate_128"])
		assert_true(loaded, outfit)
		if not loaded:
			return
		for id: String in [Candidate.DEFAULT_WEAPON] + Candidate.SWORD_IDS:
			design.select_weapon(id)
			assert_eq(design.weapon_id, id)
			assert_true(design.weapon_texture is CompressedTexture2D, id)
			if design.weapon_texture == null:
				return
			for armor: String in [""] + Candidate.ARMOR_IDS:
				design.select_armor(armor, outfit)
				count += _assert_equipped_weapon_poses(design, "%s %s %s" % [outfit, id, armor])
	assert_eq(count, 12000)
	assert_eq(atlas_cache.size(), 6)


func _assert_equipped_weapon_poses(design: Candidate, label: String) -> int:
	var count := 0
	var blade: Sprite2D = design.pose_layers["sword"]
	var hand: Sprite2D = design.pose_layers["grip"]
	var sockets: Image = design.weapon_texture.get_meta("socket_image")
	for action: String in Candidate.FRAME_COUNTS:
		for direction: String in Candidate.DIRECTIONS:
			var poses: Array = design.data[action][Candidate.DIRECTIONS[direction]]["frames"]
			for index in range(poses.size()):
				var pose: Dictionary = poses[index]
				var context := "%s %s %s %d" % [label, action, direction, index]
				design._draw_pose(action, direction, index)
				assert_eq(blade.texture, design.weapon_texture, context)
				assert_eq(blade.region_rect, pose["armor_region"], context)
				assert_eq(blade.position, hand.position, context)
				var grip_point: Vector2i = pose["grip"]
				var socket := Vector2i(blade.region_rect.position) + grip_point
				assert_eq(sockets.get_pixelv(socket).a, 1.0, context)
				var order: Array = []
				for child: Sprite2D in design.get_children():
					if child.visible:
						order.append(str(child.name))
				var expected: Array = pose["order"].duplicate()
				if not design.armor_id.is_empty():
					var tee_index := expected.find("tee")
					expected.insert(tee_index + 1, "Armor")
					if not design.armor_outfit.is_empty():
						expected.insert(tee_index + 2, "OutfitDetail")
				assert_eq(order, expected, context)
				count += 1
	return count


func test_weapon_refresh_preserves_phase_and_reuses_inventory_invalidation() -> void:
	var view := MainView.new()
	autofree(view)
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	view.player = Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var source := WeaponInventorySpy.new()
	source.item_db = db
	var owner := "character:1"
	var uid := source.create("iron_sword", owner)
	assert_true(source.equip(owner, uid))
	view.inventory = source
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	var design := view.player_sprite as Candidate
	assert_not_null(design)
	if design == null:
		return
	assert_eq(design.weapon_id, "iron_sword")
	assert_eq(source.changed.get_connections().size(), 1)
	_assert_stable_weapon_reads(view, source, 1, 1)
	design._draw_pose("walk", "left", 3)
	var snapshot := source.to_dict()
	snapshot["items"][uid]["def_id"] = "training_sword"
	source.restore(snapshot)
	view._apply_player_armor()
	assert_eq(design.weapon_id, "training_sword")
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["walk", "left", 3])
	_assert_stable_weapon_reads(view, source, 2, 2)

	source.changed.disconnect(view._invalidate_player_equipment)
	snapshot["items"][uid]["def_id"] = "stalker_fang"
	source.restore(snapshot)
	design._draw_pose("attack", "right", 2)
	view._apply_player_armor()
	assert_eq(source.changed.get_connections().size(), 1)
	assert_eq(design.weapon_id, "stalker_fang")
	_assert_stable_weapon_reads(view, source, 3, 3)

	view.character_state.selected_outfit = "wayfarer"
	view._apply_player_outfit()
	design = view.player_sprite as Candidate
	assert_not_null(design)
	if design == null:
		return
	assert_eq(design.weapon_id, "stalker_fang")
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["attack", "right", 2])
	_assert_stable_weapon_reads(view, source, 3, 3)

	var replacement := WeaponInventorySpy.new()
	replacement.item_db = db
	var replacement_uid := replacement.create("wardens_edge", owner)
	assert_eq(replacement_uid, uid)
	assert_true(replacement.equip(owner, replacement_uid))
	view.inventory = replacement
	view._apply_player_armor()
	assert_eq(source.changed.get_connections().size(), 0)
	assert_eq(replacement.changed.get_connections().size(), 1)
	assert_eq(design.weapon_id, "wardens_edge")
	_assert_stable_weapon_reads(view, replacement, 1, 1)
	assert_true(replacement.unequip(owner, "weapon"))
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["attack", "right", 2])
	_assert_stable_weapon_reads(view, replacement, 1, 1)

	assert_true(replacement.equip(owner, replacement_uid))
	view._apply_player_armor()
	view.player = Entity.new(2, "player", Vector2.ZERO, 0.0, 100.0)
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	_assert_stable_weapon_reads(view, replacement, 2, 2)
	view.inventory = null
	view._apply_player_armor()
	assert_eq(replacement.changed.get_connections().size(), 0)


func _assert_stable_weapon_reads(view: MainView, spy: WeaponInventorySpy, scans: int, definitions: int) -> void:
	for _frame in range(600):
		view._apply_player_armor()
	assert_eq(spy.owner_scans, scans)
	assert_eq(spy.definition_reads, definitions)


func test_missing_weapon_art_uses_default_without_reloading_or_resetting_pose() -> void:
	var design := Candidate.new()
	autofree(design)
	assert_true(design.setup_candidate())
	design._draw_pose("recovery", "up", 1)
	var region: Rect2 = design.data["recovery"]["north"]["frames"][1]["armor_region"]
	var path := Candidate.WEAPON_ROOT + "iron_sword.png"
	design.textures[path] = ImageTexture.create_from_image(Image.create(128, 128, false, Image.FORMAT_RGBA8))
	design.select_weapon("iron_sword")
	assert_null(design.weapon_atlases["iron_sword"])
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	assert_eq(design.weapon_texture, design.weapon_atlases[Candidate.DEFAULT_WEAPON])
	assert_eq(design.pose_layers["sword"].region_rect, region)
	design.textures.erase(path)
	design.select_weapon("wardens_edge")
	assert_eq(design.weapon_id, "wardens_edge")
	design.select_weapon("iron_sword")
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	assert_null(design.weapon_atlases["iron_sword"])
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["recovery", "up", 1])


func test_bow_replaces_the_sword_in_every_outfit_armor_and_pose() -> void:
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var atlas_cache := {}
	var texture_cache := {}
	var count := 0
	for outfit: String in ["default", "wayfarer", "workshop", "surveyor"]:
		var design := Candidate.new()
		autofree(design)
		design.weapon_atlases = atlas_cache
		design.textures = texture_cache
		var loaded := design.setup_candidate(appearances["player_" + outfit]["candidate_128"])
		assert_true(loaded, outfit)
		if not loaded:
			return
		design.select_weapon(Candidate.DEFAULT_WEAPON)
		var sword := design.weapon_texture
		design.select_weapon(Candidate.BOW_ID)
		assert_eq(design.weapon_id, Candidate.BOW_ID, outfit)
		assert_true(design.weapon_texture is CompressedTexture2D, outfit)
		assert_ne(design.weapon_texture, sword, outfit)
		if design.weapon_texture == null:
			return
		for armor: String in [""] + Candidate.ARMOR_IDS:
			design.select_armor(armor, outfit)
			count += _assert_equipped_weapon_poses(design, "%s %s %s" % [outfit, Candidate.BOW_ID, armor])
	assert_eq(count, 2000)
	assert_eq(atlas_cache.size(), 2)


func test_bow_inventory_changes_keep_active_strike_and_hit_flash() -> void:
	var view := MainView.new()
	autofree(view)
	view.character_128_candidate = true
	view.character_state = CharacterState.new()
	view.player = Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var source := WeaponInventorySpy.new()
	source.item_db = ItemDB.new(registry)
	var owner := "character:1"
	var sword := source.create("iron_sword", owner)
	var bow := source.create(Candidate.BOW_ID, owner)
	var plate := source.create("iron_plate", owner)
	assert_true(source.equip(owner, sword))
	view.inventory = source
	view.entities_root = Node2D.new()
	view.add_child(view.entities_root)
	view._create_player_marker()
	var design := view.player_sprite as Candidate
	assert_not_null(design)
	if design == null:
		return
	design._draw_pose("attack", "right", 2)
	var slash := design._make_strike(1, "right")
	assert_not_null(slash)
	design.extra_slashes.append({"sprite": slash, "until": 1.0})
	var flash := HitFlash.attach(view.player_marker, design, registry)
	flash.duration_s = 0.2
	flash.tint = Color(1.6, 1.4, 1.2)
	flash.trigger()
	flash.advance(0.05)
	var tint := design.modulate
	var slash_rect := slash.region_rect
	assert_true(source.equip(owner, bow))
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	_assert_stable_weapon_reads(view, source, 2, 2)

	assert_true(source.equip(owner, plate))
	view._apply_player_armor()
	assert_eq(design.armor_id, "iron_plate")
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	assert_eq(design.extra_slashes[0]["sprite"], slash)
	assert_eq(slash.region_rect, slash_rect)
	assert_eq(design.modulate, tint)
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["attack", "right", 2])

	var snapshot := source.to_dict()
	snapshot["items"][bow]["def_id"] = "training_sword"
	source.restore(snapshot)
	view._apply_player_armor()
	assert_eq(source.get_equipped(owner, "weapon"), bow)
	assert_eq(design.weapon_id, "training_sword")
	snapshot["items"][bow]["def_id"] = Candidate.BOW_ID
	source.restore(snapshot)
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	view.character_state.selected_outfit = "workshop"
	view._apply_player_outfit()
	design = view.player_sprite as Candidate
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	assert_eq(design.armor_outfit, "workshop")
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["attack", "right", 2])

	var replacement := WeaponInventorySpy.new()
	replacement.item_db = source.item_db
	replacement.restore(snapshot)
	view.inventory = replacement
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	assert_eq(source.changed.get_connections().size(), 0)
	assert_eq(replacement.changed.get_connections().size(), 1)
	replacement.changed.disconnect(view._invalidate_player_equipment)
	assert_true(replacement.equip(owner, sword))
	view._apply_player_armor()
	assert_eq(replacement.changed.get_connections().size(), 1)
	assert_eq(design.weapon_id, "iron_sword")
	assert_true(replacement.equip(owner, bow))
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	assert_true(replacement.unequip(owner, "weapon"))
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	assert_true(replacement.equip(owner, bow))
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.BOW_ID)
	view.player = Entity.new(2, "player", Vector2.ZERO, 0.0, 100.0)
	view._apply_player_armor()
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)


func test_bad_bow_atlas_falls_back_in_held_death_without_equipment_changes() -> void:
	var design := Candidate.new()
	autofree(design)
	assert_true(design.setup_candidate())
	design._draw_pose("death", "left", 0)
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var inventory := Inventory.new(ItemDB.new(registry))
	var owner := "character:1"
	var bow := inventory.create(Candidate.BOW_ID, owner)
	assert_true(inventory.equip(owner, bow))
	var snapshot := inventory.to_dict()
	var path := Candidate.WEAPON_ROOT + Candidate.BOW_ID + ".png"
	design.weapon_atlases[Candidate.BOW_ID] = null
	design.select_weapon(Candidate.equipped_weapon(inventory, owner))
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	design.select_weapon("")
	design.weapon_atlases.erase(Candidate.BOW_ID)
	var malformed := Image.create(3200, 512, false, Image.FORMAT_RGBA8)
	malformed.fill(Color.WHITE)
	design.textures[path] = ImageTexture.create_from_image(malformed)
	design.select_weapon(Candidate.equipped_weapon(inventory, owner))
	assert_null(design.weapon_atlases[Candidate.BOW_ID])
	assert_eq(design.weapon_id, Candidate.DEFAULT_WEAPON)
	assert_eq(design.pose_layers["sword"].texture, design.weapon_texture)
	assert_eq([design.pose_action, design.current_dir, design.current_frame], ["death", "left", 0])
	assert_eq(inventory.to_dict(), snapshot)


func test_default_and_flagged_renderers_match_every_outfit_equipment_pose() -> void:
	var normal: MainView = autofree(MainView.new())
	var flagged: MainView = autofree(MainView.new())
	flagged.character_128_candidate = true
	flagged.player_design_textures = normal.player_design_textures
	flagged.player_armor_atlases = normal.player_armor_atlases
	flagged.player_weapon_atlases = normal.player_weapon_atlases
	var count := 0
	for outfit: String in ["default"] + Candidate.OUTFIT_DETAILS:
		normal.character_state = CharacterState.new()
		normal.character_state.selected_outfit = outfit
		flagged.character_state = normal.character_state
		var first := autofree(normal._build_player_sprite()) as Candidate
		var second := autofree(flagged._build_player_sprite()) as Candidate
		assert_not_null(first, outfit)
		assert_not_null(second, outfit)
		if first == null or second == null:
			return
		for weapon: String in [""] + Candidate.WEAPON_IDS:
			first.select_weapon(weapon)
			second.select_weapon(weapon)
			assert_eq(first.weapon_id, Candidate.DEFAULT_WEAPON if weapon.is_empty() else weapon)
			for armor: String in [""] + Candidate.ARMOR_IDS:
				first.select_armor(armor, outfit)
				second.select_armor(armor, outfit)
				assert_eq(first.armor_id, armor)
				count += _assert_matching_launch_poses(first, second, "%s/%s/%s" % [outfit, weapon, armor])
	assert_eq(count, 14000)


func _assert_matching_launch_poses(first: Candidate, second: Candidate, label: String) -> int:
	var count := 0
	for action: String in Candidate.FRAME_COUNTS:
		for direction: String in Candidate.DIRECTIONS:
			for frame in range(Candidate.FRAME_COUNTS[action]):
				first._draw_pose(action, direction, frame)
				second._draw_pose(action, direction, frame)
				assert_eq(_visible_pose_layers(first), _visible_pose_layers(second),
					"%s %s %s %d" % [label, action, direction, frame])
				count += 1
	return count


func _visible_pose_layers(design: Candidate) -> Array:
	var layers := []
	for layer: Sprite2D in design.get_children():
		if layer.visible:
			layers.append([layer.name, layer.texture, layer.region_rect, layer.position])
	return layers


func test_player_health_bar_clears_every_pose_for_default_and_wayfarer() -> void:
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	for outfit: String in ["player_default", "player_wayfarer"]:
		var design: Candidate = autofree(Candidate.new())
		assert_true(design.setup_candidate(appearances[outfit]["candidate_128"]))
		if design.data.is_empty():
			continue
		var bar := EntityLayer.PlayerHPBar.new()
		autofree(bar)
		bar.y_offset = float(design.layout["hp_bar_y_offset"])
		var bar_rect := Rect2(-bar.width / 2.0 - 1.0, bar.y_offset - 1.0, bar.width + 2.0, bar.height + 2.0)
		var checked := 0
		for action: String in design.FRAME_COUNTS:
			for direction: String in design.DIRECTIONS:
				for frame: int in range(design.FRAME_COUNTS[action]):
					design._draw_pose(action, direction, frame)
					var art := _composite(design, false)
					var overlaps := 0
					for y: int in range(128):
						for x: int in range(128):
							if art.get_pixel(x, y).a <= 0.0:
								continue
							var pixel := Rect2((Vector2(x, y) - design.ground_anchor) * design.scale, design.scale)
							if bar_rect.intersects(pixel):
								overlaps += 1
					assert_eq(overlaps, 0, "%s %s %s %d" % [outfit, action, direction, frame])
					checked += 1
		assert_eq(checked, 100)
