extends GutTest
## JGT-87: hit feedback (white flash, camera shake, hit spark).

var _registry: DataRegistry = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")


func _hit(key: String) -> Variant:
	return _registry.get_balance("view.hit." + key)


func _world() -> WorldSim:
	var zone := Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")
	return WorldSim.new(zone, _registry)


func _layer(world: WorldSim = null) -> VfxLayer:
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(world, null, _registry)
	return layer


func test_player_damage_updates_both_bars_and_feedback_once_per_event() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0)
	var main: MainView = autofree(MainView.new())
	main.world = world
	main.player = player
	main.registry = _registry
	main.zone_view = autofree(ZoneView.new())
	main.player_marker = autofree(Node2D.new())
	main.camera = autofree(GameCamera.new(_registry))
	main.entity_layer = autofree(EntityLayer.new())
	main.entity_layer.setup_world(world, main.zone_view, _registry, main.player_marker)
	main.hud = autofree(HUD.new())
	main.hud.setup(null, world, player, null, null, _registry)
	var max_hp := player.stats.max_hp
	world.apply_damage(99, player, 10.0)
	main._update_views()
	assert_eq(main.hud.hp_bar_comp.label.text, HUD.format_hp_text(max_hp - 10.0, max_hp))
	assert_almost_eq(main.entity_layer.player_hp_bar.ratio, (max_hp - 10.0) / max_hp, 0.001)
	assert_true(main.player_flash.active)
	assert_eq(main.camera.shake_seed, 1)
	main.player_flash.advance(0.01)
	main._update_views()
	assert_eq(main.camera.shake_seed, 1)
	assert_almost_eq(main.player_flash.elapsed, 0.01, 0.0001)
	world.apply_damage(99, player, 1.0)
	world.apply_damage(99, player, 1.0)
	main._update_views()
	assert_eq(main.camera.shake_seed, 1)
	assert_almost_eq(main.player_flash.elapsed, 0.01, 0.0001)
	for sequence in range(2, 4):
		main.player_flash.advance(main.player_flash.duration_s)
		main.camera.advance_shake(main.camera.shake_duration_s)
		assert_false(main.player_flash.active)
		assert_false(main.camera.shaking)
		var base_color := main.player_marker.modulate
		main._advance_player_hit_feedback()
		assert_true(main.player_flash.active)
		assert_true(main.camera.shaking)
		assert_eq(main.camera.shake_seed, sequence)
		assert_true(main.player_marker.modulate.r > base_color.r)
		var full_color := main.player_marker.modulate
		main.player_flash.advance(main.player_flash.duration_s * 0.5)
		main.camera.advance_shake(main.camera.shake_duration_s * 0.5)
		assert_true(main.player_marker.modulate.r < full_color.r)
		assert_true(main.player_flash.active)
		assert_true(main.camera.shaking)
	main._update_views()
	assert_eq(main.camera.shake_seed, 3)
	main.camera.advance_shake(main.camera.shake_duration_s)
	assert_false(main.camera.shaking)
	assert_true(main.player_flash.active)
	world.apply_damage(99, player, max_hp)
	main._update_views()
	assert_eq(main.hud.hp_bar_comp.label.text, "0/%d" % int(round(max_hp)))
	assert_eq(main.entity_layer.player_hp_bar.ratio, 0.0)
	assert_eq(main.camera.shake_seed, 4)
	assert_false(main.player_flash.active)
	assert_eq(main.player_marker.modulate, Color.WHITE)
	assert_true(main.camera.shaking)
	assert_eq(main.pending_player_hit_shakes, 0)
	main.camera.advance_shake(main.camera.shake_duration_s)
	main._advance_player_hit_feedback()
	assert_false(main.player_flash.active)
	assert_false(main.camera.shaking)


func test_damage_healing_text_stacks_and_clears_for_dead_targets() -> void:
	for tile_px in [32, 64]:
		var zone := Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")
		var world := WorldSim.new(zone, _registry)
		var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
		var enemy := world.spawn("enemy", Vector2i(3, 2), 1.0, 100.0)
		var zone_view := autofree(ZoneView.new())
		zone_view.tile_px = tile_px
		var layer := autofree(EntityLayer.new())
		layer.setup_world(world, zone_view, _registry)
		world.apply_damage(player.id, enemy, 2.0)
		world.apply_damage(enemy.id, player, 8.0)
		world.apply_damage(player.id, enemy, 4.0)
		world.apply_heal(player.id, player, 3.0)
		layer.sync()
		var texts := layer.get_floating_texts()
		assert_eq(texts.size(), 4)
		assert_eq(texts[0].text, "-2")
		assert_eq(texts[2].text, "-4")
		assert_ne(texts[0].position, texts[2].position)
		assert_eq(texts[0].target_id, enemy.id)
		assert_eq(texts[1].text, "-8")
		assert_eq(texts[1].target_id, player.id)
		assert_eq(texts[3].text, "+3")
		assert_true(texts[3].is_healing)
		assert_eq(texts[3].text_color, FloatingText.DEFAULT_HEAL_COLOR)
		_assert_text_labels_do_not_overlap(texts)
		world.apply_damage(player.id, enemy, 1000.0)
		layer.sync()
		texts = layer.get_floating_texts()
		assert_eq(texts.size(), 2)
		for text: FloatingText in texts:
			assert_eq(text.target_id, player.id)
		layer.clear_floating_texts()
		assert_eq(layer.get_floating_texts().size(), 0)


func test_rapid_floating_text_hits_reuse_only_unoccupied_lanes_at_each_scale() -> void:
	for tile_px in [32, 64]:
		var world := _world()
		var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
		var zone_view := autofree(ZoneView.new())
		zone_view.tile_px = tile_px
		var layer := autofree(EntityLayer.new())
		layer.setup_world(world, zone_view, _registry)
		world.apply_damage(99, player, 1.0)
		layer.sync()
		var first := layer.get_floating_texts()[0]
		var first_start := first.start_pos
		first.advance(first.duration_s * 0.2)
		world.apply_damage(99, player, 1.0)
		layer.sync()
		var texts := layer.get_floating_texts()
		assert_eq(texts.size(), 2)
		assert_ne(texts[0].stack_index, texts[1].stack_index)
		_assert_text_labels_do_not_overlap(texts)
		first.advance(first.duration_s)
		world.apply_damage(99, player, 1.0)
		layer.sync()
		texts = layer.get_floating_texts()
		assert_eq(texts.size(), 2)
		assert_eq(texts[1].stack_index, 0)
		assert_eq(texts[1].start_pos, first_start)
		_assert_text_labels_do_not_overlap(texts)


func _assert_text_labels_do_not_overlap(texts: Array[FloatingText]) -> void:
	for first_index in range(texts.size()):
		for second_index in range(first_index + 1, texts.size()):
			var first_bounds := texts[first_index].label_bounds()
			var second_bounds := texts[second_index].label_bounds()
			assert_false(first_bounds.intersects(second_bounds))


func test_stacked_values_clear_player_and_nearby_enemy_bars_throughout_rise() -> void:
	for scale_value in [0.75, 1.0, 1.5]:
		for offset in [-82.0, -52.0, -35.0]:
			var world := _world()
			var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
			var enemy := world.spawn_enemy("ash_stalker", Vector2i(3, 2))
			var zone_view := autofree(ZoneView.new())
			zone_view.tile_px = 32
			var marker := Node2D.new()
			add_child_autofree(marker)
			marker.position = zone_view.entity_to_world(player.pos)
			marker.scale = Vector2.ONE * scale_value
			marker.set_meta("hp_bar_y_offset", offset)
			var layer := EntityLayer.new()
			add_child_autofree(layer)
			layer.setup_world(world, zone_view, _registry, marker)
			var enemy_view := layer.get_entity_view(enemy.id)
			enemy_view.scale = Vector2.ONE * scale_value
			enemy_view.hp_bar_y_offset = offset - 6.0
			for i in range(3):
				world.apply_damage(enemy.id, player, 1.0)
				world.apply_heal(player.id, player, 1.0)
				world.apply_damage(player.id, enemy, 1.0)
			layer.sync()
			var texts := layer.get_floating_texts()
			assert_eq(texts.size(), 9)
			var player_bar := layer.player_hp_bar
			var player_rect := Rect2(-player_bar.width / 2.0 - 1.0, player_bar.y_offset - 1.0, player_bar.width + 2.0, player_bar.height + 2.0)
			var enemy_rect := Rect2(-enemy_view.hp_bar_width / 2.0 - 1.0, enemy_view.hp_bar_y_offset - 1.0, enemy_view.hp_bar_width + 2.0, enemy_view.hp_bar_height + 2.0)
			var to_texts := layer.floating_texts_root.global_transform.affine_inverse()
			var bars: Array[Rect2] = [
				(to_texts * player_bar.global_transform) * player_rect,
				(to_texts * enemy_view.global_transform) * enemy_rect,
			]
			for text: FloatingText in texts:
				for bar: Rect2 in bars:
					assert_false(text.travel_bounds().intersects(bar), "Outlined text travel must clear each nearby bar")
			for step in range(3):
				_assert_text_labels_do_not_overlap(texts)
				for text: FloatingText in texts:
					var outlined := text.label_bounds().grow(3.0)
					for bar: Rect2 in bars:
						assert_false(outlined.intersects(bar), "Outlined text must clear each bar at every sampled position")
					text.advance(text.duration_s * 0.3)


func test_stacked_values_stay_in_viewport_with_simultaneous_and_staggered_hits() -> void:
	for staggered in [false, true]:
		var world := _world()
		var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
		var enemy := world.spawn_enemy("ash_stalker", Vector2i(3, 2))
		var zone_view := autofree(ZoneView.new())
		zone_view.tile_px = 32
		var viewport := SubViewport.new()
		viewport.size = Vector2i(1280, 720)
		add_child_autofree(viewport)
		var player_pos := zone_view.entity_to_world(player.pos)
		viewport.canvas_transform = Transform2D(0.0, Vector2(640, 360) - player_pos)
		var marker := Node2D.new()
		viewport.add_child(marker)
		marker.position = player_pos
		var layer := EntityLayer.new()
		viewport.add_child(layer)
		layer.setup_world(world, zone_view, _registry, marker)
		for i in range(9):
			if staggered:
				for text: FloatingText in layer.get_floating_texts():
					text.advance(0.02)
			world.apply_damage(enemy.id, player, 1.0)
			layer.sync()
		var texts := layer.get_floating_texts()
		assert_eq(texts.size(), 9)
		var visible := viewport.canvas_transform.affine_inverse() * Rect2(Vector2.ZERO, Vector2(viewport.size))
		for step in range(5):
			var bars := layer._health_bar_bounds()
			for first_index in range(texts.size()):
				var first := texts[first_index]
				var bounds := first.travel_bounds()
				assert_true(visible.encloses(bounds), "Outlined text and remaining rise must stay visible")
				for bar: Rect2 in bars:
					assert_false(bounds.intersects(bar), "Text travel must clear nearby bars")
				for second_index in range(first_index + 1, texts.size()):
					assert_false(bounds.intersects(texts[second_index].travel_bounds()), "Text travel must remain separated")
			for text: FloatingText in texts:
				text.advance(0.1)


func test_marker_fallback_receives_the_shared_swing_arc() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var main := autofree(MainView.new())
	main.world = world
	main.player = player
	main.player_marker = autofree(Node2D.new())
	main.zone_view = autofree(ZoneView.new())
	main.entity_layer = autofree(EntityLayer.new())
	main.entity_layer.setup_world(world, main.zone_view, _registry, main.player_marker)
	main.vfx_layer = _layer(world)
	main.entity_layer.visual_event_emitted.connect(main.vfx_layer.handle_event)
	assert_null(main.player_sprite)
	world._events.append({"type": "swing_strike", "entity": player.id, "swing_id": 1, "tick": 1, "facing": "up"})
	main.entity_layer.sync()
	var effects := main.vfx_layer.get_effects()
	assert_eq(effects.size(), 1)
	assert_eq(effects[0].kind, VfxLayer.KIND_SLASH)
	assert_eq(effects[0].params["dir"], Vector2.UP)


func test_player_death_clears_flash_and_pending_damage_feedback() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var main := autofree(MainView.new())
	main.world = world
	main.player = player
	main.zone_view = autofree(ZoneView.new())
	main.player_marker = autofree(Node2D.new())
	main.entity_layer = autofree(EntityLayer.new())
	main.entity_layer.setup_world(world, main.zone_view, _registry, main.player_marker)
	main.player_flash = HitFlash.attach(main.player_marker, main.player_marker, _registry)
	main.player_flash.trigger()
	world.apply_damage(99, player, player.hp)
	main._update_views()
	assert_false(main.player_flash.active)
	assert_eq(main.player_marker.modulate, Color.WHITE)
	assert_eq(main.pending_player_hit_feedback, 0)
	assert_eq(main.pending_player_hit_shakes, 0)
	assert_eq(main.entity_layer.get_floating_texts().size(), 0)


func test_travel_clears_timed_feedback() -> void:
	var world := _world()
	var main := autofree(MainView.new())
	var marker := autofree(Node2D.new())
	main.world = world
	main.player_marker = marker
	main.player_flash = HitFlash.attach(marker, marker, _registry)
	main.player_flash.trigger()
	main.entity_layer = autofree(EntityLayer.new())
	main.entity_layer.setup_world(world, null, _registry, marker)
	main.camera = autofree(GameCamera.new(_registry))
	main.camera.shake()
	var text := FloatingText.new()
	main.entity_layer.floating_texts_root.add_child(text)
	text.setup(5.0, Vector2.ZERO, false, _registry)
	main.vfx_layer = _layer(world)
	main.vfx_layer.spawn_spark(Vector2.ZERO)
	main.pending_player_hit_feedback = 2
	main.pending_player_hit_shakes = 2
	assert_eq(main.entity_layer.get_floating_texts().size(), 1)
	assert_gt(main.vfx_layer.get_effects().size(), 0)
	main._handle_travel({"ok": true, "kind": "gate"})
	assert_eq(main.pending_player_hit_feedback, 0)
	assert_eq(main.pending_player_hit_shakes, 0)
	assert_eq(main.entity_layer.get_floating_texts().size(), 0)
	assert_eq(main.vfx_layer.get_effects().size(), 0)
	assert_false(main.player_flash.active)
	assert_false(main.camera.shaking)
	assert_eq(marker.modulate, Color.WHITE)


func test_gate_travel_drains_pretravel_events_without_visual_feedback() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0)
	var main := autofree(MainView.new())
	var session := GameSession.new(world.zone, _registry)
	var marker := autofree(Node2D.new())
	var zone_view := autofree(ZoneView.new())
	var entity_layer := autofree(EntityLayer.new())
	var camera := autofree(GameCamera.new(_registry))
	var vfx_layer := _layer(world)
	session.world = world
	session.player = player
	session.last_travel = {"ok": true, "kind": "gate"}
	main.session = session
	main.world = world
	main.player = player
	main.registry = _registry
	main.zone_view = zone_view
	main.player_marker = marker
	main.player_flash = HitFlash.attach(marker, marker, _registry)
	main.player_flash.trigger()
	main.camera = camera
	main.entity_layer = entity_layer
	main.entity_layer.setup_world(world, zone_view, _registry, marker)
	main.entity_layer.camera = camera
	main.vfx_layer = vfx_layer
	main.entity_layer.visual_event_emitted.connect(vfx_layer.handle_event)
	var drained_events: Array[Dictionary] = []
	entity_layer.event_emitted.connect(func(event: Dictionary) -> void: drained_events.append(event))
	main.pending_player_hit_feedback = 2
	main.pending_player_hit_shakes = 2
	world._events.append({"type": "damage", "source": 99, "target": player.id, "amount": 2.0, "tick": 1})
	world._events.append({"type": "swing_strike", "entity": player.id, "swing_id": 1, "tick": 1, "facing": "up"})
	world._events.append({"type": "phase_transition_impact"})

	main._update_views()

	assert_eq(drained_events.size(), 3)
	assert_eq(entity_layer.last_events.size(), 3)
	assert_eq(entity_layer.get_floating_texts().size(), 0)
	assert_eq(entity_layer.get_telegraph_views().size(), 0)
	assert_eq(vfx_layer.get_effects().size(), 0)
	assert_eq(camera.shake_seed, 0)
	assert_false(main.player_flash.active)
	assert_eq(main.pending_player_hit_feedback, 0)
	assert_eq(main.pending_player_hit_shakes, 0)


func test_damage_and_movement_preserve_swing_until_death() -> void:
	for lethal in [false, true]:
		var world := _world()
		var player := world.spawn("player", Vector2i(2, 2), 4.0)
		var target := world.spawn("enemy", Vector2i(3, 2), 0.0, 1000.0, Stats.new(1000.0, 0.0, 0.0, 1.0, 1.0, 0.0))
		var design = autofree(load("res://src/view/player_design_sprite.gd").new())
		assert_true(design.setup())
		world.submit(Commands.attack_target(player.id, target.id))
		world.step(world.tick_length)
		var swing_id := player.swing_id
		world.submit(Commands.move_to(player.id, Vector2i(1, 2)))
		world.apply_damage(target.id, player, player.hp if lethal else 1.0)
		design.sync_player(player, world, world.drain_events(), 0.0)
		assert_eq(design.current_anim, "death" if lethal else "attack")
		for tick in range(20):
			world.step(world.tick_length)
			var events := world.drain_events()
			design.sync_player(player, world, events, 0.0)
			for event: Dictionary in events:
				if event.get("type") == "swing_strike":
					assert_false(lethal)
					assert_eq(event.get("swing_id"), swing_id)
			if not lethal and player.swing_phase == "recovering":
				assert_eq(design.current_anim, "recovery")
		if lethal:
			assert_eq(player.swing_target_id, 0)
			assert_eq(target.hp, 1000.0)
			assert_eq(design.current_anim, "death")
		else:
			assert_lt(target.hp, 1000.0)
			assert_eq(design.last_strike_id, swing_id)


# --- flash -----------------------------------------------------------------------------

func test_flash_strength_curve() -> void:
	assert_almost_eq(HitFlash.flash_strength(0.0, 0.2), 1.0, 0.0001, "full at the hit")
	assert_almost_eq(HitFlash.flash_strength(0.1, 0.2), 0.5, 0.0001, "half way")
	assert_eq(HitFlash.flash_strength(0.2, 0.2), 0.0, "zero at the end")
	assert_eq(HitFlash.flash_strength(1.0, 0.2), 0.0, "zero after the end")
	assert_eq(HitFlash.flash_strength(0.0, 0.0), 0.0, "no duration, no flash")
	assert_true(HitFlash.flash_strength(0.05, 0.2) > HitFlash.flash_strength(0.15, 0.2), "fades out")


func test_flash_modulate_brightens_and_keeps_alpha() -> void:
	var base := Color(1.0, 1.0, 1.0, 0.8)
	var tint := Color(3.0, 3.0, 3.0, 1.0)
	assert_eq(HitFlash.flash_modulate(base, tint, 0.0), base, "strength 0 = base")
	var full := HitFlash.flash_modulate(base, tint, 1.0)
	assert_almost_eq(full.r, 3.0, 0.0001)
	assert_almost_eq(full.a, 0.8, 0.0001, "alpha untouched")


func test_flash_config_from_balance() -> void:
	var target := Node2D.new()
	add_child_autofree(target)
	var flash := HitFlash.attach(target, target, _registry)
	assert_almost_eq(flash.duration_s, float(_hit("flash_duration_s")), 0.0001)
	var tint: Array = _hit("flash_tint")
	assert_almost_eq(flash.tint.r, float(tint[0]), 0.0001)


func test_flash_triggers_fades_and_restores_modulate() -> void:
	var target := Node2D.new()
	add_child_autofree(target)
	target.modulate = Color(0.9, 0.8, 0.7, 0.65)
	var base := target.modulate
	var flash := HitFlash.attach(target, target, _registry)
	flash.trigger()
	assert_true(flash.active)
	assert_true(target.modulate.r > 0.9, "brighter while flashing")
	assert_eq(target.modulate.a, base.a, "flash preserves the silhouette alpha")
	flash.advance(flash.duration_s * 0.5)
	assert_almost_eq(flash.strength(), 0.5, 0.0001)
	assert_eq(target.modulate.a, base.a)
	flash.advance(flash.duration_s)
	assert_false(flash.active)
	assert_eq(target.modulate, base, "modulate restored exactly")


func test_flash_disabled_without_balance() -> void:
	var target := Node2D.new()
	add_child_autofree(target)
	var flash := HitFlash.attach(target, target, DataRegistry.new())
	flash.trigger()
	assert_false(flash.active)
	assert_eq(target.modulate, Color.WHITE)


func test_overlapping_flashes_restart_and_restore_original_modulate() -> void:
	var target := Node2D.new()
	add_child_autofree(target)
	var base := Color(0.6, 0.7, 0.8, 0.5)
	target.modulate = base
	var flash := HitFlash.attach(target, target, _registry)
	flash.trigger()
	flash.advance(flash.duration_s * 0.5)
	flash.trigger()
	assert_almost_eq(flash.strength(), 1.0, 0.0001)
	flash.advance(flash.duration_s * 0.5)
	assert_true(flash.active)
	flash.advance(flash.duration_s * 0.5)
	assert_eq(target.modulate, base)
	assert_false(flash.active)


func test_interrupted_flash_restores_target_on_removal() -> void:
	var target := Node2D.new()
	add_child_autofree(target)
	target.modulate = Color(0.6, 0.7, 0.8, 0.5)
	var base := target.modulate
	var flash := HitFlash.attach(target, target, _registry)
	flash.trigger()
	target.remove_child(flash)
	assert_false(flash.active)
	assert_eq(target.modulate, base)
	flash.free()


func test_enemy_view_flashes_on_hurt() -> void:
	var world := _world()
	var enemy := world.spawn("enemy", Vector2i(3, 3), 1.0, 10.0)
	var view := EntityView.new()
	add_child_autofree(view)
	view.setup(enemy, null, _registry)
	assert_not_null(view.flash)
	view.notify_hurt(1, world.tick_length)
	assert_true(view.flash.active, "hurt starts the flash")
	view.flash.advance(view.flash.duration_s + 0.01)
	assert_false(view.flash.active)


# --- shake -----------------------------------------------------------------------------

func test_shake_offset_bounded_and_zero_at_end() -> void:
	var dur := 0.2
	var amp := 5.0
	var moved := false
	for i in range(41):
		var t := dur * float(i) / 40.0
		var off := GameCamera.shake_offset(t, dur, amp, 24.0, 3)
		assert_true(off.length() <= amp + 0.0001, "bounded at t=%f" % t)
		if off.length() > 0.01:
			moved = true
	assert_true(moved, "it actually shakes")
	assert_eq(GameCamera.shake_offset(dur, dur, amp, 24.0, 3), Vector2.ZERO, "zero at end")
	assert_eq(GameCamera.shake_offset(0.05, 0.0, amp, 24.0, 3), Vector2.ZERO, "no duration")
	assert_eq(GameCamera.shake_offset(0.05, dur, amp, 24.0, 3), GameCamera.shake_offset(0.05, dur, amp, 24.0, 3), "deterministic")


func test_camera_shake_restores_offset_exactly() -> void:
	var cam := GameCamera.new(_registry)
	add_child_autofree(cam)
	cam.follow_offset = Vector2(2.0, -3.0)
	var base := cam.offset
	assert_almost_eq(cam.shake_amplitude_px, float(_hit("shake_amplitude_px")), 0.0001)
	cam.shake()
	assert_true(cam.shaking)
	var max_dev := 0.0
	var steps := 0
	while cam.shaking and steps < 1000:
		cam.advance_shake(1.0 / 120.0)
		max_dev = maxf(max_dev, (cam.offset - base).length())
		steps += 1
	assert_false(cam.shaking, "shake ends")
	assert_true(max_dev > 0.0, "offset moved during the shake")
	assert_true(max_dev <= cam.shake_amplitude_px + 0.0001, "bounded by amplitude")
	assert_eq(cam.offset, base, "no drift: offset back to base")


func test_camera_follow_still_works_while_shaking() -> void:
	var cam := GameCamera.new(_registry)
	add_child_autofree(cam)
	cam.shake()
	cam.follow(Vector2(100.0, 50.0))
	assert_eq(cam.position, Vector2(100.0, 50.0))


func test_pinned_camera_does_not_shake() -> void:
	var cam := GameCamera.new(_registry)
	add_child_autofree(cam)
	var base := cam.offset
	cam.pin_to(Vector2(10.0, 10.0))
	cam.shake()
	assert_false(cam.shaking)
	assert_eq(cam.offset, base)
	# Pinning mid-shake stops it and restores the offset.
	cam.pinned = false
	cam.shake()
	cam.advance_shake(0.01)
	cam.pin_to(Vector2(5.0, 5.0))
	assert_false(cam.shaking)
	assert_eq(cam.offset, base)


# --- spark -----------------------------------------------------------------------------

func test_spark_params_from_balance() -> void:
	var cfg := VfxLayer.spark_params(_registry)
	assert_false(cfg.is_empty())
	assert_almost_eq(float(cfg["duration_s"]), float(_hit("spark_duration_s")), 0.0001)
	assert_eq(int(cfg["count"]), int(_hit("spark_count")))
	assert_almost_eq(float(cfg["length_px"]), float(_hit("spark_length_px")), 0.0001)
	assert_almost_eq(float(cfg["width_px"]), float(_hit("spark_width_px")), 0.0001)
	var c: Array = _hit("spark_color")
	assert_almost_eq((cfg["color"] as Color).g, float(c[1]), 0.0001)
	assert_true(VfxLayer.spark_params(DataRegistry.new()).is_empty(), "missing config = no spark")


func test_damage_spawns_spark_that_frees_itself() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var enemy := world.spawn("enemy", Vector2i(3, 2), 1.0, 10.0)
	var layer := _layer(world)
	layer.handle_event({"type": "damage", "source": player.id, "target": enemy.id, "amount": 3.0, "tick": 1})
	var effects := layer.get_effects()
	assert_eq(effects.size(), 1, "basic attack hit sparks (no skill vfx needed)")
	var fx := effects[0]
	assert_eq(fx.kind, VfxLayer.KIND_SPARK)
	assert_eq(fx.position, enemy.pos, "at the target (no zone view = entity units)")
	assert_false(fx.advance(fx.duration_s * 0.5))
	assert_true(fx.advance(fx.duration_s), "expires")
	fx._process(0.0)
	assert_true(fx.is_queued_for_deletion(), "frees itself")


func test_enemy_windup_sparks_only_for_player_inside_locked_area() -> void:
	var world := _world()
	var enemy := world.spawn_enemy("ash_stalker", Vector2i(2, 2))
	var inside := world.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var outside := world.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var cfg := _registry.get_entry("enemies", "ash_stalker")
	var ticks := int(round(float(cfg["windup_s"]) / world.tick_length))
	EnemyAI._start_windup(world, enemy, inside, cfg["attack"], float(cfg["windup_s"]), ticks)
	world.drain_events()
	outside.pos = enemy.pos + Vector2(0.0, 2.0)
	enemy.pos += Vector2(0.0, 4.0)
	for _i in range(ticks):
		world.step(world.tick_length)
	var layer := _layer(world)
	var damage_events := 0
	for event: Dictionary in world.drain_events():
		if event.get("type") == "damage":
			damage_events += 1
			assert_eq(event.get("target"), inside.id)
			layer.handle_event(event)
	assert_eq(damage_events, 1)
	assert_eq(layer.get_effects().size(), 1)
	assert_eq(layer.get_effects()[0].position, inside.pos)
	assert_eq(outside.hp, 100.0)


func test_damage_without_target_draws_nothing() -> void:
	var world := _world()
	var layer := _layer(world)
	layer.handle_event({"type": "damage", "source": 99, "target": 12345, "amount": 1.0, "tick": 1})
	layer.handle_event({"type": "damage", "tick": 1})
	layer.handle_event({"type": "swing_strike"})
	layer.handle_event({"type": "swing_strike", "entity": 12345, "swing_id": 1, "facing": "right"})
	assert_eq(layer.get_effects().size(), 0)
	var bare := _layer(null)
	bare.handle_event({"type": "damage", "source": 1, "target": 2, "tick": 1})
	bare.handle_event({"type": "swing_strike", "entity": 1, "swing_id": 1, "facing": "right"})
	assert_eq(bare.get_effects().size(), 0)
