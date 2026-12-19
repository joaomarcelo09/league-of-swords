extends GutTest

const MAP_PATH := "res://data/zones/floor1/test_arena.map"
const JSON_PATH := "res://data/zones/floor1/test_arena.json"
const DATA_DIR := "res://data"
const CAPTURE_SIZE := Vector2(1280, 720)

class MeadowCapture extends "res://src/view/debug/bog_slime_capture.gd":
	var capture_tick: int = 0

	func _capture_tick() -> int:
		return capture_tick

var _registry: DataRegistry = null
var _zone: Zone = null
var _zone_view: ZoneView = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(MAP_PATH, JSON_PATH)
	_zone_view = ZoneView.new()
	_zone_view.setup(_registry)
	_zone_view.build(_zone)
	autofree(_zone_view)


func test_layer_creates_view_for_spawned_enemy_and_removes_it_after_death() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	assert_not_null(enemy)

	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)

	assert_true(layer.has_entity_view(enemy.id), "Layer must create an EntityView for spawned enemy")
	var view := layer.get_entity_view(enemy.id)
	assert_not_null(view)
	assert_eq(view.entity_id, enemy.id)
	assert_false(layer.has_entity_view(player.id), "Player should use player marker, not EntityView")

	# Kill the enemy
	session.world.apply_damage(player.id, enemy, 9999.0)
	assert_true(enemy.dead)

	layer.sync()
	# JGT-74: a sprite enemy lingers to play its death animation;
	# the hexagon fallback is removed at once.
	var guard := 0
	while layer.has_entity_view(enemy.id) and guard < 1000:
		assert_true(view.has_sprite(), "Only sprite enemies may linger after death")
		session.step(session.world.tick_length)
		layer.sync()
		guard += 1
	assert_false(layer.has_entity_view(enemy.id), "Layer must remove EntityView after entity death")
	assert_true(view.is_queued_for_deletion(), "Removed view should be queued for deletion")


func test_regular_enemy_defeats_keep_views_until_their_death_duration() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy_types: Array[String] = ["ash_stalker", "bog_slime", "cinder_bat"]
	var enemies: Array[Entity] = []
	for enemy_type: String in enemy_types:
		enemies.append(session.world.spawn_enemy(enemy_type, Vector2i(4, 10)))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup(session, _zone_view, _registry)
	for enemy: Entity in enemies:
		session.world.apply_damage(player.id, enemy, 99999.0)
	layer.sync()
	var death_targets: Array[int] = []
	for event: Dictionary in layer.last_events:
		if event.get("type", "") == "death":
			death_targets.append(int(event.get("target", 0)))
	for enemy: Entity in enemies:
		var view := layer.get_entity_view(enemy.id)
		assert_true(death_targets.has(enemy.id), enemy.enemy_type_id)
		assert_true(enemy.dead, enemy.enemy_type_id)
		assert_not_null(session.world.get_entity(enemy.id), enemy.enemy_type_id)
		assert_not_null(view, enemy.enemy_type_id)
		assert_true(view.has_sprite(), enemy.enemy_type_id)
		assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH, enemy.enemy_type_id)
		assert_false(view.is_hp_bar_visible(), enemy.enemy_type_id)
		var linger := CharacterAnimator.hurt_ticks_for(view.death_seconds(), session.world.tick_length)
		assert_gt(linger, 0, enemy.enemy_type_id)
		assert_eq(int(layer.dying_until_tick[enemy.id]), session.world.tick_count + linger)
	var max_linger := 0
	for enemy: Entity in enemies:
		max_linger = maxi(max_linger, int(layer.dying_until_tick[enemy.id]) - session.world.tick_count)
	for step: int in range(max_linger):
		session.step(session.world.tick_length)
		layer.sync()
		for enemy: Entity in enemies:
			if step + 1 < max_linger:
				assert_true(layer.has_entity_view(enemy.id), enemy.enemy_type_id)
	for enemy: Entity in enemies:
		assert_false(layer.has_entity_view(enemy.id), enemy.enemy_type_id)


func test_hp_bar_ratio_matches_hp_over_max_hp_after_damage() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))

	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)

	var view := layer.get_entity_view(enemy.id)
	assert_not_null(view)
	assert_almost_eq(view.get_hp_ratio(), 1.0, 0.001)

	var max_hp := enemy.stats.max_hp
	var damage := max_hp * 0.4
	session.world.apply_damage(player.id, enemy, damage)

	layer.sync()
	var expected_ratio := (max_hp - damage) / max_hp
	assert_almost_eq(view.get_hp_ratio(), expected_ratio, 0.001)
	assert_almost_eq(view.hp_ratio, expected_ratio, 0.001)


func test_enemy_hit_flash_restores_on_death_and_respawn() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var enemy := sim.spawn_enemy("ash_stalker", Vector2i(4, 10))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var view := layer.get_entity_view(enemy.id)
	var base := view.flash.target.modulate
	sim.apply_damage(0, enemy, 1.0)
	layer.sync()
	assert_true(view.flash.active)
	assert_gt(view.flash.target.modulate.r, base.r)
	view.flash.advance(view.flash.duration_s * 0.5)
	sim.apply_damage(0, enemy, 1.0)
	layer.sync()
	assert_almost_eq(view.flash.elapsed, 0.0, 0.0001)
	sim.apply_damage(0, enemy, 9999.0)
	layer.sync()
	assert_true(enemy.dead)
	assert_false(view.flash.active)
	assert_eq(view.flash.target.modulate, base)
	view.notify_hurt(sim.tick_count, sim.tick_length)
	assert_false(view.flash.active)
	var respawn := sim.spawn_enemy("ash_stalker", Vector2i(4, 10))
	layer.sync()
	var respawn_view := layer.get_entity_view(respawn.id)
	assert_false(respawn_view.flash.active)
	assert_eq(respawn_view.flash.target.modulate, base)
	sim.apply_damage(0, respawn, 1.0)
	layer.sync()
	assert_true(respawn_view.flash.active)
	respawn_view.flash.advance(respawn_view.flash.duration_s)
	assert_eq(respawn_view.flash.target.modulate, base)


func test_telegraph_start_event_creates_telegraph_view_progress_0_to_1_and_frees() -> void:
	var session := GameSession.new(_zone, _registry)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)

	# Record telegraph_start event
	var duration: float = 0.5
	var event: Dictionary = {
		"type": "telegraph_start",
		"tick": 0,
		"source": 2,
		"shape": "cone",
		"duration": duration,
		"duration_s": duration,
		"duration_ticks": 10,
		"origin": Vector2(4.5, 10.5),
		"dir": Vector2(0.0, -1.0),
		"range": 2.5,
		"angle_deg": 90.0
	}
	session.world.record_event(event)

	layer.sync()
	var telegraphs := layer.get_telegraph_views()
	assert_eq(telegraphs.size(), 1, "Layer must create a TelegraphView on telegraph_start event")

	var tele: TelegraphView = telegraphs[0]
	assert_almost_eq(tele.progress, 0.0, 0.001)
	assert_false(tele.is_queued_for_deletion())

	# Advance 50%
	session.world.step(session.world.tick_length * 5.0)
	layer.sync()
	assert_almost_eq(tele.progress, 0.5, 0.01)
	assert_false(tele.is_queued_for_deletion())

	# Advance remaining 50% -> reaches 1.0 and frees
	session.world.step(session.world.tick_length * 5.0)
	layer.sync()
	assert_almost_eq(tele.progress, 1.0, 0.01)
	assert_true(tele.is_queued_for_deletion(), "TelegraphView must queue_free after duration elapsed")


func test_overlapping_telegraphs_keep_independent_geometry_and_end_ticks() -> void:
	var session := GameSession.new(_zone, _registry)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var origin := Vector2(4.5, 10.5)
	session.world.record_event({
		"type": "telegraph_start",
		"tick": 0,
		"source": 10,
		"shape": "cone",
		"duration_s": 0.4,
		"duration_ticks": 4,
		"origin": origin,
		"dir": Vector2.RIGHT,
		"range": 3.0,
		"angle_deg": 90.0,
	})
	session.world.record_event({
		"type": "telegraph_start",
		"tick": 0,
		"source": 11,
		"shape": "line",
		"duration_s": 0.8,
		"duration_ticks": 8,
		"origin": origin,
		"dir": Vector2.RIGHT,
		"range": 2.0,
		"width": 1.5,
	})
	layer.sync()

	var telegraphs := layer.get_telegraph_views()
	assert_eq(telegraphs.size(), 2, "overlapping warnings each retain a view")
	var cone: TelegraphView = telegraphs[0]
	var line: TelegraphView = telegraphs[1]
	assert_eq(cone.origin, origin)
	assert_eq(cone.range_val, 3.0)
	assert_eq(cone.angle_deg, 90.0)
	assert_eq(line.origin, origin)
	assert_eq(line.range_val, 2.0)
	assert_eq(line.width_val, 1.5)

	session.world.step(session.world.tick_length * 3.0)
	layer.sync()
	assert_eq(cone.charge_stage(), 2)
	assert_eq(line.charge_stage(), 1)
	assert_almost_eq(cone.progress, 0.75, 0.001)
	assert_almost_eq(line.progress, 0.375, 0.001)

	session.world.step(session.world.tick_length)
	layer.sync()
	assert_true(cone.is_queued_for_deletion(), "the shorter warning ends at its own tick")
	assert_false(line.is_queued_for_deletion(), "the overlapping warning remains until its end tick")
	assert_almost_eq(line.progress, 0.5, 0.001)


func test_telegraph_view_line_and_circle_shapes() -> void:
	var line_tele := TelegraphView.new()
	autofree(line_tele)
	line_tele.setup({
		"shape": "line",
		"origin": Vector2(1.0, 1.0),
		"dir": Vector2.RIGHT,
		"range": 3.0,
		"width": 1.0,
		"duration_s": 0.4
	}, 32, _registry, 0.1)
	assert_eq(line_tele.shape_type, "line")
	line_tele.sync_tick(2)
	assert_almost_eq(line_tele.progress, 0.5, 0.01)

	var circle_tele := TelegraphView.new()
	autofree(circle_tele)
	circle_tele.setup({
		"shape": "circle",
		"origin": Vector2(1.0, 1.0),
		"dir": Vector2.RIGHT,
		"range": 2.0,
		"radius": 1.5,
		"duration_s": 0.4
	}, 32, _registry, 0.1)
	assert_eq(circle_tele.shape_type, "circle")
	circle_tele.sync_tick(4)
	assert_almost_eq(circle_tele.progress, 1.0, 0.01)
	assert_true(circle_tele.is_queued_for_deletion())


func test_telegraph_boundaries_follow_event_geometry_and_ticks() -> void:
	var events: Array[Dictionary] = [
		{"shape": "cone", "origin": Vector2(2, 3), "dir": Vector2.RIGHT, "range": 3.0, "angle_deg": 90.0},
		{"shape": "line", "origin": Vector2(2, 3), "dir": Vector2.UP, "range": 3.0, "width": 2.0},
		{"shape": "circle", "origin": Vector2(2, 3), "dir": Vector2(4, 0), "range": 3.0, "radius": 1.5},
	]
	for event: Dictionary in events:
		event["tick"] = 10
		event["duration_ticks"] = 4
		var tele: TelegraphView = autofree(TelegraphView.new())
		tele.setup(event, 32, _registry, 0.1)
		assert_eq(tele.position, Vector2(64, 96))
		if tele.shape_type == "cone":
			var points: PackedVector2Array = tele.cone_points(tele.range_val * 32.0)
			assert_eq(points[0], Vector2.ZERO)
			assert_almost_eq(points[1].length(), 96.0, 0.001)
			assert_almost_eq(points[1].angle(), -PI / 4.0, 0.001)
			assert_almost_eq(points[points.size() - 1].angle(), PI / 4.0, 0.001)
		elif tele.shape_type == "line":
			var points: PackedVector2Array = tele.line_points(tele.range_val * 32.0)
			assert_eq(points, PackedVector2Array([Vector2(-32, 0), Vector2(32, 0), Vector2(32, -96), Vector2(-32, -96)]))
		else:
			assert_eq(tele.get_circle_center_px(), Vector2(96, 0))
			assert_eq(tele.circle_radius_px(), 48.0)
		tele.sync_tick(12)
		assert_eq(tele.progress, 0.5)
		assert_false(tele.is_queued_for_deletion())
		tele.sync_tick(14)
		assert_eq(tele.progress, 1.0)
		assert_true(tele.is_queued_for_deletion())


func test_telegraph_charge_stages_do_not_change_the_locked_shape_geometry() -> void:
	var tele: TelegraphView = autofree(TelegraphView.new())
	tele.setup({
		"shape": "line",
		"tick": 10,
		"duration_ticks": 10,
		"origin": Vector2(3.5, 4.5),
		"dir": Vector2.UP,
		"range": 3.25,
		"width": 1.25,
	}, 32, _registry, 0.1)
	var locked_points := tele.line_points(tele.range_val * 32.0)

	assert_eq(tele.charge_stage(), 0)
	assert_eq(tele.charge_cluster_size_px(), 2.0)
	assert_eq(tele.charge_cluster_spacing_px(), 24.0)
	assert_eq(tele.line_points(tele.range_val * 32.0), locked_points)
	tele.sync_tick(14)
	assert_eq(tele.charge_stage(), 1)
	assert_eq(tele.charge_cluster_size_px(), 3.0)
	assert_eq(tele.charge_cluster_spacing_px(), 21.0)
	assert_eq(tele.line_points(tele.range_val * 32.0), locked_points)
	tele.sync_tick(17)
	assert_eq(tele.charge_stage(), 2)
	assert_eq(tele.charge_cluster_size_px(), 4.0)
	assert_eq(tele.charge_cluster_spacing_px(), 18.0)
	assert_eq(tele.line_points(tele.range_val * 32.0), locked_points)
	assert_false(tele.is_queued_for_deletion())
	tele.sync_tick(20)
	assert_true(tele.is_queued_for_deletion())


func test_narrow_cardinal_line_charge_clusters_stay_inside_the_attack() -> void:
	var bat_attack: Dictionary = _registry.get_entry("enemies", "cinder_bat")["attack"]
	assert_eq(bat_attack["shape"], "line")
	assert_almost_eq(float(bat_attack["width"]), 0.6, 0.001)
	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		var tele: TelegraphView = autofree(TelegraphView.new())
		tele.setup({
			"shape": bat_attack["shape"],
			"dir": direction,
			"range": bat_attack["range"],
			"width": bat_attack["width"],
		}, 32, _registry, 0.1)
		var stage_counts: Array[int] = []
		for preview_progress: float in [0.2, 0.5, 0.95]:
			tele.progress = preview_progress
			var length_px := tele.range_val * float(tele.tile_px) * tele.progress
			var points := tele.line_points(length_px)
			var samples := tele._charge_cluster_samples(points)
			assert_gt(samples.size(), 0, "line charge remains visible for %s at progress %.2f" % [direction, preview_progress])
			stage_counts.append(samples.size())
			var direction_unit := direction.normalized()
			var perpendicular := Vector2(-direction_unit.y, direction_unit.x)
			var clearance := tele.charge_cluster_size_px() / 2.0 + 1.0
			for sample: Vector2 in samples:
				assert_gte(sample.dot(direction_unit) - clearance, 0.0)
				assert_lte(sample.dot(direction_unit) + clearance, length_px)
				assert_lte(absf(sample.dot(perpendicular)) + clearance, tele.width_val * float(tele.tile_px) / 2.0)
		assert_gt(stage_counts[2], stage_counts[1], "final charge adds clustered pixels along the narrow line")


func test_normal_telegraph_rendering_colors_keep_fill_translucent() -> void:
	var tele: TelegraphView = autofree(TelegraphView.new())
	var event: Dictionary = {"shape": "circle", "radius": 1.0}
	tele.setup(event, 32, _registry)
	assert_eq(tele.telegraph_color, TelegraphView.DEFAULT_TELEGRAPH_COLOR)
	assert_eq(tele.telegraph_fill_color, TelegraphView.DEFAULT_TELEGRAPH_FILL_COLOR)
	assert_eq(tele.telegraph_line_color, TelegraphView.DEFAULT_TELEGRAPH_LINE_COLOR)
	assert_lt(tele.telegraph_color.a + tele.telegraph_fill_color.a, 0.5)
	assert_gt(tele.telegraph_line_color.r, tele.telegraph_line_color.g * 2.0)
	assert_gt(TelegraphView.TELEGRAPH_EDGE_COLOR.a, 0.9)
	assert_lt(TelegraphView.TELEGRAPH_EDGE_COLOR.r, 0.2)
	assert_gt(TelegraphView.TELEGRAPH_EDGE_WIDTH, tele.telegraph_line_width)


func test_transition_telegraph_uses_its_palette_without_balance_data() -> void:
	var tele: TelegraphView = autofree(TelegraphView.new())
	tele.setup({"shape": "circle", "radius": 1.0, "transition": true}, 32)
	assert_eq(tele.telegraph_color, TelegraphView.DEFAULT_TRANSITION_TELEGRAPH_COLOR)
	assert_eq(tele.telegraph_fill_color, TelegraphView.DEFAULT_TRANSITION_TELEGRAPH_FILL_COLOR)
	assert_eq(tele.telegraph_line_color, TelegraphView.DEFAULT_TRANSITION_TELEGRAPH_LINE_COLOR)
	assert_eq(tele.telegraph_line_width, TelegraphView.DEFAULT_TRANSITION_LINE_WIDTH)


func test_telegraph_follows_batched_simulation_ticks_through_activation() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var enemy := sim.spawn_enemy("ash_stalker", Vector2i(2, 2))
	var player := sim.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var cfg := _registry.get_entry("enemies", "ash_stalker")
	var ticks := 8
	EnemyAI._start_windup(sim, enemy, player, cfg["attack"], ticks * sim.tick_length, ticks)
	sim.step(sim.tick_length * 2.0)
	layer.sync()
	var tele := layer.get_telegraph_views()[0]
	assert_almost_eq(tele.progress, 0.25, 0.001)

	var before_stall := sim.tick_count
	sim.step(MainView.clamp_frame_dt(10.0, sim.tick_length * 2.0))
	layer.sync()
	assert_eq(sim.tick_count, before_stall + 2)
	assert_almost_eq(tele.progress, 0.5, 0.001)
	assert_false(tele.is_queued_for_deletion())
	assert_eq(player.hp, 100.0)

	sim.step(sim.tick_length * 3.0)
	layer.sync()
	assert_almost_eq(tele.progress, 0.875, 0.001)
	assert_false(tele.is_queued_for_deletion())
	assert_eq(player.hp, 100.0)
	sim.step(sim.tick_length)
	layer.sync()
	assert_true(tele.is_queued_for_deletion())
	assert_lt(player.hp, 100.0)


func test_guardian_windup_tracks_telegraph_until_impact() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var guardian := sim.spawn_enemy("ruin_guardian", Vector2i(2, 2))
	var player := sim.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var view := layer.get_entity_view(guardian.id)
	var cfg: Dictionary = _registry.get_entry("enemies", "ruin_guardian")
	var ticks := int(round(float(cfg["windup_s"]) / sim.tick_length))
	var attack: Dictionary = cfg["attack"]
	EnemyAI._start_windup(sim, guardian, player, attack, float(cfg["windup_s"]), ticks)
	layer.sync()
	var telegraphs: Array[TelegraphView] = layer.get_telegraph_views()
	var telegraph: TelegraphView = telegraphs[0]
	var material := view.sprite.get_layer_sprite("body").material as ShaderMaterial
	assert_eq(view.sprite.current_anim, "windup")
	assert_eq(view.sprite.current_frame, 0)
	assert_almost_eq(telegraph.progress, 0.0, 0.001)
	var early_charge: float = material.get_shader_parameter("charge")
	assert_almost_eq(early_charge, 0.35, 0.001)

	var midpoint := floori(float(ticks) / 2.0)
	sim.step(sim.tick_length * float(midpoint))
	layer.sync()
	assert_eq(guardian.state, "windup")
	assert_almost_eq(float(material.get_shader_parameter("charge")), 0.35 + 0.65 * float(midpoint) / float(ticks), 0.001)
	assert_almost_eq(telegraph.progress, float(midpoint) / float(ticks), 0.001)

	sim.step(sim.tick_length * float(ticks - 1 - midpoint))
	layer.sync()
	assert_eq(guardian.state, "windup")
	assert_eq(view.sprite.current_frame, 2)
	assert_gt(float(material.get_shader_parameter("charge")), early_charge)
	assert_almost_eq(float(material.get_shader_parameter("charge")), 0.35 + 0.65 * float(ticks - 1) / float(ticks), 0.001)
	assert_almost_eq(telegraph.progress, float(ticks - 1) / float(ticks), 0.001)
	assert_eq(player.hp, 100.0)

	sim.step(sim.tick_length)
	layer.sync()
	assert_eq(guardian.state, "active")
	assert_eq(view.sprite.current_anim, "slash")
	assert_eq(view.sprite.current_dir, "right")
	assert_gt(view.sprite.speed_scale, 0.0)
	assert_eq(float(material.get_shader_parameter("charge")), 0.0)
	assert_true(telegraph.is_queued_for_deletion())
	assert_lt(player.hp, 100.0)
	layer.sync()
	assert_eq(view.sprite.current_anim, "slash")
	assert_eq(view.sprite.current_dir, "right")


func test_guardian_windup_clears_on_interruption_and_death() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var guardian := sim.spawn_enemy("ruin_guardian", Vector2i(2, 2))
	var player := sim.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var view := layer.get_entity_view(guardian.id)
	var cfg: Dictionary = _registry.get_entry("enemies", "ruin_guardian")
	var ticks := int(round(float(cfg["windup_s"]) / sim.tick_length))
	var attack: Dictionary = cfg["attack"]
	EnemyAI._start_windup(sim, guardian, player, attack, float(cfg["windup_s"]), ticks)
	layer.sync()
	var material := view.sprite.get_layer_sprite("body").material as ShaderMaterial
	assert_eq(view.sprite.current_anim, "windup")
	sim.apply_damage(player.id, guardian, 1.0)
	sim.submit(Commands.move_to(guardian.id, Vector2i(2, 6)))
	sim.step(sim.tick_length)
	layer.sync()
	assert_eq(guardian.state, "idle")
	assert_gt(view.animator.hurt_ticks_left(sim.tick_count), 0)
	assert_ne(view.sprite.current_anim, "windup")
	assert_eq(float(material.get_shader_parameter("charge")), 0.0)
	layer.sync()
	assert_ne(view.sprite.current_anim, "slash")

	guardian.command = null
	EnemyAI._start_windup(sim, guardian, player, attack, float(cfg["windup_s"]), ticks)
	layer.sync()
	assert_eq(view.sprite.current_anim, "windup")
	assert_almost_eq(float(material.get_shader_parameter("charge")), 0.35, 0.001)
	sim.apply_damage(player.id, guardian, 9999.0)
	layer.sync()
	assert_true(guardian.dead)
	assert_eq(view.sprite.current_anim, "death")
	assert_eq(float(material.get_shader_parameter("charge")), 0.0)
	layer.sync()
	assert_eq(view.sprite.current_anim, "death")


func test_guardian_attack_starts_when_windup_and_impact_are_batched() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var guardian := sim.spawn_enemy("ruin_guardian", Vector2i(2, 2))
	var player := sim.spawn("player", Vector2i(1, 2), 0.0, 100.0)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var view := layer.get_entity_view(guardian.id)
	var cfg: Dictionary = _registry.get_entry("enemies", "ruin_guardian")
	var ticks := int(round(float(cfg["windup_s"]) / sim.tick_length))
	var attack: Dictionary = cfg["attack"]
	EnemyAI._start_windup(sim, guardian, player, attack, float(cfg["windup_s"]), ticks)
	sim.step(sim.tick_length * float(ticks))
	layer.sync()
	assert_eq(guardian.state, "active")
	assert_eq(view.sprite.current_anim, "slash")
	assert_eq(view.sprite.current_dir, "left")
	assert_lt(player.hp, 100.0)


func test_guardian_slash_starts_and_continues_when_hurt_overlaps_impact() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var guardian := sim.spawn_enemy("ruin_guardian", Vector2i(2, 2))
	var player := sim.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var view := layer.get_entity_view(guardian.id)
	var cfg: Dictionary = _registry.get_entry("enemies", "ruin_guardian")
	var ticks := int(round(float(cfg["windup_s"]) / sim.tick_length))
	var attack: Dictionary = cfg["attack"]
	EnemyAI._start_windup(sim, guardian, player, attack, float(cfg["windup_s"]), ticks)
	layer.sync()
	sim.step(sim.tick_length * float(ticks - 1))
	sim.apply_damage(player.id, guardian, 1.0)
	layer.sync()
	assert_eq(view.sprite.current_anim, "windup")
	assert_gt(view.animator.hurt_ticks_left(sim.tick_count), 0)
	sim.step(sim.tick_length)
	layer.sync()
	var material := view.sprite.get_layer_sprite("body").material as ShaderMaterial
	assert_eq(guardian.state, "active")
	assert_gt(view.animator.hurt_ticks_left(sim.tick_count), 0)
	assert_eq(view.sprite.current_anim, "slash")
	assert_eq(view.sprite.current_dir, "right")
	assert_eq(float(material.get_shader_parameter("charge")), 0.0)
	assert_lt(player.hp, 100.0)
	layer.sync()
	assert_eq(view.sprite.current_anim, "slash")
	assert_eq(float(material.get_shader_parameter("charge")), 0.0)
	sim.apply_damage(player.id, guardian, 9999.0)
	layer.sync()
	assert_true(guardian.dead)
	assert_eq(view.sprite.current_anim, "death")
	assert_eq(float(material.get_shader_parameter("charge")), 0.0)


func test_telegraph_consumed_after_activation_is_immediately_removed() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var enemy := sim.spawn_enemy("ash_stalker", Vector2i(2, 2))
	var player := sim.spawn("player", Vector2i(3, 2), 0.0, 100.0)
	var cfg := _registry.get_entry("enemies", "ash_stalker")
	EnemyAI._start_windup(sim, enemy, player, cfg["attack"], 3.0 * sim.tick_length, 3)
	sim.step(sim.tick_length * 3.0)
	layer.sync()
	var tele := layer.get_telegraph_views()[0]
	assert_true(tele.is_queued_for_deletion())
	assert_eq(tele.progress, 1.0)
	assert_lt(player.hp, 100.0)


func test_transition_circle_telegraph_grows_from_origin_with_balance_colors() -> void:
	var tele := TelegraphView.new()
	autofree(tele)
	tele.setup({
		"shape": "circle",
		"origin": Vector2(5.0, 6.0),
		"dir": Vector2.RIGHT,
		"range": 4.0,
		"radius": 4.0,
		"duration_s": 2.0,
		"phase": 2,
		"transition": true,
	}, 32, _registry, 0.1)

	assert_true(tele.transition, "the scream telegraph is flagged as a transition")
	assert_eq(tele.position, Vector2(160.0, 192.0))
	assert_almost_eq(tele.circle_radius_px(), 128.0, 0.001)
	assert_eq(tele.get_circle_center_px(), Vector2.ZERO, "a transition circle is centred on the origin")
	assert_almost_eq(tele.current_circle_radius_px(), 0.0, 0.001, "it starts empty")
	assert_eq(tele.telegraph_fill_color, EntityView.parse_color(_registry.get_balance("view.transition_telegraph_fill_color"), Color.WHITE), "stronger tint comes from balance")
	assert_ne(tele.telegraph_fill_color, TelegraphView.DEFAULT_TELEGRAPH_FILL_COLOR, "distinct from a normal telegraph")

	tele.sync_tick(10)
	assert_almost_eq(tele.progress, 0.5, 0.01)
	assert_almost_eq(tele.current_circle_radius_px(), 4.0 * 32.0 * 0.5, 0.01, "the fill reaches half the radius at half time")
	assert_false(tele.is_queued_for_deletion())

	tele.sync_tick(20)
	assert_almost_eq(tele.current_circle_radius_px(), 4.0 * 32.0, 0.01, "full radius at impact")
	assert_true(tele.is_queued_for_deletion())


func test_transition_telegraph_clears_when_scream_is_interrupted() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var boss := sim.spawn_enemy("thornback_warden", Vector2i(4, 10))
	var cfg := _registry.get_entry("enemies", "thornback_warden")
	EnemyAI._start_scream(sim, boss, cfg)
	layer.sync()
	var tele: TelegraphView = layer.get_telegraph_views()[0]
	assert_false(tele.is_queued_for_deletion())
	assert_eq(tele.source_id, boss.id)
	assert_true(tele.transition)
	assert_eq(tele.get_circle_center_px(), Vector2.ZERO, "the scream charge stays on the caster")
	boss.state = "chase"
	layer.sync()
	assert_true(tele.is_queued_for_deletion())


func test_phase_transition_impact_shakes_the_camera() -> void:
	var session := GameSession.new(_zone, _registry)
	session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var cam := GameCamera.new(_registry)
	add_child_autofree(cam)
	layer.camera = cam

	session.world.record_event({
		"type": "phase_transition_impact",
		"tick": session.world.tick_count,
		"source": enemy.id,
		"origin": enemy.pos,
		"radius": 4.0,
	})
	layer.sync()

	assert_true(cam.shaking, "the scream impact shakes the camera")


func test_telegraph_circle_center_and_edge_points_match_skill_system() -> void:
	var tile_px: int = 32
	var origin := Vector2(10.0, 10.0)

	# 1. Circle with dir length < range
	var dir_short := Vector2(2.0, 0.0)
	var circle_event_short_dir: Dictionary = {
		"shape": "circle",
		"origin": origin,
		"dir": dir_short,
		"range": 5.0,
		"radius": 1.5,
		"duration_s": 0.5,
	}
	var tele_short := TelegraphView.new()
	autofree(tele_short)
	tele_short.setup(circle_event_short_dir, tile_px, _registry)

	var center_px_short := tele_short.get_circle_center_px()
	var expected_offset_short := Vector2(2.0, 0.0)
	assert_eq(center_px_short, expected_offset_short * float(tile_px), "Short dir: center_px should be dir * tile_px")

	var world_center_short := origin + (center_px_short / float(tile_px))
	assert_true(SkillSystem.in_shape(circle_event_short_dir, origin, dir_short, world_center_short), "World center should be inside SkillSystem.in_shape")
	# Sample inside and outside
	var inside_short := world_center_short + Vector2(1.0, 0.0)
	var outside_short := world_center_short + Vector2(2.0, 0.0)
	assert_true(SkillSystem.in_shape(circle_event_short_dir, origin, dir_short, inside_short))
	assert_false(SkillSystem.in_shape(circle_event_short_dir, origin, dir_short, outside_short))

	# 2. Circle with dir length > range (clamped)
	var dir_long := Vector2(6.0, 0.0)
	var circle_event_long_dir: Dictionary = {
		"shape": "circle",
		"origin": origin,
		"dir": dir_long,
		"range": 4.0,
		"radius": 1.0,
		"duration_s": 0.5,
	}
	var tele_long := TelegraphView.new()
	autofree(tele_long)
	tele_long.setup(circle_event_long_dir, tile_px, _registry)

	var center_px_long := tele_long.get_circle_center_px()
	var expected_offset_long := Vector2(4.0, 0.0)
	assert_eq(center_px_long, expected_offset_long * float(tile_px), "Long dir: center_px should be clamped to range * tile_px")

	var world_center_long := origin + (center_px_long / float(tile_px))
	assert_true(SkillSystem.in_shape(circle_event_long_dir, origin, dir_long, world_center_long), "Clamped world center should be inside SkillSystem.in_shape")
	# Unclamped target (origin + dir = (16, 10)) should NOT be inside circle (since center is at (14, 10) and radius is 1.0)
	var unclamped_target := origin + dir_long
	assert_false(SkillSystem.in_shape(circle_event_long_dir, origin, dir_long, unclamped_target), "Unclamped point should not be in shape when dir > range")

	# 3. Circle with zero dir
	var dir_zero := Vector2.ZERO
	var circle_event_zero_dir: Dictionary = {
		"shape": "circle",
		"origin": origin,
		"dir": dir_zero,
		"range": 3.0,
		"radius": 1.5,
		"duration_s": 0.5,
	}
	var tele_zero := TelegraphView.new()
	autofree(tele_zero)
	tele_zero.setup(circle_event_zero_dir, tile_px, _registry)

	var center_px_zero := tele_zero.get_circle_center_px()
	assert_eq(center_px_zero, Vector2.ZERO, "Zero dir: center_px should be ZERO")
	var world_center_zero := origin + (center_px_zero / float(tile_px))
	assert_true(SkillSystem.in_shape(circle_event_zero_dir, origin, dir_zero, world_center_zero), "Center at origin should be inside SkillSystem.in_shape for zero dir")

	# 4. Circle with range <= 0
	var dir_zero_range := Vector2(3.0, 2.0)
	var circle_event_zero_range: Dictionary = {
		"shape": "circle",
		"origin": origin,
		"dir": dir_zero_range,
		"range": 0.0,
		"radius": 2.0,
		"duration_s": 0.5,
	}
	var tele_zero_range := TelegraphView.new()
	autofree(tele_zero_range)
	tele_zero_range.setup(circle_event_zero_range, tile_px, _registry)
	assert_eq(tele_zero_range.get_circle_center_px(), Vector2.ZERO, "Range <= 0: center_px should be ZERO")

	# 5. Line edge sample points against SkillSystem.in_shape
	var dir_line := Vector2.RIGHT
	var line_event: Dictionary = {
		"shape": "line",
		"origin": origin,
		"dir": dir_line,
		"range": 4.0,
		"width": 2.0,
		"duration_s": 0.5,
	}
	# Along centerline inside range
	assert_true(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(2.0, 0.0)))
	# Near lateral edges (+- width / 2.0 = 1.0)
	assert_true(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(2.0, 0.95)))
	assert_true(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(2.0, -0.95)))
	# Outside lateral edge
	assert_false(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(2.0, 1.05)))
	assert_false(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(2.0, -1.05)))
	# Past max length and behind origin
	assert_false(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(4.1, 0.0)))
	assert_false(SkillSystem.in_shape(line_event, origin, dir_line, origin + Vector2(-0.5, 0.0)))

	# 6. Cone edge sample points against SkillSystem.in_shape
	var dir_cone := Vector2.RIGHT
	var cone_event: Dictionary = {
		"shape": "cone",
		"origin": origin,
		"dir": dir_cone,
		"range": 4.0,
		"angle_deg": 60.0,
		"duration_s": 0.5,
	}
	# Along center line
	assert_true(SkillSystem.in_shape(cone_event, origin, dir_cone, origin + Vector2(2.0, 0.0)))
	# Inside cone angle (half angle is 30 deg; test 25 deg at length 3.0)
	var inside_cone_pt := origin + Vector2(cos(deg_to_rad(25.0)), sin(deg_to_rad(25.0))) * 3.0
	assert_true(SkillSystem.in_shape(cone_event, origin, dir_cone, inside_cone_pt))
	# Outside cone angle (test 35 deg at length 3.0)
	var outside_cone_pt := origin + Vector2(cos(deg_to_rad(35.0)), sin(deg_to_rad(35.0))) * 3.0
	assert_false(SkillSystem.in_shape(cone_event, origin, dir_cone, outside_cone_pt))
	# Past max cone range
	assert_false(SkillSystem.in_shape(cone_event, origin, dir_cone, origin + Vector2(4.2, 0.0)))
	# Behind origin
	assert_false(SkillSystem.in_shape(cone_event, origin, dir_cone, origin + Vector2(-1.0, 0.0)))


func test_damage_event_creates_floating_text_with_amount() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))

	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)

	# Apply damage which emits "damage" event
	var damage_amount := 23.5
	session.world.apply_damage(player.id, enemy, damage_amount)

	layer.sync()
	var texts := layer.get_floating_texts()
	assert_eq(texts.size(), 1, "Layer must create FloatingText on damage event")

	var ft: FloatingText = texts[0]
	assert_almost_eq(ft.amount, damage_amount, 0.001)
	assert_eq(ft.text, "-23.5")
	assert_false(ft.is_player_damage)

	# Test rising and fading
	var start_y := ft.position.y
	ft.advance(ft.duration_s * 0.5)
	assert_lt(ft.position.y, start_y, "Floating text must rise over time")
	assert_almost_eq(ft.modulate.a, 0.5, 0.02, "Floating text alpha must fade over time")

	ft.advance(ft.duration_s * 0.5)
	assert_true(ft.is_queued_for_deletion(), "Floating text must queue_free after duration elapsed")


func test_player_taken_damage_floating_text_different_colour() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))

	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)

	# Damage player
	session.world.apply_damage(enemy.id, player, 15.0)
	layer.sync()

	var texts := layer.get_floating_texts()
	assert_eq(texts.size(), 1)
	var player_ft: FloatingText = texts[0]
	assert_true(player_ft.is_player_damage)

	# Damage enemy
	session.world.apply_damage(player.id, enemy, 10.0)
	layer.sync()

	texts = layer.get_floating_texts()
	assert_eq(texts.size(), 2)
	var enemy_ft: FloatingText = texts[1]
	assert_false(enemy_ft.is_player_damage)

	assert_ne(player_ft.text_color, enemy_ft.text_color, "Player-taken damage and enemy-taken damage must have different colours")


func test_event_emitted_signal_and_last_events() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))

	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)

	watch_signals(layer)

	session.world.apply_damage(player.id, enemy, 10.0)
	layer.sync()

	assert_signal_emitted(layer, "event_emitted")
	assert_gt(layer.last_events.size(), 0)
	assert_eq(layer.last_events[0].get("type"), "damage")


func test_player_marker_hp_bar_update() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))

	var marker := Node2D.new()
	autofree(marker)

	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry, marker)

	assert_not_null(layer.player_hp_bar)
	assert_almost_eq(layer.player_hp_bar.ratio, 1.0, 0.001)

	session.world.apply_damage(enemy.id, player, 30.0)
	layer.sync()

	assert_almost_eq(layer.player_hp_bar.ratio, 0.7, 0.001)


func test_entity_view_missing_balance_keys_push_warnings() -> void:
	var empty_reg: DataRegistry = autofree(DataRegistry.new())
	var view: EntityView = autofree(EntityView.new())
	view.setup(null, null, empty_reg)
	# Missing 9 keys: enemy_size, enemy_color, enemy_outline_color, hp_bar_width, hp_bar_height,
	# hp_bar_y_offset, hp_bar_bg_color, hp_bar_fill_color, hp_bar_border_color
	assert_push_warning_count(9, "EntityView should push 9 warnings for missing balance keys")


func test_telegraph_view_missing_balance_keys_push_warnings() -> void:
	var empty_reg: DataRegistry = autofree(DataRegistry.new())
	var tele: TelegraphView = autofree(TelegraphView.new())
	tele.setup({}, 32, empty_reg)
	# Missing 3 keys: telegraph_color, telegraph_fill_color, telegraph_line_color
	assert_push_warning_count(3, "TelegraphView should push 3 warnings for missing balance keys")


func test_floating_text_missing_balance_keys_push_warnings() -> void:
	var empty_reg: DataRegistry = autofree(DataRegistry.new())
	var ft: FloatingText = autofree(FloatingText.new())
	ft.setup(10.0, Vector2.ZERO, false, empty_reg)
	# Missing 4 keys: damage_text_duration_s, damage_text_rise_px, damage_player_color, damage_enemy_color
	assert_push_warning_count(4, "FloatingText should push 4 warnings for missing balance keys")


func test_telegraph_windup_preview_inactive_by_default() -> void:
	assert_false(TelegraphWindupPreview.is_active, "TelegraphWindupPreview must not be active by default")
	# Even if setup_if_requested is called on a MainView, without the user flag it must not activate
	var main_view := MainView.new()
	autofree(main_view)
	TelegraphWindupPreview.setup_if_requested(main_view)
	assert_false(TelegraphWindupPreview.is_active, "TelegraphWindupPreview must remain inactive without --preview=telegraph_windup")


func test_telegraph_windup_preview_exposes_comparison_stages() -> void:
	assert_eq(TelegraphWindupPreview.progress_for_stage("start"), 0.0)
	assert_eq(TelegraphWindupPreview.progress_for_stage("midpoint"), 0.5)
	assert_eq(TelegraphWindupPreview.progress_for_stage("final"), 0.95)
	assert_eq(TelegraphWindupPreview.progress_for_stage("unknown"), 0.5)


func test_preview_telegraph_stage_survives_entity_layer_sync() -> void:
	var session := GameSession.new(_zone, _registry)
	var layer := EntityLayer.new()
	autofree(layer)
	layer.setup(session, _zone_view, _registry)
	session.world.record_event({
		"type": "telegraph_start",
		"tick": session.world.tick_count,
		"source": 1,
		"shape": "cone",
		"duration_s": 1.0,
		"duration_ticks": 10,
		"origin": Vector2(4.5, 4.5),
		"dir": Vector2.RIGHT,
		"range": 2.5,
		"angle_deg": 90.0,
	})
	layer.sync()
	var tele: TelegraphView = layer.get_telegraph_views()[0]
	var stages: Array[float] = [0.0, 0.5, 0.95]
	for expected_progress: float in stages:
		tele.set_preview_progress_override(expected_progress)
		for _frame: int in range(2):
			session.world.step(session.world.tick_length)
			layer.sync()
			assert_almost_eq(tele.progress, expected_progress, 0.001)
			assert_false(tele.is_queued_for_deletion())


func test_bog_slime_final_defeat_pose_is_visible_until_last_tick() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var slime := session.world.spawn_enemy("bog_slime", Vector2i(4, 10))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var view := layer.get_entity_view(slime.id)
	assert_true(view.has_sprite())
	if not view.has_sprite():
		return
	var tick_dt := session.world.tick_length
	session.world.apply_damage(player.id, slime, 99999.0)
	layer.sync()
	var expiry := session.world.tick_count + CharacterAnimator.hurt_ticks_for(0.75, tick_dt)
	assert_eq(int(layer.dying_until_tick[slime.id]), expiry)
	assert_false(view.is_hp_bar_visible())
	while session.world.tick_count < expiry - 1:
		view.sprite.advance(tick_dt)
		session.step(tick_dt)
		layer.sync()
		assert_true(layer.has_entity_view(slime.id))
		assert_gt(view.sprite.modulate.a, 0.0)
	assert_eq(view.sprite.current_frame, 5)
	assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH)
	session.step(tick_dt)
	layer.sync()
	assert_false(layer.has_entity_view(slime.id))


func test_bog_slime_capture_starts_on_grass_and_fills_the_viewport() -> void:
	var capture := MeadowCapture.new()
	add_child_autofree(capture)
	var layer := capture.get_node("Slimes") as EntityLayer
	var terrain := layer.zone_view
	var camera := capture.get_node("Camera") as Camera2D
	assert_eq(camera.zoom, Vector2.ONE)
	assert_eq(camera.position, Vector2(496, 512))
	assert_eq(layer.get_views().size(), 2)
	for view: EntityView in layer.get_views().values():
		assert_eq(terrain.current_zone.tile_type(terrain.world_to_tile(view.position)), "grass")

	var frame := Rect2(camera.position - CAPTURE_SIZE / 2.0, CAPTURE_SIZE)
	var first_tile := terrain.world_to_tile(frame.position)
	var last_tile := terrain.world_to_tile(frame.end - Vector2.ONE)
	var visible_span := last_tile - first_tile + Vector2i.ONE
	assert_eq(visible_span.x * visible_span.y, 984)
	var drawn_tiles: Dictionary = {}
	for child: Node in capture.get_children():
		if not (child is ZoneView):
			continue
		var chunk := child as ZoneView
		var layers: Array[TileMapLayer] = [chunk]
		for ground: Node in chunk.get_children():
			if ground is TileMapLayer and (ground.name == "AtlasGround" or str(ground.name).begins_with("Terrain_")):
				layers.append(ground as TileMapLayer)
		var offset := terrain.world_to_tile(chunk.position)
		for ground: TileMapLayer in layers:
			for tile: Vector2i in ground.get_used_cells():
				drawn_tiles[tile + offset] = true

	var missing_tiles: Array[Vector2i] = []
	for y in range(first_tile.y, last_tile.y + 1):
		for x in range(first_tile.x, last_tile.x + 1):
			var tile := Vector2i(x, y)
			if not drawn_tiles.has(tile):
				missing_tiles.append(tile)
	assert_true(missing_tiles.is_empty(), "Missing terrain in capture: %s" % str(missing_tiles))


func test_bog_slime_capture_defeats_the_moving_slime_at_the_path_edge() -> void:
	var capture := MeadowCapture.new()
	capture.capture_tick = 88
	add_child_autofree(capture)
	var layer := capture.get_node("Slimes") as EntityLayer
	var terrain := layer.zone_view
	var zone := terrain.current_zone
	var camera := capture.get_node("Camera") as Camera2D
	var frame := Rect2(camera.position - CAPTURE_SIZE / 2.0, CAPTURE_SIZE)
	var defeated := 0
	assert_eq(layer.get_views().size(), 2)
	for view: EntityView in layer.get_views().values():
		assert_true(frame.has_point(view.position), "Both slimes should be in frame at defeat")
		var tile := terrain.world_to_tile(view.position)
		assert_eq(zone.tile_type(tile), "grass")
		if view.entity.dead:
			defeated += 1
			assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH)
			assert_eq(tile, Vector2i(12, 16))
			assert_eq(zone.tile_type(tile + Vector2i.LEFT), "path")
			assert_eq(zone.tile_type(tile + Vector2i.LEFT * 2), "path")
			assert_almost_eq(view.entity.pos.x, 12.125, 0.001)
	assert_eq(defeated, 1)


func test_ash_stalker_holds_directional_death_until_original_expiry() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player()
	var stalker := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup(session, _zone_view, _registry)
	var view := layer.get_entity_view(stalker.id)
	assert_true(view.has_sprite())
	if not view.has_sprite():
		return
	stalker.pos += Vector2(-0.05, 0.05)
	layer.sync()
	assert_eq(view.sprite.current_dir, AnimState.DIR_LEFT)
	session.world.apply_damage(player.id, stalker, 99999.0)
	layer.sync()
	var tick_dt := session.world.tick_length
	var expiry := session.world.tick_count + CharacterAnimator.hurt_ticks_for(0.75, tick_dt)
	assert_eq(int(layer.dying_until_tick[stalker.id]), expiry)
	assert_eq(view.sprite.current_anim, AnimState.ANIM_DEATH)
	assert_eq(view.sprite.current_dir, AnimState.DIR_LEFT)
	assert_false(view.is_hp_bar_visible())
	while session.world.tick_count < expiry - 1:
		view.sprite.advance(tick_dt)
		session.step(tick_dt)
		layer.sync()
		assert_true(layer.has_entity_view(stalker.id))
	assert_eq(view.sprite.current_frame, 5)
	assert_gt(view.sprite.modulate.a, 0.0)
	session.step(tick_dt)
	layer.sync()
	assert_false(layer.has_entity_view(stalker.id))


func test_enemy_marker_keeps_health_flash_and_ground_contact_without_appearance() -> void:
	_registry.get_entry("enemies", "bog_slime").erase("appearance")
	var sim := WorldSim.new(_zone, _registry)
	var enemy := sim.spawn_enemy("bog_slime", Vector2i(4, 10), 50.0)
	var layer := EntityLayer.new()
	add_child_autofree(layer)
	layer.setup_world(sim, _zone_view, _registry)
	var view := layer.get_entity_view(enemy.id)
	assert_false(view.has_sprite())
	assert_eq(view.position, _zone_view.entity_to_world(enemy.pos))
	assert_eq(view.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(view._marker_texture.get_image().get_used_rect(), Rect2i(0, 0, 24, 13))
	var shadow := view.get_node("Shadow") as Polygon2D
	assert_true(shadow.show_behind_parent)
	assert_eq(shadow.position, Vector2.ZERO)
	assert_true(view.is_hp_bar_visible())
	var previous_hp := view.hp_ratio
	sim.apply_damage(0, enemy, 1.0)
	layer.sync()
	assert_lt(view.hp_ratio, previous_hp)
	assert_gt(view.hp_ratio, 0.0)
	assert_eq(view.flash.target, view)
	assert_true(view.flash.active)
	view.flash.advance(view.flash.duration_s)
	assert_eq(view.modulate, Color.WHITE)


func _count_enemy_shadows(view: EntityView) -> int:
	return view.get_children().filter(func(child: Node) -> bool: return child is Polygon2D).size()


func test_enemy_repeated_setup_replaces_visuals_and_retargets_flash() -> void:
	var sim := WorldSim.new(_zone, _registry)
	var enemy := sim.spawn_enemy("ash_stalker", Vector2i(4, 10), 50.0)
	var appearance := _registry.get_entry("enemies", "ash_stalker")
	var appearance_id: String = appearance["appearance"]
	appearance.erase("appearance")
	var view := EntityView.new()
	add_child_autofree(view)
	view.setup(enemy, _zone_view, _registry)
	var flash := view.flash
	var duration := flash.duration_s
	var shadow := view.get_node("Shadow") as Polygon2D
	for _repeat in range(3):
		flash.trigger()
		assert_true(flash.active)
		view.setup(enemy, _zone_view, _registry)
		assert_eq(_count_enemy_shadows(view), 1)
		assert_eq(view.get_node_or_null("Shadow"), shadow)
		assert_true(shadow.show_behind_parent)
		assert_eq(shadow.position, Vector2.ZERO)
		assert_eq(view.flash, flash)
		assert_eq(flash.target, view)
		assert_false(flash.active)
		assert_eq(view.modulate, Color.WHITE)

	flash.trigger()
	appearance["appearance"] = appearance_id
	view.setup(enemy, _zone_view, _registry)
	var sprite := view.sprite
	assert_not_null(sprite)
	if sprite == null:
		return
	assert_eq(sprite.name, &"EnemySprite")
	assert_true(sprite.show_behind_parent)
	assert_eq(_count_enemy_shadows(view), 0)
	assert_null(view._marker_texture)
	assert_eq(view.flash, flash)
	assert_eq(flash.target, sprite)
	assert_false(flash.active)
	assert_eq(view.modulate, Color.WHITE)
	flash.trigger()
	assert_gt(sprite.modulate.r, 1.0)
	flash.advance(duration)
	assert_eq(sprite.modulate, Color.WHITE)
	flash.trigger()

	appearance.erase("appearance")
	view.setup(enemy, _zone_view, _registry)
	assert_null(sprite.get_parent())
	assert_eq(sprite.modulate, Color.WHITE)
	assert_false(view.has_sprite())
	assert_null(view.get_node_or_null("EnemySprite"))
	assert_eq(view.sprite_source, CharacterAppearance.SOURCE_NONE)
	assert_eq(_count_enemy_shadows(view), 1)
	assert_not_null(view.get_node_or_null("Shadow"))
	assert_not_null(view._marker_texture)
	assert_eq(view.position, _zone_view.entity_to_world(enemy.pos))
	assert_eq(view.flash, flash)
	assert_eq(flash.target, view)
	assert_eq(flash.duration_s, duration)
	assert_false(flash.active)
	flash.trigger()
	assert_gt(view.modulate.r, 1.0)
	flash.advance(duration)
	assert_eq(view.modulate, Color.WHITE)
