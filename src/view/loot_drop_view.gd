class_name LootDropView
extends Node2D

const DEFAULT_MARKER_SIZE: float = 8.0
const DEFAULT_MARKER_COLOR := Color(1.0, 0.84, 0.0, 1.0)
const DEFAULT_BORDER_COLOR := Color(0.1, 0.1, 0.1, 0.9)
const DEFAULT_LABEL_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const HALO_COLOR := Color(1.0, 0.78, 0.25, 0.12)
const LABEL_BACKING_COLOR := Color(0.04, 0.04, 0.06, 0.88)

var uid: int = 0
var tile: Vector2i = Vector2i.ZERO
var def_id: String = ""
var item_name: String = ""
var marker_size: float = DEFAULT_MARKER_SIZE
var marker_color: Color = DEFAULT_MARKER_COLOR
var marker_border_color: Color = DEFAULT_BORDER_COLOR
var label_color: Color = DEFAULT_LABEL_COLOR
var label: Label = null
var item_type: String = ""
var stack_labels: Array[Label] = []


func setup(
	p_uid: int,
	p_tile: Vector2i,
	p_def_id: String,
	p_item_name: String,
	p_world_pos: Vector2,
	p_registry: DataRegistry = null,
	p_item_type: String = ""
) -> void:
	uid = p_uid
	tile = p_tile
	def_id = p_def_id
	item_name = p_item_name
	item_type = p_item_type
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	position = p_world_pos

	if p_registry != null:
		var size_val: Variant = p_registry.get_balance("view.loot_marker_size")
		if size_val != null and float(size_val) > 0.0:
			marker_size = float(size_val)
		var color_val: Variant = p_registry.get_balance("view.loot_marker_color")
		if color_val != null:
			marker_color = parse_color(color_val, DEFAULT_MARKER_COLOR)
		var border_val: Variant = p_registry.get_balance("view.loot_marker_border_color")
		if border_val != null:
			marker_border_color = parse_color(border_val, DEFAULT_BORDER_COLOR)
		var label_val: Variant = p_registry.get_balance("view.loot_label_color")
		if label_val != null:
			label_color = parse_color(label_val, DEFAULT_LABEL_COLOR)

	_setup_label()
	queue_redraw()


func _setup_label() -> void:
	if label != null:
		label.queue_free()

	label = Label.new()
	label.name = "ItemLabel"
	label.text = item_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", label_color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	var backing := StyleBoxFlat.new()
	backing.bg_color = LABEL_BACKING_COLOR
	backing.set_content_margin_all(3.0)
	backing.border_color = category_color()
	backing.set_border_width_all(1)
	label.add_theme_stylebox_override("normal", backing)
	add_child(label)
	label.size = label.get_combined_minimum_size()
	label.position = Vector2(-label.size.x * 0.5, -marker_size - label.size.y - 4.0)


func set_label_text(text: String) -> void:
	label.text = text
	label.size = label.get_combined_minimum_size()
	label.position = Vector2(-label.size.x * 0.5, -marker_size - label.size.y - 4.0)


func clear_stack_labels() -> void:
	for stack_label: Label in stack_labels:
		stack_label.free()
	stack_labels.clear()


func add_stack_label(text: String, color: Color) -> void:
	var stack_label := label.duplicate() as Label
	stack_label.text = text
	stack_label.visible = true
	var backing := stack_label.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
	backing.border_color = color
	stack_label.add_theme_stylebox_override("normal", backing)
	add_child(stack_label)
	stack_label.size = stack_label.get_combined_minimum_size()
	var previous := label if stack_labels.is_empty() else stack_labels.back()
	stack_label.position = Vector2(-stack_label.size.x * 0.5, previous.position.y - stack_label.size.y - 2.0)
	stack_labels.append(stack_label)


func category_color() -> Color:
	match item_type:
		"weapon":
			return Color(0.72, 0.82, 0.9)
		"armor":
			return Color(0.44, 0.72, 0.9)
		"consumable":
			return Color(0.91, 0.39, 0.36)
		"quest":
			return Color(0.95, 0.78, 0.36)
	return marker_color


func _draw() -> void:
	var pixel := maxf(1.0, roundf(marker_size / 4.0))
	var rows: Array[String] = []
	match item_type:
		"weapon":
			rows = ["......##", ".....###", "....###.", "...###..", "#.###...", ".###....", ".##.....", "##......"]
		"armor":
			rows = ["##....##", "########", "########", ".######.", ".######.", "..####..", "...##...", "........"]
		"consumable":
			rows = ["...##...", "..####..", "...##...", "..####..", ".######.", ".######.", ".######.", "..####.."]
		"quest":
			rows = [".######.", "##....##", "#.####.#", "#.####.#", "#.####.#", "#.####.#", "##....##", ".######."]
		_:
			rows = ["..####..", ".##..##.", ".....##.", "....##..", "...##...", "........", "...##...", "........"]
	var origin := Vector2(-4.0 * pixel, -4.0 * pixel)
	var accent := category_color()
	for outline in [true, false]:
		for y in range(rows.size()):
			for x in range(rows[y].length()):
				if rows[y][x] == "#":
					var rect := Rect2(origin + Vector2(x, y) * pixel, Vector2.ONE * pixel)
					if outline:
						draw_rect(rect.grow(1.0), marker_border_color)
					else:
						draw_rect(rect, accent)


static func parse_color(val: Variant, fallback: Color) -> Color:
	if val is Color:
		return val
	if val is Array:
		var arr: Array = val
		if arr.size() >= 4:
			return Color(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
		elif arr.size() == 3:
			return Color(float(arr[0]), float(arr[1]), float(arr[2]), 1.0)
	return fallback
