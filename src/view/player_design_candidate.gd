extends "res://src/view/player_design_sprite.gd"

const STAGED_ROOT := "assets/characters/player_design/"
const STAGED_SETS := {"idle": "staged_locomotion", "walk": "staged_locomotion", "attack": "staged_action", "recovery": "staged_action", "death": "staged_death"}
const FRAME_COUNTS := {"idle": 5, "walk": 8, "attack": 6, "recovery": 3, "death": 1}

var candidate_ready := false


func setup_candidate() -> bool:
	if not setup():
		return false
	var sets := {}
	for folder: String in STAGED_SETS.values():
		if not sets.has(folder):
			var metadata := CharacterAppearance.load_json("res://" + STAGED_ROOT + folder + "/frames.json")
			if metadata.get("canvas") != [128.0, 128.0] or metadata.get("ground_anchor") != [64.0, 120.0] or float(metadata.get("world_scale", 0)) != 0.5:
				return false
			sets[folder] = metadata
	for action: String in STAGED_SETS:
		var folder: String = STAGED_SETS[action]
		for direction: String in DIRECTIONS.values():
			var directions: Dictionary = sets[folder].get("directions", {})
			if not directions.has(direction):
				return false
			var entry: Dictionary = directions[direction] if action == "death" else directions[direction].get(action, {})
			var relative := str(entry.get("composite", "")) if action == "death" else str(entry.get("sheets", {}).get("composite", ""))
			var path := STAGED_ROOT + folder + "/" + relative
			if relative.is_empty() or not _load_texture(path):
				return false
			var count: int = FRAME_COUNTS[action]
			if textures[path].get_size() != Vector2(count * 128, 128):
				return false
			data[action][direction] = {"sheet": path, "frame_count": count}
	ground_anchor = Vector2(64, 120)
	scale = Vector2(0.5, 0.5)
	sword.visible = false
	grip.visible = false
	candidate_ready = true
	_draw_pose("idle", facing, 0)
	return true


func sync_player(entity: Entity, world: WorldSim, events: Array[Dictionary], delta: float) -> void:
	super.sync_player(entity, world, events, delta)
	for effect: Dictionary in extra_slashes:
		var effect_sprite: Sprite2D = effect["sprite"]
		effect_sprite.scale = Vector2(2, 2)


func _draw_pose(action: String, direction: String, frame: int) -> void:
	if not candidate_ready:
		super._draw_pose(action, direction, frame)
		return
	var entry: Dictionary = data[action][DIRECTIONS.get(direction, "south")]
	body.texture = textures[str(entry["sheet"])]
	body.region_enabled = true
	body.region_rect = Rect2(frame * 128, 0, 128, 128)
	body.position = -ground_anchor
	current_anim = action
	current_dir = direction
	current_frame = frame
