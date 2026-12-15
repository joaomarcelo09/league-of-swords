extends Node2D

const Art = preload("res://src/view/debug/jgt1_art.gd")
const Locomotion = preload("res://src/view/debug/jgt2_art.gd")
const ACTION_ROOT := "res://assets/characters/player_design/staged_action/jgt5/"
const DEATH_ROOT := "res://assets/characters/player_design/staged_death/jgt5/"

var locomotion := Locomotion.new()
var actions: Node2D
var death: Node2D
var slash: Sprite2D
var action_data: Dictionary
var death_data: Dictionary


func setup() -> bool:
	add_child(locomotion)
	if not locomotion.setup():
		return false
	action_data = CharacterAppearance.load_json(ACTION_ROOT + "frames.json")
	death_data = CharacterAppearance.load_json(DEATH_ROOT + "frames.json")
	actions = _load_layers(ACTION_ROOT, action_data, 11)
	death = _load_layers(DEATH_ROOT, death_data, 1)
	if actions == null or death == null:
		return false
	slash = Art.make_sprite(ACTION_ROOT + str(action_data["slash"]["sheet"]))
	if slash == null:
		return false
	add_child(slash)
	slash.region_filter_clip_enabled = true
	slash.scale = actions.scale
	slash.position = -Art.ANCHOR * slash.scale
	slash.visible = false
	return true


func _load_layers(path: String, metadata: Dictionary, columns: int) -> Node2D:
	if metadata.is_empty():
		return null
	var group := Node2D.new()
	add_child(group)
	group.scale = Vector2.ONE * float(metadata["world_scale"])
	for layer: String in metadata["sheets"]:
		var sprite := Art.make_sprite(path + str(metadata["sheets"][layer]))
		if sprite == null:
			return null
		group.add_child(sprite)
		if sprite.texture.get_size() != Vector2(columns * 128, 512):
			return null
		sprite.name = layer
		sprite.region_filter_clip_enabled = true
	return group


func draw_pose(direction: String, action: String, frame: int, strike: bool) -> Dictionary:
	locomotion.visible = action in ["idle", "walk"]
	death.visible = action == "death"
	actions.visible = not locomotion.visible and not death.visible
	slash.visible = strike and action in ["attack", "recovery"]
	if slash.visible:
		var row := int(action_data["slash"]["directions"][direction])
		slash.region_rect.position = Vector2(0, row * 128)
	if locomotion.visible:
		return locomotion.draw_pose(direction, action, frame)
	if death.visible:
		return _draw_layers(death, death_data, direction, action, frame)
	return _draw_layers(actions, action_data, direction, action, frame)


func _draw_layers(group: Node2D, metadata: Dictionary, direction: String, action: String, frame: int) -> Dictionary:
	var frames: Array = metadata["directions"][direction][action]
	if frame < 0 or frame >= frames.size():
		return {}
	var pose: Dictionary = frames[frame]
	var cell := Locomotion.point(pose["cell"])
	var region := Rect2(cell * Vector2(Art.FRAME_SIZE), Vector2(Art.FRAME_SIZE))
	var order: Array = pose["order"]
	for child: Sprite2D in group.get_children():
		child.visible = str(child.name) in order
	for index in range(order.size()):
		var sprite := group.get_node(NodePath(str(order[index]))) as Sprite2D
		sprite.region_rect = region
		sprite.position = -Locomotion.point(metadata["ground_anchor"])
		group.move_child(sprite, index)
	return pose
