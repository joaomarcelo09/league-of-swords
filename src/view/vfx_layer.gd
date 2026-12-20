class_name VfxLayer
extends Node2D
## Draws short fading skill effects for sim events (skill_cast, heal, dash) using
## data/vfx.json (kind, color, duration_s) and the skill geometry in data/skills.json,
## plus a hit spark on every damage event (view.hit.spark_* in balance.json).
## View only: it reads events and entity state, never changes the sim.

const SKILLS_TABLE: String = "skills"
const VFX_TABLE: String = "vfx"
const KIND_LINE: String = "line"
const KIND_CONE: String = "cone"
const KIND_CIRCLE: String = "circle"
const KIND_TRAIL: String = "trail"
const KIND_SLASH: String = "slash"
const SUPPORTED_KINDS: Array[String] = [KIND_LINE, KIND_CONE, KIND_CIRCLE, KIND_TRAIL]
## Hit spark: not a vfx.json kind, built from view.hit.spark_* on any damage (JGT-87).
const KIND_SPARK: String = "spark"
const STRIKE_DURATION_S: float = 0.075
const SLASH_ARC_POINTS: Array[Vector2] = [
	Vector2(4, -14), Vector2(8, -16), Vector2(12, -16), Vector2(16, -14),
	Vector2(20, -10), Vector2(22, -6), Vector2(24, -2), Vector2(24, 2),
	Vector2(22, 6), Vector2(20, 10), Vector2(16, 14), Vector2(12, 16),
	Vector2(8, 16), Vector2(4, 14),
]
const SLASH_CORE_POINTS: Array[Vector2] = [
	Vector2(6, -10), Vector2(10, -12), Vector2(14, -11), Vector2(18, -8),
	Vector2(20, -4), Vector2(21, 0), Vector2(20, 4), Vector2(18, 8),
	Vector2(14, 11), Vector2(10, 12), Vector2(6, 10),
]
## Phase 2 scream impact ring, built from view.transition_impact in balance.json.
const TRANSITION_IMPACT_KEY: String = "view.transition_impact"
const DASH_SLOT: String = "E"
const BALANCE_PREFIX: String = "view.vfx."
## Fallbacks used only when data/balance.json lacks view.vfx.* (keep in sync with it).
const DEFAULTS: Dictionary = {
	"z_index": 5,
	"line_width_ratio": 0.5,
	"line_extend_share": 0.35,
	"cone_segments": 16,
	"ring_start_scale": 0.35,
	"ring_width_px": 3.0,
	"fill_alpha_ratio": 0.35,
	"trail_ghost_count": 5,
	"trail_ghost_radius_px": 9.0,
	"trail_ribbon_width_px": 6.0,
	"trail_tail_alpha": 0.3,
}


## One fading effect. Positions are in layer pixels; it frees itself once expired.
class VfxEffect extends Node2D:
	var kind: String = ""
	var art: String = ""
	var color: Color = Color.WHITE
	var accent_color: Color = Color.WHITE
	var texture: Texture2D = null
	var duration_s: float = 0.0
	var elapsed: float = 0.0
	## Shape params in pixels: dir (Vector2), length/width/range/angle_deg/radius/to, plus style.
	var params: Dictionary = {}
	var source_id: int = -1
	var target_id: int = -1
	var swing_id: int = 0

	func _process(delta: float) -> void:
		if advance(delta):
			queue_free()
		else:
			queue_redraw()

	## Moves the effect forward by `dt` seconds; true once it has fully faded.
	func advance(dt: float) -> bool:
		elapsed += maxf(dt, 0.0)
		return is_expired()

	func is_expired() -> bool:
		return elapsed >= duration_s

	func progress() -> float:
		return VfxLayer.fade_progress(elapsed, duration_s)

	func set_direction(dir: Vector2) -> void:
		if dir.is_zero_approx() or not dir.is_finite():
			return
		params["dir"] = dir.normalized()
		queue_redraw()

	func _draw() -> void:
		var alpha := VfxLayer.fade_alpha(elapsed, duration_s)
		if alpha <= 0.0:
			return
		var c := Color(color.r, color.g, color.b, color.a * alpha)
		if texture != null:
			draw_texture(texture, -texture.get_size() * 0.5, c)
		match kind:
			VfxLayer.KIND_LINE:
				_draw_line_fx(c)
			VfxLayer.KIND_CONE:
				_draw_cone_fx(c)
			VfxLayer.KIND_CIRCLE:
				_draw_circle_fx(c)
			VfxLayer.KIND_TRAIL:
				_draw_trail_fx(c)
			VfxLayer.KIND_SPARK:
				_draw_spark_fx(c)
			VfxLayer.KIND_SLASH:
				_draw_slash_fx(c)
		_draw_art(alpha)

	func _style(key: String) -> float:
		return float(params.get(key, VfxLayer.DEFAULTS.get(key, 0.0)))

	func _draw_art(alpha: float) -> void:
		if art.is_empty():
			return
		var detail_alpha := minf(accent_color.a, color.a * 1.35) * alpha
		var accent := Color(accent_color.r, accent_color.g, accent_color.b, detail_alpha)
		match art:
			"crescent_sweep":
				_draw_crescent_art(accent)
			"ember_lance":
				_draw_ember_art(accent)
			"mending_gale":
				_draw_gale_art(accent)
			"piercing_point":
				_draw_point_art(accent)
			"guarding_cut":
				_draw_guard_art(accent)
			"measured_thrust":
				_draw_measured_art(accent)
			"close_arc":
				_draw_close_arc_art(accent)
			"turning_blade":
				_draw_turning_art(accent)
			"transition_impact":
				_draw_transition_art(accent)

	func _pixel_scale() -> float:
		return maxf(float(params.get("pixel_scale", 1.0)), 0.25)

	func _draw_pixel(center: Vector2, size_px: float, c: Color) -> void:
		var block_size := maxf(roundf(size_px * _pixel_scale()), 1.0)
		var top_left := (center.round() - Vector2.ONE * block_size * 0.5).round()
		draw_rect(Rect2(top_left, Vector2.ONE * block_size), c)

	func _draw_pixel_segment(start: Vector2, end: Vector2, step_px: float, block_px: float, c: Color) -> void:
		var scale := _pixel_scale()
		var distance := start.distance_to(end)
		var steps := maxi(1, int(ceil(distance / maxf(step_px * scale, 1.0))))
		for i in range(steps + 1):
			_draw_pixel(start.lerp(end, float(i) / float(steps)), block_px, c)

	func _draw_pixel_arc(radius: float, start: float, sweep: float, block_px: float, c: Color) -> void:
		if radius <= 0.0 or is_zero_approx(sweep):
			return
		var scale := _pixel_scale()
		var arc_length := absf(sweep) * radius
		var steps := maxi(2, int(ceil(arc_length / maxf(block_px * scale * 1.5, 1.0))))
		for i in range(steps + 1):
			var angle := start + sweep * float(i) / float(steps)
			_draw_pixel(Vector2.from_angle(angle) * radius, block_px, c)

	func _draw_crescent_art(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var radius := float(params.get("range", 0.0))
		var angle := deg_to_rad(float(params.get("angle_deg", 0.0)))
		if dir.is_zero_approx() or radius <= 0.0 or angle <= 0.0:
			return
		_draw_pixel_arc(radius * 0.84, dir.angle() - angle * 0.5, angle, 4.0, c)
		for share: float in [0.22, 0.46, 0.7]:
			var point := Vector2.from_angle(dir.angle() - angle * 0.36) * radius * share
			_draw_pixel(point, 3.0, c)

	func _draw_ember_art(c: Color) -> void:
		var segments := _ember_accent_segments()
		if segments.is_empty():
			return
		_draw_pixel_segment(segments[0][0], segments[0][1], 4.0, 2.0, c)
		for i in range(1, segments.size()):
			_draw_pixel_segment(segments[i][0], segments[i][1], 3.0, 2.5, c)

	func _ember_accent_segments() -> Array[PackedVector2Array]:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var length := float(params.get("length", 0.0))
		var width := float(params.get("width", 0.0))
		if dir.is_zero_approx() or length <= 0.0 or width <= 0.0:
			return []
		var reach := _line_reach(length)
		if reach <= 0.0:
			return []
		var across := Vector2(-dir.y, dir.x)
		var segments: Array[PackedVector2Array] = []
		segments.append(PackedVector2Array([dir * reach * 0.08, dir * reach * 0.92]))
		for share: float in [0.24, 0.5, 0.76]:
			var center := dir * reach * share
			segments.append(PackedVector2Array([center - across * width * 0.22, center + across * width * 0.22]))
		return segments

	func _draw_gale_art(c: Color) -> void:
		var radius := float(params.get("radius", 0.0))
		if radius <= 0.0:
			return
		var scale := lerpf(clampf(_style("ring_start_scale"), 0.0, 1.0), 1.0, progress())
		var orbit := radius * scale * 0.58
		var turn := progress() * TAU * 0.18
		for i in range(6):
			var direction := Vector2.from_angle(turn + TAU * float(i) / 6.0)
			var center := direction * orbit
			var across := Vector2(-direction.y, direction.x)
			_draw_pixel(center, 3.0, c)
			_draw_pixel(center + across * 4.0 * _pixel_scale(), 2.0, c)

	func _draw_shadow_art(c: Color) -> void:
		var to: Vector2 = params.get("to", Vector2.ZERO)
		if to.is_zero_approx():
			return
		var scale := _pixel_scale()
		var direction := to.normalized()
		var count := maxi(1, int(_style("trail_ghost_count")))
		_draw_pixel_segment(Vector2.ZERO, to, 5.0, 3.0, Color(c.r, c.g, c.b, c.a * 0.36))
		for i in range(count):
			var share := 1.0 if count == 1 else float(i) / float(count - 1)
			var center := (to * share).round()
			var fade := lerpf(0.34, 1.0, share)
			var ghost := Color(color.r, color.g, color.b, color.a * VfxLayer.fade_alpha(elapsed, duration_s) * fade)
			var head := center
			var body := center - direction * 2.0 * scale
			var body_size := (Vector2(7.0, 12.0) * scale).round()
			var head_size := (Vector2.ONE * 5.0 * scale).round()
			var body_top_left := (body.round() - body_size * 0.5).round()
			var head_top_left := (head.round() - head_size * 0.5).round()
			draw_rect(Rect2(body_top_left, body_size), ghost)
			draw_rect(Rect2(head_top_left, head_size), Color(c.r, c.g, c.b, c.a * fade))
			_draw_pixel(center + Vector2(-direction.y, direction.x) * 7.0 * scale, 2.0, c)

	func _draw_point_art(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var length := float(params.get("length", 0.0))
		var width := float(params.get("width", 0.0))
		if dir.is_zero_approx() or length <= 0.0 or width <= 0.0:
			return
		var across := Vector2(-dir.y, dir.x)
		_draw_pixel_segment(dir * length * 0.12, dir * length * 0.94, 4.0, 2.0, c)
		var tip := dir * length * 0.94
		_draw_pixel(tip, 3.0, c)
		_draw_pixel(tip - across * minf(width * 0.24, 5.0 * _pixel_scale()), 2.0, c)
		_draw_pixel(tip + across * minf(width * 0.24, 5.0 * _pixel_scale()), 2.0, c)

	func _draw_guard_art(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var reach := float(params.get("range", 0.0))
		if dir.is_zero_approx() or reach <= 0.0:
			return
		var across := Vector2(-dir.y, dir.x)
		var center := dir * reach * 0.4
		var top := center + dir * reach * 0.11
		var left := center - dir * reach * 0.08 - across * reach * 0.2
		var right := center - dir * reach * 0.08 + across * reach * 0.2
		var bottom := center - dir * reach * 0.23
		_draw_pixel_segment(top, left, 3.0, 3.0, c)
		_draw_pixel_segment(top, right, 3.0, 3.0, c)
		_draw_pixel_segment(left, bottom, 3.0, 3.0, c)
		_draw_pixel_segment(right, bottom, 3.0, 3.0, c)
		_draw_pixel_segment(center - across * reach * 0.1, center + across * reach * 0.1, 3.0, 2.0, c)

	func _draw_measured_art(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var length := float(params.get("length", 0.0))
		var width := float(params.get("width", 0.0))
		if dir.is_zero_approx() or length <= 0.0 or width <= 0.0:
			return
		var across := Vector2(-dir.y, dir.x)
		_draw_pixel_segment(dir * length * 0.08, dir * length * 0.96, 5.0, 2.0, c)
		for share: float in [0.3, 0.56, 0.82]:
			var center := dir * length * share
			var half_tick := minf(width * 0.28, 4.0 * _pixel_scale())
			_draw_pixel_segment(center - across * half_tick, center + across * half_tick, 3.0, 2.5, c)

	func _draw_close_arc_art(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var radius := float(params.get("range", 0.0))
		var angle := deg_to_rad(float(params.get("angle_deg", 0.0)))
		if dir.is_zero_approx() or radius <= 0.0 or angle <= 0.0:
			return
		var start := dir.angle() - angle * 0.5
		_draw_pixel_arc(radius * 0.92, start, angle, 3.0, c)
		_draw_pixel_arc(radius * 0.56, start + angle * 0.14, angle * 0.72, 2.0, c)

	func _draw_turning_art(c: Color) -> void:
		var radius := float(params.get("radius", 0.0))
		if radius <= 0.0:
			return
		var rotation := progress() * TAU
		for i in range(4):
			var start := rotation + TAU * float(i) / 4.0
			_draw_pixel_arc(radius * 0.82, start, PI * 0.18, 3.0, c)
			_draw_pixel(Vector2.from_angle(start + PI * 0.18) * radius * 0.62, 3.0, c)

	func _draw_transition_art(c: Color) -> void:
		var radius := float(params.get("radius", 0.0))
		if radius <= 0.0:
			return
		_draw_pixel_arc(radius * 0.94, 0.0, TAU, 3.0, c)
		_draw_pixel_arc(radius * 0.76, PI * 0.1, TAU * 0.8, 2.0, c)
		for i in range(8):
			var direction := Vector2.from_angle(TAU * float(i) / 8.0)
			_draw_pixel_segment(direction * radius * 0.84, direction * radius * 0.94, 3.0, 2.0, c)

	func _draw_line_fx(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		if dir.is_zero_approx():
			return
		if bool(params.get("rectangular", false)):
			var footprint := line_footprint()
			if not footprint.is_empty():
				draw_colored_polygon(footprint, Color(c.r, c.g, c.b, c.a * _style("fill_alpha_ratio")))
				footprint.append(footprint[0])
				draw_polyline(footprint, c, 1.0, true)
			return
		var length := _line_reach(float(params.get("length", 0.0)))
		var half_w := float(params.get("width", 0.0)) * _style("line_width_ratio") * 0.5
		if length <= 0.0 or half_w <= 0.0:
			return
		var perp := Vector2(-dir.y, dir.x) * half_w
		var tip := dir * length
		var poly := PackedVector2Array([perp, tip, -perp])
		draw_colored_polygon(poly, Color(c.r, c.g, c.b, c.a * _style("fill_alpha_ratio")))
		draw_line(Vector2.ZERO, tip, c, maxf(1.0, half_w * 0.4))

	func _line_reach(full_length: float) -> float:
		var extend_share := _style("line_extend_share")
		var grow := 1.0 if extend_share <= 0.0 else clampf(progress() / extend_share, 0.0, 1.0)
		return full_length * grow

	func line_footprint() -> PackedVector2Array:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var length := float(params.get("length", 0.0))
		var half_w := float(params.get("width", 0.0)) * 0.5
		if dir.is_zero_approx() or length <= 0.0 or half_w <= 0.0:
			return PackedVector2Array()
		var perp := Vector2(-dir.y, dir.x) * half_w
		var tip := dir * length
		return PackedVector2Array([perp, tip + perp, tip - perp, -perp])

	func _draw_cone_fx(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.ZERO)
		var radius := float(params.get("range", 0.0))
		var angle := deg_to_rad(float(params.get("angle_deg", 0.0)))
		if dir.is_zero_approx() or radius <= 0.0 or angle <= 0.0:
			return
		var segments := maxi(2, int(_style("cone_segments")))
		var poly := PackedVector2Array([Vector2.ZERO])
		var start := dir.angle() - angle * 0.5
		for i in range(segments + 1):
			var a := start + angle * float(i) / float(segments)
			poly.append(Vector2.from_angle(a) * radius)
		draw_colored_polygon(poly, Color(c.r, c.g, c.b, c.a * _style("fill_alpha_ratio")))
		var edge := PackedVector2Array(poly.slice(1))
		draw_polyline(edge, c, _style("ring_width_px"), true)

	func _draw_circle_fx(c: Color) -> void:
		var radius := float(params.get("radius", 0.0))
		if radius <= 0.0:
			return
		var start_scale := clampf(_style("ring_start_scale"), 0.0, 1.0)
		var r := radius if bool(params.get("fixed_radius", false)) else radius * lerpf(start_scale, 1.0, progress())
		draw_circle(Vector2.ZERO, r, Color(c.r, c.g, c.b, c.a * _style("fill_alpha_ratio")))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, c, _style("ring_width_px"), true)

	## Short lines radiating from the hit point, flying outward as they fade.
	func _draw_spark_fx(c: Color) -> void:
		var count := int(params.get("count", 0))
		var length := float(params.get("length_px", 0.0))
		var width := float(params.get("width_px", 0.0))
		if count <= 0 or length <= 0.0 or width <= 0.0:
			return
		var p := progress()
		var pixel_scale := float(params.get("pixel_scale", 1.0))
		var start_r := (float(params.get("inner_px", 0.0)) + float(params.get("reach_px", 0.0)) * p) * pixel_scale
		var seg := length * (1.0 - p * 0.5) * pixel_scale
		var base_angle := float(params.get("angle", 0.0))
		var block_size := maxf(roundf(width * pixel_scale), 1.0)
		var core_size := maxf(block_size, 2.0 * pixel_scale)
		draw_rect(Rect2(Vector2(-core_size, -core_size) * 0.5, Vector2.ONE * core_size), Color(1.0, 0.97, 0.78, c.a))
		for i in range(count):
			var d := Vector2.from_angle(base_angle + TAU * float(i) / float(count))
			var start := (d * start_r).round()
			var middle := (d * (start_r + seg * 0.5)).round()
			var tip := (d * (start_r + seg)).round()
			var size := Vector2.ONE * block_size
			draw_rect(Rect2(start - size * 0.5, size), Color(1.0, 0.92, 0.54, c.a))
			draw_rect(Rect2(middle - size * 0.5, size), c)
			draw_rect(Rect2(tip - size * 0.5, size), c)

	func _draw_slash_fx(c: Color) -> void:
		var dir: Vector2 = params.get("dir", Vector2.RIGHT)
		if dir.is_zero_approx() or not dir.is_finite():
			return
		var pixel_scale := float(params.get("pixel_scale", 1.0))
		var across := Vector2(-dir.y, dir.x)
		var drift := dir * pixel_scale * progress() * 3.0
		var block_size := maxf(roundf(4.0 * pixel_scale), 1.0)
		var core_size := maxf(roundf(2.0 * pixel_scale), 1.0)
		for point: Vector2 in SLASH_ARC_POINTS:
			var center := (dir * point.x + across * point.y) * pixel_scale + drift
			draw_rect(Rect2(center.round() - Vector2.ONE * block_size * 0.5, Vector2.ONE * block_size), c)
		for point: Vector2 in SLASH_CORE_POINTS:
			var center := (dir * point.x + across * point.y) * pixel_scale + drift
			draw_rect(Rect2(center.round() - Vector2.ONE * core_size * 0.5, Vector2.ONE * core_size), Color(1.0, 0.85, 0.35, c.a))
		var hot := dir * 13.0 * pixel_scale + drift
		draw_rect(Rect2(hot.round() - Vector2.ONE * core_size * 0.5, Vector2.ONE * core_size), Color(1.0, 1.0, 0.82, c.a))

	func _draw_trail_fx(c: Color) -> void:
		if art == "shadow_step":
			_draw_shadow_art(c)
			return
		var to: Vector2 = params.get("to", Vector2.ZERO)
		var count := maxi(1, int(_style("trail_ghost_count")))
		var tail := clampf(_style("trail_tail_alpha"), 0.0, 1.0)
		var ribbon_w := _style("trail_ribbon_width_px")
		if ribbon_w > 0.0 and not to.is_zero_approx():
			draw_line(Vector2.ZERO, to, Color(c.r, c.g, c.b, c.a * tail), ribbon_w, true)
		var ghost_r := _style("trail_ghost_radius_px")
		if ghost_r <= 0.0:
			return
		for i in range(count):
			var t := 1.0 if count == 1 else float(i) / float(count - 1)
			var p := to * t
			var ghost := Color(c.r, c.g, c.b, c.a * lerpf(tail, 1.0, t))
			# Afterimage silhouette: head over a taller body ellipse.
			draw_circle(p + Vector2(0.0, -ghost_r * 1.6), ghost_r * 0.6, ghost)
			draw_set_transform(p, 0.0, Vector2(0.8, 1.4))
			draw_circle(Vector2.ZERO, ghost_r, ghost)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var world: WorldSim = null
var zone_view: ZoneView = null
var registry: DataRegistry = null
## source entity id -> {"tick", "effect" (line/cone VfxEffect or null), "aimed" (bool),
## "vfx_id", "skill_id"} for this tick's latest cast, so later events can refine it.
var _last_cast: Dictionary = {}
var _seen_strikes: Dictionary = {}
var _swing_hit_damage_ticks: Dictionary = {}


## Creates a VfxLayer under `parent` (the world-space entities root) and sets it up.
static func create(parent: Node, p_world: WorldSim, p_zone_view: ZoneView, p_registry: DataRegistry) -> VfxLayer:
	var layer := VfxLayer.new()
	layer.name = "VfxLayer"
	if parent != null:
		parent.add_child(layer)
	layer.setup(p_world, p_zone_view, p_registry)
	return layer


func setup(p_world: WorldSim, p_zone_view: ZoneView, p_registry: DataRegistry) -> void:
	clear()
	world = p_world
	zone_view = p_zone_view
	registry = p_registry
	z_index = int(style_value(registry, "z_index"))
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if world == null or registry == null:
		return
	var shape := shape_params(registry, "measured_thrust", KIND_LINE)
	if shape.is_empty():
		return
	for caster: Entity in world.entities.values():
		if caster.dead or not caster.command is Commands.CastSkill:
			continue
		var cast := caster.command as Commands.CastSkill
		if caster.skills.get(cast.slot, "") != "measured_thrust":
			continue
		var dir := (cast.aim - caster.pos).normalized()
		var origin := _to_px(caster.pos)
		var tip := origin + dir * float(shape["length"]) * _tile_px()
		var side := Vector2(-dir.y, dir.x) * float(shape["width"]) * _tile_px() * 0.5
		var outline := PackedVector2Array([origin + side, tip + side, tip - side, origin - side])
		outline.append(outline[0])
		var pixel_scale := _pixel_scale()
		for i in range(outline.size() - 1):
			_draw_preview_segment(outline[i], outline[i + 1], pixel_scale)
		_draw_preview_segment(origin, tip, pixel_scale)


func _draw_preview_segment(start: Vector2, end: Vector2, pixel_scale: float) -> void:
	var distance := start.distance_to(end)
	var step := 4.0 * pixel_scale
	var steps := maxi(1, int(ceil(distance / maxf(step, 1.0))))
	var block_size := maxf(roundf(2.0 * pixel_scale), 1.0)
	for i in range(steps + 1):
		if i % 2 != 0:
			continue
		var point := start.lerp(end, float(i) / float(steps)).round()
		var top_left := (point - Vector2.ONE * block_size * 0.5).round()
		draw_rect(Rect2(top_left, Vector2.ONE * block_size), Color(0.95, 0.85, 0.55, 0.62))


## Frees every live effect.
func clear() -> void:
	_last_cast.clear()
	_seen_strikes.clear()
	_swing_hit_damage_ticks.clear()
	for child: Node in get_children():
		child.queue_free()


func clear_entity_effects(entity_id: int) -> void:
	_last_cast.erase(entity_id)
	for effect: VfxEffect in get_effects():
		if effect.source_id == entity_id or effect.target_id == entity_id:
			effect.queue_free()


func get_effects() -> Array[VfxEffect]:
	var out: Array[VfxEffect] = []
	for child: Node in get_children():
		if child is VfxEffect and not child.is_queued_for_deletion():
			out.append(child as VfxEffect)
	return out


# --- pure helpers -------------------------------------------------------------------

## The vfx id of a skill ("" if the skill or its vfx field is unknown).
static func vfx_id_for_skill(p_registry: DataRegistry, skill_id: String) -> String:
	if p_registry == null or skill_id.is_empty():
		return ""
	return str(p_registry.get_entry(SKILLS_TABLE, skill_id).get("vfx", "")).strip_edges()


## A normalised vfx.json entry {kind, art, color, accent_color, duration_s} or {} if the id is
## unknown, its kind is not drawable here, or its duration is not positive.
static func vfx_def(p_registry: DataRegistry, vfx_id: String) -> Dictionary:
	if p_registry == null or vfx_id.is_empty() or not p_registry.has_entry(VFX_TABLE, vfx_id):
		return {}
	var entry := p_registry.get_entry(VFX_TABLE, vfx_id)
	var kind := str(entry.get("kind", ""))
	if not SUPPORTED_KINDS.has(kind):
		return {}
	var dur_val: Variant = entry.get("duration_s", 0.0)
	if not (dur_val is float or dur_val is int) or float(dur_val) <= 0.0:
		return {}
	return {
		"kind": kind,
		"art": str(entry.get("art", "")),
		"color": parse_color(entry.get("color", null), Color.WHITE),
		"accent_color": parse_color(entry.get("accent_color", null), Color.WHITE),
		"duration_s": float(dur_val),
	}


## Geometry of a skill's effect in tiles, from skills.json: line {length, width},
## cone {range, angle_deg}, circle {radius, range}; {} when the numbers are missing.
static func shape_params(p_registry: DataRegistry, skill_id: String, kind: String) -> Dictionary:
	if p_registry == null or skill_id.is_empty():
		return {}
	var skill := p_registry.get_entry(SKILLS_TABLE, skill_id)
	match kind:
		KIND_LINE:
			var length := float(skill.get("range", 0.0))
			var width := float(skill.get("width", 0.0))
			if length > 0.0 and width > 0.0:
				return {"length": length, "width": width}
		KIND_CONE:
			var range_val := float(skill.get("range", 0.0))
			var angle := float(skill.get("angle_deg", 0.0))
			if range_val > 0.0 and angle > 0.0:
				return {"range": range_val, "angle_deg": angle}
		KIND_CIRCLE:
			var radius := float(skill.get("radius", 0.0))
			if radius > 0.0:
				return {"radius": radius, "range": maxf(0.0, float(skill.get("range", 0.0)))}
	return {}


## Alpha multiplier at `elapsed` of `duration`: 1 at start, fading linearly to 0.
static func fade_alpha(elapsed: float, duration: float) -> float:
	if duration <= 0.0:
		return 0.0
	return clampf(1.0 - elapsed / duration, 0.0, 1.0)


## 0..1 share of `duration` that has elapsed.
static func fade_progress(elapsed: float, duration: float) -> float:
	if duration <= 0.0:
		return 1.0
	return clampf(elapsed / duration, 0.0, 1.0)


## view.vfx.<key> from balance.json, else the DEFAULTS fallback.
static func style_value(p_registry: DataRegistry, key: String) -> Variant:
	if p_registry != null:
		var val: Variant = p_registry.get_balance(BALANCE_PREFIX + key)
		if val is float or val is int:
			return val
	return DEFAULTS.get(key, 0.0)


static func parse_color(val: Variant, fallback: Color) -> Color:
	if val is Array and (val as Array).size() >= 3:
		var arr := val as Array
		for c: Variant in arr:
			if not (c is float or c is int):
				return fallback
		var a := float(arr[3]) if arr.size() >= 4 else 1.0
		return Color(float(arr[0]), float(arr[1]), float(arr[2]), a)
	return fallback


## Hit spark config from view.hit.spark_*: {duration_s, color, count, inner_px,
## length_px, reach_px, width_px}, or {} when the spark is disabled/missing.
static func spark_params(p_registry: DataRegistry) -> Dictionary:
	var duration := HitFlash.balance_number(p_registry, "spark_duration_s")
	var count := int(HitFlash.balance_number(p_registry, "spark_count"))
	var length := HitFlash.balance_number(p_registry, "spark_length_px")
	var width := HitFlash.balance_number(p_registry, "spark_width_px")
	if duration <= 0.0 or count <= 0 or length <= 0.0 or width <= 0.0:
		return {}
	return {
		"duration_s": duration,
		"color": HitFlash.balance_color(p_registry, "spark_color", Color.WHITE),
		"count": count,
		"inner_px": maxf(HitFlash.balance_number(p_registry, "spark_inner_px"), 0.0),
		"length_px": length,
		"reach_px": maxf(HitFlash.balance_number(p_registry, "spark_reach_px"), 0.0),
		"width_px": width,
	}


## Phase 2 scream impact ring config from view.transition_impact: {duration_s, color}
## plus optional ring style overrides, or {} when the ring is disabled/missing.
static func transition_impact_params(p_registry: DataRegistry) -> Dictionary:
	if p_registry == null:
		return {}
	var val: Variant = p_registry.get_balance(TRANSITION_IMPACT_KEY)
	if not (val is Dictionary):
		return {}
	var cfg: Dictionary = val
	var dur_val: Variant = cfg.get("duration_s", 0.0)
	if not (dur_val is float or dur_val is int) or float(dur_val) <= 0.0:
		return {}
	var params := {
		"duration_s": float(dur_val),
		"color": parse_color(cfg.get("color", null), Color.WHITE),
	}
	for key in ["ring_start_scale", "ring_width_px", "fill_alpha_ratio"]:
		var style_val: Variant = cfg.get(key, null)
		if style_val is float or style_val is int:
			params[key] = float(style_val)
	return params


# --- spawning -----------------------------------------------------------------------

## Builds (and adds) an effect of `vfx_id` at `origin_px` with pixel `params`; null and
## no node when the vfx id is unknown.
func spawn_effect(vfx_id: String, origin_px: Vector2, p_params: Dictionary) -> VfxEffect:
	var def := vfx_def(registry, vfx_id)
	if def.is_empty():
		return null
	var fx := VfxEffect.new()
	fx.kind = def["kind"]
	fx.art = str(def["art"])
	fx.color = def["color"]
	fx.accent_color = def["accent_color"]
	fx.duration_s = def["duration_s"]
	fx.position = origin_px
	var style := {}
	for key: String in DEFAULTS.keys():
		style[key] = style_value(registry, key)
	style["pixel_scale"] = _pixel_scale()
	style.merge(p_params, true)
	fx.params = style
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(fx)
	return fx


## Adds a hit spark at `origin_px` (one spoke along `dir` when given); null when the
## spark is disabled in balance.json.
func spawn_spark(origin_px: Vector2, dir: Vector2 = Vector2.ZERO) -> VfxEffect:
	var cfg := spark_params(registry)
	if cfg.is_empty():
		return null
	var fx := VfxEffect.new()
	fx.kind = KIND_SPARK
	fx.color = cfg["color"]
	fx.duration_s = cfg["duration_s"]
	fx.position = origin_px
	cfg["pixel_scale"] = _pixel_scale()
	cfg["angle"] = dir.angle() if dir.is_finite() and not dir.is_zero_approx() else 0.0
	fx.params = cfg
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(fx)
	return fx


## Entry point: called for every sim event (main.event_emitted).
func handle_event(ev: Dictionary) -> void:
	_prune_swing_hit_damage_ticks(int(ev.get("tick", 0)))
	match str(ev.get("type", "")):
		"skill_cast":
			_on_skill_cast(ev)
		"damage":
			_on_damage(ev)
		"heal":
			_on_heal(ev)
		"swing_strike":
			_on_swing_strike(ev)
		"death":
			clear_entity_effects(int(ev.get("target", -1)))
		"dash":
			_on_dash(ev)
		"phase_transition_impact":
			_on_transition_impact(ev)


func _tile_px() -> float:
	return float(zone_view.tile_px) if zone_view != null else 1.0


func _pixel_scale() -> float:
	return _tile_px() / 32.0 if zone_view != null else 1.0


func _to_px(entity_pos: Vector2) -> Vector2:
	return zone_view.entity_to_world(entity_pos) if zone_view != null else entity_pos


func _impact_position(entity_pos: Vector2) -> Vector2:
	if zone_view == null:
		return entity_pos
	return _to_px(entity_pos) - Vector2(0.0, _tile_px() * 0.25)


func _entity(id: int) -> Entity:
	if world == null:
		return null
	return world.entities.get(id, null) as Entity


func _on_swing_strike(ev: Dictionary) -> void:
	var entity_id := int(ev.get("entity", -1))
	var swing_id := int(ev.get("swing_id", 0))
	if entity_id < 0 or swing_id <= 0:
		return
	var strike_key := "%d:%d" % [entity_id, swing_id]
	if _seen_strikes.has(strike_key):
		return
	var attacker := _entity(entity_id)
	if attacker == null or attacker.dead:
		return
	var aim := Vector2.ZERO
	var aim_value: Variant = ev.get("aim", Vector2.ZERO)
	if aim_value is Vector2:
		aim = aim_value
	var dir := strike_direction(str(ev.get("facing", "")), aim)
	_seen_strikes[strike_key] = true
	var pixel_scale := _pixel_scale()
	var across := Vector2(-dir.y, dir.x)
	var lane := 4.0 if swing_id % 2 == 0 else -4.0
	_spawn_swing_slash(attacker, int(ev.get("target", -1)), swing_id, dir, across, lane, pixel_scale)
	if bool(ev.get("hit", false)):
		_spawn_swing_impact(ev, attacker, swing_id, lane, pixel_scale)


func _spawn_swing_slash(
	attacker: Entity,
	target_id: int,
	swing_id: int,
	dir: Vector2,
	across: Vector2,
	lane: float,
	pixel_scale: float
) -> void:
	var fx := VfxEffect.new()
	fx.kind = KIND_SLASH
	fx.color = Color(1.0, 0.42, 0.16, 1.0)
	fx.duration_s = STRIKE_DURATION_S
	fx.position = _to_px(attacker.pos) - Vector2(0.0, _tile_px() * 0.3) + across * lane * pixel_scale
	fx.params = {"dir": dir, "pixel_scale": pixel_scale}
	fx.source_id = attacker.id
	fx.target_id = target_id
	fx.swing_id = swing_id
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(fx)


func _spawn_swing_impact(
	ev: Dictionary,
	attacker: Entity,
	swing_id: int,
	lane: float,
	pixel_scale: float
) -> void:
	var entity_id := attacker.id
	var target_id := int(ev.get("target", -1))
	var target := _entity(target_id)
	if target == null:
		return
	var damage_key := _swing_damage_key(entity_id, target_id, int(ev.get("tick", 0)))
	_swing_hit_damage_ticks[damage_key] = int(ev.get("tick", 0))
	var impact_dir := target.pos - attacker.pos
	var impact_origin := _impact_position(target.pos) + Vector2(-impact_dir.y, impact_dir.x).normalized() * lane * pixel_scale
	var impact := spawn_spark(impact_origin, impact_dir)
	if impact != null:
		impact.source_id = entity_id
		impact.target_id = target_id
		impact.swing_id = swing_id


static func strike_direction(facing: String, aim: Vector2 = Vector2.ZERO) -> Vector2:
	match facing.to_lower():
		"up", "north":
			return Vector2.UP
		"down", "south":
			return Vector2.DOWN
		"left", "west":
			return Vector2.LEFT
		"right", "east":
			return Vector2.RIGHT
	if aim.is_finite() and not aim.is_zero_approx():
		if absf(aim.x) >= absf(aim.y):
			return Vector2.RIGHT if aim.x >= 0.0 else Vector2.LEFT
		return Vector2.DOWN if aim.y >= 0.0 else Vector2.UP
	return Vector2.DOWN


func _swing_damage_key(source_id: int, target_id: int, tick: int) -> String:
	return "%d:%d:%d" % [source_id, target_id, tick]


func _prune_swing_hit_damage_ticks(current_tick: int) -> void:
	for key: String in _swing_hit_damage_ticks.keys():
		if int(_swing_hit_damage_ticks[key]) < current_tick - 1:
			_swing_hit_damage_ticks.erase(key)


func _on_skill_cast(ev: Dictionary) -> void:
	var source_id := int(ev.get("source", -1))
	var caster := _entity(source_id)
	var skill_id := str(ev.get("skill", ""))
	var vfx_id := vfx_id_for_skill(registry, skill_id)
	var def := vfx_def(registry, vfx_id)
	if caster == null or def.is_empty():
		return
	var kind: String = def["kind"]
	var shape := shape_params(registry, skill_id, kind)
	if shape.is_empty():
		return
	var tp := _tile_px()
	var dir: Vector2 = ev.get("aim", _guess_direction(caster))
	if not dir.is_zero_approx():
		dir = dir.normalized()
	var fx: VfxEffect = null
	match kind:
		KIND_LINE:
			fx = spawn_effect(vfx_id, _to_px(caster.pos), {
				"dir": dir, "length": shape["length"] * tp, "width": shape["width"] * tp,
				"rectangular": skill_id in ["piercing_point", "measured_thrust"]})
		KIND_CONE:
			fx = spawn_effect(vfx_id, _to_px(caster.pos), {
				"dir": dir, "range": shape["range"] * tp, "angle_deg": shape["angle_deg"]})
		KIND_CIRCLE:
			var center: Vector2 = caster.pos + dir * float(shape["range"])
			var circle_fx := spawn_effect(vfx_id, _to_px(center), {"radius": shape["radius"] * tp, "fixed_radius": skill_id == "turning_blade"})
			if circle_fx != null:
				circle_fx.source_id = source_id
	if fx != null:
		fx.source_id = source_id
	_last_cast[source_id] = {
		"tick": int(ev.get("tick", 0)),
		"effect": fx,
		"aimed": ev.has("aim"),
		"vfx_id": vfx_id,
		"skill_id": skill_id,
		"kind": kind,
	}


## Every hit sparks at its target; damage from a caster in the same tick as its cast
## also points the line/cone at the hit.
func _on_damage(ev: Dictionary) -> void:
	var damage_key := _swing_damage_key(
		int(ev.get("source", -1)), int(ev.get("target", -1)), int(ev.get("tick", 0)))
	if not _swing_hit_damage_ticks.has(damage_key):
		_spark_at_target(ev)
	var cast: Dictionary = _last_cast.get(int(ev.get("source", -1)), {})
	if cast.is_empty() or bool(cast["aimed"]) or int(cast["tick"]) != int(ev.get("tick", 0)):
		return
	var fx: VfxEffect = cast["effect"]
	var caster := _entity(int(ev.get("source", -1)))
	var target := _entity(int(ev.get("target", -1)))
	if fx == null or not is_instance_valid(fx) or caster == null or target == null:
		return
	fx.set_direction(target.pos - caster.pos)
	cast["aimed"] = true


## Hit spark at the damaged entity; nothing when the target is unknown.
func _spark_at_target(ev: Dictionary) -> void:
	var target := _entity(int(ev.get("target", -1)))
	if target == null:
		return
	var source_id := int(ev.get("source", -1))
	var source := _entity(source_id)
	var dir := (target.pos - source.pos) if source != null else Vector2.ZERO
	var fx := spawn_spark(_impact_position(target.pos), dir)
	if fx != null:
		fx.source_id = source_id
		fx.target_id = target.id


## A heal on someone other than the caster gets its own ring at the healed target.
func _on_heal(ev: Dictionary) -> void:
	var source_id := int(ev.get("source", -1))
	var target_id := int(ev.get("target", -1))
	if source_id == target_id:
		return
	var cast: Dictionary = _last_cast.get(source_id, {})
	if cast.is_empty() or str(cast["kind"]) != KIND_CIRCLE or int(cast["tick"]) != int(ev.get("tick", 0)):
		return
	var target := _entity(target_id)
	var shape := shape_params(registry, str(cast["skill_id"]), KIND_CIRCLE)
	if target == null or shape.is_empty():
		return
	var fx := spawn_effect(str(cast["vfx_id"]), _to_px(target.pos), {"radius": shape["radius"] * _tile_px()})
	if fx != null:
		fx.source_id = source_id
		fx.target_id = target_id


## Phase 2 scream impact: one fast expanding ring at the charged origin, as wide as
## the damage circle that just landed.
func _on_transition_impact(ev: Dictionary) -> void:
	var cfg := transition_impact_params(registry)
	var origin_v: Variant = ev.get("origin", null)
	var radius_v: Variant = ev.get("radius", 0.0)
	if cfg.is_empty() or not (origin_v is Vector2) or not (origin_v as Vector2).is_finite():
		return
	if not (radius_v is float or radius_v is int):
		return
	var radius: float = float(radius_v)
	if not is_finite(radius) or radius <= 0.0:
		return
	var fx := VfxEffect.new()
	fx.kind = KIND_CIRCLE
	fx.art = "transition_impact"
	fx.color = cfg["color"]
	fx.accent_color = Color(1.0, 0.95, 0.68, 0.9)
	fx.duration_s = cfg["duration_s"]
	fx.position = _to_px(origin_v as Vector2)
	fx.source_id = int(ev.get("source", -1))
	var style := {}
	for key: String in DEFAULTS.keys():
		style[key] = style_value(registry, key)
	for key in ["ring_start_scale", "ring_width_px", "fill_alpha_ratio"]:
		if cfg.has(key):
			style[key] = cfg[key]
	style["radius"] = radius * _tile_px()
	style["fixed_radius"] = true
	style["pixel_scale"] = _pixel_scale()
	fx.params = style
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(fx)


func _on_dash(ev: Dictionary) -> void:
	var mover := _entity(int(ev.get("entity", -1)))
	var skills: Dictionary = mover.skills if mover != null else {}
	var skill_id := SkillIcons.skill_id_for_slot(registry, DASH_SLOT, skills)
	var from_v: Variant = ev.get("from", null)
	var to_v: Variant = ev.get("to", null)
	if not (from_v is Vector2) or not (to_v is Vector2):
		return
	var vfx_id := vfx_id_for_skill(registry, skill_id)
	var def := vfx_def(registry, vfx_id)
	if def.is_empty() or str(def["kind"]) != KIND_TRAIL:
		return
	var from_px := _to_px(from_v as Vector2)
	var fx := spawn_effect(vfx_id, from_px, {"to": _to_px(to_v as Vector2) - from_px})
	if fx != null:
		fx.source_id = int(ev.get("entity", -1))


## Cast direction (the event carries no aim): nearest living foe of another kind, else
## the caster's locked direction, else down.
func _guess_direction(caster: Entity) -> Vector2:
	var best: Entity = null
	var best_d := INF
	if world != null:
		for e: Entity in world.entities.values():
			if e == null or e.id == caster.id or e.dead or e.kind == caster.kind:
				continue
			var d := caster.pos.distance_squared_to(e.pos)
			if d < best_d and d > 0.0:
				best_d = d
				best = e
	if best != null:
		return (best.pos - caster.pos).normalized()
	if not caster.locked_dir.is_zero_approx():
		return caster.locked_dir.normalized()
	return Vector2.DOWN


## Debug/preview: stops every effect at `ratio` of its life so a screenshot can hold it.
func freeze_at(ratio: float) -> void:
	for fx: VfxEffect in get_effects():
		fx.set_process(false)
		fx.elapsed = fx.duration_s * clampf(ratio, 0.0, 1.0)
		fx.queue_redraw()
