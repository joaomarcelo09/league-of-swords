extends Node2D

const ROOT := "res://assets/characters/player_design/jgt1/"
const BODY_PATH := ROOT + "body.png"
const LAYERS := ["far_sword", "body", "near_sword", "grip"]
const FACINGS := ["south", "north", "east", "west"]
const FRAME_SIZE := Vector2i(128, 128)
const ANCHOR := Vector2(64, 120)
const FRAME_COUNTS := {"idle": 5, "walk": 8, "attack": 6, "recovery": 3}
const FRAME_OFFSETS := {"idle": 0, "walk": 5, "attack": 13, "recovery": 19}
const SCALES := {"a": 0.5, "b": 0.625}


func setup(mode: String) -> bool:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2.ONE * float(SCALES[mode])
	for layer: String in LAYERS:
		var sprite := make_sprite(ROOT + layer + ".png")
		if sprite == null:
			return false
		sprite.name = layer
		add_child(sprite)
	return true


func pose(facing: String, action: String, frame: int) -> void:
	var region := frame_region(facing, action, frame)
	for sprite: Sprite2D in get_children():
		sprite.region_rect = Rect2(region)


static func frame_region(facing: String, action: String, frame: int) -> Rect2i:
	var column := int(FRAME_OFFSETS[action]) + frame
	return Rect2i(Vector2i(column, FACINGS.find(facing)) * FRAME_SIZE, FRAME_SIZE)


static func make_sprite(path: String) -> Sprite2D:
	var image := CharacterAppearance.load_image(path)
	if image == null:
		return null
	var sprite := Sprite2D.new()
	sprite.texture = ImageTexture.create_from_image(image)
	sprite.centered = false
	sprite.region_enabled = true
	sprite.region_rect = Rect2(Vector2.ZERO, Vector2(FRAME_SIZE))
	sprite.position = -ANCHOR
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return sprite


static func sampled_height(frame: Image, anchor: Vector2, draw_scale: float) -> int:
	var bounds := frame.get_used_rect()
	var first := Vector2i(((Vector2(bounds.position) - anchor) * draw_scale).floor())
	var end := Vector2i(((Vector2(bounds.end) - anchor) * draw_scale).ceil())
	var rows := 0
	for y in range(first.y, end.y):
		var source_y := floori((y + 0.5) / draw_scale + anchor.y)
		if source_y < bounds.position.y or source_y >= bounds.end.y:
			continue
		for x in range(first.x, end.x):
			var source_x := floori((x + 0.5) / draw_scale + anchor.x)
			if source_x >= bounds.position.x and source_x < bounds.end.x:
				if frame.get_pixel(source_x, source_y).a > 0.0:
					rows += 1
					break
	return rows
