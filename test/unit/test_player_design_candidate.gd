extends GutTest

const Candidate = preload("res://src/view/player_design_candidate.gd")
const ROOT := "res://assets/characters/player_design/"


func test_candidate_loads_every_atlas_at_world_scale() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate())
	assert_eq(design.scale, Vector2(0.5, 0.5))
	assert_eq(design.ground_anchor * design.scale, Vector2(32, 60))
	assert_eq(design.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_false(design.sword.visible)
	assert_false(design.grip.visible)
	for direction in design.DIRECTIONS:
		for action in design.FRAME_COUNTS:
			var entry: Dictionary = design.data[action][design.DIRECTIONS[direction]]
			for frame in range(design.FRAME_COUNTS[action]):
				design._draw_pose(action, direction, frame)
				assert_eq(design.body.region_rect, Rect2(frame * 128, 0, 128, 128))
				assert_eq(design.body.texture.get_size(), Vector2(design.FRAME_COUNTS[action] * 128, 128))
				assert_eq(design.body.position, Vector2(-64, -120))


func test_candidate_recovery_ends_at_idle() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate())
	for direction in design.DIRECTIONS.values():
		var idle: Image = design.textures[design.data["idle"][direction]["sheet"]].get_image()
		var recovery: Image = design.textures[design.data["recovery"][direction]["sheet"]].get_image()
		assert_eq(recovery.get_region(Rect2i(256, 0, 128, 128)).get_data(), idle.get_region(Rect2i(0, 0, 128, 128)).get_data())


func test_candidate_composites_have_hard_alpha_and_ground_padding() -> void:
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate())
	for action in design.FRAME_COUNTS:
		for direction in design.DIRECTIONS.values():
			var image: Image = design.textures[design.data[action][direction]["sheet"]].get_image()
			for frame in range(design.FRAME_COUNTS[action]):
				var region := image.get_region(Rect2i(frame * 128, 0, 128, 128))
				assert_true(region.get_region(Rect2i(0, 120, 128, 8)).is_invisible())
				var hard := true
				for y in range(128):
					for x in range(128):
						var alpha := region.get_pixel(x, y).a
						hard = hard and (alpha == 0.0 or alpha == 1.0)
				assert_true(hard, "%s %s %d" % [action, direction, frame])


func test_staged_layers_reproduce_each_candidate_frame() -> void:
	for action in ["idle", "walk", "attack", "recovery"]:
		var folder := "staged_locomotion" if action in ["idle", "walk"] else "staged_action"
		var root := ROOT + folder + "/"
		var metadata := CharacterAppearance.load_json(root + "frames.json")
		for direction in ["south", "north", "east", "west"]:
			var entry: Dictionary = metadata["directions"][direction][action]
			var expected := Image.load_from_file(root + str(entry["sheets"]["composite"]))
			for frame in range(int(entry["frame_count"])):
				var pose: Dictionary = entry["frames"][frame]
				assert_eq(pose["grip"], pose["sword_pivot"])
				var socket: Array = pose["grip"]
				assert_true(int(socket[0]) >= 3 and int(socket[0]) < 125 and int(socket[1]) >= 3 and int(socket[1]) < 125)
				var composite := Image.create(128, 128, false, Image.FORMAT_RGBA8)
				for layer in pose["order"]:
					var sheet := Image.load_from_file(root + str(entry["sheets"][layer]))
					assert_eq(sheet.get_size(), expected.get_size())
					var image := sheet.get_region(Rect2i(frame * 128, 0, 128, 128))
					composite.blend_rect(image, Rect2i(0, 0, 128, 128), Vector2i.ZERO)
					if layer == "hand" or layer == "sword":
						assert_false(image.get_region(Rect2i(int(socket[0]) - 3, int(socket[1]) - 3, 7, 7)).is_invisible(), "%s %s %s %d" % [action, direction, layer, frame])
				assert_eq(composite.get_data(), expected.get_region(Rect2i(frame * 128, 0, 128, 128)).get_data())


func test_candidate_view_tracks_simulated_walk_turns_and_stops() -> void:
	var map := "#########\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#########"
	var legend := {"entry": [4, 4], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var world := WorldSim.new(Zone.load_from_strings(map, legend), null)
	var player := world.spawn("player", Vector2i(4, 4), 4.0, 100.0)
	var main: MainView = autofree(MainView.new())
	var design = autofree(Candidate.new())
	assert_true(design.setup_candidate())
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
	assert_true(design.setup_candidate())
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
	assert_true(design.setup_candidate())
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
	assert_true(design.setup_candidate())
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
