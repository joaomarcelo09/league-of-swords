extends LayeredSprite

const LOCOMOTION_PATH := "res://assets/characters/player_design/locomotion/frames.json"
const ACTION_PATH := "res://assets/characters/player_design/action/frames.json"
const DIRECTIONS := {"up": "north", "down": "south", "right": "east", "left": "west"}

var data: Dictionary = {}
var textures: Dictionary = {}
var body: Sprite2D
var sword: Sprite2D
var grip: Sprite2D
var slash: Sprite2D
var idle_time: float = 0.0
var facing: String = "down"
var last_movement_tick: int = -1
var last_strike_id: int = 0
var slash_until: float = -1.0
var cue_until: float = -1.0
var hurt_until: float = -1.0
var seen_strikes: Dictionary = {}
var extra_slashes: Array[Dictionary] = []
var ground_anchor: Vector2 = Vector2(32, 60)
var weapon_pivot: Vector2 = Vector2(32, 35)
var outfit_textures: Dictionary = {}
var pose_action := "idle"
var skill_cue_active := false
var external_strike_feedback := false


func _init() -> void:
	super("")


func setup(locomotion_path: String = LOCOMOTION_PATH, action_path: String = ACTION_PATH) -> bool:
	var locomotion := CharacterAppearance.load_json(locomotion_path)
	var actions := CharacterAppearance.load_json(action_path)
	if locomotion.is_empty() or actions.is_empty():
		return false
	var anchor: Variant = locomotion.get("ground_anchor")
	var action_anchor: Variant = actions.get("ground_anchor")
	var pivot: Variant = actions.get("weapon_pivot")
	if not _valid_point(anchor) or not _valid_point(action_anchor) or action_anchor != anchor:
		return false
	if not _valid_point(pivot):
		return false
	var loaded := {"idle": {}, "walk": {}, "attack": {}, "recovery": {}, "death": {}, "slash": {}}
	var counts := {"idle": 5, "walk": 8, "attack": 6, "recovery": 3, "death": 1}
	for direction: String in DIRECTIONS.values():
		for action: String in loaded:
			var source: Dictionary = locomotion if action == "idle" or action == "walk" else actions
			var dirs: Variant = source.get("directions", {})
			if not (dirs is Dictionary) or not (dirs.get(direction) is Dictionary):
				return false
			var direction_data: Dictionary = dirs[direction]
			var entry_value: Variant = direction_data.get(action)
			if not (entry_value is Dictionary):
				return false
			var entry: Dictionary = entry_value
			var path: Variant = entry.get("image") if action == "slash" else entry.get("sheet")
			var count: int = counts.get(action, 1)
			if not _load_pose_sheet(path, count):
				return false
			if action != "slash":
				var frames: Variant = entry.get("frames", [])
				var frame_count: Variant = entry.get("frame_count")
				if not (frame_count is int or frame_count is float) or frame_count != count:
					return false
				if not (frames is Array) or frames.size() != count:
					return false
				for pose: Variant in frames:
					if not _valid_pose(pose):
						return false
			loaded[action][direction] = entry
	for key in ["weapon", "grip_mask"]:
		var path: Variant = actions.get(key)
		if not _load_pose_sheet(path, 1):
			return false
		loaded[key] = path
	data = loaded
	ground_anchor = Vector2(float(anchor[0]), float(anchor[1]))
	weapon_pivot = Vector2(float(pivot[0]), float(pivot[1]))
	body = _make_sprite("Body")
	sword = _make_sprite("Sword")
	grip = _make_sprite("Grip")
	slash = _make_sprite("Slash")
	sword.texture = textures[data["weapon"]]
	grip.texture = textures[data["grip_mask"]]
	layout = {"hp_bar_y_offset": -64.0}
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_draw_pose("idle", facing, 0)
	return true


func _valid_pose(pose: Variant) -> bool:
	if not (pose is Dictionary):
		return false
	var hand: Variant = pose.get("grip")
	var order: Variant = pose.get("order")
	var rotation: Variant = pose.get("rotation_degrees")
	if not _valid_point(hand) or not (order is Array) or not _valid_coordinate(rotation):
		return false
	return order.has("body") and order.has("sword") and pose.has("visibility")


func _valid_point(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _valid_coordinate(value[0]) and _valid_coordinate(value[1])


func _valid_coordinate(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _load_pose_sheet(path: Variant, count: int) -> bool:
	if not (path is String) or path.is_empty() or not _load_texture(path):
		return false
	var texture: Texture2D = textures[path]
	if texture.get_size() != Vector2(count * 64, 64):
		return false
	if not texture.has_meta("complete_pose_sheet"):
		var image := texture.get_image()
		if image == null or image.is_empty():
			return false
		for frame in range(count):
			if image.get_region(Rect2i(frame * 64, 0, 64, 64)).is_invisible():
				return false
		texture.set_meta("complete_pose_sheet", true)
	return true


func _load_texture(path: String) -> bool:
	if textures.has(path):
		return textures[path] is Texture2D
	var image := CharacterAppearance.load_image("res://" + path)
	if image == null:
		return false
	textures[path] = ImageTexture.create_from_image(image)
	return true


func _make_sprite(node_name: String) -> Sprite2D:
	var node := Sprite2D.new()
	node.name = node_name
	node.centered = false
	add_child(node)
	return node


func select_outfit(outfit: String, sheet_root: String = "") -> bool:
	if outfit == "default":
		outfit_textures.clear()
		return true
	if outfit not in ["wayfarer", "workshop", "surveyor"] or sheet_root.is_empty():
		outfit_textures.clear()
		return false
	var loaded: Dictionary = {}
	for action: String in ["idle", "walk", "attack", "recovery", "death"]:
		var group := "locomotion" if action == "idle" or action == "walk" else "action"
		for direction: String in DIRECTIONS.values():
			var path := sheet_root.path_join(group).path_join(action).path_join(direction + ".png")
			var entry: Dictionary = data[action][direction]
			if not _load_pose_sheet(path, int(entry["frame_count"])):
				outfit_textures.clear()
				return false
			loaded[str(entry["sheet"])] = textures[path]
	outfit_textures = loaded
	return true


func inherit_pose(previous: Variant) -> void:
	idle_time = previous.idle_time
	facing = previous.facing
	last_movement_tick = previous.last_movement_tick
	last_strike_id = previous.last_strike_id
	slash_until = previous.slash_until
	cue_until = previous.cue_until
	hurt_until = previous.hurt_until
	seen_strikes = previous.seen_strikes
	var effect_scale: Vector2 = previous.scale / scale
	for effect: Dictionary in previous.extra_slashes:
		var sprite: Sprite2D = effect["sprite"]
		previous.remove_child(sprite)
		add_child(sprite, true)
		sprite.position *= effect_scale
		sprite.scale *= effect_scale
	extra_slashes.assign(previous.extra_slashes)
	previous.extra_slashes.clear()
	_set_skill_cue(previous.skill_cue_active)
	_draw_pose(previous.pose_action, previous.current_dir, previous.current_frame)


func reset_design() -> void:
	last_movement_tick = -1
	last_strike_id = 0
	slash_until = -1.0
	cue_until = -1.0
	hurt_until = -1.0
	_set_skill_cue(false)
	seen_strikes.clear()
	for effect: Dictionary in extra_slashes:
		(effect["sprite"] as Sprite2D).queue_free()
	extra_slashes.clear()
	if slash != null:
		slash.visible = false


func set_external_strike_feedback(active: bool) -> void:
	external_strike_feedback = active
	if not active:
		return
	for effect: Dictionary in extra_slashes:
		(effect["sprite"] as Sprite2D).queue_free()
	extra_slashes.clear()


func sync_player(entity: Entity, world: WorldSim, events: Array[Dictionary], delta: float) -> void:
	if entity == null or world == null:
		return
	idle_time += maxf(delta, 0.0)
	var now := float(world.tick_count) * world.tick_length + world._accumulator
	if entity.dead:
		reset_design()
		_draw_pose("death", facing, 0)
		return
	for effect: Dictionary in extra_slashes.duplicate():
		if now >= float(effect["until"]):
			(effect["sprite"] as Sprite2D).queue_free()
			extra_slashes.erase(effect)
	for event: Dictionary in events:
		var event_type := str(event.get("type", ""))
		var event_time := float(event.get("tick", world.tick_count)) * world.tick_length
		if event_type == "swing_strike" and int(event.get("entity", -1)) == entity.id:
			var strike_id := int(event.get("swing_id", 0))
			if strike_id > 0 and not seen_strikes.has(strike_id):
				seen_strikes[strike_id] = true
				last_strike_id = maxi(last_strike_id, strike_id)
				var direction := str(event.get("facing", facing))
				if not external_strike_feedback:
					var effect_sprite := _make_strike(strike_id, direction)
					extra_slashes.append({"sprite": effect_sprite, "until": now + 0.075})
					slash_until = now + 0.075
		if event_type == "skill_cast" and int(event.get("source", -1)) == entity.id:
			cue_until = maxf(cue_until, event_time + 0.12)
		if event_type == "damage" and int(event.get("target", -1)) == entity.id:
			hurt_until = maxf(hurt_until, event_time + 0.12)
		if event_type == "dash" and int(event.get("entity", -1)) == entity.id:
			cue_until = -1.0
	if slash != null:
		slash.visible = false
	var action := "idle"
	var frame := int(floor(idle_time / 0.24)) % 5
	var skill_cue := false
	if entity.walking_tick > last_movement_tick:
		last_movement_tick = entity.walking_tick
		facing = AnimState.dir_for_vector(entity.walking_direction, facing)
	if entity.walking_tick == world.tick_count:
		action = "walk"
		frame = int(floor(fposmod(entity.walking_distance, 3.2) / 0.4)) % 8
	if not entity.swing_phase.is_empty():
		facing = entity.swing_facing
		var elapsed := maxf(now - float(entity.swing_start_tick) * world.tick_length, 0.0)
		if elapsed < world._swing_attack_s:
			action = "attack"
			frame = mini(int(floor(elapsed / (world._swing_attack_s / 6.0))), 5)
		else:
			action = "recovery"
			frame = mini(int(floor((elapsed - world._swing_attack_s) / (maxf(world._swing_recovery_s, 0.000001) / 3.0))), 2)
	elif now < cue_until:
		action = "skill"
		frame = 0
		skill_cue = true
	elif now < hurt_until:
		action = "hurt"
		frame = 0
	_set_skill_cue(skill_cue)
	_draw_pose(action, facing, frame)


func _make_strike(strike_id: int, direction: String) -> Sprite2D:
	var slash_data: Dictionary = data["slash"][DIRECTIONS.get(direction, "south")]
	var effect := _make_sprite("Strike%d" % strike_id)
	effect.texture = textures[str(slash_data["image"])]
	effect.position = -ground_anchor
	if slash_data.has("region"):
		effect.region_enabled = true
		effect.region_filter_clip_enabled = true
		effect.region_rect = slash_data["region"]
	return effect


func _set_skill_cue(active: bool) -> void:
	skill_cue_active = active
	var tint := Color(0.55, 0.85, 1.0) if active else Color.WHITE
	for sprite in [body, sword, grip]:
		if sprite != null:
			sprite.modulate = tint


func _draw_pose(action: String, direction: String, frame: int) -> void:
	pose_action = action
	if action == "skill":
		action = "idle"
	elif action == "hurt":
		action = "recovery"
	var entry: Dictionary = data[action][DIRECTIONS.get(direction, "south")]
	var pose: Dictionary = entry["frames"][frame]
	body.texture = outfit_textures.get(str(entry["sheet"]), textures[str(entry["sheet"])])
	body.region_enabled = true
	body.region_rect = Rect2(frame * 64, 0, 64, 64)
	body.position = -ground_anchor
	var hand: Array = pose["grip"]
	var position_at_grip := Vector2(float(hand[0]), float(hand[1])) - ground_anchor
	sword.position = position_at_grip
	sword.offset = -weapon_pivot
	sword.rotation_degrees = float(pose["rotation_degrees"])
	grip.position = position_at_grip
	grip.offset = -weapon_pivot
	grip.rotation_degrees = sword.rotation_degrees
	var order: Array = pose["order"]
	if order.find("sword") < order.find("body"):
		move_child(sword, 0)
	else:
		move_child(body, 0)
	grip.visible = order.has("grip")
	current_anim = action
	current_dir = direction
	current_frame = frame
