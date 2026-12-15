extends Node2D

const Art = preload("res://src/view/debug/jgt1_art.gd")
const ROOT := "res://assets/characters/player_design/staged_locomotion/jgt2/"
const FRAME_COUNTS := {"idle": 5, "walk": 8}

var metadata: Dictionary
var sprites: Dictionary


func setup() -> bool:
	metadata = CharacterAppearance.load_json(ROOT + "frames.json")
	if metadata.is_empty():
		return false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2.ONE * float(metadata["world_scale"])
	for layer: String in metadata["sheets"]:
		var sprite := Art.make_sprite(ROOT + str(metadata["sheets"][layer]))
		if sprite == null or sprite.texture.get_size() != Vector2(1664, 512):
			if sprite != null:
				sprite.free()
			return false
		sprite.name = layer
		sprite.region_filter_clip_enabled = true
		add_child(sprite)
		sprites[layer] = sprite
	return true


func walk_frame(direction: String, distance_px: float) -> int:
	var step := float(metadata["walk_step_source_px"]) * scale.x
	var phase := maxi(floori(distance_px / step - 0.5), 0)
	var offset := 4 if direction == "west" else 0
	return (phase + offset) % int(FRAME_COUNTS["walk"])


func draw_pose(direction: String, action: String, frame: int) -> Dictionary:
	var directions: Dictionary = metadata.get("directions", {})
	var cycles: Dictionary = directions.get(direction, {})
	var frames: Array = cycles.get(action, [])
	if frame < 0 or frame >= frames.size():
		return {}
	var entry: Variant = frames[frame]
	if not (entry is Dictionary) or entry.is_empty():
		return {}
	var pose: Dictionary = entry
	var cell: Array = pose["cell"]
	var region := Rect2(Vector2(int(cell[0]), int(cell[1])) * Vector2(Art.FRAME_SIZE), Vector2(Art.FRAME_SIZE))
	var position_at_anchor := -point(metadata["ground_anchor"])
	for index in range(pose["order"].size()):
		var layer: String = pose["order"][index]
		var sprite: Sprite2D = sprites[layer]
		sprite.region_rect = region
		sprite.position = position_at_anchor
		if layer == "shadow":
			sprite.position = -point(pose["shadow_origin"])
		move_child(sprite, index)
	return pose


static func point(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))
