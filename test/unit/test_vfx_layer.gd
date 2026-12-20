extends GutTest

var _registry: DataRegistry = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")


func _layer(world: WorldSim = null) -> VfxLayer:
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(world, null, _registry)
	return layer


func _world() -> WorldSim:
	var zone := Zone.load_files("res://data/zones/floor1/test_small.map", "res://data/zones/floor1/test_small.json")
	return WorldSim.new(zone, _registry)


func test_vfx_id_lookup_from_skill_id() -> void:
	for s_id: String in _registry.ids("skills"):
		var expected := str(_registry.get_entry("skills", s_id).get("vfx", ""))
		assert_eq(VfxLayer.vfx_id_for_skill(_registry, s_id), expected, "skill '%s'" % s_id)
	assert_eq(VfxLayer.vfx_id_for_skill(_registry, "no_such_skill"), "")
	assert_eq(VfxLayer.vfx_id_for_skill(null, "ember_lance"), "")


func test_vfx_def_reads_data() -> void:
	var expected_durations := {
		"vfx_crescent_sweep": 0.25,
		"vfx_ember_lance": 0.2,
		"vfx_mending_gale": 0.5,
		"vfx_shadow_step": 0.15,
		"vfx_piercing_point": 0.2,
		"vfx_guarding_cut": 0.2,
		"vfx_measured_thrust": 0.22,
		"vfx_close_arc": 0.2,
		"vfx_turning_blade": 0.25,
	}
	for v_id: String in _registry.ids("vfx"):
		var raw := _registry.get_entry("vfx", v_id)
		var def := VfxLayer.vfx_def(_registry, v_id)
		assert_false(def.is_empty(), "vfx '%s' should be drawable" % v_id)
		assert_eq(def["kind"], str(raw["kind"]))
		assert_eq(def["art"], str(raw["art"]))
		assert_almost_eq(float(def["duration_s"]), float(raw["duration_s"]), 0.0001)
		var c: Array = raw["color"]
		assert_almost_eq((def["color"] as Color).a, float(c[3]), 0.0001)
		var accent: Array = raw["accent_color"]
		assert_almost_eq((def["accent_color"] as Color).a, float(accent[3]), 0.0001)
		assert_almost_eq(float(def["duration_s"]), float(expected_durations[v_id]), 0.0001)


func test_unknown_or_bad_vfx_gives_nothing() -> void:
	assert_true(VfxLayer.vfx_def(_registry, "vfx_missing").is_empty())
	assert_true(VfxLayer.vfx_def(_registry, "").is_empty())
	var reg := DataRegistry.new()
	reg._tables["vfx"] = {
		"bad_kind": {"kind": "sparkles", "color": [1, 1, 1, 1], "duration_s": 0.2},
		"no_dur": {"kind": "line", "color": [1, 1, 1, 1], "duration_s": 0.0},
		"no_art": {"kind": "line", "color": [1, 1, 1, 1], "duration_s": 0.2},
	}
	assert_true(VfxLayer.vfx_def(reg, "bad_kind").is_empty())
	assert_true(VfxLayer.vfx_def(reg, "no_dur").is_empty())
	assert_eq(VfxLayer.vfx_def(reg, "no_art")["art"], "")


func test_shape_params_come_from_skill_data() -> void:
	var lance := _registry.get_entry("skills", "ember_lance")
	var line := VfxLayer.shape_params(_registry, "ember_lance", VfxLayer.KIND_LINE)
	assert_almost_eq(float(line["length"]), float(lance["range"]), 0.0001)
	assert_almost_eq(float(line["width"]), float(lance["width"]), 0.0001)
	assert_almost_eq(float(line["length"]), 5.0, 0.0001)
	assert_almost_eq(float(line["width"]), 1.0, 0.0001)

	var sweep := _registry.get_entry("skills", "crescent_sweep")
	var cone := VfxLayer.shape_params(_registry, "crescent_sweep", VfxLayer.KIND_CONE)
	assert_almost_eq(float(cone["range"]), float(sweep["range"]), 0.0001)
	assert_almost_eq(float(cone["angle_deg"]), float(sweep["angle_deg"]), 0.0001)
	assert_almost_eq(float(cone["range"]), 3.0, 0.0001)
	assert_almost_eq(float(cone["angle_deg"]), 90.0, 0.0001)

	var gale := _registry.get_entry("skills", "mending_gale")
	var circle := VfxLayer.shape_params(_registry, "mending_gale", VfxLayer.KIND_CIRCLE)
	assert_almost_eq(float(circle["radius"]), float(gale["radius"]), 0.0001)
	assert_almost_eq(float(circle["radius"]), 2.5, 0.0001)
	var piercing := VfxLayer.shape_params(_registry, "piercing_point", VfxLayer.KIND_LINE)
	assert_almost_eq(float(piercing["length"]), 3.5, 0.0001)
	assert_almost_eq(float(piercing["width"]), 0.6, 0.0001)
	var guard := VfxLayer.shape_params(_registry, "guarding_cut", VfxLayer.KIND_CONE)
	assert_almost_eq(float(guard["range"]), 2.0, 0.0001)
	assert_almost_eq(float(guard["angle_deg"]), 70.0, 0.0001)
	var measured := VfxLayer.shape_params(_registry, "measured_thrust", VfxLayer.KIND_LINE)
	assert_almost_eq(float(measured["length"]), 4.5, 0.0001)
	assert_almost_eq(float(measured["width"]), 0.5, 0.0001)
	var close := VfxLayer.shape_params(_registry, "close_arc", VfxLayer.KIND_CONE)
	assert_almost_eq(float(close["range"]), 1.7, 0.0001)
	assert_almost_eq(float(close["angle_deg"]), 140.0, 0.0001)
	var turning := VfxLayer.shape_params(_registry, "turning_blade", VfxLayer.KIND_CIRCLE)
	assert_almost_eq(float(turning["radius"]), 1.5, 0.0001)
	assert_almost_eq(float(turning["range"]), 0.0, 0.0001)

	assert_true(VfxLayer.shape_params(_registry, "shadow_step", VfxLayer.KIND_LINE).is_empty())
	assert_true(VfxLayer.shape_params(_registry, "no_such_skill", VfxLayer.KIND_CONE).is_empty())


func test_fade_alpha_by_elapsed() -> void:
	assert_almost_eq(VfxLayer.fade_alpha(0.0, 0.5), 1.0, 0.0001)
	assert_almost_eq(VfxLayer.fade_alpha(0.25, 0.5), 0.5, 0.0001)
	assert_almost_eq(VfxLayer.fade_alpha(0.5, 0.5), 0.0, 0.0001)
	assert_almost_eq(VfxLayer.fade_alpha(2.0, 0.5), 0.0, 0.0001)
	assert_almost_eq(VfxLayer.fade_alpha(0.1, 0.0), 0.0, 0.0001)


func test_style_values_come_from_balance() -> void:
	assert_eq(int(VfxLayer.style_value(_registry, "trail_ghost_count")), int(_registry.get_balance("view.vfx.trail_ghost_count")))
	assert_eq(int(VfxLayer.style_value(null, "z_index")), int(VfxLayer.DEFAULTS["z_index"]))


func test_ember_lance_accents_follow_line_extension() -> void:
	var fx := VfxLayer.VfxEffect.new()
	fx.duration_s = 1.0
	fx.params = {"dir": Vector2.RIGHT, "length": 100.0, "width": 10.0}
	var extend_share := float(VfxLayer.style_value(_registry, "line_extend_share"))
	var progress_samples: Array[float] = [
		0.0, extend_share * 0.25, extend_share * 0.5, extend_share * 0.999,
		extend_share, extend_share * 1.001, 1.0,
	]
	var shares: Array[float] = [0.24, 0.5, 0.76]
	for sample: float in progress_samples:
		fx.elapsed = sample
		var expected_reach := 100.0 * minf(sample / extend_share, 1.0)
		var segments: Array[PackedVector2Array] = fx._ember_accent_segments()
		if expected_reach <= 0.0:
			assert_true(segments.is_empty())
			continue
		assert_eq(segments.size(), 4)
		assert_almost_eq(segments[0][0].x, expected_reach * 0.08, 0.001)
		assert_almost_eq(segments[0][1].x, expected_reach * 0.92, 0.001)
		for i in range(shares.size()):
			var segment := segments[i + 1]
			assert_almost_eq(segment[0].x, expected_reach * shares[i], 0.001)
			assert_almost_eq(segment[1].x, expected_reach * shares[i], 0.001)
			assert_almost_eq(segment[0].y, -2.2, 0.001)
			assert_almost_eq(segment[1].y, 2.2, 0.001)
		for segment: PackedVector2Array in segments:
			assert_lte(segment[0].x, expected_reach)
			assert_lte(segment[1].x, expected_reach)


func test_unknown_vfx_spawns_no_node() -> void:
	var layer := _layer()
	assert_null(layer.spawn_effect("vfx_missing", Vector2.ZERO, {}))
	layer.handle_event({"type": "skill_cast", "source": 1, "skill": "no_such_skill", "slot": "Q", "tick": 0})
	assert_eq(layer.get_child_count(), 0)


func test_spawned_effect_expires_and_frees() -> void:
	var layer := _layer()
	var fx := layer.spawn_effect("vfx_mending_gale", Vector2.ZERO, {"radius": 10.0})
	assert_not_null(fx)
	assert_eq(fx.duration_s, float(_registry.get_entry("vfx", "vfx_mending_gale")["duration_s"]))
	assert_false(fx.advance(fx.duration_s * 0.5))
	fx._process(fx.duration_s)
	assert_true(fx.is_queued_for_deletion(), "expired effect should free itself")
	await get_tree().process_frame
	assert_false(is_instance_valid(fx))
	assert_eq(layer.get_child_count(), 0)


func test_skill_cast_events_spawn_matching_effects() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var enemy := world.spawn("enemy", Vector2i(4, 2), 1.0, 10.0)
	assert_not_null(player)
	assert_not_null(enemy)
	var layer := _layer(world)
	layer.handle_event({"type": "skill_cast", "source": player.id, "skill": "ember_lance", "slot": "Q", "tick": 1})
	layer.handle_event({"type": "skill_cast", "source": player.id, "skill": "crescent_sweep", "slot": "W", "tick": 2})
	layer.handle_event({"type": "skill_cast", "source": player.id, "skill": "mending_gale", "slot": "R", "tick": 3})
	var kinds: Array[String] = []
	for fx: VfxLayer.VfxEffect in layer.get_effects():
		kinds.append(fx.kind)
	assert_eq(kinds, [VfxLayer.KIND_LINE, VfxLayer.KIND_CONE, VfxLayer.KIND_CIRCLE] as Array[String])
	var lance: VfxLayer.VfxEffect = layer.get_effects()[0]
	assert_almost_eq((lance.params["dir"] as Vector2).x, 1.0, 0.001, "lance aims at the nearest foe")
	var skill_ids: Array[String] = ["piercing_point", "guarding_cut", "measured_thrust", "close_arc", "turning_blade"]
	for i in range(skill_ids.size()):
		var skill_id := skill_ids[i]
		layer.handle_event({"type": "skill_cast", "source": player.id, "skill": skill_id, "aim": Vector2.RIGHT, "tick": 4 + i})
	player.skills["E"] = "shadow_step"
	layer.handle_event({"type": "dash", "entity": player.id, "from": player.pos, "to": player.pos + Vector2.RIGHT * 3.0})
	var art: Array[String] = []
	for fx: VfxLayer.VfxEffect in layer.get_effects():
		art.append(fx.art)
	assert_eq(art, [
		"ember_lance", "crescent_sweep", "mending_gale", "piercing_point", "guarding_cut",
		"measured_thrust", "close_arc", "turning_blade", "shadow_step",
	] as Array[String])


func test_damage_in_cast_tick_aims_the_effect() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	world.spawn("enemy", Vector2i(4, 2), 1.0, 10.0)
	var hit := world.spawn("enemy", Vector2i(2, 4), 1.0, 10.0)
	var layer := _layer(world)
	layer.handle_event({"type": "skill_cast", "source": player.id, "skill": "ember_lance", "slot": "Q", "tick": 5})
	layer.handle_event({"type": "damage", "source": player.id, "target": hit.id, "amount": 3.0, "tick": 5})
	var fx: VfxLayer.VfxEffect = layer.get_effects()[0]
	assert_almost_eq((fx.params["dir"] as Vector2).y, 1.0, 0.001)


func test_swing_strikes_draw_one_directional_arc_per_swing_id() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var layer := _layer(world)
	var facings: Array[String] = ["up", "down", "left", "right"]
	var directions := {1: Vector2.UP, 2: Vector2.DOWN, 3: Vector2.LEFT, 4: Vector2.RIGHT}
	for swing_id in range(1, 5):
		var event := {
			"type": "swing_strike", "entity": player.id, "swing_id": swing_id,
			"tick": swing_id, "facing": facings[swing_id - 1], "hit": false,
		}
		layer.handle_event(event)
		layer.handle_event(event.duplicate())
	var arcs: Array[VfxLayer.VfxEffect] = []
	for fx: VfxLayer.VfxEffect in layer.get_effects():
		if fx.kind == VfxLayer.KIND_SLASH:
			arcs.append(fx)
	assert_eq(arcs.size(), 4)
	for fx: VfxLayer.VfxEffect in arcs:
		assert_eq(fx.params["dir"], directions[fx.swing_id])
		assert_almost_eq(fx.duration_s, VfxLayer.STRIKE_DURATION_S, 0.0001)


func test_rapid_swing_hits_share_one_cluster_and_clear_on_death() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var enemy := world.spawn("enemy", Vector2i(3, 2), 1.0, 100.0)
	var layer := _layer(world)
	for swing_id in [1, 2]:
		var tick := int(swing_id)
		var strike := {
			"type": "swing_strike", "entity": player.id, "swing_id": swing_id,
			"target": enemy.id, "tick": tick, "facing": "right", "hit": true,
		}
		layer.handle_event(strike)
		layer.handle_event(strike.duplicate())
		var damage := {"type": "damage", "source": player.id, "target": enemy.id, "tick": tick, "amount": 3.0}
		layer.handle_event(damage)
		layer.handle_event(damage.duplicate())
	var arcs: Array[VfxLayer.VfxEffect] = []
	var sparks: Array[VfxLayer.VfxEffect] = []
	for fx: VfxLayer.VfxEffect in layer.get_effects():
		if fx.kind == VfxLayer.KIND_SLASH:
			arcs.append(fx)
		elif fx.kind == VfxLayer.KIND_SPARK:
			sparks.append(fx)
	assert_eq(arcs.size(), 2)
	assert_eq(sparks.size(), 2)
	assert_ne(arcs[0].position, arcs[1].position)
	assert_ne(sparks[0].position, sparks[1].position)
	layer.handle_event({"type": "death", "target": enemy.id, "tick": 3})
	assert_eq(layer.get_effects().size(), 0)
	layer.clear()
	assert_eq(layer.get_effects().size(), 0)


func test_swing_arc_pixel_scale_and_expiration_match_tile_scale() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var zone_32 := autofree(ZoneView.new())
	zone_32.tile_px = 32
	var layer_32 := VfxLayer.new()
	add_child_autofree(layer_32)
	layer_32.setup(world, zone_32, _registry)
	var event := {"type": "swing_strike", "entity": player.id, "swing_id": 1, "facing": "right", "tick": 1}
	layer_32.handle_event(event)
	var arc_32 := layer_32.get_effects()[0]
	var spark_32 := layer_32.spawn_spark(Vector2.ZERO)
	var zone_64 := autofree(ZoneView.new())
	zone_64.tile_px = 64
	var layer_64 := VfxLayer.new()
	add_child_autofree(layer_64)
	layer_64.setup(world, zone_64, _registry)
	event["swing_id"] = 2
	layer_64.handle_event(event)
	var arc_64 := layer_64.get_effects()[0]
	var spark_64 := layer_64.spawn_spark(Vector2.ZERO)
	assert_almost_eq(float(arc_32.params["pixel_scale"]), 1.0, 0.0001)
	assert_almost_eq(float(arc_64.params["pixel_scale"]), 2.0, 0.0001)
	assert_almost_eq(float(spark_32.params["pixel_scale"]), 1.0, 0.0001)
	assert_almost_eq(float(spark_64.params["pixel_scale"]), 2.0, 0.0001)
	assert_almost_eq(arc_64.duration_s, arc_32.duration_s, 0.0001)
	assert_true(arc_64.advance(arc_64.duration_s))
	assert_eq(VfxLayer.fade_alpha(arc_64.elapsed, arc_64.duration_s), 0.0)
	arc_64._process(0.0)
	assert_true(arc_64.is_queued_for_deletion())


func test_phase_transition_impact_spawns_an_expanding_ring() -> void:
	var world := _world()
	var enemy := world.spawn("enemy", Vector2i(4, 2), 1.0, 10.0)
	var layer := _layer(world)
	layer.handle_event({
		"type": "phase_transition_impact",
		"source": enemy.id,
		"origin": enemy.pos,
		"radius": 4.0,
		"tick": 1,
	})
	var effects := layer.get_effects()
	assert_eq(effects.size(), 1, "the impact draws one ring")
	assert_eq(effects[0].kind, VfxLayer.KIND_CIRCLE)
	assert_eq(effects[0].art, "transition_impact")
	assert_eq(effects[0].position, enemy.pos)
	assert_almost_eq(float(effects[0].params["radius"]), 4.0, 0.001, "ring radius follows the event (tiles -> px)")
	assert_true(bool(effects[0].params["fixed_radius"]))
	assert_almost_eq(effects[0].duration_s, float(VfxLayer.transition_impact_params(_registry)["duration_s"]), 0.001)
	assert_almost_eq(float(effects[0].params["ring_start_scale"]), 1.0, 0.001)
	assert_false(effects[0].advance(effects[0].duration_s * 0.5))
	assert_almost_eq(effects[0].progress(), 0.5, 0.001)
	assert_true(effects[0].advance(effects[0].duration_s * 0.5))
	layer.handle_event({"type": "phase_transition_impact", "origin": "bad", "radius": 4.0})
	assert_eq(layer.get_effects().size(), 1, "malformed impacts draw nothing")
	layer.clear()
	assert_eq(layer.get_effects().size(), 0)


func test_transition_impact_uses_zone_pixel_scale() -> void:
	var zone_view := ZoneView.new()
	autofree(zone_view)
	zone_view.setup(_registry)
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(_world(), zone_view, _registry)
	var event: Dictionary = {"type": "phase_transition_impact", "origin": Vector2(3.5, 2.5), "radius": 4.0}
	layer.handle_event(event)
	var effects: Array[VfxLayer.VfxEffect] = layer.get_effects()
	assert_eq(effects.size(), 1)
	assert_eq(effects[0].position, zone_view.entity_to_world(event["origin"]))
	assert_almost_eq(float(effects[0].params["radius"]), 4.0 * zone_view.tile_px, 0.001)


func test_dash_event_spawns_trail() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var layer := _layer(world)
	layer.handle_event({"type": "dash", "entity": player.id, "from": Vector2(2, 2), "to": Vector2(5, 2), "duration_ticks": 5, "tick": 0})
	var effects := layer.get_effects()
	assert_eq(effects.size(), 1)
	assert_eq(effects[0].kind, VfxLayer.KIND_TRAIL)
	assert_eq(effects[0].params["to"], Vector2(3, 0))
	assert_eq(effects[0].art, "shadow_step")
	assert_eq(effects[0].source_id, player.id)
	assert_eq(effects[0].texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	layer.handle_event({"type": "dash", "entity": player.id, "from": "bad", "to": null})
	assert_eq(layer.get_effects().size(), 1, "malformed dash draws nothing")


func test_skill_effect_palette_and_lifetime_are_subtle() -> void:
	var ids: Array[String] = [
		"vfx_crescent_sweep", "vfx_ember_lance", "vfx_mending_gale", "vfx_shadow_step",
		"vfx_piercing_point", "vfx_guarding_cut", "vfx_measured_thrust", "vfx_close_arc", "vfx_turning_blade",
	]
	var layer := _layer()
	for id: String in ids:
		var fx := layer.spawn_effect(id, Vector2.ZERO, {})
		assert_gt(fx.color.a, 0.0)
		assert_lte(fx.color.a, 0.56)
		assert_gt(fx.duration_s, 0.0)
		assert_lte(fx.duration_s, 0.5)
		assert_false(fx.advance(fx.duration_s * 0.5))
		assert_almost_eq(VfxLayer.fade_alpha(fx.elapsed, fx.duration_s), 0.5, 0.001)
		fx._process(fx.duration_s * 0.5 + 0.001)
		assert_true(fx.is_queued_for_deletion())
	assert_eq(layer.get_effects().size(), 0)
	assert_almost_eq(float(VfxLayer.vfx_def(_registry, ids[2])["duration_s"]), 0.5, 0.001)
	var sweep: Color = VfxLayer.vfx_def(_registry, ids[0])["color"]
	var lance: Color = VfxLayer.vfx_def(_registry, ids[1])["color"]
	var heal: Color = VfxLayer.vfx_def(_registry, ids[2])["color"]
	var dash: Color = VfxLayer.vfx_def(_registry, ids[3])["color"]
	assert_gt(sweep.r, sweep.b)
	assert_gt(lance.r, lance.b)
	assert_gt(heal.g, heal.r)
	assert_gt(heal.g, heal.b)
	assert_gt(dash.b, dash.r)
	assert_gt(dash.r, dash.g)
	assert_eq(VfxLayer.vfx_def(_registry, ids[4])["art"], "piercing_point")
	assert_eq(VfxLayer.vfx_def(_registry, ids[5])["art"], "guarding_cut")
	assert_eq(VfxLayer.vfx_def(_registry, ids[6])["art"], "measured_thrust")
	assert_eq(VfxLayer.vfx_def(_registry, ids[7])["art"], "close_arc")
	assert_eq(VfxLayer.vfx_def(_registry, ids[8])["art"], "turning_blade")
	var heal_color: Color = VfxLayer.vfx_def(_registry, ids[2])["color"]
	var guard_color: Color = VfxLayer.vfx_def(_registry, ids[5])["color"]
	assert_ne(heal_color, guard_color, "friendly healing stays distinct from the guard strike")
	assert_lt(float(VfxLayer.style_value(_registry, "fill_alpha_ratio")), 0.5)


func test_skill_effect_geometry_uses_world_positions_and_pixel_scale() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var target := world.spawn("enemy", Vector2i(4, 2), 1.0, 10.0)
	var zone_view := ZoneView.new()
	autofree(zone_view)
	zone_view.setup(_registry)
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(world, zone_view, _registry)
	var events: Array[Dictionary] = [
		{"type": "skill_cast", "source": player.id, "skill": "ember_lance", "tick": 1},
		{"type": "skill_cast", "source": player.id, "skill": "crescent_sweep", "tick": 2},
		{"type": "skill_cast", "source": player.id, "skill": "mending_gale", "tick": 3},
		{"type": "heal", "source": player.id, "target": target.id, "tick": 3},
		{"type": "dash", "entity": player.id, "from": Vector2(2.5, 2.5), "to": Vector2(4.5, 2.5)},
	]
	for event: Dictionary in events:
		layer.handle_event(event)
	var effects: Array[VfxLayer.VfxEffect] = layer.get_effects()
	assert_eq(effects.size(), 5)
	var scale_px := float(zone_view.tile_px)
	var lance := VfxLayer.shape_params(_registry, "ember_lance", VfxLayer.KIND_LINE)
	var sweep := VfxLayer.shape_params(_registry, "crescent_sweep", VfxLayer.KIND_CONE)
	var heal := VfxLayer.shape_params(_registry, "mending_gale", VfxLayer.KIND_CIRCLE)
	assert_eq(effects[0].position, zone_view.entity_to_world(player.pos))
	assert_eq(effects[0].params["dir"], Vector2.RIGHT)
	assert_almost_eq(float(effects[0].params["length"]), float(lance["length"]) * scale_px, 0.001)
	assert_almost_eq(float(effects[0].params["width"]), float(lance["width"]) * scale_px, 0.001)
	assert_eq(effects[1].params["dir"], Vector2.RIGHT)
	assert_almost_eq(float(effects[1].params["range"]), float(sweep["range"]) * scale_px, 0.001)
	assert_almost_eq(float(effects[1].params["angle_deg"]), float(sweep["angle_deg"]), 0.001)
	assert_eq(effects[2].position, zone_view.entity_to_world(player.pos))
	assert_eq(effects[3].position, zone_view.entity_to_world(target.pos))
	assert_almost_eq(float(effects[3].params["radius"]), float(heal["radius"]) * scale_px, 0.001)
	assert_eq(effects[4].position, zone_view.entity_to_world(events[4]["from"]))
	assert_eq(effects[4].params["to"], Vector2(2.0 * scale_px, 0.0))
	layer.clear()
	assert_eq(layer.get_effects().size(), 0)
	await get_tree().process_frame
	assert_eq(layer.get_child_count(), 0)


func test_piercing_point_footprint_is_full_size_at_cast_resolution() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var layer := _layer(world)
	layer.handle_event({"type": "skill_cast", "source": player.id, "skill": "piercing_point", "aim": Vector2.UP, "tick": 5})
	var fx: VfxLayer.VfxEffect = layer.get_effects()[0]
	assert_true(fx.params["rectangular"])
	var skill := _registry.get_entry("skills", "piercing_point")
	var half_width := float(skill["width"]) * 0.5
	var length := float(skill["range"])
	var expected := PackedVector2Array([Vector2(half_width, 0), Vector2(half_width, -length), Vector2(-half_width, -length), Vector2(-half_width, 0)])
	assert_eq(fx.line_footprint(), expected)
	fx.advance(fx.duration_s * 0.2)
	assert_eq(fx.line_footprint(), expected)


func test_close_arc_effect_matches_cast_cone() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var layer := _layer(world)
	layer.handle_event({"type": "skill_cast", "source": player.id, "skill": "close_arc", "aim": Vector2.UP, "tick": 5})
	var fx: VfxLayer.VfxEffect = layer.get_effects()[0]
	var skill := _registry.get_entry("skills", "close_arc")
	assert_eq(fx.params["dir"], Vector2.UP)
	assert_almost_eq(float(fx.params["range"]), float(skill["range"]), 0.001)
	assert_eq(float(fx.params["angle_deg"]), float(skill["angle_deg"]))
	assert_eq(fx.art, "close_arc")


func test_all_effect_geometry_centers_and_directions_match_skill_data() -> void:
	var world := _world()
	var player := world.spawn("player", Vector2i(2, 2), 4.0, 100.0)
	var zone_view := ZoneView.new()
	autofree(zone_view)
	zone_view.setup(_registry)
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(world, zone_view, _registry)
	var skill_ids: Array[String] = ["piercing_point", "guarding_cut", "measured_thrust", "close_arc", "turning_blade"]
	var directions: Array[Vector2] = [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.RIGHT]
	for i in range(skill_ids.size()):
		layer.handle_event({
			"type": "skill_cast",
			"source": player.id,
			"skill": skill_ids[i],
			"aim": directions[i],
			"tick": i + 1,
		})
	var effects := layer.get_effects()
	assert_eq(effects.size(), skill_ids.size())
	var scale_px := float(zone_view.tile_px)
	var piercing := _registry.get_entry("skills", "piercing_point")
	assert_eq(effects[0].position, zone_view.entity_to_world(player.pos))
	assert_eq(effects[0].params["dir"], Vector2.UP)
	assert_almost_eq(float(effects[0].params["length"]), float(piercing["range"]) * scale_px, 0.001)
	assert_almost_eq(float(effects[0].params["width"]), float(piercing["width"]) * scale_px, 0.001)
	assert_true(bool(effects[0].params["rectangular"]))
	var guarding := _registry.get_entry("skills", "guarding_cut")
	assert_eq(effects[1].params["dir"], Vector2.LEFT)
	assert_almost_eq(float(effects[1].params["range"]), float(guarding["range"]) * scale_px, 0.001)
	assert_almost_eq(float(effects[1].params["angle_deg"]), float(guarding["angle_deg"]), 0.001)
	var measured := _registry.get_entry("skills", "measured_thrust")
	assert_eq(effects[2].params["dir"], Vector2.RIGHT)
	assert_almost_eq(float(effects[2].params["length"]), float(measured["range"]) * scale_px, 0.001)
	assert_almost_eq(float(effects[2].params["width"]), float(measured["width"]) * scale_px, 0.001)
	assert_true(bool(effects[2].params["rectangular"]))
	var close := _registry.get_entry("skills", "close_arc")
	assert_eq(effects[3].params["dir"], Vector2.DOWN)
	assert_almost_eq(float(effects[3].params["range"]), float(close["range"]) * scale_px, 0.001)
	assert_almost_eq(float(effects[3].params["angle_deg"]), float(close["angle_deg"]), 0.001)
	var turning := _registry.get_entry("skills", "turning_blade")
	assert_eq(effects[4].position, zone_view.entity_to_world(player.pos))
	assert_almost_eq(float(effects[4].params["radius"]), float(turning["radius"]) * scale_px, 0.001)
	assert_true(bool(effects[4].params["fixed_radius"]))
	for fx: VfxLayer.VfxEffect in effects:
		assert_eq(fx.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)


func test_missing_transition_impact_data_spawns_nothing() -> void:
	var layer := VfxLayer.new()
	add_child_autofree(layer)
	layer.setup(null, null, DataRegistry.new())
	layer.handle_event({"type": "phase_transition_impact", "origin": Vector2.ZERO, "radius": 4.0})
	assert_eq(layer.get_effects().size(), 0)
