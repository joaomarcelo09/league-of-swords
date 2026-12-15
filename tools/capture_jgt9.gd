extends SceneTree

const PlayerArt = preload("res://src/view/player_design_sprite.gd")
const SIZE := Vector2i(1280, 720)
const WALK_END := 39
const WINDUP := 61
const HURT := 80
const DEFEAT := 97
const DIRECTIONS := {"up": Vector2i.UP, "left": Vector2i.LEFT, "down": Vector2i.DOWN, "right": Vector2i.RIGHT}
const CHUNK := "res://data/zones/floor1/chunk_x%d_y%d"

var registry := DataRegistry.new()
var world: WorldSim
var terrain: ZoneView
var camera: Camera2D
var layer: EntityLayer
var player_art: PlayerArt
var player: Entity
var bat: Entity
var attack: Dictionary
var direction: Vector2
var impact: int
var removal: int
var initial_hp: float


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[0] not in ["grass", "road"] or not DIRECTIONS.has(args[1]):
		_fail("Expected terrain (grass or road), cardinal facing and output directory")
		return
	var output := args[2]
	if not output.is_absolute_path() or DirAccess.make_dir_recursive_absolute(output) != OK:
		_fail("Invalid capture output " + output)
		return
	root.size = SIZE
	if not _setup(args[0], Vector2i(DIRECTIONS[args[1]])):
		_fail("Could not build capture stage")
		return

	var frames: Array[Dictionary] = []
	for tick: int in range(removal + 1):
		_replay(tick)
		var sample := _sample(tick, args[0], args[1])
		if sample.is_empty():
			_fail("Unexpected capture state at tick %d" % tick)
			return
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.get_size() != SIZE:
			_fail("Expected native 1280x720 frame")
			return
		if tick >= WINDUP and tick < impact:
			layer.telegraphs_root.hide()
			await process_frame
			await RenderingServer.frame_post_draw
			var without_line := root.get_texture().get_image()
			layer.telegraphs_root.show()
			if not _line_is_visible(image, without_line):
				_fail("Line warning was obscured at tick %d" % tick)
				return
		if image.save_png(output.path_join("%03d.png" % tick)) != OK:
			_fail("Could not save frame %d" % tick)
			return
		frames.append(sample)

	var trace := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if trace == null:
		_fail("Could not write capture trace")
		return
	trace.store_string(JSON.stringify({"size": [SIZE.x, SIZE.y], "zoom": _point(camera.zoom),
		"camera": _point(camera.position), "tick_seconds": world.tick_length, "impact": impact,
		"removal": removal, "frames": frames}, "\t") + "\n")
	var error := trace.get_error()
	trace.close()
	if error != OK:
		_fail("Could not finish capture trace")
		return
	quit()


func _setup(site: String, heading: Vector2i) -> bool:
	direction = Vector2(heading)
	var chunk_x := 6
	var target := Vector2i(22, 16)
	if site == "road":
		chunk_x = 3
		target = Vector2i(1, 22)
		if heading.x != 0:
			target = Vector2i(21, 2)
	registry.load_dir("res://data")
	var arena := Node2D.new()
	arena.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(arena)
	if not _build_terrain(arena, chunk_x):
		return false
	camera = Camera2D.new()
	camera.position = terrain.entity_to_world(WorldSim.tile_center(target))
	camera.zoom = Vector2.ONE
	arena.add_child(camera)
	camera.make_current()
	camera.force_update_scroll()

	world = WorldSim.new(terrain.current_zone, registry)
	bat = world.spawn_enemy("cinder_bat", target - heading * 5)
	player = world.spawn("player", target + heading * 3, 0.0)
	if bat == null or player == null:
		return false
	initial_hp = player.hp
	if not _setup_actors(arena, heading):
		return false
	var config := registry.get_entry("enemies", "cinder_bat")
	attack = config["attack"]
	impact = WINDUP + maxi(1, roundi(float(config["windup_s"]) / world.tick_length))
	var view := layer.get_entity_view(bat.id)
	if view == null or not view.has_sprite() or view.flash == null:
		return false
	view.sprite.set_process(false)
	removal = DEFEAT + CharacterAnimator.hurt_ticks_for(view.death_seconds(), world.tick_length)
	return terrain.tile_px == 32 and is_equal_approx(world.tick_length, 1.0 / 30.0)


func _build_terrain(parent: Node2D, chunk_x: int) -> bool:
	var zones: Dictionary = {}
	for y: int in range(-1, 2):
		for x: int in range(-1, 2):
			var path := CHUNK % [chunk_x + x, 2 + y]
			var zone := Zone.load_files(path + ".map", path + ".json")
			if zone == null:
				return false
			zones[Vector2i(x, y)] = zone
	var type_at := func(tile: Vector2i) -> String:
		var coord := Vector2i(floori(tile.x / 32.0), floori(tile.y / 32.0))
		var zone: Zone = zones.get(coord)
		return zone.tile_type(tile - coord * 32) if zone != null else ""
	for coord: Vector2i in zones:
		var view := ZoneView.new(registry)
		parent.add_child(view)
		var offset := coord * 32
		var neighbor_type := func(local_tile: Vector2i) -> String:
			return type_at.call(local_tile + offset)
		view.build(zones[coord], neighbor_type, offset + Vector2i(chunk_x, 2) * 32)
		view.position = Vector2(offset * view.tile_px)
		if coord == Vector2i.ZERO:
			terrain = view
	return terrain != null


func _setup_actors(parent: Node2D, heading: Vector2i) -> bool:
	var actors := Node2D.new()
	actors.y_sort_enabled = true
	parent.add_child(actors)
	var marker := Node2D.new()
	marker.position = terrain.entity_to_world(player.pos)
	actors.add_child(marker)
	player_art = PlayerArt.new()
	player_art.facing = CharacterAnimator.facing_from_vector(-Vector2(heading))
	marker.add_child(player_art)
	if not player_art.setup():
		return false
	player_art.set_process(false)
	marker.set_meta("hp_bar_y_offset", float(player_art.layout["hp_bar_y_offset"]))
	layer = EntityLayer.new()
	layer.view_parent = actors
	actors.add_child(layer)
	layer.setup_world(world, terrain, registry, marker)
	layer.floating_texts_root.hide()
	return true


func _replay(tick: int) -> void:
	var view := layer.get_entity_view(bat.id)
	if tick > 0:
		view.sprite.advance(world.tick_length)
		view.flash.advance(world.tick_length)
	world.tick_count = tick
	if tick >= 1 and tick <= WALK_END:
		bat.pos += direction * bat.speed * world.tick_length
	elif tick == WINDUP:
		var event := attack.duplicate()
		event.merge({"type": "telegraph_start", "tick": tick, "source": bat.id,
			"origin": bat.pos, "dir": direction, "duration_ticks": impact - tick,
			"duration_s": (impact - tick) * world.tick_length})
		world.record_event(event)
	elif tick == impact:
		world.apply_attack_shape_damage(bat, attack, bat.pos, direction, float(attack["damage_mult"]), "player")
	elif tick == HURT:
		world.apply_damage(player.id, bat, 12.0)
	elif tick == DEFEAT:
		world.apply_damage(player.id, bat, 99999.0)
	layer.sync()
	if layer.has_entity_view(bat.id):
		view.flash.set_process(false)
	player_art.sync_player(player, world, layer.last_events, world.tick_length)


func _sample(tick: int, site: String, facing: String) -> Dictionary:
	if terrain.current_zone.tile_type(bat.tile()) != site or terrain.current_zone.tile_type(player.tile()) != site:
		return {}
	var line := -1.0
	for warning: TelegraphView in layer.get_telegraph_views():
		if warning.is_queued_for_deletion():
			continue
		if warning.shape_type != "line" or warning.origin != bat.pos or warning.dir != direction:
			return {}
		line = warning.progress
	var winding_up := tick >= WINDUP and tick < impact
	if (line >= 0.0) != winding_up or (tick >= impact and player.hp >= initial_hp):
		return {}
	var view := layer.get_entity_view(bat.id)
	if (view == null) != (tick == removal):
		return {}
	var sample := {"tick": tick, "bat": _point(terrain.entity_to_world(bat.pos)), "hero": _point(terrain.entity_to_world(player.pos)),
		"bat_hp": bat.hp, "hero_hp": player.hp, "line": line, "view": view != null}
	if view == null:
		return sample
	if not view.position.is_equal_approx(terrain.entity_to_world(bat.pos)):
		return {}
	var sprite := view.sprite
	var anim := sprite.current_anim
	if tick > 0 and sprite.current_dir != facing:
		return {}
	if tick > 0 and tick <= WALK_END and anim != "walk":
		return {}
	if tick > WALK_END and tick < WINDUP and anim != "idle":
		return {}
	if winding_up and anim != "slash":
		return {}
	if tick >= HURT and tick < HURT + 12 and anim != "hurt":
		return {}
	if tick == HURT and view.flash.strength() <= 0.0:
		return {}
	if tick >= DEFEAT and (anim != "death" or view.is_hp_bar_visible()):
		return {}
	if tick == removal - 1 and (sprite.current_frame != 5 or sprite.modulate.a <= 0.0):
		return {}
	sample.merge({"anim": anim, "direction": sprite.current_dir, "frame": sprite.current_frame,
		"alpha": sprite.modulate.a, "flash": view.flash.strength(), "bar": view.is_hp_bar_visible()})
	return sample


func _line_is_visible(image: Image, without_line: Image) -> bool:
	var origin := terrain.entity_to_world(bat.pos)
	var canvas := root.get_canvas_transform()
	var across := direction.orthogonal()
	var distinct := 0
	for distance: int in range(29, 55):
		for step: int in range(-8, 9):
			var point := Vector2i(canvas * (origin + direction * distance + across * step))
			if not image.get_pixelv(point).is_equal_approx(without_line.get_pixelv(point)):
				distinct += 1
	return distinct >= 100


func _point(point: Vector2) -> Array[float]:
	return [point.x, point.y]


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
