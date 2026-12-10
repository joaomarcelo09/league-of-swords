class_name WorldSim
extends RefCounted

var zone: Zone = null
var registry: DataRegistry = null
var inventory: Inventory = null
var item_db: ItemDB = null
var rng: RandomNumberGenerator = null
var zone_id: String = "floor1"
## Chunk streaming owner when this world runs on a chunked floor (null for the
## classic single-zone path, e.g. the dungeon).
var chunked_world: ChunkedWorld = null
## Chunk id of each entity spawned from a chunk's zone (entity id -> chunk id).
var _entity_chunks: Dictionary = {}
## Chunks whose zone spawns are already live in this world.
var _spawned_chunks: Dictionary = {}
var spawn_timers: Dictionary = {}
var _areas: Dictionary = {}
var _area_entities: Dictionary = {}
var _ruin_guardian_spawn: Dictionary = {}
var _tick_len: float = 0.0
var tick_length: float:
	get:
		return _tick_len
var tick_count: int = 0
var entities: Dictionary = {}
var _events: Array[Dictionary] = []
## Boss spawn ids already defeated. Callers may assign WorldState.bosses_defeated
## (shared by reference) so kills are recorded straight into the save state.
var bosses_defeated: Array[String] = []
var quest_flags: Dictionary = {}
var ruin_diamond_commit: Callable
var slime_defeat_commit: Callable
var bat_defeat_commit: Callable
## Last exit tile each entity stood on (entity id -> Vector2i); cleared when it leaves.
var _exit_tiles: Dictionary = {}
## Last world tile checked for a gate/door transition (entity id -> Vector2i).
## Kept after a travel so arriving on a transition tile does not travel straight
## back until the entity steps off it.
var _travel_tiles: Dictionary = {}
## Gate/door resolver for the chunked floor (null on the classic single-zone path).
var _chunk_travel: ChunkTravel = null

var _next_entity_id: int = 1
var _next_swing_id: int = 1
var _swing_strike_s: float = 0.15
var _swing_attack_s: float = 0.45
var _swing_recovery_s: float = 0.2
var _command_queue: Array[Commands.Command] = []
var _held_moves: Dictionary = {}
var _rejected_held_moves: Dictionary = {}
var _deferred_moves: Dictionary = {}
var _accumulator: float = 0.0

var _begin_handlers: Dictionary = {}
## Movement tuning, loaded from balance "movement" (defaults if absent).
var path_smoothing: bool = true
var arrival_epsilon: float = 0.001
var _update_handlers: Dictionary = {}


func _init(
	p_zone: Zone,
	p_registry: DataRegistry,
	p_inventory: Inventory = null,
	p_item_db: ItemDB = null,
	p_rng: RandomNumberGenerator = null,
	p_zone_id: String = ""
) -> void:
	zone = p_zone
	registry = p_registry
	inventory = p_inventory
	item_db = p_item_db
	rng = p_rng
	if not p_zone_id.is_empty():
		zone_id = p_zone_id
	var chunked_zone := zone as ChunkedZone
	if chunked_zone != null:
		chunked_world = chunked_zone.world
		if chunked_world != null:
			_chunk_travel = ChunkTravel.new(chunked_world.map, chunked_world.loader)
	var tick_hz: float = 30.0
	if registry != null:
		var hz_val: Variant = registry.get_balance("sim.tick_hz")
		if hz_val != null and float(hz_val) > 0.0:
			tick_hz = float(hz_val)
	_tick_len = 1.0 / tick_hz
	if registry != null:
		var smoothing_val: Variant = registry.get_balance("movement.path_smoothing")
		if typeof(smoothing_val) == TYPE_BOOL:
			path_smoothing = smoothing_val
		var eps_val: Variant = registry.get_balance("movement.arrival_epsilon_tiles")
		if (eps_val is float or eps_val is int) and float(eps_val) >= 0.0:
			arrival_epsilon = float(eps_val)
		var swing: Variant = registry.get_balance("combat.player_swing")
		if swing is Dictionary:
			_swing_strike_s = float(swing.get("strike_s", _swing_strike_s))
			_swing_attack_s = float(swing.get("attack_s", _swing_attack_s))
			_swing_recovery_s = float(swing.get("recovery_s", _swing_recovery_s))

	_begin_handlers = {
		Commands.MoveTo: _begin_move_to,
		Commands.AttackTarget: _begin_attack_target,
		Commands.CastSkill: _begin_cast_skill,
		Commands.Dash: _begin_dash,
	}
	_update_handlers = {
		Commands.MoveTo: _update_move_to,
		Commands.AttackTarget: _update_attack_target,
		Commands.CastSkill: _update_cast_skill,
		Commands.Dash: _update_dash,
	}


static func tile_center(t: Vector2i) -> Vector2:
	return Vector2(t.x + 0.5, t.y + 0.5)


static func parse_tile_coord(tile: Variant) -> Variant:
	if tile is Vector2i:
		return tile
	elif tile is Vector2:
		return Vector2i(int(floor(tile.x)), int(floor(tile.y)))
	elif (tile is Array or tile is PackedInt32Array or tile is PackedFloat32Array) and tile.size() >= 2:
		if (tile[0] is int or tile[0] is float) and (tile[1] is int or tile[1] is float):
			return Vector2i(int(tile[0]), int(tile[1]))
	return null


func spawn(kind: String, tile: Variant, speed: float, hp: float = -1.0, stats: Stats = null) -> Entity:
	var parsed: Variant = parse_tile_coord(tile)
	if parsed == null:
		push_error("spawn: invalid tile coordinate %s" % str(tile))
		return null
	var target_tile: Vector2i = parsed

	if zone != null and not zone.is_walkable(target_tile):
		push_error("spawn: tile %s is not walkable" % str(target_tile))
		return null

	var entity_id := _next_entity_id
	_next_entity_id += 1
	var entity_pos := tile_center(target_tile)

	var final_stats := stats
	if final_stats == null and registry != null and not kind.is_empty():
		var kind_data: Variant = registry.get_balance(kind)
		if kind_data is Dictionary:
			final_stats = Stats.from_dict(kind_data)

	var final_hp := hp
	if final_hp < 0.0:
		if final_stats != null and final_stats.max_hp > 0.0:
			final_hp = final_stats.max_hp
		elif registry != null and not kind.is_empty():
			var val: Variant = registry.get_balance(kind + ".max_hp")
			if val != null and float(val) > 0.0:
				final_hp = float(val)

	if final_hp < 0.0:
		push_error("Entity %d (kind '%s') cannot resolve HP source and spawned dead" % [entity_id, kind])
		final_hp = 0.0

	var entity := Entity.new(entity_id, kind, entity_pos, speed, final_hp, final_stats)
	if registry != null and not kind.is_empty():
		var kind_skills: Variant = registry.get_balance(kind + ".skills")
		if kind_skills is Dictionary:
			entity.skills = (kind_skills as Dictionary).duplicate()
	entities[entity_id] = entity
	return entity


func spawn_enemy(type_id: String, tile: Variant, hp: float = -1.0, stats: Stats = null) -> Entity:
	if registry == null or not registry.has_entry("enemies", type_id):
		push_error("spawn_enemy: unknown or missing enemy type '%s'" % type_id)
		return null

	var enemy_cfg: Dictionary = registry.get_entry("enemies", type_id)
	var errors := EnemyAI.validate_config(enemy_cfg)
	if not errors.is_empty():
		push_error("spawn_enemy: invalid enemy config for '%s': %s" % [type_id, ", ".join(errors)])
		return null

	var speed: float = 0.0
	if enemy_cfg.has("move_speed_tiles_per_s") and (enemy_cfg["move_speed_tiles_per_s"] is int or enemy_cfg["move_speed_tiles_per_s"] is float):
		speed = float(enemy_cfg["move_speed_tiles_per_s"])
	elif registry != null:
		var balance_speed: Variant = registry.get_balance("enemy.move_speed_tiles_per_s")
		if balance_speed != null and float(balance_speed) > 0.0:
			speed = float(balance_speed)

	if speed <= 0.0:
		push_error("spawn_enemy: enemy '%s' has no valid move speed in config or balance" % type_id)
		return null

	var final_stats := stats
	if final_stats == null:
		final_stats = _enemy_stats_for(enemy_cfg)

	var entity := spawn("enemy", tile, speed, hp, final_stats)
	if entity == null:
		return null
	entity.enemy_type_id = type_id
	entity.state = "idle"
	entity.spawn_pos = entity.pos
	if enemy_cfg.has("recovery_damage_mult"):
		entity.recovery_damage_mult = float(enemy_cfg["recovery_damage_mult"])
	return entity


## Builds enemy Stats from balance `enemy` overlaid per-field with the type's
## `max_hp`, `atk`, `defense` when present (numeric). Returns null if neither exists.
func _enemy_stats_for(enemy_cfg: Dictionary) -> Stats:
	var base: Dictionary = {}
	if registry != null:
		var balance_enemy: Variant = registry.get_balance("enemy")
		if balance_enemy is Dictionary:
			base = (balance_enemy as Dictionary).duplicate()
	var has_override := false
	for key: String in ["max_hp", "atk", "defense"]:
		if enemy_cfg.has(key) and (enemy_cfg[key] is int or enemy_cfg[key] is float):
			base[key] = float(enemy_cfg[key])
			has_override = true
	if base.is_empty() and not has_override:
		return null
	return Stats.from_dict(base)


func spawn_zone_enemies() -> Array[Entity]:
	if chunked_world != null:
		var chunk_spawned: Array[Entity] = []
		for chunk_id: String in chunked_world.loaded_ids():
			chunk_spawned.append_array(_spawn_chunk_enemies(chunk_id))
		return chunk_spawned
	if zone == null:
		var empty_spawned: Array[Entity] = []
		return empty_spawned
	return _spawn_entries(zone, Vector2i.ZERO, "")


## Streams the chunked world around player_world_tile: newly loaded chunks spawn
## their zone enemies, unloaded chunks drop theirs. Returns the loader changes
## plus "changed" (bool) and "spawned" (Array[Entity]). No-op on classic zones.
func update_chunks(player_world_tile: Vector2i) -> Dictionary:
	if chunked_world == null:
		return {"loaded": [], "unloaded": [], "player_chunk": "", "changed": false}

	return _apply_chunk_changes(chunked_world.update(player_world_tile))


## Applies already-known loader changes (from ChunkedWorld.update or from
## ChunkTravel, which updates the loader itself): drops the unloaded chunks'
## entities, refreshes the world-space zone and spawns the newly loaded chunks.
## Returns the changes plus "changed" (bool) and "spawned" (Array[Entity]).
func _apply_chunk_changes(changes: Dictionary) -> Dictionary:
	var loaded_ids: Array = changes.get("loaded", [])
	var unloaded_ids: Array = changes.get("unloaded", [])
	if loaded_ids.is_empty() and unloaded_ids.is_empty():
		changes["changed"] = false
		return changes

	for chunk_val: Variant in unloaded_ids:
		_drop_chunk_entities(str(chunk_val))
	if zone is ChunkedZone:
		(zone as ChunkedZone).refresh()

	var spawned: Array[Entity] = []
	for chunk_val: Variant in loaded_ids:
		spawned.append_array(_spawn_chunk_enemies(str(chunk_val)))
	changes["changed"] = true
	changes["spawned"] = spawned
	return changes


## Checks whether the entity stands on a world tile that holds a gate or door
## transition and resolves it with ChunkTravel. Gates teleport the entity to the
## destination world tile, clear its movement and refresh chunk streaming; doors
## to a zone are resolved but not entered here (GameSession loads that zone).
## The tile is remembered, so an arrival on a transition tile (e.g. the gate
## back) does not travel again until the entity steps off it.
## Returns a ChunkTravel result, with "changed"/"spawned" for gate streaming.
func check_world_transition(entity_id: int) -> Dictionary:
	var none := {"ok": false, "reason": "none"}
	if chunked_world == null or _chunk_travel == null:
		return none
	var entity: Entity = get_entity(entity_id)
	if entity == null or entity.dead:
		_travel_tiles.erase(entity_id)
		return none

	var world_tile := entity.tile()
	if _travel_tiles.get(entity_id) == world_tile:
		return none
	var chunk_id := chunked_world.chunk_at(world_tile)
	if chunk_id.is_empty():
		_travel_tiles.erase(entity_id)
		return none

	var local_tile := chunked_world.local_tile_at(world_tile)
	var result := _chunk_travel.travel(chunk_id, local_tile, bosses_defeated)
	var reason := str(result.get("reason", ""))
	if bool(result.get("ok", false)):
		var is_zone_door := str(result.get("kind", "")) == "door" and not str(result.get("to_zone", "")).is_empty()
		if is_zone_door:
			_travel_tiles[entity_id] = world_tile
			return result
		# Gates and doors that target a chunk both move within the chunked floor.
		return _travel_through_gate(entity, result)

	if reason == "none":
		_travel_tiles.erase(entity_id)
		return result

	# Locked (or otherwise failed) tile: remember it so standing there does not
	# re-check every frame; stepping off and back retries.
	_travel_tiles[entity_id] = world_tile
	if reason == "locked":
		_events.append({
			"type": "world_travel_locked",
			"tick": tick_count,
			"entity": entity_id,
			"id": str(result.get("id", "")),
			"label": str(result.get("label", "")),
			"boss": str(result.get("boss", "")),
		})
	return result


## Teleports entity to the gate's destination world tile and streams chunks around it.
func _travel_through_gate(entity: Entity, result: Dictionary) -> Dictionary:
	_clear_swing(entity)
	for cmd: Commands.Command in _command_queue.duplicate():
		if cmd.entity_id == entity.id:
			_command_queue.erase(cmd)
	_held_moves.erase(entity.id)
	_rejected_held_moves.erase(entity.id)
	_deferred_moves.erase(entity.id)
	var to_world: Vector2i = result.get("to_world", entity.tile())
	_travel_tiles[entity.id] = to_world
	entity.command = null
	entity.path.clear()
	entity.path_index = 0
	entity.pos = tile_center(to_world)

	# ChunkTravel already moved the loader, so feed its changes to the world;
	# the update only refreshes the tracked player chunk here (no changes left).
	chunked_world.update(to_world)
	var applied := _apply_chunk_changes({
		"loaded": result.get("loaded", []),
		"unloaded": result.get("unloaded", []),
		"player_chunk": chunked_world.player_chunk,
	})
	result["changed"] = bool(applied.get("changed", false))
	result["spawned"] = applied.get("spawned", [])
	return result


## Spawns one chunk's zone spawns in world tiles (once per world).
func _spawn_chunk_enemies(chunk_id: String) -> Array[Entity]:
	var spawned: Array[Entity] = []
	if chunked_world == null or _spawned_chunks.has(chunk_id):
		return spawned
	var chunk_zone := chunked_world.zone_for(chunk_id)
	if chunk_zone == null:
		return spawned
	_spawned_chunks[chunk_id] = true
	return _spawn_entries(chunk_zone, chunked_world.chunk_offset(chunk_id), chunk_id)


## Spawns every enemy entry of source_zone, offset into world tiles. Spawns from
## a chunk are recorded so the chunk unloading can drop them again.
func _spawn_entries(source_zone: Zone, offset: Vector2i, chunk_id: String) -> Array[Entity]:
	var spawned: Array[Entity] = []
	if source_zone == null:
		return spawned
	for area: Dictionary in source_zone.spawn_areas:
		_register_spawn_area(area, offset, chunk_id)
	for spawn_index in range(source_zone.spawns.size()):
		var s: Dictionary = source_zone.spawns[spawn_index]
		var enemy_type: String = str(s.get("enemy", s.get("enemy_type_id", s.get("type", ""))))
		if enemy_type.is_empty() or s.get("tile") == null:
			continue
		if not bool(s.get("boss", false)) and (s.get("respawn_s") is int or s.get("respawn_s") is float) and float(s["respawn_s"]) > 0.0:
			var exclusion := 0.0
			if registry != null:
				exclusion = float(registry.get_balance("spawn.player_exclusion_tiles", 0.0))
			_register_spawn_area({"id": "fixed:%d" % spawn_index, "enemies": [enemy_type], "tiles": [s.get("tile")], "max_population": 1, "respawn_s": s["respawn_s"], "player_exclusion_tiles": exclusion}, offset, chunk_id)
			continue
		var tile_val: Variant = s.get("tile")
		if enemy_type.is_empty() or tile_val == null:
			continue
		var spawn_id: String = str(s.get("id", ""))
		var is_boss: bool = typeof(s.get("boss", false)) == TYPE_BOOL and bool(s.get("boss", false))
		if spawn_id == "floor1_ruin_guardian":
			_ruin_guardian_spawn = {"tile": parse_tile_coord(tile_val) + offset, "chunk": chunk_id}
			if str(quest_flags.get("diamond_quest", "not_started")) == "completed" or _has_ruin_diamond():
				continue
		if is_boss and not spawn_id.is_empty() and bosses_defeated.has(spawn_id):
			continue
		var parsed_tile: Variant = parse_tile_coord(tile_val)
		if parsed_tile == null:
			continue
		var world_tile: Vector2i = parsed_tile
		var entity := spawn_enemy(enemy_type, world_tile + offset)
		if entity != null:
			entity.spawn_id = spawn_id
			entity.is_boss = is_boss
			if not chunk_id.is_empty():
				_entity_chunks[entity.id] = chunk_id
			spawned.append(entity)
	spawned.append_array(_update_spawn_areas())
	return spawned


## Removes the entities spawned from an unloaded chunk.
func _drop_chunk_entities(chunk_id: String) -> void:
	if str(_ruin_guardian_spawn.get("chunk", "")) == chunk_id:
		_ruin_guardian_spawn.clear()
	var to_drop: Array[int] = []
	for entity_key: Variant in _entity_chunks.keys():
		if str(_entity_chunks[entity_key]) == chunk_id:
			to_drop.append(int(entity_key))
	for entity_id: int in to_drop:
		entities.erase(entity_id)
		_entity_chunks.erase(entity_id)
	for id: int in to_drop:
		_area_entities.erase(id)
	for key: Variant in _areas.keys():
		if _areas[key]["chunk"] == chunk_id:
			_areas.erase(key)
	_spawned_chunks.erase(chunk_id)


func _register_spawn_area(area: Dictionary, offset: Vector2i, chunk_id: String) -> void:
	var key := "%s/%s/%s" % [zone_id, chunk_id, str(area["id"])]
	_areas[key] = {"data": area, "offset": offset, "chunk": chunk_id}
	if not spawn_timers.has(key):
		spawn_timers[key] = []
	var timers: Array = spawn_timers[key]
	while timers.size() < int(area["max_population"]):
		timers.append(0.0)


func _update_spawn_areas() -> Array[Entity]:
	var spawned: Array[Entity] = []
	for key: String in _areas:
		var record: Dictionary = _areas[key]
		var area: Dictionary = record["data"]
		var timers: Array = spawn_timers[key]
		for i in range(int(area["max_population"])):
			if float(timers[i]) > 0.000001 or _area_slot_alive(key, i):
				continue
			var tiles: Array = area["tiles"]
			for n in range(tiles.size()):
				var parsed: Variant = parse_tile_coord(tiles[(i + n) % tiles.size()])
				if parsed == null:
					continue
				var offset: Vector2i = record["offset"]
				var tile: Vector2i = parsed + offset
				if not _area_tile_available(tile, float(area["player_exclusion_tiles"])):
					continue
				var types: Array = area["enemies"]
				var enemy := spawn_enemy(str(types[i % types.size()]), tile)
				if enemy != null:
					_area_entities[enemy.id] = {"key": key, "index": i, "delay": area["respawn_s"]}
					if not str(record["chunk"]).is_empty():
						_entity_chunks[enemy.id] = record["chunk"]
					spawned.append(enemy)
				break
	return spawned


func _area_slot_alive(key: String, index: int) -> bool:
	for slot: Dictionary in _area_entities.values():
		if slot["key"] == key and int(slot["index"]) == index:
			return true
	return false


func _area_tile_available(tile: Vector2i, distance: float) -> bool:
	if zone == null or not zone.is_walkable(tile) or zone.is_safe(tile):
		return false
	var pos := tile_center(tile)
	for entity: Entity in entities.values():
		if entity.dead:
			continue
		if entity.kind == "player" and entity.pos.distance_to(pos) < distance:
			return false
		if entity.tile() == tile:
			return false
	return true


func _has_ruin_diamond() -> bool:
	if inventory == null:
		return false
	var items: Dictionary = inventory.to_dict()["items"]
	for item: Dictionary in items.values():
		if str(item.get("def_id", "")) == "quest_diamond" and str(item.get("owner", "")).begins_with("character:"):
			return true
	return false


func _respawn_ruin_guardian() -> void:
	if str(quest_flags.get("diamond_quest", "not_started")) == "completed":
		return
	if _ruin_guardian_spawn.is_empty() or _has_ruin_diamond():
		return
	for entity: Entity in entities.values():
		if entity.spawn_id == "floor1_ruin_guardian" and not entity.dead:
			return
	var tile: Vector2i = _ruin_guardian_spawn["tile"]
	if not _area_tile_available(tile, 8.0):
		return
	var guardian := spawn_enemy("ruin_guardian", tile)
	if guardian == null:
		return
	guardian.is_boss = true
	guardian.spawn_id = "floor1_ruin_guardian"
	var chunk_id := str(_ruin_guardian_spawn["chunk"])
	if not chunk_id.is_empty():
		_entity_chunks[guardian.id] = chunk_id
	bosses_defeated.erase("floor1_ruin_guardian")


func spawn_enemies() -> Array[Entity]:
	return spawn_zone_enemies()


## Shares the caller's defeated-boss list (e.g. WorldState.bosses_defeated) by reference.
func set_bosses_defeated(list: Array[String]) -> void:
	bosses_defeated = list


func is_boss_defeated(boss_id: String) -> bool:
	return bosses_defeated.has(boss_id)


## Returns the zone exit at tile `t` or an empty Dictionary.
func exit_at(t: Vector2i) -> Dictionary:
	if zone == null:
		return {}
	for e: Dictionary in zone.exits:
		var et: Variant = parse_tile_coord(e.get("tile"))
		if et != null and et == t:
			return e
	return {}


## True when the exit's required boss (if any) has been defeated.
func is_exit_unlocked(exit: Dictionary) -> bool:
	var req: String = str(exit.get("requires_boss", ""))
	return req.is_empty() or bosses_defeated.has(req)


## Checks whether the entity stands on an exit tile. Emits `floor_cleared` or
## `exit_locked` once per entry onto the tile and returns that event; returns {}
## when off any exit, still on the same exit, or the entity is missing/dead.
func check_exit(entity_id: int) -> Dictionary:
	var entity: Entity = get_entity(entity_id)
	if entity == null or entity.dead:
		_exit_tiles.erase(entity_id)
		return {}
	var t: Vector2i = entity.tile()
	var exit: Dictionary = exit_at(t)
	if exit.is_empty():
		_exit_tiles.erase(entity_id)
		return {}
	if _exit_tiles.get(entity_id) == t:
		return {}
	_exit_tiles[entity_id] = t
	var label: String = str(exit.get("label", ""))
	var ev: Dictionary
	if is_exit_unlocked(exit):
		_clear_swing(entity)
		ev = {
			"type": "floor_cleared",
			"tick": tick_count,
			"to_zone": str(exit.get("to_zone", "")),
			"label": label,
			"tile": t,
		}
	else:
		ev = {
			"type": "exit_locked",
			"tick": tick_count,
			"boss": str(exit.get("requires_boss", "")),
			"tile": t,
			"label": label,
		}
	_events.append(ev)
	return ev


## Returns the zone NPC with id `npc_id` or an empty Dictionary.
func get_npc(npc_id: String) -> Dictionary:
	if zone == null or npc_id.is_empty():
		return {}
	for n: Dictionary in zone.npcs:
		if str(n.get("id", "")) == npc_id:
			return n
	return {}


## Centre of an NPC's tile in entity (tile) units, or Vector2.INF if the tile is invalid.
static func npc_center(npc: Dictionary) -> Vector2:
	var t: Variant = parse_tile_coord(npc.get("tile"))
	if t == null:
		return Vector2.INF
	return tile_center(t)


## Interaction range in tiles from balance key `npc_interact_range` (-1 when missing).
func npc_interact_range() -> float:
	if registry == null:
		return -1.0
	var val: Variant = registry.get_balance("npc_interact_range")
	if val == null or not (val is float or val is int):
		return -1.0
	return float(val)


## True when the live player entity is within `npc_interact_range` tiles of the NPC
## tile centre. False for an unknown NPC, a missing/dead player or a missing range key.
func npc_in_range(player_id: int, npc_id: String) -> bool:
	var entity: Entity = get_entity(player_id)
	if entity == null or entity.dead:
		return false
	var npc := get_npc(npc_id)
	if npc.is_empty():
		return false
	var center := npc_center(npc)
	if not center.is_finite():
		return false
	var max_range := npc_interact_range()
	if max_range < 0.0:
		return false
	return entity.pos.distance_to(center) <= max_range + 1e-6


## The zone NPC whose tile centre is nearest `pos` (entity units) within `radius`, or {}.
## Ties go to the NPC listed first in the zone data.
func npc_at(pos: Vector2, radius: float) -> Dictionary:
	if zone == null or radius < 0.0 or not pos.is_finite():
		return {}
	var best: Dictionary = {}
	var best_dist: float = INF
	for n: Dictionary in zone.npcs:
		var center := npc_center(n)
		if not center.is_finite():
			continue
		var dist := center.distance_to(pos)
		if dist <= radius + 1e-6 and dist < best_dist - 1e-6:
			best = n
			best_dist = dist
	return best


func record_event(event: Dictionary) -> void:
	_events.append(event)


func get_entity(id: int) -> Entity:
	return entities.get(id, null)


func submit(cmd: Commands.Command) -> void:
	if cmd != null:
		_held_moves.erase(cmd.entity_id)
		_command_queue.append(cmd)


func stop_movement(entity_id: int) -> void:
	for cmd: Commands.Command in _command_queue.duplicate():
		if cmd.entity_id == entity_id and cmd is Commands.MoveTo:
			_command_queue.erase(cmd)
	_held_moves.erase(entity_id)
	_deferred_moves.erase(entity_id)
	var entity := get_entity(entity_id)
	if entity == null:
		return
	if entity.command is Commands.MoveTo or entity.command is Commands.AttackTarget:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		entity.path_goal = Vector2.INF


func submit_held_move(cmd: Commands.MoveTo) -> bool:
	var entity := get_entity(cmd.entity_id)
	if entity == null or entity.dead or zone == null:
		return false
	for pending: Commands.Command in _command_queue:
		if pending.entity_id != cmd.entity_id:
			continue
		if pending is Commands.CastSkill or pending is Commands.Dash:
			return false
		if pending is Commands.AttackTarget:
			var target := get_entity((pending as Commands.AttackTarget).target_id)
			if target != null and not target.dead:
				return false
	if not zone.is_walkable(cmd.target):
		return false
	var origin := [zone, zone.navigation_revision, entity.tile()]
	var rejected: Dictionary = _rejected_held_moves.get(cmd.entity_id, {})
	if rejected.get("origin") != origin:
		rejected = {"origin": origin, "targets": {}}
		_rejected_held_moves[cmd.entity_id] = rejected
	if rejected.targets.has(cmd.target):
		return false
	if zone.find_path(entity.tile(), cmd.target).is_empty():
		rejected.targets[cmd.target] = true
		return false
	if _held_moves.has(cmd.entity_id):
		_command_queue.erase(_held_moves[cmd.entity_id])
	_held_moves[cmd.entity_id] = cmd
	_command_queue.append(cmd)
	return true


func drain_events() -> Array[Dictionary]:
	var result: Array[Dictionary] = _events.duplicate()
	_events.clear()
	return result


func step(dt: float) -> void:
	if dt <= 0.0:
		return
	_accumulator += dt
	while _accumulator >= _tick_len - 1e-9:
		_accumulator -= _tick_len
		if _accumulator < 0.0:
			_accumulator = 0.0
		_tick()


func _tick() -> void:
	tick_count += 1
	for id: Variant in _deferred_moves.keys():
		var entity: Entity = get_entity(id)
		if entity == null or entity.dead:
			_deferred_moves.erase(id)
		elif entity.swing_phase.is_empty() and not (entity.command is Commands.Dash or entity.command is Commands.CastSkill):
			var move: Commands.MoveTo = _deferred_moves[id]
			_deferred_moves.erase(id)
			_apply_command(entity, move)
	var pending: Array[Commands.Command] = _command_queue.duplicate()
	_command_queue.clear()
	var held_moves := _held_moves.values()
	_held_moves.clear()
	for cmd: Commands.Command in pending:
		if cmd == null:
			continue
		var entity: Entity = get_entity(cmd.entity_id)
		if entity == null or entity.dead:
			continue
		if held_moves.has(cmd) and (zone == null or zone.find_path(entity.tile(), (cmd as Commands.MoveTo).target).is_empty()):
			continue
		_apply_command(entity, cmd)
	for key: Variant in spawn_timers:
		var timers: Array = spawn_timers[key]
		for i in range(timers.size()):
			timers[i] = maxf(0.0, float(timers[i]) - _tick_len)
	_update_entities()
	_update_spawn_areas()
	_respawn_ruin_guardian()
	_check_player_exits()


func _check_player_exits() -> void:
	if zone == null or zone.exits.is_empty():
		return
	var ids: Array = entities.keys()
	ids.sort()
	for id: Variant in ids:
		var entity: Entity = entities[id]
		if entity.kind == "player":
			check_exit(entity.id)


func _apply_command(entity: Entity, cmd: Commands.Command) -> void:
	if cmd is Commands.MoveTo and entity.command is Commands.MoveTo and (zone == null or zone.find_path(entity.tile(), cmd.target).is_empty()):
		return
	if cmd is Commands.MoveTo and (not entity.swing_phase.is_empty() or entity.command is Commands.Dash or entity.command is Commands.CastSkill):
		if zone != null and not zone.find_path(entity.tile(), cmd.target).is_empty() and (entity.command is Commands.Dash or can_move_to(entity, cmd)):
			_deferred_moves[entity.id] = cmd
		return
	if entity.command is Commands.Dash and not (cmd is Commands.CastSkill or cmd is Commands.Dash):
		return
	if entity.command is Commands.CastSkill and (cmd is Commands.MoveTo or cmd is Commands.AttackTarget):
		return
	if not entity.swing_phase.is_empty() and entity.command is Commands.AttackTarget and cmd is Commands.AttackTarget and cmd.target_id == entity.command.target_id:
		return
	if not entity.swing_phase.is_empty() and not (cmd is Commands.MoveTo or cmd is Commands.AttackTarget or cmd is Commands.CastSkill or cmd is Commands.Dash):
		return
	var old_command := entity.command
	var old_path := entity.path.duplicate()
	var old_path_index := entity.path_index
	var old_path_goal := entity.path_goal

	var handler: Callable = _begin_handlers.get(cmd.get_script(), Callable())
	if not handler.is_valid():
		if not entity.swing_phase.is_empty():
			return
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return

	var accepted: bool = handler.call(entity, cmd)
	if accepted:
		if not entity.enemy_type_id.is_empty():
			entity.state = "idle"
			entity.target_id = 0
	elif cmd is Commands.MoveTo or cmd is Commands.AttackTarget or not entity.swing_phase.is_empty():
		entity.command = old_command
		entity.path.assign(old_path)
		entity.path_index = old_path_index
		entity.path_goal = old_path_goal


func _update_entities() -> void:
	var ids: Array = entities.keys()
	ids.sort()
	for id: Variant in ids:
		var entity: Entity = entities[id]
		if entity.dead:
			_clear_swing(entity)
			_deferred_moves.erase(entity.id)
			continue
		if entity.command is Commands.AttackTarget:
			var target: Entity = get_entity(entity.command.target_id)
			if target == null or target.dead:
				entity.command = null
				entity.path.clear()
				entity.path_index = 0
		if not entity.buffs.is_empty():
			var active_buffs: Array[Dictionary] = []
			for buff: Dictionary in entity.buffs:
				var expires: float = float(buff.get("expires_tick", 0.0))
				if float(tick_count) < expires - 1e-9:
					active_buffs.append(buff)
			entity.buffs = active_buffs
		if not entity.swing_phase.is_empty():
			_update_swing(entity)
			if not entity.swing_phase.is_empty():
				continue
			if _deferred_moves.has(entity.id):
				continue
		# Active command takes priority over AI; when no command is active, EnemyAI drives the entity.
		if entity.command != null:
			var handler: Callable = _update_handlers.get(entity.command.get_script(), Callable())
			if handler.is_valid():
				handler.call(entity, entity.command)
			else:
				entity.command = null
				entity.path.clear()
				entity.path_index = 0
		elif entity.kind == "enemy" and not entity.enemy_type_id.is_empty():
			EnemyAI.update(self, entity)


func movement_path(from: Vector2i, target_tile: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if zone == null:
		return path
	path = zone.find_path(from, target_tile)
	if path.is_empty():
		var alt_tile: Vector2i = zone.nearest_reachable(from, target_tile)
		if alt_tile != Vector2i(-1, -1):
			path = zone.find_path(from, alt_tile)
	return path


func can_move_to(entity: Entity, cmd: Commands.MoveTo) -> bool:
	var path := movement_path(entity.tile(), cmd.target)
	if path.is_empty():
		return false
	if path.size() > 1:
		return true
	var goal := Vector2.INF
	if cmd.point.is_finite() and _tile_of(cmd.point) == path[0] and zone.is_walkable(path[0]):
		goal = cmd.point
	return not entity.pos.is_equal_approx(waypoint_position(path, 0, goal))


## Paths the entity toward target_tile with A* (8-way, no corner cutting),
## then string-pulls the tile path so it walks straight segments. When
## goal_point is finite, walkable and inside the reached tile, it becomes the
## exact final waypoint; otherwise the last tile's centre is.
func path_entity_to_tile(entity: Entity, target_tile: Vector2i, goal_point: Vector2 = Vector2.INF) -> void:
	entity.path_goal = Vector2.INF
	if zone == null:
		entity.path.clear()
		entity.path_index = 0
		entity.command = null
		return

	var path := movement_path(entity.tile(), target_tile)

	if path.is_empty():
		entity.path.clear()
		entity.path_index = 0
		return

	var goal := Vector2.INF
	if goal_point.is_finite() and _tile_of(goal_point) == path[path.size() - 1] and zone.is_walkable(_tile_of(goal_point)):
		goal = goal_point
	entity.path_goal = goal

	if path.size() == 1:
		entity.path = path
		entity.path_index = 0
		var dest := waypoint_position(path, 0, goal)
		if entity.pos.is_equal_approx(dest):
			entity.pos = dest
		return

	var avoid_safe: bool = not entity.enemy_type_id.is_empty()
	# Skip the start tile's centre when the entity can head straight on.
	var start_index: int = 1 if _segment_clear(zone, entity.pos, waypoint_position(path, 1, goal), avoid_safe) else 0
	if path_smoothing:
		var anchor: Vector2 = entity.pos if start_index == 1 else tile_center(path[0])
		path = smooth_path(zone, path, anchor, goal, avoid_safe)
	entity.path = path
	entity.path_index = start_index


## Waypoint i of a tile path: the tile centre, or goal for the last tile when
## goal is finite.
static func waypoint_position(tiles: Array[Vector2i], i: int, goal: Vector2 = Vector2.INF) -> Vector2:
	if i == tiles.size() - 1 and goal.is_finite() and _tile_of(goal) == tiles[i]:
		return goal
	return tile_center(tiles[i])


## String pulling: from anchor (standing in tiles[0]), keeps only the tiles
## whose waypoints cannot be skipped by a straight walkable segment. The first
## and last tiles are always kept. With avoid_safe, shortcuts never enter a
## safe tile (so safe tiles on the raw path stay as waypoints).
static func smooth_path(
	p_zone: Zone,
	tiles: Array[Vector2i],
	anchor: Vector2,
	goal: Vector2 = Vector2.INF,
	avoid_safe: bool = false
) -> Array[Vector2i]:
	var n: int = tiles.size()
	if n <= 2 or p_zone == null:
		return tiles.duplicate()
	var out: Array[Vector2i] = [tiles[0]]
	var i: int = 0
	var from_pos: Vector2 = anchor
	while i < n - 1:
		var j: int = i + 1
		while j + 1 < n and _segment_clear(p_zone, from_pos, waypoint_position(tiles, j + 1, goal), avoid_safe):
			j += 1
		out.append(tiles[j])
		from_pos = waypoint_position(tiles, j, goal)
		i = j
	return out


static func _segment_clear(p_zone: Zone, p0: Vector2, p1: Vector2, avoid_safe: bool) -> bool:
	if not DashRules.is_segment_walkable(p0, p1, p_zone):
		return false
	if avoid_safe and p_zone.segment_crosses_safe(p0, p1, _tile_of(p0)):
		return false
	return true


static func _tile_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x)), int(floor(p.y)))


func step_entity_along_path(entity: Entity, max_dist: float) -> void:
	var remaining_dist: float = max_dist
	while remaining_dist > 0.0 and (entity.command != null or not entity.enemy_type_id.is_empty()):
		if entity.path_index >= entity.path.size():
			break

		var target_pos: Vector2 = waypoint_position(entity.path, entity.path_index, entity.path_goal)
		var to_target: Vector2 = target_pos - entity.pos
		var dist: float = to_target.length()

		if zone != null and not DashRules.is_segment_walkable(entity.pos, target_pos, zone):
			entity.command = null
			entity.path.clear()
			entity.path_index = 0
			break

		if dist > 0.0:
			entity.facing_dir = to_target / dist

		if dist <= remaining_dist:
			entity.pos = target_pos
			if entity.kind == "player" and dist > 0.0:
				entity.walking_distance += dist
				entity.walking_tick = tick_count
				entity.walking_direction = to_target / dist
			remaining_dist -= dist
			if remaining_dist < 0.0:
				remaining_dist = 0.0
			entity.path_index += 1
			if entity.path_index >= entity.path.size():
				break
		else:
			var step_move: Vector2 = (to_target / dist) * remaining_dist
			var next_pos: Vector2 = entity.pos + step_move
			if zone != null and not DashRules.is_segment_walkable(entity.pos, next_pos, zone):
				entity.command = null
				entity.path.clear()
				entity.path_index = 0
				break
			entity.pos = next_pos
			if entity.kind == "player":
				entity.walking_distance += step_move.length()
				entity.walking_tick = tick_count
				entity.walking_direction = step_move.normalized()
			if entity.path_index == entity.path.size() - 1 and entity.pos.distance_to(target_pos) <= arrival_epsilon:
				entity.path_index += 1
			remaining_dist = 0.0


func _begin_move_to(entity: Entity, cmd: Commands.MoveTo) -> bool:
	path_entity_to_tile(entity, cmd.target, cmd.point)
	if entity.path.is_empty():
		entity.command = null
		return false
	if entity.path.size() == 1 and entity.pos.is_equal_approx(waypoint_position(entity.path, 0, entity.path_goal)):
		entity.command = null
		return false
	entity.command = cmd
	return true


func _update_move_to(entity: Entity, _cmd: Commands.MoveTo) -> void:
	if entity.path.is_empty():
		entity.command = null
		return

	step_entity_along_path(entity, entity.speed * _tick_len)
	if entity.path_index >= entity.path.size():
		entity.command = null


func _begin_attack_target(entity: Entity, cmd: Commands.AttackTarget) -> bool:
	if cmd.target_id == entity.id:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return false

	var target: Entity = get_entity(cmd.target_id)
	if target == null or target.dead:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return false

	var attack_range: float = _get_attack_range(entity)
	var attack_interval: float = _get_attack_interval(entity)
	if attack_range <= 0.0 or attack_interval <= 0.0:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return false

	entity.command = cmd
	var dist: float = entity.pos.distance_to(target.pos)
	if dist > attack_range + 1e-9:
		cmd.last_target_tile = target.tile()
		path_entity_to_tile(entity, cmd.last_target_tile, _attack_path_goal(target))
	else:
		entity.path.clear()
		entity.path_index = 0
		entity.path_goal = Vector2.INF
		cmd.last_target_tile = Vector2i(-1, -1)
	return true


func _update_attack_target(entity: Entity, cmd: Commands.AttackTarget) -> void:
	if cmd.target_id == entity.id:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return

	var target: Entity = get_entity(cmd.target_id)
	if target == null or target.dead:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return

	var attack_range: float = _get_attack_range(entity)
	var attack_interval: float = _get_attack_interval(entity)
	if attack_range <= 0.0 or attack_interval <= 0.0:
		entity.command = null
		entity.path.clear()
		entity.path_index = 0
		return

	var dist: float = entity.pos.distance_to(target.pos)

	if dist > attack_range + 1e-9:
		var target_tile := target.tile()
		var target_goal := _attack_path_goal(target)
		if cmd.last_target_tile != target_tile:
			cmd.last_target_tile = target_tile
			path_entity_to_tile(entity, target_tile, target_goal)
		elif not entity.path.is_empty() and entity.path[-1] == target_tile:
			var last_index := entity.path.size() - 1
			var anchor := entity.pos
			if entity.path_index < last_index:
				anchor = tile_center(entity.path[last_index - 1])
			if _segment_clear(zone, anchor, target.pos, not entity.enemy_type_id.is_empty()):
				entity.path_goal = target_goal
				entity.path_index = mini(entity.path_index, last_index)
			elif entity.path_index >= entity.path.size():
				path_entity_to_tile(entity, target_tile, target_goal)

		step_entity_along_path(entity, entity.speed * _tick_len)
		dist = entity.pos.distance_to(target.pos)

	if dist <= attack_range + 1e-9:
		entity.path.clear()
		entity.path_index = 0
		cmd.last_target_tile = Vector2i(-1, -1)
		if tick_count >= entity.attack_ready_tick - 1e-9:
			if entity.kind == "player":
				if float(tick_count) < entity.swing_next_start_tick - 1e-9:
					return
				_start_swing(entity, target)
			else:
				_perform_attack(entity, target)
			var interval_ticks: float = attack_interval / _tick_len
			if entity.attack_ready_tick <= float(tick_count - 1) + 1e-9:
				entity.attack_ready_tick = float(tick_count) + interval_ticks
			else:
				entity.attack_ready_tick += interval_ticks


func _attack_path_goal(target: Entity) -> Vector2:
	if target.pos == tile_center(target.tile()):
		return Vector2.INF
	return target.pos


func _swing_facing(direction: Vector2, fallback: String = "down") -> String:
	var octant := Facing.octant(direction)
	if octant == Facing.NONE:
		return fallback
	return ["right", "right", "down", "left", "left", "left", "up", "right"][octant]


func _start_swing(entity: Entity, target: Entity) -> void:
	var aim := target.pos - entity.pos
	var fallback := _swing_facing(entity.facing_dir)
	entity.swing_facing = _swing_facing(aim, fallback)
	if aim.is_zero_approx():
		aim = entity.facing_dir
	if aim.is_zero_approx():
		aim = Vector2.DOWN
	entity.swing_aim = aim.normalized()
	entity.facing_dir = entity.swing_aim
	entity.swing_id = _next_swing_id
	_next_swing_id += 1
	entity.swing_start_tick = tick_count
	entity.swing_target_id = target.id
	entity.swing_phase = "attacking"
	entity.swing_struck = false
	entity.swing_next_start_tick = float(tick_count) + (_swing_attack_s + _swing_recovery_s) / _tick_len
	_events.append({"type": "swing_start", "tick": tick_count, "entity": entity.id, "swing_id": entity.swing_id, "target": target.id, "aim": entity.swing_aim, "facing": entity.swing_facing, "attack_s": _swing_attack_s, "recovery_s": _swing_recovery_s, "strike_s": _swing_strike_s})
	if _swing_strike_s <= 0.0:
		_update_swing(entity)


func _update_swing(entity: Entity) -> void:
	var elapsed := float(tick_count - entity.swing_start_tick) * _tick_len
	if not entity.swing_struck and elapsed >= _swing_strike_s - 1e-9:
		entity.swing_struck = true
		var target := get_entity(entity.swing_target_id)
		var hit := false
		if target != null and not target.dead:
			var offset := target.pos - entity.pos
			var facing := _swing_facing(offset, entity.swing_facing)
			hit = offset.length() <= _get_attack_range(entity) + 1e-9 and facing == entity.swing_facing
		_events.append({"type": "swing_strike", "tick": tick_count, "entity": entity.id, "swing_id": entity.swing_id, "target": entity.swing_target_id, "aim": entity.swing_aim, "facing": entity.swing_facing, "hit": hit})
		if hit:
			_perform_attack(entity, target)
	if elapsed >= _swing_attack_s + _swing_recovery_s - 1e-9:
		_clear_swing(entity)
	elif elapsed >= _swing_attack_s - 1e-9:
		entity.swing_phase = "recovering"


func _clear_swing(entity: Entity) -> void:
	entity.swing_phase = ""
	entity.swing_target_id = 0


func _get_attack_range(entity: Entity) -> float:
	if entity.stats != null and entity.stats.attack_range > 0.0:
		return entity.stats.attack_range
	if registry != null and not entity.kind.is_empty():
		var val: Variant = registry.get_balance(entity.kind + ".attack_range")
		if val != null and float(val) > 0.0:
			return float(val)
	push_error("Entity %d (kind '%s') missing attack_range in stats or data" % [entity.id, entity.kind])
	return 0.0


func _get_attack_interval(entity: Entity) -> float:
	if entity.stats != null and entity.stats.attack_interval > 0.0:
		return entity.stats.attack_interval
	if registry != null and not entity.kind.is_empty():
		var val: Variant = registry.get_balance(entity.kind + ".attack_interval")
		if val != null and float(val) > 0.0:
			return float(val)
	push_error("Entity %d (kind '%s') missing attack_interval in stats or data" % [entity.id, entity.kind])
	return 0.0


func apply_damage(source_id: int, target: Entity, amount: float) -> void:
	if target == null or target.dead:
		return
	var final_amount := amount
	if target.state == "recovery" and target.recovery_damage_mult != 1.0:
		final_amount = amount * target.recovery_damage_mult
	var previous_hp := target.hp
	target.hp -= final_amount
	_events.append({
		"type": "damage",
		"tick": tick_count,
		"source": source_id,
		"target": target.id,
		"amount": final_amount,
	})
	if target.hp <= 0.0:
		var source := get_entity(source_id)
		if _qualifies_for_slime_quest(target, source):
			if not slime_defeat_commit.is_valid() or not bool(slime_defeat_commit.call("defeat", "character:%d" % source_id)):
				target.hp = previous_hp
				_events.append({"type": "slime_quest_save_failed", "tick": tick_count})
				return
		if _qualifies_for_bat_quest(target, source):
			if not bat_defeat_commit.is_valid() or not bool(bat_defeat_commit.call("defeat", "character:%d" % source_id)):
				target.hp = previous_hp
				_events.append({"type": "bat_quest_save_failed", "tick": tick_count})
				return
		var committed_ruin := false
		if target.spawn_id == "floor1_ruin_guardian" and ruin_diamond_commit.is_valid():
			if not _commit_ruin_guardian(target):
				target.hp = previous_hp
				_events.append({"type": "ruin_diamond_save_failed", "tick": tick_count})
				return
			committed_ruin = true
		target.dead = true
		_events.append({
			"type": "death",
			"tick": tick_count,
			"target": target.id,
			"source": source_id,
		})
		_award_defeat_xp(source_id, target)
		_handle_entity_death(target, committed_ruin)


func _qualifies_for_slime_quest(target: Entity, source: Entity) -> bool:
	if target.enemy_type_id != "bog_slime":
		return false
	if source == null or source.kind != "player":
		return false
	if str(quest_flags.get("q12_slime.state", "not_started")) != "active":
		return false
	return int(quest_flags.get("q12_slime.count", 0)) < 3


func _qualifies_for_bat_quest(target: Entity, source: Entity) -> bool:
	if target.enemy_type_id != "cinder_bat":
		return false
	if source == null or source.kind != "player":
		return false
	if str(quest_flags.get("q13_bat.state", "not_started")) != "active":
		return false
	return int(quest_flags.get("q13_bat.count", 0)) < 3


func _commit_ruin_guardian(guardian: Entity) -> bool:
	if inventory == null or item_db == null or rng == null or not item_db.has_loot_table(guardian.enemy_type_id):
		return false
	var recipient: Entity = null
	for entity: Entity in entities.values():
		if entity.kind == "player" and not entity.dead:
			recipient = entity
			break
	if recipient == null:
		return false
	var snapshot := inventory.to_dict()
	var was_defeated := bosses_defeated.has(guardian.spawn_id)
	var eff_zone := zone_id if not zone_id.is_empty() else "floor1"
	var drops := Loot.roll(guardian.enemy_type_id, eff_zone, inventory, rng, item_db)
	var owner := "character:%d" % recipient.id
	var diamond_found := false
	var picked_up := true
	for uid: int in drops:
		if inventory.def_id_of(uid) == "quest_diamond":
			diamond_found = true
		if not inventory.pickup(uid, owner):
			picked_up = false
	if not was_defeated:
		bosses_defeated.append(guardian.spawn_id)
	if not diamond_found or not picked_up or not bool(ruin_diamond_commit.call(owner)):
		inventory.restore(snapshot)
		if not was_defeated:
			bosses_defeated.erase(guardian.spawn_id)
		return false
	if not was_defeated:
		_events.append({"type": "boss_defeated", "tick": tick_count, "boss": guardian.spawn_id, "entity": guardian.id, "enemy_type": guardian.enemy_type_id})
	_events.append({"type": "ruin_diamond_acquired", "tick": tick_count, "items": drops})
	return true


static func xp_threshold(progression: Variant, level: int) -> int:
	if not (progression is Dictionary):
		return 0
	var first_xp := int(progression.get("first_level_xp", 0))
	var increment := int(progression.get("level_xp_increment", 0))
	if first_xp <= 0 or increment < 0:
		return 0
	return first_xp + (level - 1) * increment


func _award_defeat_xp(source_id: int, target: Entity) -> void:
	if target.kind != "enemy" or target.is_boss or registry == null:
		return
	var source := get_entity(source_id)
	if source == null or source.kind != "player" or source.dead or source.stats == null:
		return
	if not registry.has_entry("enemies", target.enemy_type_id):
		return
	var enemy_data: Dictionary = registry.get_entry("enemies", target.enemy_type_id)
	var reward := int(enemy_data.get("xp_reward", 0))
	var progression: Variant = registry.get_balance("progression")
	if reward <= 0:
		return
	var threshold := xp_threshold(progression, source.level)
	if threshold <= 0:
		return
	source.xp += reward
	while source.xp >= threshold:
		source.xp -= threshold
		source.level += 1
		source.stats.max_hp += float(progression.get("max_hp_per_level", 0.0))
		source.stats.atk += float(progression.get("atk_per_level", 0.0))
		source.stats.defense += float(progression.get("defense_per_level", 0.0))
		threshold = xp_threshold(progression, source.level)


func effective_stats(entity: Entity) -> Stats:
	if entity == null:
		return null
	var base := entity.stats
	if base == null and registry != null and not entity.kind.is_empty():
		var kind_data: Variant = registry.get_balance(entity.kind)
		if kind_data is Dictionary:
			base = Stats.from_dict(kind_data)
	if base == null:
		return null

	var eff := base.duplicate()
	if entity.kind == "player" and inventory != null:
		eff = inventory.equipped_stats(eff, "character:%d" % entity.id)
	for buff: Dictionary in entity.buffs:
		var expires: float = float(buff.get("expires_tick", 0.0))
		if float(tick_count) >= expires - 1e-9:
			continue
		var stat_name: String = str(buff.get("stat", ""))
		var mult: float = float(buff.get("mult", 1.0))
		match stat_name:
			"atk":
				eff.atk *= mult
			"defense":
				eff.defense *= mult
			"max_hp":
				eff.max_hp *= mult
			"attack_range":
				eff.attack_range *= mult
			"attack_interval":
				eff.attack_interval *= mult
			"weapon_damage":
				eff.weapon_damage *= mult
	return eff


func apply_heal(source_id: int, target: Entity, amount: float) -> float:
	if target == null or target.dead:
		return 0.0
	var max_hp: float = 0.0
	var eff := effective_stats(target)
	if eff != null and eff.max_hp > 0.0:
		max_hp = eff.max_hp
	elif target.stats != null and target.stats.max_hp > 0.0:
		max_hp = target.stats.max_hp
	elif registry != null and not target.kind.is_empty():
		var val: Variant = registry.get_balance(target.kind + ".max_hp")
		if val != null:
			max_hp = float(val)

	var old_hp := target.hp
	target.hp = minf(max_hp, target.hp + amount)
	var healed := target.hp - old_hp
	_events.append({
		"type": "heal",
		"tick": tick_count,
		"source": source_id,
		"target": target.id,
		"amount": healed,
	})
	return healed


func _perform_attack(attacker: Entity, target: Entity) -> void:
	var attacker_stats := effective_stats(attacker)
	if attacker_stats == null:
		push_error("Entity %d cannot attack without usable stats" % attacker.id)
		attacker.command = null
		return
	var target_stats := effective_stats(target)
	var damage: float = Combat.compute_damage(attacker_stats, target_stats, registry)
	apply_damage(attacker.id, target, damage)


func _begin_cast_skill(entity: Entity, cmd: Commands.CastSkill) -> bool:
	if not entity.skills.has(cmd.slot):
		_events.append({
			"type": "cast_failed",
			"tick": tick_count,
			"source": entity.id,
			"slot": cmd.slot,
			"reason": "unknown_slot",
		})
		return false

	var skill_id: String = entity.skills.get(cmd.slot, "")
	if skill_id.is_empty() or registry == null or not registry.has_entry("skills", skill_id):
		_events.append({
			"type": "cast_failed",
			"tick": tick_count,
			"source": entity.id,
			"slot": cmd.slot,
			"reason": "unknown_skill",
		})
		return false

	var skill: Dictionary = registry.get_entry("skills", skill_id)
	var errors: Array[String] = SkillSystem.validate_skill(skill)
	if not errors.is_empty():
		for err in errors:
			push_error("Skill '%s' invalid: %s" % [skill_id, err])
		_events.append({
			"type": "cast_failed",
			"tick": tick_count,
			"source": entity.id,
			"slot": cmd.slot,
			"reason": "invalid_skill",
		})
		return false

	var to_aim := cmd.aim - entity.pos
	if to_aim.is_zero_approx() or not to_aim.is_finite():
		_events.append({
			"type": "cast_failed",
			"tick": tick_count,
			"source": entity.id,
			"slot": cmd.slot,
			"reason": "zero_direction",
		})
		return false

	var ready_tick: float = entity.skill_ready_ticks.get(cmd.slot, 0.0)
	if float(tick_count) < ready_tick - 1e-9:
		_events.append({
			"type": "cast_failed",
			"tick": tick_count,
			"source": entity.id,
			"slot": cmd.slot,
			"reason": "cooldown",
		})
		return false

	if entity.command is Commands.CastSkill or entity.command is Commands.Dash or not entity.swing_phase.is_empty():
		return false
	entity.path.clear()
	entity.path_index = 0

	var cast_time_s: float = float(skill.get("cast_time_s", 0.0))
	var cast_ticks: int = int(round(cast_time_s / _tick_len))
	if cast_ticks <= 0:
		entity.command = cmd
		_resolve_cast_skill(entity, cmd, skill)
		entity.command = null
	else:
		cmd.resolve_tick = tick_count + cast_ticks - 1
		entity.command = cmd
	return true


func _update_cast_skill(entity: Entity, cmd: Commands.CastSkill) -> void:
	if tick_count >= cmd.resolve_tick:
		var skill_id: String = entity.skills.get(cmd.slot, "")
		var skill: Dictionary = registry.get_entry("skills", skill_id)
		_resolve_cast_skill(entity, cmd, skill)
		entity.command = null


func _begin_dash(entity: Entity, cmd: Commands.Dash) -> bool:
	var dash_data: Variant = null
	if registry != null:
		dash_data = registry.get_balance("dash")

	var param_errors: Array[String] = []
	if not (dash_data is Dictionary):
		param_errors.append("dash balance config missing or not a Dictionary")
	else:
		param_errors = DashRules.validate_params(dash_data as Dictionary)

	if not param_errors.is_empty():
		for err in param_errors:
			push_error("Dash invalid: %s" % err)
		_events.append({
			"type": "dash_failed",
			"tick": tick_count,
			"source": entity.id,
			"reason": "invalid_params",
		})
		return false

	if cmd.aim.is_zero_approx() or not cmd.aim.is_finite():
		_events.append({
			"type": "dash_failed",
			"tick": tick_count,
			"source": entity.id,
			"reason": "invalid_aim",
		})
		return false

	cmd.aim = cmd.aim.normalized()

	if float(tick_count) < entity.dash_ready_tick - 1e-9:
		_events.append({
			"type": "dash_failed",
			"tick": tick_count,
			"source": entity.id,
			"reason": "cooldown",
		})
		return false

	if entity.command is Commands.CastSkill or entity.command is Commands.Dash or not entity.swing_phase.is_empty():
		return false
	var dash_dict: Dictionary = dash_data as Dictionary
	var distance_tiles: float = float(dash_dict.get("distance_tiles", 0.0))
	var duration_s: float = float(dash_dict.get("duration_s", 0.0))
	var cooldown_s: float = float(dash_dict.get("cooldown_s", 0.0))

	var cd_ticks: float = cooldown_s / _tick_len
	entity.dash_ready_tick = float(tick_count) + cd_ticks

	entity.path.clear()
	entity.path_index = 0

	var from_pos: Vector2 = entity.pos
	var to_pos: Vector2 = DashRules.compute_end_position(from_pos, cmd.aim, distance_tiles, zone)

	var nominal_speed: float = distance_tiles / duration_s
	var real_distance: float = from_pos.distance_to(to_pos)
	var real_duration_s: float = real_distance / nominal_speed if nominal_speed > 0.0 else 0.0
	var step_dist: float = nominal_speed * _tick_len

	var duration_ticks: int = 1
	if real_distance > 1e-6 and step_dist > 0.0:
		duration_ticks = int(ceil(real_distance / step_dist - 1e-9))
		if duration_ticks < 1:
			duration_ticks = 1

	cmd.from = from_pos
	cmd.to = to_pos
	cmd.distance = real_distance
	cmd.duration_s = real_duration_s

	entity.command = cmd

	_events.append({
		"type": "dash",
		"tick": tick_count,
		"entity": entity.id,
		"from": from_pos,
		"to": to_pos,
		"duration_ticks": duration_ticks,
	})
	return true


func _update_dash(entity: Entity, cmd: Commands.Dash) -> void:
	if entity.dead:
		entity.command = null
		return

	var to_target: Vector2 = cmd.to - entity.pos
	var dist_to_target: float = to_target.length()

	var speed: float = 0.0
	if cmd.duration_s > 1e-9:
		speed = cmd.distance / cmd.duration_s
	var max_dist_this_tick: float = speed * _tick_len

	if dist_to_target <= max_dist_this_tick + 0.001:
		if zone != null and not DashRules.is_segment_walkable(entity.pos, cmd.to, zone):
			entity.command = null
			return
		entity.pos = cmd.to
		entity.command = null
		return

	var dir: Vector2 = to_target / dist_to_target
	var remaining := max_dist_this_tick
	var max_step := 0.5
	while remaining > 1e-9:
		var step := minf(max_step, remaining)
		var next_pos := entity.pos + dir * step
		if zone != null and not DashRules.is_segment_walkable(entity.pos, next_pos, zone):
			entity.command = null
			return
		entity.pos = next_pos
		remaining -= step



func get_entities_in_shape(
	shape_def: Dictionary,
	origin: Vector2,
	dir: Vector2,
	ignore_id: int = -1,
	target_kind: String = ""
) -> Array[Entity]:
	var result: Array[Entity] = []
	var sorted_ids: Array = entities.keys()
	sorted_ids.sort()
	for other_id: Variant in sorted_ids:
		var other: Entity = entities[other_id]
		if other.id == ignore_id or other.dead:
			continue
		if not target_kind.is_empty() and other.kind != target_kind:
			continue
		if SkillSystem.in_shape(shape_def, origin, dir, other.pos):
			result.append(other)
	return result


func apply_attack_shape_damage(
	attacker: Entity,
	shape_def: Dictionary,
	origin: Vector2,
	dir: Vector2,
	mult: float = 1.0,
	target_kind: String = ""
) -> Array[Entity]:
	var hit_targets := get_entities_in_shape(shape_def, origin, dir, attacker.id, target_kind)
	var attacker_stats := effective_stats(attacker)
	for target: Entity in hit_targets:
		if target.dead:
			continue
		var target_stats := effective_stats(target)
		var base_dmg: float = Combat.compute_damage(attacker_stats, target_stats, registry)
		apply_damage(attacker.id, target, mult * base_dmg)
	return hit_targets


func _resolve_cast_skill(entity: Entity, cmd: Commands.CastSkill, skill: Dictionary) -> void:
	if entity.dead:
		return

	var cooldown_s: float = float(skill.get("cooldown_s", 0.0))
	var cd_ticks: float = cooldown_s / _tick_len
	entity.skill_ready_ticks[cmd.slot] = float(tick_count) + cd_ticks

	var skill_id: String = entity.skills.get(cmd.slot, "")
	_events.append({
		"type": "skill_cast",
		"tick": tick_count,
		"source": entity.id,
		"skill": skill_id,
		"slot": cmd.slot,
		"aim": cmd.aim - entity.pos,
	})

	var aim_offset := cmd.aim - entity.pos
	var hit_entities := get_entities_in_shape(skill, entity.pos, aim_offset, entity.id, str(skill.get("target_kind", "")))

	for effect: Dictionary in skill.get("effects", []):
		var eff_type: String = str(effect.get("type", ""))
		var target_mode: String = str(effect.get("target", ""))
		if target_mode.is_empty():
			if eff_type == "damage":
				target_mode = "hit"
			else:
				target_mode = "self"

		var targets: Array[Entity] = []
		if target_mode == "hit":
			targets = hit_entities
		elif target_mode == "self":
			if not entity.dead:
				targets = [entity]

		match eff_type:
			"damage":
				var mult: float = float(effect.get("mult", 1.0))
				var attacker_stats := effective_stats(entity)
				for target: Entity in targets:
					if target.dead:
						continue
					var target_stats := effective_stats(target)
					var base_dmg: float = Combat.compute_damage(attacker_stats, target_stats, registry)
					apply_damage(entity.id, target, mult * base_dmg)
			"heal":
				var amount: float = float(effect.get("amount", 0.0))
				for target: Entity in targets:
					if target.dead:
						continue
					apply_heal(entity.id, target, amount)
			"buff":
				var stat: String = str(effect.get("stat", ""))
				var mult: float = float(effect.get("mult", 1.0))
				var duration_s: float = float(effect.get("duration_s", 0.0))
				var duration_ticks: float = duration_s / _tick_len
				var expires_tick: int = tick_count + int(round(duration_ticks))
				for target: Entity in targets:
					if target.dead:
						continue
					target.buffs.append({
						"stat": stat,
						"mult": mult,
						"expires_tick": expires_tick,
					})
					_events.append({
						"type": "buff",
						"tick": tick_count,
						"source": entity.id,
						"target": target.id,
						"stat": stat,
						"mult": mult,
						"expires_tick": expires_tick,
					})


func _handle_entity_death(dead_entity: Entity, loot_committed: bool = false) -> void:
	_clear_swing(dead_entity)
	_deferred_moves.erase(dead_entity.id)
	if _area_entities.has(dead_entity.id):
		var slot: Dictionary = _area_entities[dead_entity.id]
		var timers: Array = spawn_timers[slot["key"]]
		timers[int(slot["index"])] = float(slot["delay"])
		_area_entities.erase(dead_entity.id)
	dead_entity.command = null
	dead_entity.path.clear()
	dead_entity.path_index = 0
	for entity: Entity in entities.values():
		if entity.command != null and entity.command.is_targeting(dead_entity.id):
			entity.command = null
			entity.path.clear()
			entity.path_index = 0

	if dead_entity.is_boss and not dead_entity.spawn_id.is_empty() and not bosses_defeated.has(dead_entity.spawn_id):
		bosses_defeated.append(dead_entity.spawn_id)
		_events.append({
			"type": "boss_defeated",
			"tick": tick_count,
			"boss": dead_entity.spawn_id,
			"entity": dead_entity.id,
			"enemy_type": dead_entity.enemy_type_id,
		})

	# Roll loot for enemy death
	if not loot_committed and dead_entity.kind == "enemy" and inventory != null and rng != null and item_db != null:
		if not dead_entity.enemy_type_id.is_empty() and item_db.has_loot_table(dead_entity.enemy_type_id):
			var tile := Vector2i(int(floor(dead_entity.pos.x)), int(floor(dead_entity.pos.y)))
			var eff_zone := zone_id if not zone_id.is_empty() else "floor1"
			var drops: Array[int] = Loot.roll(dead_entity.enemy_type_id, eff_zone, inventory, rng, item_db)
			if dead_entity.spawn_id == "floor1_ruin_guardian":
				for entity: Entity in entities.values():
					if entity.kind == "player" and not entity.dead:
						for uid: int in drops:
							inventory.pickup(uid, "character:%d" % entity.id)
						_events.append({"type": "ruin_diamond_acquired", "tick": tick_count, "items": drops})
						drops = []
						break
			if not drops.is_empty():
				_events.append({
					"type": "loot_drop",
					"tick": tick_count,
					"entity": dead_entity.id,
					"items": drops,
					"tile": tile,
				})
