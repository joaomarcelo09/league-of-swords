extends GutTest
## JGT-103: characters visibly animate. Walk keeps cycling while the sim ticks slower than
## the render rate, facing follows movement in 8 directions (mapped to the 4 direction rows),
## and the slash length follows the attack interval / windup from data.

const LAYOUT_PATH := "res://data/sprites/layout.json"
const P := Vector2(5, 5)
const RENDER_DT := 1.0 / 60.0


func _tick_hz() -> int:
	var reg := DataRegistry.new()
	reg.load_dir("res://data")
	return int(reg.get_balance("sim.tick_hz"))


func _setup() -> Array:
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var anim := CharacterAnimator.new()
	anim.reset(P)
	anim.update(sprite, P, false, null, 0)
	return [sprite, anim]


## Drives the animator like the game: render frames at 60 fps, sim ticks at tick_hz,
## the entity moves by step on every sim tick. Returns the walk frames seen.
func _walk(sprite: LayeredSprite, anim: CharacterAnimator, step: Vector2, seconds: float, tick_hz: int) -> Dictionary:
	var frames_seen := {}
	var pos := P
	var tick := 0
	var acc := 0.0
	var tick_len := 1.0 / float(tick_hz)
	for i in range(int(seconds / RENDER_DT)):
		acc += RENDER_DT
		while acc >= tick_len - 1e-9:
			acc -= tick_len
			tick += 1
			pos += step
		anim.update(sprite, pos, false, null, tick)
		sprite.advance(RENDER_DT)
		if sprite.current_anim == "walk":
			frames_seen[sprite.current_frame] = true
	return frames_seen


# --- state -> animation mapping ----------------------------------------------------------

func test_still_maps_to_idle() -> void:
	assert_eq(AnimState.state_for(Vector2.ZERO, false, 0, false)["anim"], "idle")


func test_moving_maps_to_walk() -> void:
	assert_eq(AnimState.state_for(Vector2(0.1, 0.1), false, 0, false)["anim"], "walk")


func test_attack_maps_to_slash() -> void:
	assert_eq(AnimState.state_for(Vector2(0.1, 0), true, 0, false, Vector2.UP)["anim"], "slash")


func test_octant_to_direction_row() -> void:
	var expected := {
		Facing.EAST: "right", Facing.SOUTH_EAST: "right", Facing.SOUTH: "down",
		Facing.SOUTH_WEST: "left", Facing.WEST: "left", Facing.NORTH_WEST: "left",
		Facing.NORTH: "up", Facing.NORTH_EAST: "right",
	}
	var layout: Dictionary = autofree(LayeredSprite.new(LAYOUT_PATH)).layout
	var dirs := AnimState.octant_dirs_from_layout(layout)
	assert_eq(dirs.size(), 8, "layout has octant_dirs")
	var rows: Dictionary = layout["animations"]["walk"]["rows"]
	for octant: int in expected.keys():
		var dir := AnimState.dir_for_octant(octant, "down", dirs)
		assert_eq(dir, expected[octant], "octant %d" % octant)
		assert_true(rows.has(dir), "walk has a row for %s" % dir)
	assert_eq(AnimState.dir_for_octant(Facing.NONE, "up", dirs), "up", "NONE keeps facing")


func test_movement_vector_uses_octants() -> void:
	assert_eq(AnimState.dir_for_vector(Vector2(1, 1)), "right", "south-east")
	assert_eq(AnimState.dir_for_vector(Vector2(-1, 1)), "left", "south-west")
	assert_eq(AnimState.dir_for_vector(Vector2(-1, -1)), "left", "north-west")
	assert_eq(AnimState.dir_for_vector(Vector2(1, -1)), "right", "north-east")
	assert_eq(AnimState.dir_for_vector(Vector2(0.1, 1)), "down")
	assert_eq(AnimState.dir_for_vector(Vector2(-0.1, -1)), "up")
	assert_eq(AnimState.dir_for_vector(Vector2.ZERO, "left"), "left")


# --- animator: the reported bug ----------------------------------------------------------

func test_walk_frames_advance_when_sim_ticks_slower_than_render() -> void:
	var s: Array = _setup()
	var hz := _tick_hz()
	assert_gt(hz, 0)
	assert_lt(float(hz), 1.0 / RENDER_DT, "sim ticks slower than render (the bug's precondition)")
	var seen := _walk(s[0], s[1], Vector2(0.1, 0), 2.0, hz)
	assert_eq((s[0] as LayeredSprite).current_anim, "walk")
	var walk_frames: int = int((s[0] as LayeredSprite).layout["animations"]["walk"]["frame_count"])
	assert_eq(seen.size(), walk_frames, "the whole walk cycle plays, not only frame 0")


func test_walk_frames_advance_when_sim_matches_render() -> void:
	var s: Array = _setup()
	var seen := _walk(s[0], s[1], Vector2(0.05, 0), 1.0, 60)
	assert_gt(seen.size(), 1)


func test_idle_after_stopping() -> void:
	var s: Array = _setup()
	var sprite: LayeredSprite = s[0]
	var anim: CharacterAnimator = s[1]
	anim.update(sprite, P + Vector2(0.1, 0), false, null, 1)
	anim.update(sprite, P + Vector2(0.1, 0), false, null, 1)
	assert_eq(sprite.current_anim, "walk", "same tick: still walking")
	anim.update(sprite, P + Vector2(0.1, 0), false, null, 2)
	assert_eq(sprite.current_anim, "idle", "a tick without movement: idle")
	assert_true(sprite.is_playing)


func test_turning_keeps_walk_cycle() -> void:
	var s: Array = _setup()
	var sprite: LayeredSprite = s[0]
	var anim: CharacterAnimator = s[1]
	anim.update(sprite, P + Vector2(0.1, 0), false, null, 1)
	sprite.advance(0.3)
	var frame := sprite.current_frame
	var timer := sprite.frame_timer
	assert_gt(frame, 0)
	anim.update(sprite, P + Vector2(0.1, 0.2), false, null, 2)
	assert_eq(sprite.current_dir, "down")
	assert_eq(sprite.current_anim, "walk")
	assert_eq(sprite.current_frame, frame, "turning does not restart the cycle")
	assert_eq(sprite.frame_timer, timer, "turning keeps the frame timer")


func test_facing_follows_eight_directions() -> void:
	var cases := [
		[Vector2(1, 0), "right"], [Vector2(1, 1), "right"], [Vector2(0, 1), "down"],
		[Vector2(-1, 1), "left"], [Vector2(-1, 0), "left"], [Vector2(-1, -1), "left"],
		[Vector2(0, -1), "up"], [Vector2(1, -1), "right"],
	]
	for c: Array in cases:
		var s: Array = _setup()
		var anim: CharacterAnimator = s[1]
		anim.update(s[0], P + (c[0] as Vector2) * 0.1, false, null, 1)
		assert_eq(anim.facing, c[1], "move %s" % c[0])
		assert_eq((s[0] as LayeredSprite).current_dir, c[1])


func test_move_commands_drive_facing_and_return_to_idle() -> void:
	var map := "#########\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#.......#\n#########"
	var legend := {"entry": [4, 4], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var cases := [
		[Vector2i(6, 4), "right"], [Vector2i(6, 6), "right"],
		[Vector2i(4, 6), "down"], [Vector2i(2, 6), "left"],
		[Vector2i(2, 4), "left"], [Vector2i(2, 2), "left"],
		[Vector2i(4, 2), "up"], [Vector2i(6, 2), "right"],
	]
	for c: Array in cases:
		var sim := WorldSim.new(Zone.load_from_strings(map, legend), null)
		var entity := sim.spawn("player", Vector2i(4, 4), 4.0, 100.0)
		var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
		var anim := CharacterAnimator.new()
		anim.reset(entity.pos)
		sim.submit(Commands.move_to(entity.id, c[0]))
		sim.step(sim.tick_length)
		anim.update(sprite, entity.pos, false, null, sim.tick_count)
		assert_eq(sprite.current_anim, "walk")
		assert_eq(sprite.current_dir, c[1])
		for tick in range(100):
			if entity.command == null:
				break
			sim.step(sim.tick_length)
			anim.update(sprite, entity.pos, false, null, sim.tick_count)
		assert_null(entity.command, "movement reaches its destination")
		sim.step(sim.tick_length)
		anim.update(sprite, entity.pos, false, null, sim.tick_count)
		assert_eq(sprite.current_anim, "idle")
		assert_eq(sprite.current_dir, c[1])
		anim.reset(Vector2(3.5, 3.5), true)
		anim.update(sprite, Vector2(3.5, 3.5), false, null, 0)
		assert_eq(sprite.current_anim, "idle")
		assert_eq(sprite.current_dir, c[1])
		anim.update(sprite, Vector2(3.5, 3.4), false, null, 1)
		assert_eq(sprite.current_anim, "walk")
		assert_eq(sprite.current_dir, "up")


func test_ground_click_shows_fading_effect_before_sim_tick() -> void:
	var map := "#####\n#...#\n#...#\n#####"
	var legend := {"entry": [1, 1], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var sim := WorldSim.new(Zone.load_from_strings(map, legend), null)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, 100.0)
	var main: MainView = autofree(MainView.new())
	main.zone_view = autofree(ZoneView.new())
	main.vfx_layer = autofree(VfxLayer.new())
	var input: PlayerInput = autofree(PlayerInput.new(player.id, sim))
	input.ground_move_requested.connect(main._on_ground_move_requested)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	var target := Vector2(2.25, 1.5)
	var start := player.pos
	input.handle_input(click, target)
	assert_eq(sim.tick_count, 0)
	assert_eq(player.pos, start)
	assert_eq(main.vfx_layer.get_child_count(), 1)
	var fx: VfxLayer.VfxEffect = main.vfx_layer.get_child(0)
	assert_eq(fx.position, main.zone_view.entity_to_world(target))
	assert_eq(fx.kind, VfxLayer.KIND_CIRCLE)
	assert_false(fx.advance(0.1))
	assert_true(fx.advance(0.21))


func test_first_view_sync_after_ground_click_shows_movement() -> void:
	var map := "#####\n#...#\n#...#\n#####"
	var legend := {"entry": [1, 1], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var sim := WorldSim.new(Zone.load_from_strings(map, legend), null)
	var player := sim.spawn("player", Vector2i(1, 1), 4.0, 100.0)
	var main: MainView = autofree(MainView.new())
	main.world = sim
	main.player = player
	main.zone_view = autofree(ZoneView.new())
	main.player_marker = autofree(Node2D.new())
	main.player_sprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	main.player_animator.reset(player.pos)
	main._update_views()
	var start_view := main.player_marker.position
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var legacy := main.player_sprite
	main.player_sprite = design
	var input: PlayerInput = autofree(PlayerInput.new(player.id, sim))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	assert_true(input.handle_input(click, Vector2(2.25, 1.5)) is Commands.MoveTo)
	sim.step(sim.tick_length)
	main._update_views()
	assert_ne(main.player_marker.position, start_view)
	assert_eq(main.player_marker.position, main.zone_view.entity_to_world(player.pos))
	assert_eq(design.current_anim, "walk")
	assert_eq(design.facing, "right")
	main.player_sprite = legacy
	main._update_views()
	assert_eq(main.player_sprite.current_anim, "walk")
	assert_eq(main.player_sprite.current_dir, "right")


func test_moving_player_hit_and_death_survive_repeated_view_syncs() -> void:
	for use_design in [false, true]:
		var map := "#####\n#...#\n#...#\n#####"
		var legend := {"entry": [1, 1], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
		var sim := WorldSim.new(Zone.load_from_strings(map, legend), null)
		var player := sim.spawn("player", Vector2i(1, 1), 4.0, 100.0)
		var main: MainView = autofree(MainView.new())
		main.world = sim
		main.player = player
		main.zone_view = autofree(ZoneView.new())
		main.entity_layer = autofree(EntityLayer.new())
		main.entity_layer.setup_world(sim, main.zone_view, null)
		if use_design:
			var design = autofree(load("res://src/view/player_design_sprite.gd").new())
			assert_true(design.setup())
			main.player_sprite = design
		else:
			main.player_sprite = autofree(LayeredSprite.new(LAYOUT_PATH))
		main.player_animator.reset(player.pos)
		main._update_views()
		var input: PlayerInput = autofree(PlayerInput.new(player.id, sim))
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_RIGHT
		click.pressed = true
		input.handle_input(click, Vector2(2.25, 1.5))
		sim.step(sim.tick_length)
		main._update_views()
		assert_eq(main.player_sprite.current_anim, "walk")
		sim.apply_damage(99, player, 10.0)
		main._update_views()
		var hurt_anim := "recovery" if use_design else "hurt"
		assert_eq(main.player_sprite.current_anim, hurt_anim)
		main._update_views()
		assert_eq(main.player_sprite.current_anim, hurt_anim)
		sim.apply_damage(99, player, 100.0)
		main._update_views()
		assert_true(player.dead)
		assert_eq(main.player_sprite.current_anim, "death")
		for _i in range(3):
			main._update_views()
			assert_eq(main.player_sprite.current_anim, "death")


func test_obstructed_movement_returns_to_idle() -> void:
	var map := "#####\n#...#\n#...#\n#...#\n#####"
	var legend := {"entry": [2, 2], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var sim := WorldSim.new(Zone.load_from_strings(map, legend), null)
	var entity := sim.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var anim := CharacterAnimator.new()
	anim.reset(entity.pos)
	sim.submit(Commands.move_to(entity.id, Vector2i(3, 2)))
	sim.step(sim.tick_length)
	anim.update(sprite, entity.pos, false, null, sim.tick_count)
	assert_eq(sprite.current_anim, "walk")
	entity.path.clear()
	entity.path.append(Vector2i(4, 2))
	entity.path_index = 0
	entity.path_goal = Vector2.INF
	sim.step(sim.tick_length)
	anim.update(sprite, entity.pos, false, null, sim.tick_count)
	assert_null(entity.command)
	assert_eq(sprite.current_anim, "idle")
	assert_eq(sprite.current_dir, "right")


func test_default_outfit_has_distinct_walk_frames() -> void:
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var appearances := CharacterAppearance.load_json("res://data/appearances.json")
	var entry := CharacterAppearance.get_appearance(appearances, "player_default")
	var layers: Dictionary = CharacterAppearance.build_images(entry, sprite.layout)["layers"]
	for armored in [false, true]:
		var frames: Array[PackedByteArray] = []
		for dir in ["up", "left", "down", "right"]:
			var rect := Rect2i(LayeredSprite.region_for(sprite.layout, "walk", dir, 0))
			var image := Image.create_empty(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
			for layer in ["body", "clothes", "armor", "hair", "weapon"]:
				if layer == "armor" and not armored:
					continue
				image.blend_rect(layers[layer], rect, Vector2i.ZERO)
			var pixels := image.get_data()
			assert_false(frames.has(pixels), "distinct %s frame, armor=%s" % [dir, armored])
			frames.append(pixels)


# --- slash timing from data --------------------------------------------------------------

func test_slash_seconds_within_attack_interval() -> void:
	var layout: Dictionary = autofree(LayeredSprite.new(LAYOUT_PATH)).layout
	var base := LayeredSprite.anim_seconds(layout, "slash")
	assert_gt(base, 0.0)
	assert_eq(CharacterAnimator.slash_seconds_within(layout, base * 4.0), base, "slow attacks keep layout length")
	assert_almost_eq(CharacterAnimator.slash_seconds_within(layout, base * 0.5), base * 0.5, 1e-6, "fast attacks shorten it")
	assert_eq(CharacterAnimator.slash_seconds_within(layout, 0.0), base)


func test_slash_speed_for() -> void:
	var layout: Dictionary = autofree(LayeredSprite.new(LAYOUT_PATH)).layout
	var base := LayeredSprite.anim_seconds(layout, "slash")
	assert_eq(CharacterAnimator.slash_speed_for(layout, 0.0), 1.0)
	assert_almost_eq(CharacterAnimator.slash_speed_for(layout, base * 0.5), 2.0, 1e-6)
	var rng: Array = layout["slash_speed_scale_range"]
	assert_eq(CharacterAnimator.slash_speed_for(layout, base * 1000.0), float(rng[0]), "clamped to min")
	assert_eq(CharacterAnimator.slash_speed_for(layout, base / 1000.0), float(rng[1]), "clamped to max")


func test_slash_lasts_requested_seconds() -> void:
	var s: Array = _setup()
	var sprite: LayeredSprite = s[0]
	var anim: CharacterAnimator = s[1]
	var base := LayeredSprite.anim_seconds(sprite.layout, "slash")
	var want := base * 0.5
	anim.update(sprite, P, false, Vector2.LEFT, 1, want)
	assert_eq(sprite.current_anim, "slash")
	assert_eq(sprite.current_dir, "left")
	sprite.advance(want * 0.9)
	assert_true(sprite.is_playing, "still swinging before the requested length")
	sprite.advance(want * 0.2)
	assert_false(sprite.is_playing, "done after the requested length")


func test_new_slash_resets_speed_and_play_resets_scale() -> void:
	var s: Array = _setup()
	var sprite: LayeredSprite = s[0]
	var anim: CharacterAnimator = s[1]
	anim.update(sprite, P, false, Vector2.UP, 1, 0.1)
	assert_gt(sprite.speed_scale, 1.0)
	sprite.play("walk", "down")
	assert_eq(sprite.speed_scale, 1.0)


func test_entity_view_notify_attack_accepts_windup() -> void:
	var view: EntityView = autofree(EntityView.new())
	view.notify_attack(Vector2.RIGHT, 0.8)
	assert_eq(view._pending_attack_seconds, 0.8)
	view.notify_attack(Vector2.RIGHT, -1.0)
	assert_eq(view._pending_attack_seconds, 0.0)


func test_player_design_frames_and_weapon_attachment() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	for direction in ["up", "down", "left", "right"]:
		for action in ["idle", "walk", "attack", "recovery", "death"]:
			var name: String = design.DIRECTIONS[direction]
			var entry: Dictionary = design.data[action][name]
			for frame in range(int(entry["frame_count"])):
				design._draw_pose(action, direction, frame)
				var pose: Dictionary = entry["frames"][frame]
				assert_eq(design.body.region_rect.position.x, float(frame * 64))
				assert_eq(design.sword.position, Vector2(pose["grip"][0] - 32, pose["grip"][1] - 60))
				assert_eq(design.sword.rotation_degrees, float(pose["rotation_degrees"]))
				assert_eq(design.grip.visible, pose["order"].has("grip"))
				assert_eq(design.sword.get_index() < design.body.get_index(), pose["order"].find("sword") < pose["order"].find("body"))


func test_player_design_timeline_and_cancellation() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	player.id = 1
	player.swing_phase = "attacking"
	player.swing_facing = "left"
	player.swing_start_tick = 0
	world.tick_count = 3
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "attack")
	assert_eq(design.current_dir, "left")
	world.tick_count = 14
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "recovery")
	player.swing_phase = ""
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "idle")
	assert_eq(design.current_dir, "left")
	player.dead = true
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "death")


func test_player_design_walk_phase_and_strike_deduplication() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	player.id = 1
	world.tick_count = 10
	player.walking_tick = 10
	player.walking_distance = 1.2
	player.walking_direction = Vector2(1, 1)
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "walk")
	assert_eq(design.current_dir, "right")
	var frame: int = design.current_frame
	world.tick_count = 11
	player.walking_tick = 11
	player.walking_direction = Vector2(-1, -1)
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_frame, frame)
	assert_eq(design.current_dir, "left")
	world.tick_count = 12
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "idle")
	assert_eq(design.current_dir, "left")
	var strike: Dictionary = {"type": "swing_strike", "entity": 1, "swing_id": 7, "tick": 12, "facing": "left", "hit": false}
	design.sync_player(player, world, [strike, strike], 0.0)
	assert_gt(design.extra_slashes.size(), 0)
	var deadline: float = design.slash_until
	design.sync_player(player, world, [strike], 0.0)
	assert_eq(design.slash_until, deadline)
	design.reset_design()
	assert_eq(design.extra_slashes.size(), 0)


func test_external_strike_feedback_does_not_duplicate_renderer_slashes() -> void:
	var player := Entity.new()
	player.id = 1
	player.swing_phase = "attacking"
	player.swing_facing = "right"
	player.swing_start_tick = 9
	var world := WorldSim.new(null, null)
	world.tick_count = 9
	var strike: Dictionary = {"type": "swing_strike", "entity": 1, "swing_id": 8, "tick": 9, "facing": "right"}
	for path in ["res://src/view/player_design_sprite.gd", "res://src/view/player_design_candidate.gd"]:
		var design = autofree(load(path).new())
		if path.ends_with("player_design_sprite.gd"):
			assert_true(design.setup())
		else:
			assert_true(design.setup_candidate())
		design.set_external_strike_feedback(true)
		design.sync_player(player, world, [strike, strike], 0.0)
		assert_eq(design.current_anim, "attack")
		assert_eq(design.current_dir, "right")
		assert_eq(design.last_strike_id, 8)
		assert_eq(design.extra_slashes.size(), 0)


func test_player_design_samples_exact_attack_timeline() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	player.swing_phase = "attacking"
	player.swing_facing = "up"
	player.swing_start_tick = 0
	for sample in [[0.0, "attack", 0], [0.149, "attack", 1], [0.15, "attack", 2], [0.449, "attack", 5], [0.45, "recovery", 0], [0.649, "recovery", 2]]:
		world._accumulator = sample[0]
		design.sync_player(player, world, [], 0.0)
		assert_eq(design.current_anim, sample[1])
		assert_eq(design.current_frame, sample[2])
		assert_eq(design.current_dir, "up")


func test_player_design_uses_simulation_swing_durations() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	world._swing_attack_s = 0.6
	world._swing_recovery_s = 0.3
	var player := Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	player.swing_phase = "attacking"
	player.swing_start_tick = 0
	var events: Array[Dictionary] = []
	world._accumulator = 0.5
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "attack")
	assert_eq(design.current_frame, 5)
	world._accumulator = 0.8
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "recovery")
	assert_eq(design.current_frame, 2)
	world._accumulator = 0.95
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "recovery")
	assert_eq(design.current_frame, 2)


func test_player_design_sparse_strike_and_death_clear() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	player.id = 1
	world.tick_count = 30
	var old_strike: Dictionary = {"type": "swing_strike", "entity": 1, "swing_id": 1, "tick": 1, "facing": "right"}
	var new_strike: Dictionary = {"type": "swing_strike", "entity": 1, "swing_id": 2, "tick": 30, "facing": "left"}
	design.sync_player(player, world, [old_strike, new_strike], 0.0)
	assert_eq(design.last_strike_id, 2)
	assert_gt(design.extra_slashes.size(), 0)
	player.dead = true
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.extra_slashes.size(), 0)
	assert_eq(design.current_anim, "death")


func test_player_design_octant_boundaries_and_stillness() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	world.tick_count = 1
	player.walking_tick = 1
	var cases := [[22.4, "right"], [22.6, "right"], [67.4, "right"], [67.6, "down"], [112.4, "down"], [112.6, "left"], [157.4, "left"], [157.6, "left"], [202.4, "left"], [202.6, "left"], [247.4, "left"], [247.6, "up"], [292.4, "up"], [292.6, "right"], [337.4, "right"], [337.6, "right"]]
	for sample in cases:
		world.tick_count += 1
		player.walking_tick = world.tick_count
		player.walking_direction = Vector2.RIGHT.rotated(deg_to_rad(sample[0]))
		design.sync_player(player, world, [], 0.0)
		assert_eq(design.current_dir, sample[1])
	var last_dir: String = design.current_dir
	world.tick_count += 1
	design.idle_time = 0.001
	for i in range(5):
		design.sync_player(player, world, [], 0.24)
		assert_eq(design.current_anim, "idle")
		assert_eq(design.current_dir, last_dir)
		assert_eq(design.current_frame, (i + 1) % 5)


func test_player_design_reactions_do_not_override_swing_or_death() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	player.id = 1
	world.tick_count = 1
	player.swing_phase = "attacking"
	player.swing_start_tick = 1
	player.swing_facing = "right"
	var events: Array[Dictionary] = [{"type": "damage", "target": 1, "tick": 1}, {"type": "skill_cast", "source": 1, "tick": 1}]
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "attack")
	assert_eq(design.current_frame, 0)
	assert_eq(design.body.modulate, Color.WHITE)
	player.swing_phase = ""
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.current_anim, "idle")
	assert_eq(design.current_frame, 0)
	assert_eq(design.body.modulate, Color(0.55, 0.85, 1.0))
	assert_eq(design.sword.modulate, design.body.modulate)
	var dash: Array[Dictionary] = [{"type": "dash", "entity": 1, "tick": 1}]
	design.sync_player(player, world, dash, 0.0)
	assert_eq(design.current_anim, "recovery")
	assert_eq(design.body.modulate, Color.WHITE)
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.body.modulate, Color(0.55, 0.85, 1.0))
	world.tick_count = 10
	design.sync_player(player, world, [], 0.0)
	assert_eq(design.body.modulate, Color.WHITE)
	var skill: Array[Dictionary] = [{"type": "skill_cast", "source": 1, "tick": 10}]
	design.sync_player(player, world, skill, 0.0)
	player.dead = true
	design.sync_player(player, world, skill, 0.0)
	assert_eq(design.current_anim, "death")
	assert_eq(design.body.modulate, Color.WHITE)
	assert_eq(design.extra_slashes.size(), 0)


func test_player_design_tracks_walking_distance_around_obstacles() -> void:
	var map := "#####\n#...#\n#...#\n#...#\n#####"
	var legend := {"entry": [2, 2], "legend": {"#": {"walkable": false}, ".": {"walkable": true}}}
	var world := WorldSim.new(Zone.load_from_strings(map, legend), null)
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	world.submit(Commands.move_to(player.id, Vector2i(3, 2)))
	world.step(world.tick_length)
	var walked := player.walking_distance
	assert_gt(walked, 0.0)
	var events: Array[Dictionary] = []
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "walk")
	player.path.clear()
	player.path.append(Vector2i(4, 2))
	player.path_index = 0
	player.path_goal = Vector2.INF
	world.step(world.tick_length)
	design.sync_player(player, world, events, 0.0)
	assert_eq(player.walking_distance, walked)
	assert_eq(design.current_anim, "idle")
	player.pos = Vector2(1.5, 1.5)
	world.step(world.tick_length)
	design.sync_player(player, world, events, 0.0)
	assert_eq(player.walking_distance, walked)
	assert_eq(design.current_anim, "idle")


func test_player_design_batched_distinct_strikes_and_reset() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new()
	player.id = 1
	world.tick_count = 100
	var events: Array[Dictionary] = [
		{"type": "swing_strike", "entity": 1, "swing_id": 3, "tick": 1, "facing": "left", "hit": false},
		{"type": "swing_strike", "entity": 1, "swing_id": 4, "tick": 2, "facing": "up", "hit": true},
	]
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.extra_slashes.size(), 2)
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.extra_slashes.size(), 2)
	design.reset_design()
	assert_eq(design.extra_slashes.size(), 0)
	assert_true(design.seen_strikes.is_empty())


func test_player_design_rejects_incomplete_frames() -> void:
	var path := "user://jgt166_incomplete.json"
	var metadata := CharacterAppearance.load_json("res://assets/characters/player_design/locomotion/frames.json")
	metadata["directions"]["west"]["walk"]["frames"].pop_back()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(metadata))
	file.close()
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_false(design.setup(path))
	DirAccess.remove_absolute(path)


func test_player_design_reaction_reuse_in_every_direction() -> void:
	for direction in ["up", "down", "left", "right"]:
		var design = autofree(load("res://src/view/player_design_sprite.gd").new())
		assert_true(design.setup())
		var world := WorldSim.new(null, null)
		var player := Entity.new()
		player.id = 1
		design.facing = direction
		var damage: Array[Dictionary] = [{"type": "damage", "target": 1, "tick": 0}]
		design.sync_player(player, world, damage, 0.0)
		assert_eq(design.current_anim, "recovery")
		assert_eq(design.current_frame, 0)
		assert_eq(design.current_dir, direction)
		var name: String = design.DIRECTIONS[direction]
		var hurt_pose: Dictionary = design.data["recovery"][name]["frames"][0]
		assert_eq(design.sword.position, Vector2(hurt_pose["grip"][0] - 32, hurt_pose["grip"][1] - 60))
		assert_eq(design.sword.rotation_degrees, float(hurt_pose["rotation_degrees"]))
		assert_eq(design.grip.visible, hurt_pose["order"].has("grip"))
		var skill: Array[Dictionary] = [{"type": "skill_cast", "source": 1, "tick": 0}]
		design.sync_player(player, world, skill, 0.0)
		assert_eq(design.current_anim, "idle")
		assert_eq(design.current_frame, 0)
		assert_eq(design.body.modulate, Color(0.55, 0.85, 1.0))
		assert_eq(design.sword.modulate, design.body.modulate)
		assert_eq(design.grip.modulate, design.body.modulate)
		var skill_pose: Dictionary = design.data["idle"][name]["frames"][0]
		assert_eq(design.sword.position, Vector2(skill_pose["grip"][0] - 32, skill_pose["grip"][1] - 60))
		assert_eq(design.sword.rotation_degrees, float(skill_pose["rotation_degrees"]))
		assert_eq(design.grip.visible, skill_pose["order"].has("grip"))
		player.dead = true
		design.sync_player(player, world, [], 0.0)
		assert_eq(design.current_anim, "death")
		assert_eq(design.current_frame, 0)
		assert_eq(design.current_dir, direction)


func test_player_design_facing_uses_simulated_direction_through_turns() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new(1, "player", Vector2.ZERO, 4.0, 100.0)
	var events: Array[Dictionary] = []
	design.sync_player(player, world, events, 0.0)
	world.tick_count = 1
	player.walking_tick = 1
	player.walking_distance = 1.2
	player.pos += Vector2.RIGHT
	player.facing_dir = Vector2.UP
	player.walking_direction = Vector2.RIGHT
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "walk")
	assert_eq(design.current_dir, "right")
	var frame: int = design.current_frame
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_dir, "right")
	world.tick_count = 2
	player.walking_tick = 2
	player.pos += Vector2.DOWN
	player.walking_direction = Vector2.DOWN
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_dir, "down")
	assert_eq(design.current_frame, frame)
	world.tick_count = 3
	design.sync_player(player, world, events, 0.0)
	assert_eq(design.current_anim, "idle")
	assert_eq(design.current_dir, "down")


func test_jgt5_reaction_priority_and_expiration() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var player := Entity.new(1, "player", Vector2.ZERO, 0.0, 100.0)
	var empty: Array[Dictionary] = []
	for facing: String in ["down", "up", "right", "left"]:
		design.reset_design()
		world.tick_count = 10
		player.swing_phase = "attacking"
		player.swing_start_tick = 10
		player.swing_facing = facing
		var cast: Array[Dictionary] = [{"type": "skill_cast", "source": player.id, "tick": 10}]
		design.sync_player(player, world, cast, 0.0)
		assert_eq(design.current_anim, "attack", facing)
		assert_eq(design.body.modulate, Color.WHITE, facing)
		player.swing_phase = ""
		world.tick_count = 11
		var hit: Array[Dictionary] = [{"type": "damage", "target": player.id, "tick": 11}]
		design.sync_player(player, world, hit, 0.0)
		assert_eq(design.current_anim, "idle", facing)
		assert_eq(design.current_frame, 0, facing)
		assert_eq(design.body.modulate, Color(0.55, 0.85, 1.0), facing)
		world.tick_count = 13
		design.sync_player(player, world, empty, 0.0)
		assert_eq(design.body.modulate, Color(0.55, 0.85, 1.0), facing)
		world.tick_count = 14
		design.sync_player(player, world, empty, 0.0)
		assert_eq(design.current_anim, "recovery", facing)
		assert_eq(design.current_frame, 0, facing)
		assert_eq(design.body.modulate, Color.WHITE, facing)
		world.tick_count = 15
		design.sync_player(player, world, empty, 0.0)
		assert_eq(design.current_anim, "idle", facing)
		assert_eq(design.current_dir, facing)


func test_jgt5_death_holds_facing_after_walk_and_strike() -> void:
	var design = autofree(load("res://src/view/player_design_sprite.gd").new())
	assert_true(design.setup())
	var world := WorldSim.new(null, null)
	var empty: Array[Dictionary] = []
	var headings := {"up": Vector2.UP, "down": Vector2.DOWN, "left": Vector2.LEFT, "right": Vector2.RIGHT}
	for facing: String in headings:
		for interruption: String in ["walk", "attack"]:
			design.reset_design()
			var player := Entity.new(1, "player", Vector2.ZERO, 4.0, 100.0)
			var events: Array[Dictionary] = [{"type": "damage", "target": player.id, "tick": 1}]
			world.tick_count = 1
			if interruption == "attack":
				player.swing_phase = "attacking"
				player.swing_facing = facing
				player.swing_start_tick = 1
				events.append({"type": "swing_strike", "entity": player.id, "tick": 1,
					"swing_id": 1, "facing": facing})
				events.append({"type": "skill_cast", "source": player.id, "tick": 1})
			else:
				player.walking_tick = 1
				player.walking_direction = headings[facing]
				design.sync_player(player, world, empty, 0.0)
				assert_eq(design.current_anim, "walk", facing)
			design.sync_player(player, world, events, 0.0)
			if interruption == "attack":
				assert_eq(design.current_anim, "attack", facing)
				assert_eq(design.extra_slashes.size(), 1, facing)
			player.dead = true
			world.tick_count = 2
			design.sync_player(player, world, empty, 0.0)
			var held_grip: Vector2 = design.sword.position
			for tick in [2, 3, 30]:
				world.tick_count = tick
				design.sync_player(player, world, empty, world.tick_length)
				assert_eq(design.current_dir, facing)
				assert_eq(design.current_anim, "death", facing)
				assert_eq(design.current_frame, 0, facing)
				assert_eq(design.body.position, -design.ground_anchor, facing)
				assert_eq(design.sword.position, held_grip, facing)
				assert_eq(design.grip.position, held_grip, facing)
				assert_eq(design.body.modulate, Color.WHITE, facing)
				assert_eq(design.cue_until, -1.0, facing)
				assert_eq(design.hurt_until, -1.0, facing)
				assert_false(design.slash.visible, facing)
				assert_eq(design.extra_slashes.size(), 0, facing)


func test_cinder_bat_preserves_pose_rates_and_windup_duration() -> void:
	var layout := CharacterAppearance.load_json(EntityView.layout_path_for("cinder_bat"))
	var sprite := LayeredSprite.new(EntityView.layout_path_for("cinder_bat"))
	autofree(sprite)
	var timing := {"idle": [2, 2.0, true], "walk": [9, 8.0, true], "slash": [6, 12.0, false],
		"hurt": [6, 10.0, false], "death": [6, 8.0, false]}
	for anim: String in timing:
		var info: Dictionary = layout["animations"][anim]
		assert_eq(int(info["frame_count"]), timing[anim][0], anim)
		assert_eq(float(info["fps"]), timing[anim][1], anim)
		assert_eq(bool(info["loop"]), timing[anim][2], anim)
	assert_true(layout["animations"]["death"]["hold_last"])
	assert_eq(CharacterAnimator.hurt_seconds_from_layout(layout), 0.4)
	assert_eq(LayeredSprite.anim_seconds(layout, "death"), 0.75)
	var animator := CharacterAnimator.new()
	animator.reset(Vector2.ZERO)
	var windup := 0.35
	animator.update(sprite, Vector2.ZERO, false, Vector2.UP, 0, windup)
	assert_eq(sprite.current_anim, "slash")
	assert_eq(sprite.current_dir, "up")
	sprite.advance(windup - 0.001)
	assert_true(sprite.is_playing)
	assert_eq(sprite.current_frame, 5)
	sprite.advance(0.002)
	assert_false(sprite.is_playing)


func test_legacy_animated_fallback_advances_visible_layers_together() -> void:
	var sprite: LayeredSprite = autofree(LayeredSprite.new(LAYOUT_PATH))
	var idle: Dictionary = sprite.layout["animations"]["idle"]
	idle["fallback"].erase("frame")
	var entry := CharacterAppearance.get_appearance(CharacterAppearance.load_json("res://data/appearances.json"), "player_default")
	var textures: Dictionary = {}
	for layer: String in entry["layers"]:
		var imported: Texture2D = load(entry["layers"][layer])
		assert_not_null(imported, layer)
		if imported == null:
			return
		var art := imported.get_image()
		var short_sheet := art.get_region(Rect2i(0, 0, art.get_width(), 21 * 64))
		textures[layer] = ImageTexture.create_from_image(CharacterAppearance.extend_stacked(short_sheet, sprite.layout))
	sprite.set_layer_textures(textures)
	sprite.play("idle", "down")
	sprite.advance(0.51)
	assert_eq(sprite.current_frame, 1)
	for layer: String in textures:
		var layer_sprite := sprite.get_layer_sprite(layer)
		var art: Image = textures[layer].get_image()
		var frame := art.get_region(Rect2i(layer_sprite.region_rect))
		var source := art.get_region(Rect2i(LayeredSprite.region_for(sprite.layout, "walk", "down", 1)))
		assert_false(frame.is_invisible(), layer)
		assert_eq(frame.get_data(), source.get_data(), layer)
		assert_eq(layer_sprite.offset, Vector2(0, -30), layer)


func test_guardian_charge_frames_and_reset_for_each_direction() -> void:
	var directions := {"up": Vector2.UP, "left": Vector2.LEFT, "down": Vector2.DOWN, "right": Vector2.RIGHT}
	for direction: String in directions:
		var sprite: LayeredSprite = autofree(LayeredSprite.new("res://data/sprites/layout_ruin_guardian.json"))
		var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
		sprite.set_layer_textures({"body": ImageTexture.create_from_image(image)})
		var material := ShaderMaterial.new()
		material.shader = load("res://assets/characters/ruin_guardian/windup.gdshader")
		sprite.get_layer_sprite("body").material = material
		var animator := CharacterAnimator.new()
		animator.reset(P)
		for tick: int in [0, 5, 10]:
			animator.update_guardian_windup(sprite, P, directions[direction], tick, 10, 10)
			assert_eq(sprite.current_dir, direction)
			assert_eq(sprite.current_frame, mini(int(float(tick) / 10.0 * 3.0), 2))
			assert_almost_eq(float(material.get_shader_parameter("charge")), 0.35 + 0.65 * float(tick) / 10.0, 0.001)
		animator.update(sprite, P, false, null, 11)
		assert_eq(float(material.get_shader_parameter("charge")), 0.0)
		animator.update_guardian_windup(sprite, P, directions[direction], 12, 22, 10)
		assert_almost_eq(float(material.get_shader_parameter("charge")), 0.35, 0.001)
		animator.update(sprite, P, true, null, 13)
		assert_eq(float(material.get_shader_parameter("charge")), 0.0)
