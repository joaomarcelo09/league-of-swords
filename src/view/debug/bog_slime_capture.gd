extends Node2D

const FLOOR_PATH := "res://data/zones/floor1/chunk_x%d_y2"
const MEADOW_CHUNK_X := 6
const CAMERA_TILE := Vector2(15.5, 16.0)
const SLIME_START := Vector2(14.125, 16.5)
const WALK_END := 36
const WINDUP_TICK := 40
const HURT_TICK := 69
const DEFEAT_TICK := 88


func _ready() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var terrain := _build_terrain(registry, MEADOW_CHUNK_X)
	var chunk_width := terrain.current_zone.width * terrain.tile_px
	for direction: int in [-1, 1]:
		var neighbor := _build_terrain(registry, MEADOW_CHUNK_X + direction)
		neighbor.position.x = direction * chunk_width

	var camera := Camera2D.new()
	camera.name = "Camera"
	camera.position = terrain.entity_to_world(CAMERA_TILE)
	camera.zoom = Vector2.ONE
	add_child(camera)
	camera.make_current()

	var world := WorldSim.new(terrain.current_zone, registry)
	var slime := world.spawn_enemy("bog_slime", Vector2i(SLIME_START))
	slime.pos = SLIME_START
	var other := world.spawn_enemy("bog_slime", Vector2i(14, 18))
	var layer := EntityLayer.new()
	layer.name = "Slimes"
	layer.y_sort_enabled = true
	add_child(layer)
	layer.setup_world(world, terrain, registry)
	layer.floating_texts_root.hide()

	for entity: Entity in [slime, other]:
		var view := layer.get_entity_view(entity.id)
		if not view.has_sprite():
			push_error("Bog Slime capture requires the imported body sheet.")
			get_tree().quit(1)
			return
		view.sprite.set_process(false)

	var config := registry.get_entry("enemies", "bog_slime")
	for tick: int in range(1, _capture_tick() + 1):
		_advance(world, layer)
		world.tick_count = tick
		if tick <= WALK_END:
			slime.pos += Vector2.LEFT * slime.speed * world.tick_length
			other.pos += Vector2(1.0, -1.0).normalized() * other.speed * world.tick_length
		elif tick == WINDUP_TICK:
			_start_warning(world, slime, config)
		elif tick == HURT_TICK:
			world.apply_damage(0, slime, 48.0)
		elif tick > HURT_TICK + 4 and tick < DEFEAT_TICK:
			slime.pos += Vector2.LEFT * slime.speed * world.tick_length
		elif tick == DEFEAT_TICK:
			world.apply_damage(0, slime, 99999.0)
		layer.sync()
		for view: EntityView in layer.get_views().values():
			view.flash.set_process(false)


func _build_terrain(registry: DataRegistry, chunk_x: int) -> ZoneView:
	var path := FLOOR_PATH % chunk_x
	var zone := Zone.load_files(path + ".map", path + ".json")
	var terrain := ZoneView.new(registry)
	add_child(terrain)
	terrain.build(zone)
	return terrain


func _capture_tick() -> int:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--slime-tick="):
			return clampi(int(arg.trim_prefix("--slime-tick=")), 0, 120)
	return 52


func _advance(world: WorldSim, layer: EntityLayer) -> void:
	for view: EntityView in layer.get_views().values():
		if view.sprite.is_playing:
			view.sprite.advance(world.tick_length)
		view.flash.advance(world.tick_length)


func _start_warning(world: WorldSim, slime: Entity, config: Dictionary) -> void:
	var attack: Dictionary = config["attack"]
	var windup_s := float(config["windup_s"])
	world.record_event({
		"type": "telegraph_start",
		"tick": world.tick_count,
		"source": slime.id,
		"shape": attack["shape"],
		"origin": slime.pos,
		"dir": Vector2.RIGHT,
		"duration_s": windup_s,
		"duration_ticks": roundi(windup_s / world.tick_length),
		"range": attack["range"],
		"radius": attack["radius"],
	})
