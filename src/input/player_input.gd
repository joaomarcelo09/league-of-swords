class_name PlayerInput
extends Node

signal attack_mode_changed(active: bool)
signal ground_move_requested(pos: Vector2)
signal route_notes_interact
signal safety_notice_interact
signal ledger_interact
signal supply_cache_interact
signal ruin_cache_interact
signal tool_interact
signal herb_interact
signal marker_interact
## Right-click on a zone NPC while within `npc_interact_range`; the view opens its UI.
signal npc_interact(npc_id: String)

const DEFAULT_MOVE_REPEAT_S: float = 0.15
const DEFAULT_ENEMY_PICK_RADIUS: float = 0.5
const DEFAULT_ATTACK_PICK_RADIUS: float = 1.5
const DEFAULT_NPC_PICK_RADIUS: float = 0.6

var player_id: int = 0
var world: WorldSim = null
var zone_view: ZoneView = null
var registry: DataRegistry = null

var move_repeat_s: float = DEFAULT_MOVE_REPEAT_S
var enemy_pick_radius: float = DEFAULT_ENEMY_PICK_RADIUS
var attack_pick_radius: float = DEFAULT_ATTACK_PICK_RADIUS
var npc_pick_radius: float = DEFAULT_NPC_PICK_RADIUS

var is_holding_right: bool = false
var hold_timer: float = 0.0
var held_destination: Vector2 = Vector2.INF
var attack_target_mode: bool = false


func _init(
	p_player_id: int = 0,
	p_world: WorldSim = null,
	p_zone_view: ZoneView = null,
	p_registry: DataRegistry = null
) -> void:
	if p_player_id != 0 or p_world != null or p_zone_view != null or p_registry != null:
		setup(p_player_id, p_world, p_zone_view, p_registry)


func setup(
	p_player_id: int,
	p_world: WorldSim,
	p_zone_view: ZoneView,
	p_registry: DataRegistry = null
) -> void:
	player_id = p_player_id
	world = p_world
	zone_view = p_zone_view
	registry = p_registry
	is_holding_right = false
	hold_timer = 0.0
	held_destination = Vector2.INF

	if attack_target_mode:
		cancel_attack_mode()

	if registry != null:
		var repeat_val: Variant = registry.get_balance("input.move_repeat_s")
		if repeat_val != null and float(repeat_val) > 0.0:
			move_repeat_s = float(repeat_val)
		else:
			push_warning("PlayerInput: missing balance key 'input.move_repeat_s'")

		var radius_val: Variant = registry.get_balance("input.enemy_pick_radius")
		if radius_val != null and float(radius_val) >= 0.0:
			enemy_pick_radius = float(radius_val)
		else:
			push_warning("PlayerInput: missing balance key 'input.enemy_pick_radius'")

		var attack_radius_val: Variant = registry.get_balance("input.attack_pick_radius")
		if attack_radius_val != null and float(attack_radius_val) >= 0.0:
			attack_pick_radius = float(attack_radius_val)
		else:
			push_warning("PlayerInput: missing balance key 'input.attack_pick_radius'")

		# Optional key (added in JGT-83): falls back to DEFAULT_NPC_PICK_RADIUS silently.
		var npc_radius_val: Variant = registry.get_balance("input.npc_pick_radius")
		if npc_radius_val != null and float(npc_radius_val) >= 0.0:
			npc_pick_radius = float(npc_radius_val)


func cancel_attack_mode() -> void:
	if attack_target_mode:
		attack_target_mode = false
		attack_mode_changed.emit(false)


func get_mouse_entity_position() -> Vector2:
	if zone_view != null and zone_view.is_inside_tree():
		var mouse_local: Vector2 = zone_view.get_local_mouse_position()
		return zone_view.world_to_entity(mouse_local)
	return Vector2.ZERO


func get_player_position() -> Vector2:
	var p: Entity = _get_player_entity()
	if p != null:
		return p.pos
	return Vector2.ZERO


func _get_player_entity() -> Entity:
	if world != null:
		return world.get_entity(player_id)
	return null


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		is_holding_right = false
		hold_timer = 0.0
		held_destination = Vector2.INF


func _unhandled_input(event: InputEvent) -> void:
	handle_input(event)


func _process(delta: float) -> void:
	if _is_panel_control(get_viewport().gui_get_hovered_control()):
		return
	handle_process(delta)


func _is_panel_control(control: Control) -> bool:
	var node: Node = control
	while node != null:
		if node.is_in_group("world_input_blocker"):
			return true
		node = node.get_parent()
	return false


func handle_input(event: InputEvent, override_mouse_pos: Vector2 = Vector2.INF) -> Commands.Command:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		is_holding_right = false
		hold_timer = 0.0
		held_destination = Vector2.INF
		return null

	var player := _get_player_entity()
	if player == null or player.dead:
		return null

	var mouse_pos := override_mouse_pos if override_mouse_pos.is_finite() else get_mouse_entity_position()
	var player_pos := player.pos

	if event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_F or event.keycode == KEY_F):
		if not attack_target_mode and world != null and world.zone is ChunkedZone:
			var marker_pos := Vector2(243.5, 82.5)
			if player_pos.distance_to(marker_pos) <= world.npc_interact_range():
				marker_interact.emit()
				return null
			var herb_pos := Vector2(236.5, 82.5)
			if player_pos.distance_to(herb_pos) <= world.npc_interact_range():
				herb_interact.emit()
				return null
			var tool_pos := Vector2(72.5, 58.5)
			if player_pos.distance_to(tool_pos) <= world.npc_interact_range():
				tool_interact.emit()
				return null

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if attack_target_mode:
				cancel_attack_mode()
				var cmd := command_for_attack_click(world, player_id, mouse_pos, attack_pick_radius)
				if cmd != null and world != null:
					world.submit(cmd)
				return cmd
			else:
				if world != null and world.zone is ChunkedZone:
					var ruin_cache_pos := Vector2(244.5, 80.5)
					if mouse_pos.distance_to(ruin_cache_pos) <= npc_pick_radius and player_pos.distance_to(ruin_cache_pos) <= world.npc_interact_range():
						is_holding_right = false
						hold_timer = 0.0
						held_destination = Vector2.INF
						world.stop_movement(player_id)
						ruin_cache_interact.emit()
						return null
					var marker_pos := Vector2(243.5, 82.5)
					if mouse_pos.distance_to(marker_pos) <= npc_pick_radius and player_pos.distance_to(marker_pos) <= world.npc_interact_range():
						is_holding_right = false
						hold_timer = 0.0
						held_destination = Vector2.INF
						world.stop_movement(player_id)
						marker_interact.emit()
						return null
					var herb_pos := Vector2(236.5, 82.5)
					if mouse_pos.distance_to(herb_pos) <= npc_pick_radius and player_pos.distance_to(herb_pos) <= world.npc_interact_range():
						is_holding_right = false
						hold_timer = 0.0
						held_destination = Vector2.INF
						world.stop_movement(player_id)
						herb_interact.emit()
						return null
				if tool_available():
					var tool_pos := Vector2(72.5, 58.5)
					if mouse_pos.distance_to(tool_pos) <= npc_pick_radius and player_pos.distance_to(tool_pos) <= world.npc_interact_range():
						is_holding_right = false
						hold_timer = 0.0
						held_destination = Vector2.INF
						world.stop_movement(player_id)
						tool_interact.emit()
						return null
				if world != null and world.zone is ChunkedZone:
					var cache_pos := Vector2(44.5, 58.5)
					if mouse_pos.distance_to(cache_pos) <= npc_pick_radius and player_pos.distance_to(cache_pos) <= world.npc_interact_range():
						is_holding_right = false
						hold_timer = 0.0
						held_destination = Vector2.INF
						world.stop_movement(player_id)
						supply_cache_interact.emit()
						return null
				if _ledger_available():
					var ledger_pos := Vector2(44.5, 60.5)
					if mouse_pos.distance_to(ledger_pos) <= npc_pick_radius and player_pos.distance_to(ledger_pos) <= world.npc_interact_range():
						is_holding_right = false
						world.stop_movement(player_id)
						ledger_interact.emit()
						return null
				var npc_id := npc_to_interact(world, player_id, mouse_pos, npc_pick_radius)
				if not npc_id.is_empty():
					is_holding_right = false
					hold_timer = 0.0
					held_destination = Vector2.INF
					world.stop_movement(player_id)
					npc_interact.emit(npc_id)
					if is_inside_tree() and get_viewport() != null:
						get_viewport().set_input_as_handled()
					return null
				var notes_pos := Vector2(3.5, 1.5)
				var notes_zone := world != null and not world.zone is ChunkedZone
				var notes_available := notes_zone and world.zone.decor_at(Vector2i(3, 1)) == "cartographer_route_notes"
				var notes_picked := notes_available and mouse_pos.distance_to(notes_pos) <= npc_pick_radius
				var notes_in_range := notes_picked and player_pos.distance_to(notes_pos) <= world.npc_interact_range()
				if notes_in_range:
					is_holding_right = false
					hold_timer = 0.0
					held_destination = Vector2.INF
					world.stop_movement(player_id)
					route_notes_interact.emit()
					return null
				var notice_pos := Vector2(7.5, 0.5)
				var notice_zone := world != null and not world.zone is ChunkedZone
				var notice_available := notice_zone and world.zone.decor_at(Vector2i(7, 0)) == "watchkeeper_notice"
				var notice_picked := notice_available and mouse_pos.distance_to(notice_pos) <= npc_pick_radius
				var notice_in_range := notice_picked and player_pos.distance_to(notice_pos) <= world.npc_interact_range()
				if notice_in_range:
					is_holding_right = false
					hold_timer = 0.0
					held_destination = Vector2.INF
					world.stop_movement(player_id)
					safety_notice_interact.emit()
					return null
				is_holding_right = true
				hold_timer = 0.0
				held_destination = Vector2.INF
				var npc := world.npc_at(mouse_pos, npc_pick_radius)
				var cmd: Commands.Command
				if not npc.is_empty() and str(npc.get("kind", "")) == "merchant":
					cmd = command_for_right_click(world, player_id, mouse_pos, -1.0)
				else:
					cmd = command_for_right_click(world, player_id, mouse_pos, enemy_pick_radius)
				if cmd != null and world != null:
					world.submit(cmd)
					if cmd is Commands.MoveTo:
						held_destination = mouse_pos
						if not player.command is Commands.Dash and world.npc_at(mouse_pos, npc_pick_radius).is_empty() and world.can_move_to(player, cmd):
							ground_move_requested.emit(mouse_pos)
				return cmd

	if event.is_echo():
		return null

	if event.is_action_pressed("attack_mode") or (event is InputEventKey and event.pressed and (event.physical_keycode == KEY_A or event.keycode == KEY_A)):
		if attack_target_mode:
			cancel_attack_mode()
		else:
			attack_target_mode = true
			attack_mode_changed.emit(true)
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
		return null

	if attack_target_mode:
		if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and (event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE)):
			cancel_attack_mode()
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
			return null

	if event.is_action_pressed("skill_q"):
		held_destination = Vector2.INF
		var cmd := command_for_skill(player_id, "Q", mouse_pos, player_pos)
		if cmd != null and world != null:
			world.submit(cmd)
		return cmd
	elif event.is_action_pressed("skill_w"):
		held_destination = Vector2.INF
		var cmd := command_for_skill(player_id, "W", mouse_pos, player_pos)
		if cmd != null and world != null:
			world.submit(cmd)
		return cmd
	elif event.is_action_pressed("skill_r"):
		held_destination = Vector2.INF
		var cmd := command_for_skill(player_id, "R", mouse_pos, player_pos)
		if cmd != null and world != null:
			world.submit(cmd)
		return cmd
	elif event.is_action_pressed("dash"):
		held_destination = Vector2.INF
		var cmd := command_for_dash(player_id, player_pos, mouse_pos)
		if cmd != null and world != null:
			world.submit(cmd)
		return cmd

	return null


func _ledger_available() -> bool:
	if world == null or not world.zone is ChunkedZone or world.inventory == null:
		return false
	if str(world.quest_flags.get("q03_ledger.state", "not_started")) != "active":
		return false
	var items: Dictionary = world.inventory.to_dict()["items"]
	for item: Dictionary in items.values():
		if str(item.get("def_id", "")) == "q03_ledger":
			return false
	return true


func tool_available() -> bool:
	if world == null or not world.zone is ChunkedZone or world.inventory == null:
		return false
	if str(world.quest_flags.get("q03_tool.state", "not_started")) != "active":
		return false
	var items: Dictionary = world.inventory.to_dict()["items"]
	for item: Dictionary in items.values():
		if str(item.get("def_id", "")) == "q03_tool":
			return false
	return true


func tool_message() -> String:
	if world == null:
		return "The tool is unavailable."
	var state := str(world.quest_flags.get("q03_tool.state", "not_started"))
	if state == "completed":
		return "Orrin's tool has already been returned."
	if state != "active":
		return "Ask Orrin about this tool first."
	if not tool_available():
		return "The tool is elsewhere. Check the ground, your inventory, or Tavi's recovery stock."
	return ""


func herb_available() -> bool:
	if world == null or not world.zone is ChunkedZone or world.inventory == null:
		return false
	if str(world.quest_flags.get("q03_herb.state", "not_started")) != "active":
		return false
	var items: Dictionary = world.inventory.to_dict()["items"]
	for item: Dictionary in items.values():
		if str(item.get("def_id", "")) == "q03_herb":
			return false
	return true


func herb_message() -> String:
	if world == null:
		return "The herb is unavailable."
	var state := str(world.quest_flags.get("q03_herb.state", "not_started"))
	if state == "completed":
		return "Elowen's herb has already been returned."
	if state != "active":
		return "Ask Elowen about this herb first."
	if not herb_available():
		return "The herb is elsewhere. Check the ground, your inventory, or Tavi's recovery stock."
	return ""


func marker_available() -> bool:
	if world == null or not world.zone is ChunkedZone or world.inventory == null:
		return false
	if str(world.quest_flags.get("q03_marker.state", "not_started")) != "active":
		return false
	var items: Dictionary = world.inventory.to_dict()["items"]
	for item: Dictionary in items.values():
		if str(item.get("def_id", "")) == "q03_marker":
			return false
	return true


func marker_message() -> String:
	if world == null:
		return "The marker is unavailable."
	var state := str(world.quest_flags.get("q03_marker.state", "not_started"))
	if state == "completed":
		return "Neris's marker has already been returned."
	if state != "active":
		return "Ask Neris about this marker first."
	if not marker_available():
		return "The marker is elsewhere. Check the ground, your inventory, or Tavi's recovery stock."
	return ""


func handle_process(_delta: float, override_mouse_pos: Vector2 = Vector2.INF) -> Commands.Command:
	if not is_holding_right:
		return null

	var player := _get_player_entity()
	if player == null or player.dead:
		return null

	var mouse_pos := override_mouse_pos if override_mouse_pos.is_finite() else get_mouse_entity_position()
	if mouse_pos == held_destination:
		return null
	var cmd := command_for_right_click(world, player_id, mouse_pos, enemy_pick_radius)
	if not cmd is Commands.MoveTo or world == null:
		return null
	if not world.submit_held_move(cmd as Commands.MoveTo):
		return null
	held_destination = mouse_pos
	return cmd


# --- Pure helper functions ---

static func pick_enemy_at(p_world: WorldSim, entity_pos: Vector2, radius: float) -> Entity:
	if p_world == null or not entity_pos.is_finite() or not is_finite(radius) or radius < 0.0:
		return null

	var best_enemy: Entity = null
	var best_dist: float = INF
	var sorted_ids: Array = p_world.entities.keys()
	sorted_ids.sort()
	for e_id: Variant in sorted_ids:
		var e: Entity = p_world.entities[e_id]
		if e == null or e.dead or e.kind != "enemy" or not e.pos.is_finite():
			continue
		var dist: float = e.pos.distance_to(entity_pos)
		if dist <= radius:
			if dist < best_dist:
				best_dist = dist
				best_enemy = e
			elif dist == best_dist:
				if best_enemy == null or e.id < best_enemy.id:
					best_dist = dist
					best_enemy = e

	return best_enemy


## Id of the NPC under `mouse_pos` (within `radius`) when the player is in interact range;
## "" when there is no NPC there or it is too far (the caller then walks closer).
static func npc_to_interact(p_world: WorldSim, p_player_id: int, mouse_pos: Vector2, radius: float) -> String:
	if p_world == null or not mouse_pos.is_finite():
		return ""
	var npc := p_world.npc_at(mouse_pos, radius)
	if npc.is_empty():
		return ""
	if str(npc.get("kind", "")) != "merchant":
		return ""
	var npc_id := str(npc.get("id", ""))
	if not p_world.npc_in_range(p_player_id, npc_id):
		return ""
	return npc_id


static func aim_from(player_pos: Vector2, mouse_entity_pos: Vector2, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	var diff: Vector2 = mouse_entity_pos - player_pos
	if diff.is_zero_approx():
		if not fallback.is_zero_approx() and fallback.is_finite():
			return fallback.normalized()
		return Vector2.ZERO
	return diff.normalized()


static func command_for_attack_click(
	p_world: WorldSim,
	p_player_id: int,
	mouse_pos: Variant,
	radius: float
) -> Commands.Command:
	var pos := Vector2.ZERO
	if mouse_pos is Vector2:
		if not (mouse_pos as Vector2).is_finite():
			return null
		pos = mouse_pos
	elif mouse_pos is Vector2i:
		pos = Vector2(float(mouse_pos.x) + 0.5, float(mouse_pos.y) + 0.5)
	else:
		return null

	var enemy := pick_enemy_at(p_world, pos, radius)
	if enemy != null:
		return Commands.attack_target(p_player_id, enemy.id)

	return null


static func command_for_right_click(
	p_world: WorldSim,
	p_player_id: int,
	target: Variant,
	pick_radius: float = 0.5
) -> Commands.Command:
	var mouse_pos := Vector2.ZERO
	var target_tile := Vector2i.ZERO
	if target is Vector2i:
		target_tile = target
		mouse_pos = Vector2(float(target.x) + 0.5, float(target.y) + 0.5)
	elif target is Vector2:
		if not (target as Vector2).is_finite():
			return null
		mouse_pos = target
		target_tile = Vector2i(int(floor(target.x)), int(floor(target.y)))
	else:
		return null

	var enemy := pick_enemy_at(p_world, mouse_pos, pick_radius)
	if enemy != null:
		return Commands.attack_target(p_player_id, enemy.id)

	if p_world != null and p_world.zone != null:
		if not p_world.zone.is_walkable(target_tile):
			return null

	if target is Vector2:
		return Commands.move_to_point(p_player_id, mouse_pos)
	return Commands.move_to(p_player_id, target_tile)


static func command_for_skill(
	p_player_id: int,
	slot: String,
	mouse_entity_pos: Vector2,
	player_pos: Vector2 = Vector2.INF
) -> Commands.CastSkill:
	if not mouse_entity_pos.is_finite():
		return null
	if player_pos.is_finite() and mouse_entity_pos.is_equal_approx(player_pos):
		return null
	return Commands.cast_skill(p_player_id, slot, mouse_entity_pos)


static func command_for_dash(
	p_player_id: int,
	player_pos: Vector2,
	mouse_entity_pos: Vector2,
	fallback: Vector2 = Vector2.ZERO
) -> Commands.Dash:
	if not player_pos.is_finite() or not mouse_entity_pos.is_finite():
		return null
	var aim := aim_from(player_pos, mouse_entity_pos, fallback)
	if aim.is_zero_approx():
		return null
	return Commands.dash(p_player_id, aim)


static func command_for_action(
	action: String,
	p_player_id: int,
	player_pos: Vector2,
	mouse_entity_pos: Vector2
) -> Commands.Command:
	match action:
		"skill_q":
			return command_for_skill(p_player_id, "Q", mouse_entity_pos, player_pos)
		"skill_w":
			return command_for_skill(p_player_id, "W", mouse_entity_pos, player_pos)
		"skill_r":
			return command_for_skill(p_player_id, "R", mouse_entity_pos, player_pos)
		"dash":
			return command_for_dash(p_player_id, player_pos, mouse_entity_pos)
		_:
			return null


static func pickup_loot(p_inventory: Inventory, uid: int, p_player_id: int) -> bool:
	if p_inventory == null or p_player_id <= 0:
		return false
	return p_inventory.pickup(uid, "character:%d" % p_player_id)


static func equip_item(p_inventory: Inventory, p_player_id: int, uid: int) -> bool:
	if p_inventory == null or p_player_id <= 0:
		return false
	return p_inventory.equip("character:%d" % p_player_id, uid)


static func unequip_item(p_inventory: Inventory, p_player_id: int, slot: String) -> bool:
	if p_inventory == null or p_player_id <= 0:
		return false
	return p_inventory.unequip("character:%d" % p_player_id, slot)


static func use_item(p_inventory: Inventory, uid: int, player_entity: Entity) -> bool:
	if p_inventory == null or player_entity == null:
		return false
	return p_inventory.use(uid, player_entity, "character:%d" % player_entity.id)


static func activate_inventory_item(
	p_inventory: Inventory,
	p_item_db: ItemDB,
	uid: int,
	player_entity: Entity,
	effective_max_hp: float = 0.0
) -> bool:
	if p_inventory == null or p_item_db == null or player_entity == null:
		return false
	var char_owner := "character:%d" % player_entity.id
	if not p_inventory.items_of(char_owner).has(uid):
		return false
	var def_id := p_inventory.def_id_of(uid)
	if not p_item_db.has_item(def_id):
		return false
	var item := p_item_db.get_item(def_id)
	if item.is_empty():
		return false
	var item_type := str(item.get("type", ""))
	if item_type in ["weapon", "armor"]:
		var current_equipped := p_inventory.get_equipped(char_owner, item_type)
		var changed := false
		if current_equipped == uid:
			changed = p_inventory.unequip(char_owner, item_type)
		else:
			changed = p_inventory.equip(char_owner, uid)
		if changed and player_entity.stats != null:
			var stats := p_inventory.equipped_stats(player_entity.stats, char_owner)
			player_entity.hp = minf(player_entity.hp, stats.max_hp)
		return changed
	elif item_type == "consumable":
		return p_inventory.use(uid, player_entity, char_owner, effective_max_hp)
	return false
