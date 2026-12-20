class_name FloatingText
extends Node2D

const DEFAULT_DURATION_S: float = 0.8
const DEFAULT_RISE_PX: float = 24.0
const LABEL_POSITION := Vector2(-40, -13)
const LABEL_SIZE := Vector2(80, 26)
const DEFAULT_PLAYER_COLOR := Color(1.0, 0.3, 0.3, 1.0)
const DEFAULT_ENEMY_COLOR := Color(1.0, 0.9, 0.2, 1.0)
const DEFAULT_HEAL_COLOR := Color(0.35, 1.0, 0.55, 1.0)

var amount: float = 0.0
var text: String = ""
var elapsed: float = 0.0
var duration_s: float = DEFAULT_DURATION_S
var rise_px: float = DEFAULT_RISE_PX
var start_pos: Vector2 = Vector2.ZERO
var is_player_damage: bool = false
var is_healing: bool = false
var target_id: int = -1
var stack_index: int = 0
var text_color: Color = DEFAULT_ENEMY_COLOR

var label: Label = null


func setup(
	p_amount: float,
	p_world_pos: Vector2,
	p_is_player_damage: bool,
	registry: DataRegistry = null,
	p_is_healing: bool = false,
	p_stack_index: int = 0,
	p_target_id: int = -1
) -> void:
	amount = p_amount
	is_healing = p_is_healing
	stack_index = maxi(p_stack_index, 0)
	target_id = p_target_id
	is_player_damage = p_is_player_damage
	start_pos = p_world_pos + Vector2(0.0, -16.0) + _stack_offset(stack_index)
	position = start_pos
	z_index = 100

	_load_balance_config(registry)

	if is_equal_approx(absf(amount), roundf(absf(amount))):
		text = str(int(roundf(absf(amount))))
	else:
		text = "%.1f" % absf(amount)
	text = ("+" if is_healing else "-") + text

	_setup_label()


func _load_balance_config(registry: DataRegistry) -> void:
	if registry == null:
		text_color = _default_text_color()
		return

	var dur_val: Variant = registry.get_balance("view.damage_text_duration_s")
	if dur_val != null and float(dur_val) > 0.0:
		duration_s = float(dur_val)
	else:
		push_warning("FloatingText: missing balance key 'view.damage_text_duration_s'")

	var rise_val: Variant = registry.get_balance("view.damage_text_rise_px")
	if rise_val != null and float(rise_val) >= 0.0:
		rise_px = float(rise_val)
	else:
		push_warning("FloatingText: missing balance key 'view.damage_text_rise_px'")

	var player_color_val: Variant = registry.get_balance("view.damage_player_color")
	var enemy_color_val: Variant = registry.get_balance("view.damage_enemy_color")

	var player_col := DEFAULT_PLAYER_COLOR
	if player_color_val != null:
		player_col = EntityView.parse_color(player_color_val, DEFAULT_PLAYER_COLOR)
	else:
		push_warning("FloatingText: missing balance key 'view.damage_player_color'")

	var enemy_col := DEFAULT_ENEMY_COLOR
	if enemy_color_val != null:
		enemy_col = EntityView.parse_color(enemy_color_val, DEFAULT_ENEMY_COLOR)
	else:
		push_warning("FloatingText: missing balance key 'view.damage_enemy_color'")

	text_color = _default_text_color(player_col, enemy_col)


func _default_text_color(
	player_color: Color = DEFAULT_PLAYER_COLOR,
	enemy_color: Color = DEFAULT_ENEMY_COLOR
) -> Color:
	if is_healing:
		return DEFAULT_HEAL_COLOR
	return player_color if is_player_damage else enemy_color


static func text_bounds_at(world_pos: Vector2, lane: int) -> Rect2:
	var start := world_pos + Vector2(0.0, -16.0) + _stack_offset(lane)
	return Rect2(start + LABEL_POSITION, LABEL_SIZE)


func label_bounds() -> Rect2:
	return Rect2(position + label.position, label.size)


func travel_bounds() -> Rect2:
	var size := label.size.max(label.get_combined_minimum_size())
	var bounds := Rect2(position + label.position, size).grow(3.0)
	var remaining_rise := rise_px * (1.0 - clampf(elapsed / duration_s, 0.0, 1.0)) if duration_s > 0.0 else 0.0
	return bounds.merge(Rect2(bounds.position - Vector2(0.0, remaining_rise), bounds.size))


func move_by_offset(offset: Vector2, lane: int) -> void:
	stack_index += lane
	start_pos += offset
	position += offset


static func _stack_offset(index: int) -> Vector2:
	return Vector2(0.0, -30.0 * float(index))


func _setup_label() -> void:
	if label == null:
		label = Label.new()
		add_child(label)

	label.text = text
	label.modulate = text_color
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_outline_color", Color(0.07, 0.05, 0.05, 0.98))
	label.add_theme_constant_override("outline_size", 3)
	label.position = LABEL_POSITION
	label.size = LABEL_SIZE


func advance(dt: float) -> void:
	if is_queued_for_deletion():
		return

	elapsed += dt
	var t := clampf(elapsed / duration_s, 0.0, 1.0) if duration_s > 0.0 else 1.0
	position = start_pos + Vector2(0.0, -rise_px * t)
	modulate.a = 1.0 - t

	if elapsed >= duration_s - 1e-6:
		queue_free()


func _process(delta: float) -> void:
	advance(delta)
