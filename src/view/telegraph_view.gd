class_name TelegraphView
extends Node2D

const DEFAULT_TELEGRAPH_COLOR := Color(0.35, 0.05, 0.07, 0.12)
const DEFAULT_TELEGRAPH_FILL_COLOR := Color(0.85, 0.1, 0.06, 0.16)
const DEFAULT_TELEGRAPH_LINE_COLOR := Color(1.0, 0.25, 0.2, 1.0)
const TELEGRAPH_EDGE_COLOR := Color(0.12, 0.02, 0.02, 0.95)
const TELEGRAPH_EDGE_WIDTH: float = 6.0
const TELEGRAPH_CHARGE_PIXEL_COLOR := Color(1.0, 0.86, 0.52, 0.96)
const DEFAULT_TRANSITION_TELEGRAPH_COLOR := Color(0.45, 0.2, 0.05, 0.14)
const DEFAULT_TRANSITION_TELEGRAPH_FILL_COLOR := Color(1.0, 0.38, 0.07, 0.22)
const DEFAULT_TRANSITION_TELEGRAPH_LINE_COLOR := Color(1.0, 0.88, 0.45, 1.0)
const DEFAULT_TRANSITION_LINE_WIDTH: float = 4.0

var progress: float = 0.0
var preview_progress_override: float = -1.0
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
		if transition:
			telegraph_color = DEFAULT_TRANSITION_TELEGRAPH_COLOR
			telegraph_fill_color = DEFAULT_TRANSITION_TELEGRAPH_FILL_COLOR
			telegraph_line_color = DEFAULT_TRANSITION_TELEGRAPH_LINE_COLOR
			telegraph_line_width = DEFAULT_TRANSITION_LINE_WIDTH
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
	if preview_progress_override >= 0.0:
		progress = preview_progress_override

	queue_redraw()

	if elapsed_ticks >= duration_ticks:
		queue_free()


func set_preview_progress_override(value: float) -> void:
	preview_progress_override = clampf(value, 0.0, 1.0)
	progress = preview_progress_override
	queue_redraw()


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
		var charged_points := cone_points(r_px * progress)
		_draw_charge_clusters(charged_points)
		_draw_charge_front(charged_points)
	points.append(Vector2.ZERO)
	_draw_boundary(points)
	_draw_origin_marker(Vector2.ZERO)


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
		var charged_points := line_points(length_px * progress)
		_draw_charge_clusters(charged_points)
		_draw_charge_front(charged_points)
	points.append(points[0])
	_draw_boundary(points)
	_draw_origin_marker(Vector2.ZERO)


func _draw_boundary(points: PackedVector2Array) -> void:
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


func charge_stage() -> int:
	if progress >= 0.7:
		return 2
	if progress >= 0.35:
		return 1
	return 0


func charge_cluster_size_px() -> float:
	return float(charge_stage() + 2) * maxf(1.0, float(tile_px) / 32.0)


func charge_cluster_spacing_px() -> float:
	return maxf(8.0, roundf(float(tile_px) * 0.75 - float(charge_stage()) * 3.0))


func _draw_circle() -> void:
	var radius_px := circle_radius_px()
	if radius_px <= 0.0:
		return

	var center := get_circle_center_px()

	draw_circle(center, radius_px, telegraph_color)

	if progress > 0.0:
		_draw_charge_clusters(PackedVector2Array(), center, current_circle_radius_px())
		_draw_circle_edge(center, current_circle_radius_px(), telegraph_line_color, maxf(1.0, telegraph_line_width - 1.0))
	_draw_circle_edge(center, radius_px, TELEGRAPH_EDGE_COLOR, TELEGRAPH_EDGE_WIDTH)
	draw_arc(center, radius_px, 0.0, TAU, 48, telegraph_line_color, telegraph_line_width)
	_draw_origin_marker(center)


func _draw_charge_clusters(points: PackedVector2Array, circle_center: Vector2 = Vector2.ZERO, circle_radius: float = 0.0) -> void:
	if progress <= 0.0:
		return
	if circle_radius <= 0.0 and points.is_empty():
		return

	var samples := _charge_cluster_samples(points, circle_center, circle_radius)
	var stage := charge_stage()
	var pixel_size := charge_cluster_size_px()
	for sample: Vector2 in samples:
		_draw_charge_pixel(sample, pixel_size, stage)


func _charge_cluster_samples(points: PackedVector2Array, circle_center: Vector2 = Vector2.ZERO, circle_radius: float = 0.0) -> PackedVector2Array:
	if progress <= 0.0:
		return PackedVector2Array()
	if circle_radius <= 0.0 and points.is_empty():
		return PackedVector2Array()

	var bounds: Rect2
	if circle_radius > 0.0:
		bounds = Rect2(circle_center - Vector2.ONE * circle_radius, Vector2.ONE * circle_radius * 2.0)
	else:
		var minimum := points[0]
		var maximum := points[0]
		for point: Vector2 in points:
			minimum.x = minf(minimum.x, point.x)
			minimum.y = minf(minimum.y, point.y)
			maximum.x = maxf(maximum.x, point.x)
			maximum.y = maxf(maximum.y, point.y)
		bounds = Rect2(minimum, maximum - minimum)

	var stage := charge_stage()
	var pixel_size := charge_cluster_size_px()
	var grid_step := charge_cluster_spacing_px()
	var samples := PackedVector2Array()
	var sample_y := floorf(bounds.position.y / grid_step) * grid_step + grid_step / 2.0
	var row := 0
	while sample_y <= bounds.end.y:
		var sample_x := floorf(bounds.position.x / grid_step) * grid_step + grid_step / 2.0
		var column := 0
		while sample_x <= bounds.end.x:
			var sample := Vector2(sample_x, sample_y)
			var inside := _charge_cluster_fits(sample, pixel_size, points, circle_center, circle_radius)
			if inside and _charge_cluster_is_visible(column, row, stage):
				samples.append(sample)
			sample_x += grid_step
			column += 1
		sample_y += grid_step
		row += 1
	if samples.is_empty() and shape_type == "line" and circle_radius <= 0.0:
		return _line_charge_cluster_samples(points, stage, pixel_size, grid_step)
	return samples


func _line_charge_cluster_samples(points: PackedVector2Array, stage: int, pixel_size: float, grid_step: float) -> PackedVector2Array:
	var samples := PackedVector2Array()
	var direction: Vector2 = dir.normalized() if not dir.is_zero_approx() else Vector2.RIGHT
	var length_px := range_val * float(tile_px) * progress
	var distance := grid_step / 2.0
	var column := 0
	while distance <= length_px:
		var sample := direction * distance
		if _charge_cluster_fits(sample, pixel_size, points, Vector2.ZERO, 0.0) and _charge_cluster_is_visible(column, 0, stage):
			samples.append(sample)
		distance += grid_step
		column += 1
	return samples


func _charge_cluster_fits(sample: Vector2, pixel_size: float, points: PackedVector2Array, circle_center: Vector2, circle_radius: float) -> bool:
	var half_size := pixel_size / 2.0 + 1.0
	if circle_radius > 0.0:
		return sample.distance_to(circle_center) + half_size * 1.41421356 <= circle_radius

	for offset: Vector2 in [Vector2(-half_size, -half_size), Vector2(half_size, -half_size), Vector2(half_size, half_size), Vector2(-half_size, half_size)]:
		if not Geometry2D.is_point_in_polygon(sample + offset, points):
			return false
	return true


func _charge_cluster_is_visible(column: int, row: int, stage: int) -> bool:
	if stage == 0:
		return (column + row) % 3 == 0
	if stage == 1:
		return (column + row) % 2 == 0
	return true


func _draw_charge_pixel(sample: Vector2, pixel_size: float, stage: int) -> void:
	var shadow_size := pixel_size + 2.0
	draw_rect(Rect2(sample - Vector2.ONE * shadow_size / 2.0, Vector2.ONE * shadow_size), TELEGRAPH_EDGE_COLOR)
	var pixel_color := telegraph_fill_color.lerp(TELEGRAPH_CHARGE_PIXEL_COLOR, 0.8)
	pixel_color.a = TELEGRAPH_CHARGE_PIXEL_COLOR.a
	draw_rect(Rect2(sample - Vector2.ONE * pixel_size / 2.0, Vector2.ONE * pixel_size), pixel_color)
	if stage > 0:
		var highlight_size := float(stage)
		draw_rect(Rect2(sample - Vector2.ONE * highlight_size / 2.0, Vector2.ONE * highlight_size), telegraph_line_color)


func _draw_charge_front(points: PackedVector2Array) -> void:
	if points.size() < 2:
		return
	var front_width := maxf(1.0, telegraph_line_width - 1.0)
	if shape_type == "cone":
		var arc_points := PackedVector2Array()
		for index in range(1, points.size()):
			arc_points.append(points[index])
		draw_polyline(arc_points, telegraph_line_color, front_width)
	elif shape_type == "line" and points.size() >= 4:
		draw_line(points[2], points[3], telegraph_line_color, front_width)


func _draw_circle_edge(center: Vector2, radius: float, color: Color, width: float) -> void:
	if radius <= 0.0:
		return
	draw_arc(center, radius, 0.0, TAU, 48, color, width)


func _draw_origin_marker(center: Vector2) -> void:
	var horizontal_shadow := Rect2(center + Vector2(-5.0, -2.0), Vector2(10.0, 4.0))
	var vertical_shadow := Rect2(center + Vector2(-2.0, -5.0), Vector2(4.0, 10.0))
	draw_rect(horizontal_shadow, TELEGRAPH_EDGE_COLOR)
	draw_rect(vertical_shadow, TELEGRAPH_EDGE_COLOR)
	draw_rect(Rect2(center + Vector2(-4.0, -1.0), Vector2(8.0, 2.0)), telegraph_line_color)
	draw_rect(Rect2(center + Vector2(-1.0, -4.0), Vector2(2.0, 8.0)), TELEGRAPH_CHARGE_PIXEL_COLOR)
