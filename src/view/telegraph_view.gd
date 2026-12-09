class_name TelegraphView
extends Node2D

const DEFAULT_TELEGRAPH_COLOR := Color(1.0, 0.15, 0.15, 0.12)
const DEFAULT_TELEGRAPH_FILL_COLOR := Color(1.0, 0.1, 0.1, 0.25)
const DEFAULT_TELEGRAPH_LINE_COLOR := Color(1.0, 0.25, 0.2, 1.0)
const TELEGRAPH_EDGE_COLOR := Color(0.12, 0.02, 0.02, 0.95)
const TELEGRAPH_EDGE_WIDTH: float = 5.0
const DEFAULT_TRANSITION_TELEGRAPH_COLOR := Color(1.0, 0.55, 0.12, 0.16)
const DEFAULT_TRANSITION_TELEGRAPH_FILL_COLOR := Color(1.0, 0.62, 0.15, 0.32)
const DEFAULT_TRANSITION_TELEGRAPH_LINE_COLOR := Color(1.0, 0.88, 0.45, 1.0)
const DEFAULT_TRANSITION_LINE_WIDTH: float = 4.0

var progress: float = 0.0
var elapsed: float = 0.0
var duration_s: float = 1.0
var start_tick: int = 0
var duration_ticks: int = 1
var tick_length: float = 1.0

var shape_type: String = ""
var origin: Vector2 = Vector2.ZERO
var dir: Vector2 = Vector2.RIGHT
var range_val: float = 0.0
var width_val: float = 0.0
var angle_deg: float = 0.0
var radius_val: float = 0.0
var tile_px: int = 32
## Phase 2 scream charge: a circle charged at the caster, drawn in the stronger
## transition tint from balance.json.
var transition: bool = false
var source_id: int = 0

var telegraph_color: Color = DEFAULT_TELEGRAPH_COLOR
var telegraph_fill_color: Color = DEFAULT_TELEGRAPH_FILL_COLOR
var telegraph_line_color: Color = DEFAULT_TELEGRAPH_LINE_COLOR
var telegraph_line_width: float = 2.0


func setup(event: Dictionary, p_tile_px: int, registry: DataRegistry = null, p_tick_length: float = 1.0) -> void:
	tile_px = p_tile_px
	origin = event.get("origin", Vector2.ZERO)
	dir = event.get("dir", Vector2.RIGHT)
	shape_type = str(event.get("shape", ""))
	duration_s = float(event.get("duration_s", event.get("duration", 1.0)))
	tick_length = p_tick_length
	start_tick = int(event.get("tick", 0))
	duration_ticks = int(event.get("duration_ticks", maxi(1, roundi(duration_s / tick_length))))
	transition = bool(event.get("transition", false))
	source_id = int(event.get("source", 0))

	range_val = float(event.get("range", 0.0))
	width_val = float(event.get("width", 0.0))
	angle_deg = float(event.get("angle_deg", 0.0))
	radius_val = float(event.get("radius", 0.0))

	position = origin * float(tile_px)
	z_index = 0

	_load_balance_config(registry)
	queue_redraw()


func _load_balance_config(registry: DataRegistry) -> void:
	if registry == null:
		return

	var color_val: Variant = registry.get_balance("view.telegraph_color")
	if color_val != null:
		telegraph_color = EntityView.parse_color(color_val, DEFAULT_TELEGRAPH_COLOR)
	else:
		push_warning("TelegraphView: missing balance key 'view.telegraph_color'")

	var fill_val: Variant = registry.get_balance("view.telegraph_fill_color")
	if fill_val != null:
		telegraph_fill_color = EntityView.parse_color(fill_val, DEFAULT_TELEGRAPH_FILL_COLOR)
	else:
		push_warning("TelegraphView: missing balance key 'view.telegraph_fill_color'")

	var line_val: Variant = registry.get_balance("view.telegraph_line_color")
	if line_val != null:
		telegraph_line_color = EntityView.parse_color(line_val, DEFAULT_TELEGRAPH_LINE_COLOR)
	else:
		push_warning("TelegraphView: missing balance key 'view.telegraph_line_color'")

	if not transition:
		return
	# Transition charges are the boss's biggest tell: brighter, thicker and warmer
	# than a normal attack telegraph, all from balance.json.
	var t_color: Variant = registry.get_balance("view.transition_telegraph_color")
	if t_color != null:
		telegraph_color = EntityView.parse_color(t_color, DEFAULT_TRANSITION_TELEGRAPH_COLOR)
	else:
		push_warning("TelegraphView: missing balance key 'view.transition_telegraph_color'")

	var t_fill: Variant = registry.get_balance("view.transition_telegraph_fill_color")
	if t_fill != null:
		telegraph_fill_color = EntityView.parse_color(t_fill, DEFAULT_TRANSITION_TELEGRAPH_FILL_COLOR)
	else:
		push_warning("TelegraphView: missing balance key 'view.transition_telegraph_fill_color'")

	var t_line: Variant = registry.get_balance("view.transition_telegraph_line_color")
	if t_line != null:
		telegraph_line_color = EntityView.parse_color(t_line, DEFAULT_TRANSITION_TELEGRAPH_LINE_COLOR)
	else:
		push_warning("TelegraphView: missing balance key 'view.transition_telegraph_line_color'")

	var width_key: Variant = registry.get_balance("view.transition_telegraph_line_width")
	if width_key != null and float(width_key) > 0.0:
		telegraph_line_width = float(width_key)
	else:
		telegraph_line_width = DEFAULT_TRANSITION_LINE_WIDTH
		push_warning("TelegraphView: missing balance key 'view.transition_telegraph_line_width'")


func sync_tick(now_tick: int) -> void:
	if is_queued_for_deletion():
		return

	var elapsed_ticks := maxi(0, now_tick - start_tick)
	elapsed = float(elapsed_ticks) * tick_length
	if duration_ticks > 0:
		progress = clampf(float(elapsed_ticks) / float(duration_ticks), 0.0, 1.0)
	else:
		progress = 1.0

	queue_redraw()

	if elapsed_ticks >= duration_ticks:
		queue_free()


func _draw() -> void:
	match shape_type:
		"cone":
			_draw_cone()
		"line":
			_draw_line()
		"circle":
			_draw_circle()


func cone_points(radius_px: float) -> PackedVector2Array:
	if radius_px <= 0.0 or angle_deg <= 0.0:
		return PackedVector2Array()

	var base_angle: float = dir.angle() if not dir.is_zero_approx() else 0.0
	var half_angle := deg_to_rad(angle_deg / 2.0)
	var start_angle := base_angle - half_angle
	var end_angle := base_angle + half_angle

	var segments := 24

	var points := PackedVector2Array([Vector2.ZERO])
	for i in range(segments + 1):
		var a := start_angle + (end_angle - start_angle) * (float(i) / float(segments))
		points.append(Vector2(cos(a), sin(a)) * radius_px)
	return points


func _draw_cone() -> void:
	var r_px := range_val * float(tile_px)
	var points := cone_points(r_px)
	if points.is_empty():
		return

	draw_colored_polygon(points, telegraph_color)
	if progress > 0.0:
		draw_colored_polygon(cone_points(r_px * progress), telegraph_fill_color)
	points.append(Vector2.ZERO)
	_draw_boundary(points)


func line_points(length_px: float) -> PackedVector2Array:
	var width_px := width_val * float(tile_px)
	if length_px <= 0.0 or width_px <= 0.0:
		return PackedVector2Array()

	var d: Vector2 = dir.normalized() if not dir.is_zero_approx() else Vector2.RIGHT
	var perp := Vector2(-d.y, d.x)
	var hw := perp * (width_px / 2.0)
	return PackedVector2Array([-hw, hw, d * length_px + hw, d * length_px - hw])


func _draw_line() -> void:
	var length_px := range_val * float(tile_px)
	var points := line_points(length_px)
	if points.is_empty():
		return

	draw_colored_polygon(points, telegraph_color)
	if progress > 0.0:
		draw_colored_polygon(line_points(length_px * progress), telegraph_fill_color)
	points.append(points[0])
	_draw_boundary(points)


func _draw_boundary(points: PackedVector2Array) -> void:
	if not transition:
		draw_polyline(points, TELEGRAPH_EDGE_COLOR, TELEGRAPH_EDGE_WIDTH)
	draw_polyline(points, telegraph_line_color, telegraph_line_width)


func get_circle_center_px() -> Vector2:
	if transition:
		return Vector2.ZERO  # the scream charges on the caster's origin, never offset
	if range_val <= 0.0:
		return Vector2.ZERO
	var offset: Vector2 = dir
	if offset.length() > range_val:
		offset = offset.normalized() * range_val
	return offset * float(tile_px)


## Full radius of the circle in pixels (the telegraph grows to this by duration_s).
func circle_radius_px() -> float:
	return radius_val * float(tile_px)


## Radius currently filled in pixels (0 at the start, circle_radius_px at impact).
func current_circle_radius_px() -> float:
	return circle_radius_px() * progress


func _draw_circle() -> void:
	var radius_px := circle_radius_px()
	if radius_px <= 0.0:
		return

	var center := get_circle_center_px()

	# Full background circle with an outline at the final radius, so the player can
	# read the whole danger zone while the fill grows from the centre.
	draw_circle(center, radius_px, telegraph_color)

	# Filling progress circle
	if progress > 0.0:
		draw_circle(center, current_circle_radius_px(), telegraph_fill_color)
		if transition and progress < 1.0:
			draw_arc(center, current_circle_radius_px(), 0.0, TAU, 48, telegraph_line_color, maxf(1.0, telegraph_line_width - 1.0))
	if not transition:
		draw_arc(center, radius_px, 0.0, TAU, 48, TELEGRAPH_EDGE_COLOR, TELEGRAPH_EDGE_WIDTH)
	draw_arc(center, radius_px, 0.0, TAU, 48, telegraph_line_color, telegraph_line_width)
