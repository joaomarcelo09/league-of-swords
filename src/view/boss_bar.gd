class_name BossBar
extends Control
## Top-centre HUD bar for the boss: name + HP fill. View-only, reads logic state.
## Visible while a living boss entity (is_boss) is aggroed (target_id != 0).

const DEFAULT_WIDTH: float = 420.0
const DEFAULT_HEIGHT: float = 18.0
const DEFAULT_TOP_MARGIN: float = 16.0
const NAME_HEIGHT: float = 20.0
const NAME_FONT_SIZE: int = 15
const HP_FONT_SIZE: int = 11
const DEFAULT_BG_COLOR := Color(0.1, 0.06, 0.06, 0.88)
const DEFAULT_FILL_COLOR := Color(0.78, 0.16, 0.14, 1.0)
const DEFAULT_BORDER_COLOR := Color(0.05, 0.03, 0.03, 0.95)
const NAME_COLOR := Color(1.0, 0.9, 0.75, 1.0)
const GUARDIAN_FILL_COLOR := Color(0.22, 0.62, 0.78, 1.0)
const GORVAK_FILL_COLOR := Color(0.82, 0.29, 0.14, 1.0)
const VIEWPORT_SIDE_MARGIN: float = 16.0
const BAR_INSET: float = 3.0
const ENEMIES_TABLE: String = "enemies"

var bar_width: float = DEFAULT_WIDTH
var bar_height: float = DEFAULT_HEIGHT
var bg_color: Color = DEFAULT_BG_COLOR
var fill_color: Color = DEFAULT_FILL_COLOR
var border_color: Color = DEFAULT_BORDER_COLOR
var active_fill_color: Color = DEFAULT_FILL_COLOR

var ratio: float = 1.0
var boss_entity_id: int = 0
var name_label: Label = null
var hp_label: Label = null
var phase_label: Label = null
var name_height: float = NAME_HEIGHT


func _init() -> void:
	name = "BossBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label = _make_label("BossName", NAME_FONT_SIZE, NAME_COLOR)
	hp_label = _make_label("BossHP", HP_FONT_SIZE, Color(1.0, 1.0, 1.0, 1.0))
	phase_label = _make_label("BossPhase", HP_FONT_SIZE, NAME_COLOR)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(name_label)
	add_child(hp_label)
	add_child(phase_label)
	_relayout()
	visible = false


func _make_label(p_name: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.name = p_name
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.03, 1.0))
	lbl.add_theme_constant_override("outline_size", 2)
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	return lbl


func _relayout() -> void:
	var font := name_label.get_theme_font("font")
	var text_height := font.get_multiline_string_size(name_label.text, HORIZONTAL_ALIGNMENT_CENTER, maxf(1.0, bar_width - 8.0), NAME_FONT_SIZE, -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_GRAPHEME_BOUND).y
	name_height = maxf(NAME_HEIGHT, ceilf(text_height) + 4.0)
	custom_minimum_size = Vector2(bar_width, name_height + bar_height + NAME_HEIGHT)
	size = custom_minimum_size
	name_label.position = Vector2.ZERO
	name_label.size = Vector2(bar_width, name_height)
	hp_label.position = Vector2(0.0, name_height)
	hp_label.size = Vector2(bar_width, bar_height)
	phase_label.position = Vector2(0.0, name_height + bar_height)
	phase_label.size = Vector2(bar_width, NAME_HEIGHT)
	queue_redraw()


## Centres the bar at the top of a viewport of the given width.
func place_top_center(viewport_width: float) -> void:
	var width := minf(DEFAULT_WIDTH, maxf(0.0, viewport_width - VIEWPORT_SIDE_MARGIN * 2.0))
	if not is_equal_approx(bar_width, width):
		bar_width = width
		_relayout()
	position = Vector2((viewport_width - bar_width) / 2.0, DEFAULT_TOP_MARGIN)


## Applies optional colours from balance.json "view.hud_boss_bar_*" keys.
func apply_registry(registry: DataRegistry) -> void:
	if registry == null:
		return
	var bg: Variant = registry.get_balance("view.hud_boss_bar_bg_color")
	if bg != null:
		bg_color = HUD.parse_color(bg, DEFAULT_BG_COLOR)
	var fill: Variant = registry.get_balance("view.hud_boss_bar_fill_color")
	if fill != null:
		fill_color = HUD.parse_color(fill, DEFAULT_FILL_COLOR)
	active_fill_color = fill_color
	var border: Variant = registry.get_balance("view.hud_boss_bar_border_color")
	if border != null:
		border_color = HUD.parse_color(border, DEFAULT_BORDER_COLOR)
	queue_redraw()


## Shows the bar for the aggroed living boss in world (if any), hides it otherwise.
func update_from_world(world: WorldSim, registry: DataRegistry) -> void:
	var boss: Entity = null
	if world != null:
		boss = find_aggroed_boss(world.entities)
	if boss == null:
		boss_entity_id = 0
		phase_label.text = ""
		visible = false
		return
	boss_entity_id = boss.id
	active_fill_color = fill_color
	if boss.enemy_type_id == "ruin_guardian":
		active_fill_color = GUARDIAN_FILL_COLOR
	elif boss.enemy_type_id == "thornback_warden":
		active_fill_color = GORVAK_FILL_COLOR
	var max_hp := boss.stats.max_hp if boss.stats != null and boss.stats.max_hp > 0.0 else maxf(boss.hp, 1.0)
	var entry: Dictionary = registry.get_entry(ENEMIES_TABLE, boss.enemy_type_id) if registry != null else {}
	phase_label.text = ""
	if entry.get("phase2") is Dictionary:
		phase_label.text = "PHASE II" if EnemyAI.is_phase2(boss, entry) else "PHASE I"
		if boss.state == "scream":
			phase_label.text = "PHASE II • TRANSITION"
	set_boss(boss_display_name(boss, registry), boss.hp, max_hp)
	visible = true


func set_boss(display_name: String, hp: float, max_hp: float) -> void:
	ratio = HUD.hp_fraction(hp, max_hp)
	if name_label.text != display_name:
		name_label.text = display_name
		_relayout()
	hp_label.text = HUD.format_hp_text(hp, max_hp)
	queue_redraw()


func get_boss_name() -> String:
	return name_label.text


func get_ratio() -> float:
	return ratio


## Pure: the living, aggroed boss with the lowest id in an id -> Entity dictionary, or null.
static func find_aggroed_boss(entities: Dictionary) -> Entity:
	var best: Entity = null
	for key: Variant in entities.keys():
		var e: Entity = entities[key]
		if e == null or not e.is_boss or e.dead or e.target_id == 0:
			continue
		if best == null or e.id < best.id:
			best = e
	return best


## Pure: display name from enemies.json "name", falling back to the type id.
static func boss_display_name(boss: Entity, registry: DataRegistry) -> String:
	var type_id := boss.enemy_type_id if not boss.enemy_type_id.is_empty() else boss.kind
	if registry != null and not type_id.is_empty():
		var entry := registry.get_entry(ENEMIES_TABLE, type_id)
		var n := str(entry.get("name", "")).strip_edges()
		if not n.is_empty():
			return n
	return type_id


func _draw() -> void:
	var r := Rect2(0.0, name_height, bar_width, bar_height)
	draw_rect(Rect2(0.0, 0.0, bar_width, name_height), Color(0.04, 0.04, 0.06, 0.8))
	draw_rect(Rect2(0.0, 0.0, bar_width, name_height), border_color, false, 1.0)
	draw_rect(r, bg_color)
	var inner_width := maxf(0.0, bar_width - BAR_INSET * 2.0)
	var fill_w := inner_width * ratio
	if fill_w > 0.0:
		draw_rect(Rect2(BAR_INSET, name_height + BAR_INSET, fill_w, maxf(0.0, bar_height - BAR_INSET * 2.0)), active_fill_color)
	draw_rect(r, border_color, false, 2.0)
	if fill_w > 0.0:
		draw_rect(Rect2(BAR_INSET, name_height + BAR_INSET, fill_w, 1.0), active_fill_color.lightened(0.3))
