extends SceneTree

const PlayerArt = preload("res://src/view/player_design_sprite.gd")
const ZONE_PATH := "res://data/zones/floor1/chunk_x%d_y2"
const SIZE := Vector2i(1280, 720)
const CAMERA_TILE := Vector2(15.5, 16.0)
const DIAGONAL_TICK := 15
const WALK_END := 28
const WINDUP_TICK := 32
const HURT_TICK := 56
const DEFEAT_TICK := 74

var registry := DataRegistry.new()
var world: WorldSim
var terrain: ZoneView
var camera: Camera2D
var layer: EntityLayer
var player: Entity
var stalker: Entity
var player_art: LayeredSprite
var attack: Dictionary
var attack_dir: Vector2
var impact_tick: int
var removal_tick: int


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] not in ["grass", "path"] or not args[1].is_absolute_path():
		_fail("Expected terrain (grass or path) and an absolute output directory.")
		return
	var site := args[0]
	var output := args[1]
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		_fail("Cannot create " + output)
		return
	if not _setup(site):
		_fail("Cannot set up production terrain, framing or actors for " + site)
		return

	var samples: Array[Dictionary] = []
	for tick: int in range(removal_tick + 1):
		_replay_tick(tick)
		var sample := _sample(tick, site)
		if sample.is_empty():
			_fail("Unexpected replay state on %s at tick %d" % [site, tick])
			return
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var path := output.path_join("%03d.png" % tick)
		if image == null or image.get_size() != SIZE or image.save_png(path) != OK:
			_fail("Cannot write native frame " + path)
			return
		samples.append(sample)
	var manifest := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if manifest == null:
		_fail("Cannot write capture trace in " + output)
		return
	manifest.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "tick_seconds": world.tick_length,
		"camera": _point(camera.position), "zoom": _point(camera.zoom), "frames": samples}, "\t") + "\n")
	var error := manifest.get_error()
	manifest.close()
	if error != OK:
		_fail("Cannot finish capture trace in " + output)
		return
	quit()


func _setup(site: String) -> bool:
	registry.load_dir("res://data")
	var arena := Node2D.new()
	arena.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(arena)
	terrain = _build_chunk(arena, 6)
	if terrain == null:
		return false
	for side: int in [-1, 1]:
		var neighbor := _build_chunk(arena, 6 + side)
		if neighbor == null:
			return false
		neighbor.position.x = side * terrain.current_zone.width * terrain.tile_px
	camera = Camera2D.new()
	camera.position = terrain.entity_to_world(CAMERA_TILE)
	camera.zoom = Vector2.ONE
	arena.add_child(camera)
	camera.make_current()
	camera.force_update_scroll()
	if not _terrain_covers_frame(arena):
		return false

	world = WorldSim.new(terrain.current_zone, registry)
	var x := 11 if site == "path" else 14
	stalker = world.spawn_enemy("ash_stalker", Vector2i(x, 14))
	player = world.spawn("player", Vector2i(x - 1, 18), 0.0)
	if stalker == null or player == null:
		return false
	var actors := Node2D.new()
	actors.y_sort_enabled = true
	arena.add_child(actors)
	var marker := Node2D.new()
	marker.position = terrain.entity_to_world(player.pos)
	actors.add_child(marker)
	if not _setup_player(marker):
		return false
	layer = EntityLayer.new()
	layer.view_parent = actors
	actors.add_child(layer)
	layer.setup_world(world, terrain, registry, marker)
	layer.floating_texts_root.hide()
	var view := layer.get_entity_view(stalker.id)
	if view == null or not view.has_sprite():
		return false
	view.sprite.set_process(false)

	var config := registry.get_entry("enemies", "ash_stalker")
	attack = config["attack"]
	impact_tick = WINDUP_TICK + roundi(float(config["windup_s"]) / world.tick_length)
	removal_tick = DEFEAT_TICK + CharacterAnimator.hurt_ticks_for(0.75, world.tick_length)
	return true


func _build_chunk(parent: Node2D, x: int) -> ZoneView:
	var path := ZONE_PATH % x
	var zone := Zone.load_files(path + ".map", path + ".json")
	if zone == null:
		return null
	var view := ZoneView.new(registry)
	parent.add_child(view)
	view.build(zone)
	return view


func _terrain_covers_frame(arena: Node2D) -> bool:
	var drawn: Dictionary = {}
	for child: Node in arena.get_children():
		var chunk := child as ZoneView
		if chunk == null:
			continue
		var layers: Array[TileMapLayer] = [chunk]
		for ground: Node in chunk.get_children():
			if ground is TileMapLayer and (ground.name == "AtlasGround" or str(ground.name).begins_with("Terrain_")):
				layers.append(ground as TileMapLayer)
		var offset := terrain.world_to_tile(chunk.position)
		for ground: TileMapLayer in layers:
			for cell: Vector2i in ground.get_used_cells():
				drawn[cell + offset] = true
	var corner := camera.position - Vector2(SIZE) / 2.0
	var first := terrain.world_to_tile(corner)
	var last := terrain.world_to_tile(corner + Vector2(SIZE) - Vector2.ONE)
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			if not drawn.has(Vector2i(x, y)):
				return false
	return true


func _setup_player(marker: Node2D) -> bool:
	var redesigned := PlayerArt.new()
	redesigned.facing = AnimState.DIR_UP
	if redesigned.setup():
		player_art = redesigned
	else:
		redesigned.free()
		player_art = LayeredSprite.new()
		var entry := registry.get_entry("appearances", "player_default")
		var built := CharacterAppearance.build_textures(entry, player_art.layout)
		var textures: Dictionary = built["layers"]
		if textures.is_empty():
			player_art.free()
			return false
		player_art.set_layer_textures(textures)
		player_art.play(AnimState.ANIM_IDLE, AnimState.DIR_UP)
	marker.add_child(player_art)
	player_art.set_process(false)
	marker.set_meta("hp_bar_y_offset", float(player_art.layout["hp_bar_y_offset"]))
	return true


func _replay_tick(tick: int) -> void:
	var view := layer.get_entity_view(stalker.id)
	if tick > 0:
		view.sprite.advance(world.tick_length)
		view.flash.advance(world.tick_length)
	world.tick_count = tick
	if tick >= 1 and tick <= WALK_END:
		var direction := Vector2.DOWN
		if tick >= DIAGONAL_TICK:
			direction = Vector2(-1, 1).normalized()
		stalker.pos += direction * stalker.speed * world.tick_length
	elif tick == WINDUP_TICK:
		attack_dir = (player.pos - stalker.pos).normalized()
		world.record_event({"type": "telegraph_start", "tick": tick, "source": stalker.id,
			"shape": attack["shape"], "origin": stalker.pos, "dir": attack_dir,
			"range": attack["range"], "angle_deg": attack["angle_deg"],
			"duration_ticks": impact_tick - tick, "duration_s": (impact_tick - tick) * world.tick_length})
	elif tick == impact_tick:
		world.apply_attack_shape_damage(stalker, attack, stalker.pos, attack_dir, float(attack["damage_mult"]), "player")
	elif tick == HURT_TICK:
		world.apply_damage(player.id, stalker, 30.0)
	elif tick == DEFEAT_TICK:
		world.apply_damage(player.id, stalker, 99999.0)
	layer.sync()
	if layer.has_entity_view(stalker.id):
		view.flash.set_process(false)
	var redesigned := player_art as PlayerArt
	if redesigned != null:
		redesigned.sync_player(player, world, layer.last_events, world.tick_length)
	elif tick > 0:
		player_art.advance(world.tick_length)


func _sample(tick: int, site: String) -> Dictionary:
	var zone := terrain.current_zone
	if zone.tile_type(stalker.tile()) != site or zone.tile_type(player.tile()) != site:
		return {}
	var view := layer.get_entity_view(stalker.id)
	var live_cones := 0
	for warning: TelegraphView in layer.get_telegraph_views():
		if not warning.is_queued_for_deletion() and warning.shape_type == "cone":
			live_cones += 1
	if live_cones != int(tick >= WINDUP_TICK and tick < impact_tick):
		return {}
	if (view == null) != (tick == removal_tick):
		return {}
	var sample := {"tick": tick, "player": _point(terrain.entity_to_world(player.pos)),
		"stalker": _point(terrain.entity_to_world(stalker.pos)), "player_hp": player.hp,
		"stalker_hp": stalker.hp, "cone": live_cones, "view": view != null,
		"player_anim": player_art.current_anim, "player_frame": player_art.current_frame,
		"player_art": "current" if player_art is PlayerArt else "legacy"}
	if view == null:
		return sample
	var sprite := view.sprite
	if tick == impact_tick and player.hp >= player.stats.max_hp:
		return {}
	if tick == DIAGONAL_TICK and (sprite.current_anim != "walk" or sprite.current_dir != "left"):
		return {}
	if tick == WINDUP_TICK and sprite.current_anim != "slash":
		return {}
	if tick == HURT_TICK and (sprite.current_anim != "hurt" or stalker.hp >= 100.0):
		return {}
	if tick >= DEFEAT_TICK and (sprite.current_anim != "death" or view.is_hp_bar_visible()):
		return {}
	if tick == removal_tick - 1 and (sprite.current_frame != 5 or sprite.modulate.a <= 0.0):
		return {}
	sample.merge({"anim": sprite.current_anim, "direction": sprite.current_dir,
		"frame": sprite.current_frame, "alpha": sprite.modulate.a, "bar": view.is_hp_bar_visible()})
	return sample


func _point(point: Vector2) -> Array[float]:
	return [point.x, point.y]


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
