class_name EntityLayer
extends Node2D

signal event_emitted(event: Dictionary)
signal visual_event_emitted(event: Dictionary)

class PlayerHPBar extends Node2D:
	var width: float = 24.0
	var height: float = 4.0
	var y_offset: float = -18.0
	var ratio: float = 1.0
	var bg_color := Color(0.1, 0.1, 0.1, 0.8)
	var fill_color := Color(0.2, 0.8, 0.2, 1.0)
	var border_color := Color(0.0, 0.0, 0.0, 0.9)

	func update_ratio(new_ratio: float) -> void:
		ratio = clampf(new_ratio, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		EntityView.draw_health_bar(self, width, height, y_offset, ratio, bg_color, fill_color, border_color)


var session: GameSession = null
var world: WorldSim = null
var zone_view: ZoneView = null
var registry: DataRegistry = null
var player_marker: Node2D = null
var player_hp_bar: PlayerHPBar = null
## Node enemy views are added to. MainView points this at the y-sorted Entities root so
## the player, enemies, boss and NPCs all sort by feet Y (null -> this layer).
var view_parent: Node = null

var views: Dictionary = {}
## Dead enemy views kept alive to play their death animation: id -> sim tick to free at.
var dying_until_tick: Dictionary = {}
var last_events: Array[Dictionary] = []

var telegraphs_root: Node2D = null
var floating_texts_root: Node2D = null
## Camera used for impact shakes (set by MainView; null in headless/unit setups).
var camera: GameCamera = null


func _ready() -> void:
	_init_containers()


func reset() -> void:
	for id_val: Variant in views.keys():
		var view: EntityView = views[id_val]
		if is_instance_valid(view):
			view.queue_free()
	views.clear()
	dying_until_tick.clear()

	if telegraphs_root != null:
		for child: Node in telegraphs_root.get_children():
			if is_instance_valid(child):
				child.queue_free()

	clear_floating_texts()

	last_events.clear()


func _init_containers() -> void:
	if telegraphs_root == null:
		telegraphs_root = Node2D.new()
		telegraphs_root.name = "Telegraphs"
		telegraphs_root.z_index = 0
		add_child(telegraphs_root)

	if floating_texts_root == null:
		floating_texts_root = Node2D.new()
		floating_texts_root.name = "FloatingTexts"
		floating_texts_root.z_index = 10
		add_child(floating_texts_root)


func setup(
	p_session: GameSession,
	p_zone_view: ZoneView,
	p_registry: DataRegistry,
	p_player_marker: Node2D = null,
	suppress_visual_events: bool = false
) -> void:
	session = p_session
	world = p_session.world if p_session != null else null
	zone_view = p_zone_view
	registry = p_registry
	player_marker = p_player_marker

	_init_containers()
	_setup_player_hp_bar()
	sync(suppress_visual_events)


func setup_world(
	p_world: WorldSim,
	p_zone_view: ZoneView,
	p_registry: DataRegistry,
	p_player_marker: Node2D = null
) -> void:
	session = null
	world = p_world
	zone_view = p_zone_view
	registry = p_registry
	player_marker = p_player_marker

	_init_containers()
	_setup_player_hp_bar()
	sync()


func _setup_player_hp_bar() -> void:
	if player_marker == null:
		return

	if player_marker.has_node("PlayerHPBar"):
		player_hp_bar = player_marker.get_node("PlayerHPBar") as PlayerHPBar
		return

	player_hp_bar = PlayerHPBar.new()
	player_hp_bar.name = "PlayerHPBar"

	if registry != null:
		var width_val: Variant = registry.get_balance("view.hp_bar_width")
		if width_val != null and float(width_val) > 0.0:
			player_hp_bar.width = float(width_val)
		var height_val: Variant = registry.get_balance("view.hp_bar_height")
		if height_val != null and float(height_val) > 0.0:
			player_hp_bar.height = float(height_val)
		var offset_val: Variant = registry.get_balance("view.hp_bar_y_offset")
		if offset_val != null:
			player_hp_bar.y_offset = float(offset_val)
		var bg_val: Variant = registry.get_balance("view.hp_bar_bg_color")
		if bg_val != null:
			player_hp_bar.bg_color = EntityView.parse_color(bg_val, player_hp_bar.bg_color)
		var fill_val: Variant = registry.get_balance("view.hp_bar_fill_color")
		if fill_val != null:
			player_hp_bar.fill_color = EntityView.parse_color(fill_val, player_hp_bar.fill_color)
		var border_val: Variant = registry.get_balance("view.hp_bar_border_color")
		if border_val != null:
			player_hp_bar.border_color = EntityView.parse_color(border_val, player_hp_bar.border_color)

	# A tall player sprite (64px frame) sets its own bar height via marker meta.
	if player_marker.has_meta("hp_bar_y_offset"):
		player_hp_bar.y_offset = float(player_marker.get_meta("hp_bar_y_offset"))

	player_marker.add_child(player_hp_bar)


func sync(suppress_visual_events: bool = false) -> void:
	# 1. Drain events once per frame
	var events: Array[Dictionary] = []
	if session != null:
		events = session.drain_events()
	elif world != null:
		events = world.drain_events()

	last_events = events
	for ev: Dictionary in events:
		if not suppress_visual_events:
			visual_event_emitted.emit(ev)
		event_emitted.emit(ev)
		if not suppress_visual_events:
			_handle_sim_event(ev)

	# 2. Sync entity views with world.entities
	if world == null:
		return

	if telegraphs_root != null:
		for child: Node in telegraphs_root.get_children():
			if child is TelegraphView:
				if child.transition and child.source_id != 0:
					var source: Entity = world.get_entity(child.source_id)
					if source == null or source.dead or source.state != "scream":
						child.queue_free()
						continue
				child.sync_tick(world.tick_count)

	var current_living_ids: Dictionary = {}
	var player_entity: Entity = session.player if session != null else null

	for entity_id_val: Variant in world.entities.keys():
		var entity_id: int = int(entity_id_val)
		var entity: Entity = world.entities[entity_id]
		if entity == null:
			continue

		var is_player: bool = false
		if player_entity != null and entity.id == player_entity.id:
			is_player = true
		elif entity.kind == "player":
			is_player = true

		if is_player:
			_update_player(entity)
			continue
		if entity.dead:
			continue

		current_living_ids[entity_id] = true
		var view: EntityView = views.get(entity_id, null)
		if view == null:
			view = EntityView.new()
			view.name = "EntityView_%d" % entity_id
			views[entity_id] = view
			_view_container().add_child(view)
			_set_view_clock(view)
			view.setup(entity, zone_view, registry)
		else:
			_set_view_clock(view)
			view.sync()

	# Remove views for dead or removed entities. A sprite enemy that just died keeps its
	# view until its death animation (layout frame_count / fps) has played.
	var now_tick: int = world.tick_count
	var to_remove: Array[int] = []
	for id_val: Variant in views.keys():
		var id: int = int(id_val)
		if current_living_ids.has(id):
			continue
		var view: EntityView = views[id]
		if not is_instance_valid(view):
			to_remove.append(id)
			continue
		if not dying_until_tick.has(id):
			var linger := CharacterAnimator.hurt_ticks_for(view.death_seconds(), world.tick_length)
			var still_in_world: bool = world.entities.has(id)
			if linger <= 0 or not still_in_world:
				to_remove.append(id)
				continue
			dying_until_tick[id] = now_tick + linger
		if now_tick >= int(dying_until_tick[id]):
			to_remove.append(id)
			continue
		_set_view_clock(view)
		view.sync()

	for id: int in to_remove:
		var view: EntityView = views[id]
		views.erase(id)
		dying_until_tick.erase(id)
		if is_instance_valid(view):
			view.queue_free()

	_clear_floating_text_bars()


## Enemy views must be siblings of PlayerMarker and the NPC views so the shared
## y-sorted parent draws the bigger feet Y in front; the layer only holds effect roots.
func _view_container() -> Node:
	return view_parent if view_parent != null else self


## Pure: y-sort rule — with every sprite under one y-sorted parent, the feet Y decides
## the draw order: a larger Y is drawn later, i.e. in front of the smaller one.
static func is_in_front(front_y: float, back_y: float) -> bool:
	return front_y > back_y


func _set_view_clock(view: EntityView) -> void:
	if world == null:
		return
	view.now_tick = world.tick_count
	view.tick_length = world.tick_length


func _update_player(entity: Entity) -> void:
	if player_hp_bar == null and player_marker != null:
		_setup_player_hp_bar()

	if player_hp_bar != null:
		var max_hp: float = 100.0
		if entity.stats != null and entity.stats.max_hp > 0.0:
			max_hp = entity.stats.max_hp
		elif registry != null:
			var val: Variant = registry.get_balance("player.max_hp")
			if val != null and float(val) > 0.0:
				max_hp = float(val)
		var ratio := clampf(entity.hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
		player_hp_bar.update_ratio(ratio)


func _handle_sim_event(event: Dictionary) -> void:
	var event_type: String = str(event.get("type", ""))
	match event_type:
		"telegraph_start":
			_spawn_telegraph(event)
			_notify_view_attack(event)
		"damage":
			_spawn_floating_text(event, false)
			_notify_view_hurt(event)
		"heal":
			_spawn_floating_text(event, true)
		"death":
			_clear_floating_texts_for(int(event.get("target", -1)))
		"phase_transition_impact":
			_shake_camera()


## View-only: an enemy started its attack; its sprite slashes toward the locked direction.
func _notify_view_attack(event: Dictionary) -> void:
	var view: EntityView = views.get(int(event.get("source", 0)), null)
	if view == null or not is_instance_valid(view):
		return
	var dir: Variant = event.get("dir", null)
	var windup: Variant = event.get("duration_s", 0.0)
	var windup_s: float = float(windup) if (windup is float or windup is int) else 0.0
	view.notify_attack(dir as Vector2 if dir is Vector2 else Vector2.ZERO, windup_s)


## View-only: the phase 2 scream lands -> shake the camera with the shared hit shake.
func _shake_camera() -> void:
	if camera != null:
		camera.shake()


## View-only: an enemy took damage; its sprite plays the hurt reaction.
func _notify_view_hurt(event: Dictionary) -> void:
	var view: EntityView = views.get(int(event.get("target", 0)), null)
	if view == null or not is_instance_valid(view) or world == null:
		return
	view.notify_hurt(int(event.get("tick", world.tick_count)), world.tick_length)


func _spawn_telegraph(event: Dictionary) -> void:
	_init_containers()
	var tile_px: int = 32
	if registry != null:
		var px_val: Variant = registry.get_balance("view.tile_px")
		if px_val != null and int(px_val) > 0:
			tile_px = int(px_val)

	var telegraph := TelegraphView.new()
	telegraphs_root.add_child(telegraph)
	telegraph.setup(event, tile_px, registry, world.tick_length)


func _spawn_floating_text(event: Dictionary, is_healing: bool) -> void:
	_init_containers()
	var target_id: int = int(event.get("target", 0))
	var target_entity: Entity = world.get_entity(target_id) if world != null else null

	var world_pos := Vector2.ZERO
	var is_player := false

	if target_entity != null:
		if zone_view != null:
			world_pos = zone_view.entity_to_world(target_entity.pos)
		else:
			world_pos = target_entity.pos * 32.0
		is_player = target_entity.kind == "player"

	var amount: float = float(event.get("amount", 0.0))
	var ft := FloatingText.new()
	floating_texts_root.add_child(ft)
	ft.setup(amount, world_pos, is_player, registry, is_healing, 0, target_id)
	_place_floating_text(ft, get_floating_texts())


func _health_bar_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	var to_texts := floating_texts_root.global_transform.affine_inverse()
	if is_instance_valid(player_hp_bar) and player_hp_bar.visible:
		var bar := player_hp_bar
		var rect := Rect2(-bar.width / 2.0 - 1.0, bar.y_offset - 1.0, bar.width + 2.0, bar.height + 2.0)
		bounds.append((to_texts * bar.global_transform) * rect)
	for view: EntityView in views.values():
		if not is_instance_valid(view) or not view.visible or not view.is_hp_bar_visible():
			continue
		var rect := Rect2(-view.hp_bar_width / 2.0 - 1.0, view.hp_bar_y_offset - 1.0, view.hp_bar_width + 2.0, view.hp_bar_height + 2.0)
		bounds.append((to_texts * view.global_transform) * rect)
	return bounds


func _place_floating_text(text: FloatingText, texts: Array[FloatingText]) -> void:
	var obstacles := _health_bar_bounds()
	for other: FloatingText in texts:
		if other != text:
			obstacles.append(other.travel_bounds().grow(2.0))
	var viewport_bounds := Rect2()
	if is_inside_tree():
		var to_texts := floating_texts_root.global_transform.affine_inverse()
		viewport_bounds = (to_texts * get_viewport().get_canvas_transform().affine_inverse()) * get_viewport().get_visible_rect()
	var original := text.travel_bounds()
	var best_offset := Vector2.ZERO
	var best_score := INF
	var best_lane := 0
	var lane := 0
	for radius in range(17):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius:
					continue
				var offset := Vector2(x * 90.0, y * 60.0)
				var candidate := Rect2(original.position + offset, original.size)
				var score := 0.0
				for bounds: Rect2 in obstacles:
					var overlap := candidate.intersection(bounds)
					score += overlap.get_area()
				if viewport_bounds.has_area():
					score += candidate.get_area() - candidate.intersection(viewport_bounds).get_area()
				if score < best_score:
					best_score = score
					best_offset = offset
					best_lane = lane
				if score <= 0.0:
					text.move_by_offset(best_offset, best_lane)
					return
				lane += 1
	text.move_by_offset(best_offset, best_lane)
	push_warning("FloatingText: insufficient viewport space for clear placement")


func _clear_floating_text_bars() -> void:
	var placed: Array[FloatingText] = []
	for text: FloatingText in get_floating_texts():
		_place_floating_text(text, placed)
		placed.append(text)


func _clear_floating_texts_for(target_id: int) -> void:
	if floating_texts_root == null:
		return
	for child: Node in floating_texts_root.get_children():
		if child is FloatingText and (child as FloatingText).target_id == target_id:
			child.queue_free()


func clear_floating_texts() -> void:
	if floating_texts_root == null:
		return
	for child: Node in floating_texts_root.get_children():
		if is_instance_valid(child):
			child.queue_free()


func get_entity_view(id: int) -> EntityView:
	return views.get(id, null)


func has_entity_view(id: int) -> bool:
	return views.has(id)


func get_views() -> Dictionary:
	return views


func get_telegraph_views() -> Array[TelegraphView]:
	var result: Array[TelegraphView] = []
	if telegraphs_root != null:
		for child: Node in telegraphs_root.get_children():
			if child is TelegraphView:
				result.append(child)
	return result


func get_floating_texts() -> Array[FloatingText]:
	var result: Array[FloatingText] = []
	if floating_texts_root != null:
		for child: Node in floating_texts_root.get_children():
			if child is FloatingText and not child.is_queued_for_deletion():
				result.append(child)
	return result
