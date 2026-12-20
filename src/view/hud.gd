class_name HUD
extends CanvasLayer

const INTERFACE_THEME: Theme = preload("res://assets/ui/interface_theme.tres")

const DEFAULT_HP_BAR_WIDTH: float = 240.0
const DEFAULT_HP_BAR_HEIGHT: float = 22.0
const DEFAULT_HP_BG_COLOR := Color(0.12, 0.12, 0.15, 0.85)
const DEFAULT_HP_FILL_COLOR := Color(0.18, 0.75, 0.32, 1.0)
const DEFAULT_HP_BORDER_COLOR := Color(0.05, 0.05, 0.08, 0.95)
const LOW_HP_COLOR := Color(0.85, 0.18, 0.16, 1.0)
const LOW_HP_THRESHOLD: float = 0.25
const DEFAULT_XP_FILL_COLOR := Color(0.25, 0.48, 0.85, 1.0)

const DEFAULT_SLOT_SIZE: float = 48.0
const DEFAULT_SLOT_GAP: float = 8.0
const DEFAULT_SLOT_BG_COLOR := Color(0.12, 0.14, 0.18, 0.9)
const DEFAULT_SLOT_BORDER_COLOR := Color(0.28, 0.35, 0.45, 0.95)
const DEFAULT_SWEEP_COLOR := Color(0.05, 0.05, 0.08, 0.55)
const DEFAULT_SLOT_ICON_INSET: float = 8.0
const DEFAULT_SLOT_ICON_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const DEFAULT_SLOT_FALLBACK_FONT_SIZE: int = 22
const DEFAULT_CAST_FAIL_FLASH_COLOR := Color(1.0, 0.15, 0.15, 0.4)
const DEFAULT_CAST_FAIL_LABEL_COLOR := Color(1.0, 0.45, 0.4, 1.0)
const DEFAULT_CAST_FAIL_LABEL_FONT_SIZE: int = 11
const DEFAULT_CAST_FAIL_LABEL_OFFSET_Y: float = 16.0
## Slot that dash_failed events (no slot field) light up.
const DASH_SLOT_KEY: String = "E"

const DEFAULT_INVENTORY_WIDTH: float = 340.0
const DEFAULT_INVENTORY_HEIGHT: float = 560.0
const DEFAULT_PICKUP_RADIUS: float = 1.2
const DEFAULT_CLICK_RADIUS: float = 24.0

## Transient travel message shown when a locked gate/door blocks the player.
const DEFAULT_TRAVEL_MESSAGE_DURATION_S: float = 2.5
const DEFAULT_TRAVEL_MESSAGE_FONT_SIZE: int = 20
const DEFAULT_TRAVEL_MESSAGE_COLOR := Color(1.0, 0.82, 0.4, 1.0)

const EQUIPPED_MARKER: String = "[E]"


# --- Inner Classes for HUD Components ---

class HPBarComponent extends Control:
	var bar_width: float = DEFAULT_HP_BAR_WIDTH
	var bar_height: float = DEFAULT_HP_BAR_HEIGHT
	var bg_color: Color = DEFAULT_HP_BG_COLOR
	var fill_color: Color = DEFAULT_HP_FILL_COLOR
	var border_color: Color = DEFAULT_HP_BORDER_COLOR
	var ratio: float = 1.0
	var health_display: bool = false
	var label: Label = null

	func _init() -> void:
		custom_minimum_size = Vector2(bar_width, bar_height)
		size = custom_minimum_size

		label = Label.new()
		label.name = "HPLabel"
		label.position = Vector2.ZERO
		label.size = custom_minimum_size
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.theme = INTERFACE_THEME
		label.theme_type_variation = &"HUDExperienceLabel"
		add_child(label)

	func update_dimensions(p_w: float, p_h: float) -> void:
		bar_width = p_w
		bar_height = p_h
		custom_minimum_size = Vector2(bar_width, bar_height)
		size = custom_minimum_size
		if label != null:
			label.size = custom_minimum_size
		queue_redraw()

	func set_hp(current_hp: float, max_hp: float) -> void:
		ratio = HUD.hp_fraction(current_hp, max_hp)
		var text := HUD.format_hp_text(current_hp, max_hp)
		if label != null:
			label.text = text
			HUD.fit_label_text(label, INTERFACE_THEME.get_font_size("font_size", "HUDHealthLabel" if health_display else "HUDExperienceLabel"), bar_width - 8.0)
		queue_redraw()

	func frame_style() -> StyleBoxFlat:
		var type := "HUDHealth" if health_display else "HUDExperience"
		var style := INTERFACE_THEME.get_stylebox("frame", type).duplicate() as StyleBoxFlat
		if bg_color != DEFAULT_HP_BG_COLOR:
			style.bg_color = bg_color
		if border_color != DEFAULT_HP_BORDER_COLOR:
			style.border_color = border_color
		return style

	func fill_rect() -> Rect2:
		var style := frame_style()
		var left := float(style.border_width_left)
		var top := float(style.border_width_top)
		var width := maxf(0.0, bar_width - left - float(style.border_width_right))
		var height := maxf(0.0, bar_height - top - float(style.border_width_bottom))
		return Rect2(left, top, width * ratio, height)

	func _draw() -> void:
		var r := Rect2(0.0, 0.0, bar_width, bar_height)
		draw_style_box(frame_style(), r)
		var fill := fill_rect()
		if fill.size.x > 0.0 and fill.size.y > 0.0:
			var color := LOW_HP_COLOR if is_low_health() else fill_color
			draw_rect(fill, color)
		if is_low_health():
			var center_y := bar_height * 0.5
			var points := PackedVector2Array([Vector2(bar_width - 20.0, center_y + 6.0), Vector2(bar_width - 14.0, center_y - 6.0), Vector2(bar_width - 8.0, center_y + 6.0)])
			draw_colored_polygon(points, Color.WHITE)
			draw_line(Vector2(bar_width - 14.0, center_y - 2.0), Vector2(bar_width - 14.0, center_y + 3.0), Color.BLACK, 2.0)

	func is_low_health() -> bool:
		return health_display and ratio <= LOW_HP_THRESHOLD


class SkillSlotComponent extends Control:
	var slot_key: String = ""
	var slot_size: float = DEFAULT_SLOT_SIZE
	var bg_color: Color = DEFAULT_SLOT_BG_COLOR
	var border_color: Color = DEFAULT_SLOT_BORDER_COLOR
	var sweep_color: Color = DEFAULT_SWEEP_COLOR
	var icon_inset: float = DEFAULT_SLOT_ICON_INSET
	var icon_texture: Texture2D = null
	var icon_color: Color = DEFAULT_SLOT_ICON_COLOR
	var fallback_letter: String = ""
	var fallback_font_size: int = DEFAULT_SLOT_FALLBACK_FONT_SIZE
	var cd_fraction: float = 0.0
	var remaining_s: float = 0.0
	var key_label: Label = null
	var cd_label: Label = null
	# Cast-failed feedback: red flash over the slot plus a short reason label above it.
	var fail_flash_duration: float = 0.0
	var fail_label_duration: float = 0.0
	var fail_flash_color: Color = DEFAULT_CAST_FAIL_FLASH_COLOR
	var fail_label_color: Color = DEFAULT_CAST_FAIL_LABEL_COLOR
	var fail_elapsed: float = 0.0
	var fail_active: bool = false
	var fail_flash: float = 0.0
	var fail_label: Label = null

	func _init(p_slot_key: String, p_size: float = DEFAULT_SLOT_SIZE) -> void:
		slot_key = p_slot_key
		slot_size = p_size
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		custom_minimum_size = Vector2(slot_size, slot_size)
		size = custom_minimum_size

		key_label = Label.new()
		key_label.name = "KeyLabel"
		key_label.text = slot_key
		key_label.position = Vector2(4.0, 2.0)
		key_label.size = Vector2(slot_size - 8.0, 16.0)
		key_label.theme = INTERFACE_THEME
		key_label.theme_type_variation = &"HUDKeyLabel"
		add_child(key_label)

		cd_label = Label.new()
		cd_label.name = "CDLabel"
		cd_label.text = ""
		cd_label.position = Vector2(0.0, (slot_size - 20.0) / 2.0)
		cd_label.size = Vector2(slot_size, 20.0)
		cd_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cd_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cd_label.theme = INTERFACE_THEME
		cd_label.theme_type_variation = &"HUDCooldownLabel"
		cd_label.visible = false
		add_child(cd_label)

		fail_label = Label.new()
		fail_label.name = "FailLabel"
		fail_label.text = ""
		fail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fail_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fail_label.theme = INTERFACE_THEME
		fail_label.theme_type_variation = &"HUDFailLabel"
		fail_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		fail_label.add_theme_constant_override("outline_size", 4)
		fail_label.visible = false
		add_child(fail_label)
		configure_fail({})
		set_process(false)

	func update_size(p_size: float) -> void:
		slot_size = p_size
		custom_minimum_size = Vector2(slot_size, slot_size)
		size = custom_minimum_size
		if key_label != null:
			key_label.size = Vector2(slot_size - 8.0, 16.0)
		if cd_label != null:
			_layout_cooldown()
		queue_redraw()

	func set_cooldown(fraction: float, p_remaining_s: float) -> void:
		remaining_s = maxf(0.0, p_remaining_s)
		cd_fraction = clampf(fraction, 0.0, 1.0) if remaining_s > 0.0 else 0.0
		var text := HUD.cooldown_remaining_text(remaining_s)
		if cd_label != null:
			cd_label.text = text
			var available_width := slot_size - 4.0
			if icon_texture == null and not fallback_letter.is_empty():
				available_width = slot_size - float(cd_label.get_theme_constant("outline_size") * 2)
			HUD.fit_label_text(cd_label, INTERFACE_THEME.get_font_size("font_size", "HUDCooldownLabel"), available_width)
			cd_label.visible = not text.is_empty()
			_layout_cooldown()
		queue_redraw()

	## Applies a HUD.cast_fail_config() dictionary; {} switches the feedback off.
	func configure_fail(config: Dictionary) -> void:
		fail_flash_duration = float(config.get("flash_duration_s", 0.0))
		fail_label_duration = float(config.get("label_duration_s", 0.0))
		fail_flash_color = config.get("flash_color", DEFAULT_CAST_FAIL_FLASH_COLOR)
		fail_label_color = config.get("label_color", DEFAULT_CAST_FAIL_LABEL_COLOR)
		var font_size: int = int(config.get("label_font_size", DEFAULT_CAST_FAIL_LABEL_FONT_SIZE))
		var offset_y: float = float(config.get("label_offset_y", DEFAULT_CAST_FAIL_LABEL_OFFSET_Y))
		if fail_label != null:
			fail_label.add_theme_font_size_override("font_size", font_size)
			var height := maxf(offset_y, fail_label.get_theme_font("font").get_height(font_size) + fail_label.get_theme_stylebox("normal").get_minimum_size().y + 8.0)
			var row := 1 if slot_key in ["W", "E"] else 0
			fail_label.position = Vector2(-slot_size * 0.5, -height * float(row + 1))
			fail_label.size = Vector2(slot_size * 2.0, height)
		if fail_flash_duration <= 0.0 and fail_label_duration <= 0.0:
			fail_active = false
			_refresh_fail()
			set_process(false)

	## Starts (or restarts) the fail flash and shows `reason_text` ("" = flash only).
	func show_fail(reason_text: String) -> void:
		if fail_flash_duration <= 0.0 and fail_label_duration <= 0.0:
			return
		fail_elapsed = 0.0
		fail_active = true
		if fail_label != null:
			fail_label.text = reason_text if fail_label_duration > 0.0 else ""
		_refresh_fail()
		set_process(true)

	## Advances the fail feedback by `dt` seconds; returns whether it is still running.
	func advance_fail(dt: float) -> bool:
		if not fail_active:
			return false
		fail_elapsed += maxf(0.0, dt)
		if fail_elapsed >= maxf(fail_flash_duration, fail_label_duration):
			fail_active = false
		_refresh_fail()
		return fail_active

	func is_fail_label_visible() -> bool:
		return fail_label != null and fail_label.visible

	func _refresh_fail() -> void:
		fail_flash = HUD.fail_flash_strength(fail_elapsed, fail_flash_duration) if fail_active else 0.0
		if fail_label != null:
			var label_alpha := HUD.fail_flash_strength(fail_elapsed, fail_label_duration) if fail_active else 0.0
			fail_label.visible = label_alpha > 0.0 and not fail_label.text.is_empty()
			if not fail_label.visible:
				fail_label.text = ""
			var c := fail_label_color
			fail_label.add_theme_color_override("font_color", c)
			fail_label.modulate.a = label_alpha
		queue_redraw()

	func _process(delta: float) -> void:
		if not advance_fail(delta):
			set_process(false)

	## Sets the skill icon (null = draw `letter` in `color` instead) and its tint colour.
	func set_icon(texture: Texture2D, color: Color, letter: String) -> void:
		icon_texture = texture
		icon_color = color
		fallback_letter = letter
		_layout_cooldown()
		queue_redraw()

	func _layout_cooldown() -> void:
		if cd_label == null:
			return
		if icon_texture == null and not fallback_letter.is_empty() and cd_label.visible:
			var font := cd_label.get_theme_font("font")
			var font_size := cd_label.get_theme_font_size("font_size")
			var outline := cd_label.get_theme_constant("outline_size")
			var height := font.get_height(font_size) + float(outline * 2)
			cd_label.position = Vector2(0.0, slot_size - height)
			cd_label.size = Vector2(slot_size, height)
		else:
			cd_label.position = Vector2(0.0, (slot_size - 20.0) / 2.0)
			cd_label.size = Vector2(slot_size, 20.0)

	func fallback_draw_font_size() -> int:
		var font_size := fallback_font_size
		var font := ThemeDB.fallback_font
		if font != null and cd_label != null and cd_label.visible:
			while font_size > 1 and font.get_height(font_size) + 4.0 > cd_label.position.y:
				font_size -= 1
		return font_size

	func fallback_baseline() -> Vector2:
		var font := ThemeDB.fallback_font
		var font_size := fallback_draw_font_size()
		var text_size := font.get_string_size(fallback_letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
		var height := slot_size
		if cd_label != null and cd_label.visible:
			height = cd_label.position.y
		return Vector2((slot_size - text_size.x) * 0.5, (height - text_size.y) * 0.5 + font.get_ascent(font_size))

	func has_icon_texture() -> bool:
		return icon_texture != null

	func icon_rect() -> Rect2:
		var inset := clampf(icon_inset, 0.0, slot_size * 0.5)
		return Rect2(inset, inset, slot_size - inset * 2.0, slot_size - inset * 2.0)

	func current_border_color() -> Color:
		var color := (INTERFACE_THEME.get_stylebox("frame", "HUDSlot") as StyleBoxFlat).border_color
		if border_color != DEFAULT_SLOT_BORDER_COLOR:
			color = border_color
		if remaining_s > 0.0:
			return color
		return color.lerp(Color(0.65, 0.8, 0.72, 1.0), 0.45)

	func _draw() -> void:
		var r := Rect2(0.0, 0.0, slot_size, slot_size)
		var style := INTERFACE_THEME.get_stylebox("frame", "HUDSlot").duplicate() as StyleBoxFlat
		if bg_color != DEFAULT_SLOT_BG_COLOR:
			style.bg_color = bg_color
		style.border_color = current_border_color()
		draw_style_box(style, r)
		if icon_texture != null:
			draw_texture_rect(icon_texture, icon_rect(), false, icon_color)
		elif not fallback_letter.is_empty():
			var font := ThemeDB.fallback_font
			if font != null:
				var font_size := fallback_draw_font_size()
				var baseline := fallback_baseline()
				draw_string_outline(font, baseline, fallback_letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 2, Color(0.03, 0.04, 0.06, 1.0))
				draw_string(font, baseline, fallback_letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, icon_color.lerp(Color.WHITE, 0.35))
		if cd_fraction > 0.0:
			var sweep_h := slot_size * cd_fraction
			var sweep_r := Rect2(0.0, 0.0, slot_size, sweep_h)
			draw_rect(sweep_r, sweep_color)
		if fail_flash > 0.0:
			var fc := fail_flash_color
			draw_rect(r, Color(fc.r, fc.g, fc.b, fc.a * fail_flash))
			style.border_color = Color(fc.r, fc.g, fc.b, fail_flash)
		style.draw_center = false
		draw_style_box(style, r)


# --- HUD Member Variables ---

var field_tonic_use: Callable

var session: GameSession = null
var world: WorldSim = null
var player: Entity = null
var inventory: Inventory = null
var item_db: ItemDB = null
var registry: DataRegistry = null
var entities_root: Node2D = null
var zone_view: ZoneView = null

var loot_pickup_radius: float = DEFAULT_PICKUP_RADIUS
var loot_click_radius: float = DEFAULT_CLICK_RADIUS
var loot_markers: Dictionary = {} # uid -> LootDropView

# UI Containers
var root_control: Control = null
var bottom_hud: VBoxContainer = null
var hp_bar_comp: HPBarComponent = null
var xp_bar_comp: HPBarComponent = null
var slots_container: HBoxContainer = null
var slot_components: Dictionary = {} # "Q", "W", "R", "E" -> SkillSlotComponent
var cast_fail_labels: Dictionary = {} # reason -> short text (view.hud_cast_fail.labels)

var inventory_panel: PanelContainer = null
var inventory_items_vbox: VBoxContainer = null
var inventory_empty_label: Label = null
var inventory_comparison: Label = null
var inventory_stats: Label = null
var inventory_feedback: Label = null
var selected_inventory_uid: int = 0

var boss_bar: BossBar = null
var floor_cleared_panel: FloorClearedPanel = null
var route_notes_panel: RouteNotesPanel = null
var safety_notice_panel: SafetyNoticePanel = null
var merchant_panel: MerchantPanel = null
var travel_message_label: Label = null
var travel_message_time_left: float = 0.0
var acquisition_label: Label = null
var acquisition_time_left: float = 0.0


# --- Lifecycle & Setup ---

func _ready() -> void:
	layer = 10
	_ensure_ui_tree()


func setup(
	p_session: GameSession,
	p_world: WorldSim = null,
	p_player: Entity = null,
	p_inventory: Inventory = null,
	p_item_db: ItemDB = null,
	p_registry: DataRegistry = null,
	p_entities_root: Node2D = null,
	p_zone_view: ZoneView = null
) -> void:
	session = p_session
	world = p_world if p_world != null else (p_session.world if p_session != null else null)
	player = p_player if p_player != null else (p_session.player if p_session != null else null)
	if inventory != null and inventory.changed.is_connected(refresh_inventory):
		inventory.changed.disconnect(refresh_inventory)
	inventory = p_inventory if p_inventory != null else (p_session.inventory if p_session != null else null)
	if inventory != null:
		inventory.changed.connect(refresh_inventory)
	item_db = p_item_db if p_item_db != null else (p_session.item_db if p_session != null else null)
	registry = p_registry if p_registry != null else (p_session.registry if p_session != null else null)
	entities_root = p_entities_root
	zone_view = p_zone_view

	_apply_registry_balance()
	_ensure_ui_tree()
	route_notes_panel.close()
	safety_notice_panel.close()
	boss_bar.apply_registry(registry)
	refresh_skill_icons()
	apply_cast_fail_config()
	refresh_inventory()
	update_view()


func _apply_registry_balance() -> void:
	if registry == null:
		return

	var radius_val: Variant = registry.get_balance("view.loot_pickup_radius")
	if radius_val != null and float(radius_val) > 0.0:
		loot_pickup_radius = float(radius_val)


func _ensure_ui_tree() -> void:
	if root_control != null:
		return

	root_control = Control.new()
	root_control.name = "HUDControl"
	root_control.theme = INTERFACE_THEME
	root_control.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_control)

	_build_bottom_hud()
	_build_inventory_panel()
	_build_boss_bar()
	_build_floor_cleared_panel()
	_build_merchant_panel()
	route_notes_panel = RouteNotesPanel.new()
	route_notes_panel.position = (_viewport_size() - route_notes_panel.custom_minimum_size) / 2.0
	root_control.add_child(route_notes_panel)
	safety_notice_panel = SafetyNoticePanel.new()
	safety_notice_panel.position = (_viewport_size() - safety_notice_panel.custom_minimum_size) / 2.0
	root_control.add_child(safety_notice_panel)
	_build_travel_message()
	_build_acquisition_message()


func _build_bottom_hud() -> void:
	bottom_hud = VBoxContainer.new()
	bottom_hud.name = "BottomHUD"
	bottom_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_hud.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_hud.add_theme_constant_override("separation", 6)

	var hp_w := DEFAULT_HP_BAR_WIDTH
	var hp_h := DEFAULT_HP_BAR_HEIGHT
	var slot_sz := DEFAULT_SLOT_SIZE
	var slot_g := DEFAULT_SLOT_GAP

	if registry != null:
		var w_val: Variant = registry.get_balance("view.hud_hp_bar_width")
		if w_val != null and float(w_val) > 0.0:
			hp_w = float(w_val)
		var h_val: Variant = registry.get_balance("view.hud_hp_bar_height")
		if h_val != null and float(h_val) > 0.0:
			hp_h = float(h_val)
		var sz_val: Variant = registry.get_balance("view.hud_slot_size")
		if sz_val != null and float(sz_val) > 0.0:
			slot_sz = float(sz_val)
		var g_val: Variant = registry.get_balance("view.hud_slot_gap")
		if g_val != null and float(g_val) >= 0.0:
			slot_g = float(g_val)

	hp_bar_comp = HPBarComponent.new()
	hp_bar_comp.name = "HPBar"
	hp_bar_comp.health_display = true
	hp_bar_comp.label.theme_type_variation = &"HUDHealthLabel"
	hp_bar_comp.update_dimensions(hp_w, hp_h)
	if registry != null:
		var bg_val: Variant = registry.get_balance("view.hud_hp_bar_bg_color")
		if bg_val != null:
			hp_bar_comp.bg_color = parse_color(bg_val, DEFAULT_HP_BG_COLOR)
		var fill_val: Variant = registry.get_balance("view.hud_hp_bar_fill_color")
		if fill_val != null:
			hp_bar_comp.fill_color = parse_color(fill_val, DEFAULT_HP_FILL_COLOR)
		var border_val: Variant = registry.get_balance("view.hud_hp_bar_border_color")
		if border_val != null:
			hp_bar_comp.border_color = parse_color(border_val, DEFAULT_HP_BORDER_COLOR)

	var hp_bar_container := CenterContainer.new()
	hp_bar_container.name = "HPCenter"
	hp_bar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bar_container.add_child(hp_bar_comp)
	bottom_hud.add_child(hp_bar_container)

	xp_bar_comp = HPBarComponent.new()
	xp_bar_comp.name = "XPBar"
	xp_bar_comp.update_dimensions(hp_w, hp_h)
	xp_bar_comp.fill_color = DEFAULT_XP_FILL_COLOR
	xp_bar_comp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	xp_bar_comp.label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var xp_bar_container := CenterContainer.new()
	xp_bar_container.name = "XPCenter"
	xp_bar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	xp_bar_container.add_child(xp_bar_comp)
	bottom_hud.add_child(xp_bar_container)

	slots_container = HBoxContainer.new()
	slots_container.name = "SkillSlots"
	slots_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slots_container.alignment = BoxContainer.ALIGNMENT_CENTER
	slots_container.add_theme_constant_override("separation", int(slot_g))

	var slot_keys := ["Q", "W", "R", "E"]
	for k: String in slot_keys:
		var slot_comp := SkillSlotComponent.new(k, slot_sz)
		slot_comp.name = "Slot_" + k
		if registry != null:
			var sbg_val: Variant = registry.get_balance("view.hud_slot_bg_color")
			if sbg_val != null:
				slot_comp.bg_color = parse_color(sbg_val, DEFAULT_SLOT_BG_COLOR)
			var sbord_val: Variant = registry.get_balance("view.hud_slot_border_color")
			if sbord_val != null:
				slot_comp.border_color = parse_color(sbord_val, DEFAULT_SLOT_BORDER_COLOR)
			var swp_val: Variant = registry.get_balance("view.hud_cooldown_sweep_color")
			if swp_val != null:
				slot_comp.sweep_color = parse_color(swp_val, DEFAULT_SWEEP_COLOR)
		slots_container.add_child(slot_comp)
		slot_components[k] = slot_comp

	bottom_hud.add_child(slots_container)

	var total_w := maxf(hp_w, float(slot_keys.size()) * slot_sz + float(slot_keys.size() - 1) * slot_g)
	var total_h := hp_h * 2.0 + 12.0 + slot_sz
	root_control.add_child(bottom_hud)
	bottom_hud.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_hud.offset_left = -total_w / 2.0
	bottom_hud.offset_right = total_w / 2.0
	bottom_hud.offset_top = -total_h - 16.0
	bottom_hud.offset_bottom = -16.0


func _build_inventory_panel() -> void:
	var inv_w := DEFAULT_INVENTORY_WIDTH
	var inv_h := DEFAULT_INVENTORY_HEIGHT
	if registry != null:
		var w_val: Variant = registry.get_balance("view.hud_inventory_width")
		if w_val != null and float(w_val) > 0.0:
			inv_w = maxf(inv_w, float(w_val))
		var h_val: Variant = registry.get_balance("view.hud_inventory_height")
		if h_val != null and float(h_val) > 0.0:
			inv_h = maxf(inv_h, float(h_val))

	var vp_size := _viewport_size()
	inv_w = minf(inv_w, maxf(1.0, vp_size.x - 40.0))
	inv_h = minf(inv_h, maxf(1.0, vp_size.y - 100.0))
	inventory_panel = PanelContainer.new()
	inventory_panel.name = "InventoryPanel"
	inventory_panel.add_to_group("world_input_blocker")
	inventory_panel.custom_minimum_size = Vector2(inv_w, inv_h)
	inventory_panel.size = Vector2(inv_w, inv_h)
	inventory_panel.position = Vector2(vp_size.x - inv_w - 20.0, 80.0)

	var vbox := VBoxContainer.new()
	vbox.name = "MainVBox"
	vbox.add_theme_constant_override("separation", 6)
	inventory_panel.add_child(vbox)

	# Header HBox
	var header := HBoxContainer.new()
	header.name = "Header"

	var title_lbl := Label.new()
	title_lbl.name = "TitleLabel"
	title_lbl.text = "INVENTORY (I)"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.48, 1.0))
	header.add_child(title_lbl)

	var close_btn := Button.new()
	close_btn.name = "CloseButton"
	close_btn.text = "X"
	close_btn.custom_minimum_size = Vector2(24.0, 24.0)
	close_btn.pressed.connect(close_inventory)
	header.add_child(close_btn)
	vbox.add_child(header)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	inventory_stats = Label.new()
	inventory_stats.name = "EffectiveStats"
	inventory_stats.add_theme_font_size_override("font_size", 11)
	inventory_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(inventory_stats)

	# Scroll area for items
	var scroll := ScrollContainer.new()
	scroll.name = "ItemScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	inventory_items_vbox = VBoxContainer.new()
	inventory_items_vbox.name = "ItemList"
	inventory_items_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inventory_items_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(inventory_items_vbox)
	vbox.add_child(scroll)

	inventory_comparison = Label.new()
	inventory_comparison.name = "EquipmentComparison"
	inventory_comparison.add_theme_font_size_override("font_size", 11)
	inventory_comparison.add_theme_color_override("font_color", Color(0.93, 0.81, 0.56, 1.0))
	inventory_comparison.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(inventory_comparison)

	var feedback_panel := PanelContainer.new()
	feedback_panel.name = "FeedbackPanel"
	feedback_panel.theme_type_variation = &"ErrorPanel"
	feedback_panel.visible = false
	vbox.add_child(feedback_panel)

	inventory_feedback = Label.new()
	inventory_feedback.name = "ItemFeedback"
	inventory_feedback.add_theme_font_size_override("font_size", 11)
	inventory_feedback.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4, 1.0))
	inventory_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback_panel.add_child(inventory_feedback)

	inventory_empty_label = Label.new()
	inventory_empty_label.name = "EmptyLabel"
	inventory_empty_label.text = "(empty)"
	inventory_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inventory_empty_label.add_theme_font_size_override("font_size", 11)
	inventory_empty_label.add_theme_color_override("font_color", Color(0.6, 0.65, 0.7, 0.8))
	inventory_items_vbox.add_child(inventory_empty_label)

	inventory_panel.visible = false
	root_control.add_child(inventory_panel)


func _viewport_size() -> Vector2:
	var vp_size := Vector2(1280.0, 720.0)
	if get_viewport() != null:
		var vp_rect := get_viewport().get_visible_rect()
		if vp_rect.size.x > 0.0:
			vp_size = vp_rect.size
	return vp_size


func _build_boss_bar() -> void:
	boss_bar = BossBar.new()
	boss_bar.apply_registry(registry)
	boss_bar.place_top_center(_viewport_size().x)
	root_control.add_child(boss_bar)


func _build_floor_cleared_panel() -> void:
	floor_cleared_panel = FloorClearedPanel.new()
	floor_cleared_panel.place_center(_viewport_size())
	root_control.add_child(floor_cleared_panel)


func _build_merchant_panel() -> void:
	merchant_panel = MerchantPanel.new()
	merchant_panel.place_center(_viewport_size())
	merchant_panel.item_taken.connect(func(_uid: int) -> void: refresh_inventory())
	merchant_panel.items_acquired.connect(show_items_acquired)
	root_control.add_child(merchant_panel)
	merchant_panel.visibility_changed.connect(_layout_messages)


## Short centered message above the bottom HUD (locked gates/doors).
func _build_travel_message() -> void:
	travel_message_label = _make_message_label("TravelMessage")


## Shows `text` centered for a few seconds, replacing any previous message.
func show_travel_message(text: String) -> void:
	if travel_message_label == null or text.is_empty():
		return
	travel_message_label.text = text
	travel_message_label.visible = true
	travel_message_time_left = DEFAULT_TRAVEL_MESSAGE_DURATION_S
	_layout_messages()


func _build_acquisition_message() -> void:
	acquisition_label = _make_message_label("AcquisitionMessage")


func _make_message_label(label_name: String) -> Label:
	var label := Label.new()
	label.name = label_name
	label.visible = false
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.theme_type_variation = &"HUDMessage"
	label.add_theme_font_size_override("font_size", DEFAULT_TRAVEL_MESSAGE_FONT_SIZE)
	label.add_theme_color_override("font_color", DEFAULT_TRAVEL_MESSAGE_COLOR)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("outline_size", 2)
	root_control.add_child(label)
	return label


func _layout_messages() -> void:
	var vp := _viewport_size()
	var width := minf(720.0, vp.x - 32.0)
	var left := (vp.x - width) * 0.5
	var bottom := vp.y * 0.5 - 55.0
	if merchant_panel != null and merchant_panel.is_shown():
		width = maxf(1.0, merchant_panel.position.x - 32.0)
		left = 16.0
		bottom = vp.y - 16.0
	var labels: Array[Label] = []
	for label: Label in [acquisition_label, travel_message_label]:
		if label == null or not label.visible:
			continue
		labels.append(label)
	var font_size := DEFAULT_TRAVEL_MESSAGE_FONT_SIZE
	var heights: Array[float] = []
	while true:
		heights.clear()
		var total_height := maxf(0.0, float(labels.size() - 1) * 5.0)
		for label: Label in labels:
			var height := _message_height(label, width, font_size)
			heights.append(height)
			total_height += height
		if total_height <= bottom - 16.0:
			break
		if merchant_panel == null or not merchant_panel.is_shown():
			bottom = vp.y - 150.0
			if total_height <= bottom - 16.0:
				break
		if font_size <= 1:
			break
		font_size -= 1
	for i in range(labels.size()):
		var label := labels[i]
		label.add_theme_font_size_override("font_size", font_size)
		label.size = Vector2(width, heights[i])
		label.position = Vector2(left, bottom - heights[i])
		bottom = label.position.y - 5.0


func _message_height(label: Label, width: float, font_size: int) -> float:
	var style := label.get_theme_stylebox("normal")
	var margins := style.get_minimum_size()
	var font := label.get_theme_font("font")
	var text_size := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, maxf(1.0, width - margins.x), font_size)
	return maxf(30.0, text_size.y + margins.y + float(label.get_theme_constant("outline_size") * 2))


func show_items_acquired(def_ids: Array[String]) -> void:
	if acquisition_label == null or def_ids.is_empty():
		return
	var counts: Dictionary = {}
	for def_id: String in def_ids:
		counts[def_id] = int(counts.get(def_id, 0)) + 1
	var entries: Array[String] = []
	for def_id: String in counts:
		var item_name := def_id
		if item_db != null and item_db.has_item(def_id):
			item_name = str(item_db.get_item(def_id).get("name", def_id))
		entries.append("%s x%d" % [item_name, counts[def_id]])
	acquisition_label.text = "Acquired: " + ", ".join(entries)
	acquisition_label.visible = true
	acquisition_time_left = DEFAULT_TRAVEL_MESSAGE_DURATION_S
	_layout_messages()


func get_travel_message_label() -> Label:
	return travel_message_label


## Resolves each slot's icon (data/skills.json icon id -> data/icons.json) and hands it to
## the slot; missing art falls back to a coloured letter.
func refresh_skill_icons() -> void:
	if slot_components.is_empty():
		return
	var inset := DEFAULT_SLOT_ICON_INSET
	var default_color := DEFAULT_SLOT_ICON_COLOR
	var font_size := DEFAULT_SLOT_FALLBACK_FONT_SIZE
	if registry != null:
		var inset_val: Variant = registry.get_balance("view.hud_slot_icon_inset")
		if inset_val != null and float(inset_val) >= 0.0:
			inset = float(inset_val)
		var color_val: Variant = registry.get_balance("view.hud_slot_icon_default_color")
		if color_val != null:
			default_color = parse_color(color_val, DEFAULT_SLOT_ICON_COLOR)
		var fs_val: Variant = registry.get_balance("view.hud_slot_fallback_font_size")
		if fs_val != null and int(fs_val) > 0:
			font_size = int(fs_val)
	var player_skills: Dictionary = player.skills if player != null else {}
	for slot_key: String in slot_components.keys():
		var comp: SkillSlotComponent = slot_components[slot_key]
		if comp == null:
			continue
		var info := SkillIcons.resolve_slot(registry, slot_key, player_skills, default_color)
		comp.icon_inset = inset
		comp.fallback_font_size = font_size
		comp.set_icon(info["texture"], info["color"], str(info["letter"]))


## Reads view.hud_cast_fail into every slot; missing config switches the feedback off.
func apply_cast_fail_config() -> void:
	var config := cast_fail_config(registry.get_balance("view.hud_cast_fail") if registry != null else null)
	cast_fail_labels = config.get("labels", {})
	for comp: SkillSlotComponent in slot_components.values():
		if comp != null:
			comp.configure_fail(config)


# --- Input Handling ---

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory") or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_I):
		toggle_inventory()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var mouse_pos: Vector2 = Vector2.ZERO
		if zone_view != null and zone_view.is_inside_tree():
			mouse_pos = zone_view.get_local_mouse_position()
		elif entities_root != null and entities_root.is_inside_tree():
			mouse_pos = entities_root.get_local_mouse_position()

		if _try_pickup_at_world_pos(mouse_pos):
			get_viewport().set_input_as_handled()
			return


func _try_pickup_at_world_pos(world_pos: Vector2) -> bool:
	if loot_markers.is_empty():
		return false

	var best_uid := -1
	var best_dist := loot_click_radius
	for uid_val: Variant in loot_markers.keys():
		var uid: int = int(uid_val)
		var marker: LootDropView = loot_markers[uid]
		if marker != null and is_instance_valid(marker):
			var d := marker.position.distance_to(world_pos)
			if d <= best_dist:
				best_dist = d
				best_uid = uid

	if best_uid != -1:
		return pickup_loot_item(best_uid)
	return false


# --- Process & View Updates ---

func _process(delta: float) -> void:
	_advance_travel_message(delta)
	_advance_acquisition_message(delta)
	update_view()


func _advance_travel_message(delta: float) -> void:
	if travel_message_time_left <= 0.0:
		return
	travel_message_time_left -= maxf(delta, 0.0)
	if travel_message_time_left <= 0.0 and travel_message_label != null:
		travel_message_label.visible = false
		_layout_messages()


func _advance_acquisition_message(delta: float) -> void:
	if acquisition_time_left <= 0.0:
		return
	acquisition_time_left -= maxf(delta, 0.0)
	if acquisition_time_left <= 0.0 and acquisition_label != null:
		acquisition_label.visible = false
		_layout_messages()


func update_view() -> void:
	if is_inventory_open():
		_update_inventory_stats()
		_update_inventory_comparison()
	_update_hp_bar()
	_update_xp_bar()
	_update_skill_slots()
	_update_boss_bar()
	_check_loot_proximity()
	_check_merchant_range()


## Closes the merchant panel once the player walks out of range or dies.
func _check_merchant_range() -> void:
	if merchant_panel == null or not merchant_panel.is_shown():
		return
	if world == null or player == null or not world.npc_in_range(player.id, merchant_panel.merchant_id):
		merchant_panel.close()


func _update_boss_bar() -> void:
	if boss_bar != null:
		boss_bar.place_top_center(_viewport_size().x)
		boss_bar.update_from_world(world, registry)


func _update_hp_bar() -> void:
	if hp_bar_comp == null:
		return

	var current_hp: float = 0.0
	var max_hp: float = 100.0

	if player != null:
		current_hp = player.hp
		var stats := world.effective_stats(player) if world != null else player.stats
		if stats != null and stats.max_hp > 0.0:
			max_hp = stats.max_hp
		elif registry != null:
			var val: Variant = registry.get_balance("player.max_hp")
			if val != null and float(val) > 0.0:
				max_hp = float(val)
	elif registry != null:
		var val: Variant = registry.get_balance("player.max_hp")
		if val != null and float(val) > 0.0:
			max_hp = float(val)
			current_hp = max_hp

	hp_bar_comp.set_hp(current_hp, max_hp)


func _update_xp_bar() -> void:
	if xp_bar_comp == null:
		return
	if player == null or registry == null:
		xp_bar_comp.visible = false
		return
	var threshold := WorldSim.xp_threshold(registry.get_balance("progression"), player.level)
	if threshold <= 0:
		xp_bar_comp.visible = false
		return
	xp_bar_comp.visible = true
	xp_bar_comp.set_hp(float(player.xp), float(threshold))
	xp_bar_comp.label.text = "Lv %d   XP %d/%d" % [player.level, player.xp, threshold]
	fit_label_text(xp_bar_comp.label, INTERFACE_THEME.get_font_size("font_size", "HUDExperienceLabel"), xp_bar_comp.bar_width - 8.0)


func _update_skill_slots() -> void:
	if slot_components.is_empty() or world == null or player == null:
		return

	var now_tick := float(world.tick_count)
	var tick_len := world.tick_length
	var tick_hz := 30.0
	if tick_len > 0.0:
		tick_hz = 1.0 / tick_len

	# Q, W, R slots
	for slot_key: String in ["Q", "W", "R"]:
		var comp: SkillSlotComponent = slot_components.get(slot_key, null)
		if comp == null:
			continue

		var skill_id: String = player.skills.get(slot_key, "")
		var cd_s := 0.0
		if registry != null and not skill_id.is_empty():
			var entry := registry.get_entry("skills", skill_id)
			if entry.has("cooldown_s"):
				cd_s = float(entry["cooldown_s"])

		var total_ticks := cd_s * tick_hz
		var ready_tick: float = player.skill_ready_ticks.get(slot_key, 0.0)
		var fraction := cooldown_fraction(ready_tick, now_tick, total_ticks)
		var rem_s := cooldown_remaining_seconds(ready_tick, now_tick, tick_len)
		comp.set_cooldown(fraction, rem_s)

	# E slot (Dash)
	var dash_comp: SkillSlotComponent = slot_components.get("E", null)
	if dash_comp != null:
		var dash_cd_s := 6.0
		if registry != null:
			var dval: Variant = registry.get_balance("dash.cooldown_s")
			if dval != null and float(dval) >= 0.0:
				dash_cd_s = float(dval)

		var total_ticks := dash_cd_s * tick_hz
		var ready_tick := player.dash_ready_tick
		var fraction := cooldown_fraction(ready_tick, now_tick, total_ticks)
		var rem_s := cooldown_remaining_seconds(ready_tick, now_tick, tick_len)
		dash_comp.set_cooldown(fraction, rem_s)


func _check_loot_proximity() -> void:
	if player == null or player.dead or inventory == null or loot_markers.is_empty():
		return

	var player_pos := player.pos
	var to_pickup: Array[int] = []

	for uid_val: Variant in loot_markers.keys():
		var uid := int(uid_val)
		var marker: LootDropView = loot_markers[uid]
		if marker != null and is_instance_valid(marker):
			if is_in_pickup_range(player_pos, marker.tile, loot_pickup_radius):
				to_pickup.append(uid)

	var acquired: Array[String] = []
	for uid: int in to_pickup:
		var def_id := inventory.def_id_of(uid)
		if pickup_loot_item(uid, false):
			acquired.append(def_id)
	show_items_acquired(acquired)


# --- Event Handling & Loot Markers ---

func handle_event(event: Dictionary) -> void:
	var event_type: String = str(event.get("type", ""))
	if event_type == "loot_drop":
		spawn_loot_drop(event)
	elif event_type == "floor_cleared":
		show_floor_cleared(event)
	elif event_type == "cast_failed":
		show_cast_fail(str(event.get("slot", "")), event)
	elif event_type == "dash_failed":
		show_cast_fail(DASH_SLOT_KEY, event)
	elif event_type == "world_travel_locked":
		show_travel_locked(event)
	elif event_type == "ruin_diamond_acquired":
		show_travel_message("Ruin Diamond acquired")
		refresh_inventory()
	elif event_type == "ruin_diamond_save_failed":
		show_travel_message("Could not save the diamond. Defeat the guardian again to retry.")


## Message for a gate/door that is sealed until its boss is defeated.
func show_travel_locked(event: Dictionary) -> void:
	var boss := str(event.get("boss", ""))
	if boss.is_empty():
		show_travel_message("The way is locked")
	else:
		show_travel_message("Locked: defeat %s first" % boss)


## Flashes `slot_key`'s slot with the event's reason, only for the player's own failures.
func show_cast_fail(slot_key: String, event: Dictionary) -> void:
	if player == null or int(event.get("source", -1)) != player.id:
		return
	var comp: SkillSlotComponent = slot_components.get(slot_key, null)
	if comp == null:
		return
	if comp.is_inside_tree():
		_layout_cast_fail_label(comp)
	comp.show_fail(fail_label(str(event.get("reason", "")), cast_fail_labels))


func _layout_cast_fail_label(comp: SkillSlotComponent) -> void:
	var bounds := hp_bar_comp.get_global_rect().merge(xp_bar_comp.get_global_rect())
	for slot: SkillSlotComponent in slot_components.values():
		bounds = bounds.merge(slot.get_global_rect())
	var label := comp.fail_label
	var outline := float(label.get_theme_constant("outline_size"))
	var gap := outline * 2.0
	var left_side := comp.slot_key in ["Q", "W"]
	var second_row := comp.slot_key in ["W", "E"]
	var x := bounds.position.x - label.size.x - gap if left_side else bounds.end.x + gap
	var y := hp_bar_comp.get_global_rect().position.y
	if second_row:
		y += label.size.y + gap
	label.global_position = Vector2(x, y)


## Opens the merchant panel for zone NPC `npc_id` (from PlayerInput.npc_interact).
## Taken items go to the live player ("character:<entity id>"), like loot pickup.
func open_merchant(npc_id: String) -> bool:
	if merchant_panel == null or world == null or player == null or inventory == null:
		return false
	var npc := world.get_npc(npc_id)
	if npc.is_empty() or str(npc.get("kind", "")) != "merchant":
		return false
	merchant_panel.open_for(npc, inventory, item_db, "character:%d" % player.id, world.quest_flags, world.bosses_defeated)
	return true


func show_floor_cleared(event: Dictionary) -> void:
	if floor_cleared_panel == null:
		return
	var zone_id := world.zone_id if world != null else ""
	floor_cleared_panel.show_for_event(event, zone_id)


func spawn_loot_drop(event: Dictionary) -> Array[LootDropView]:
	var items: Array = event.get("items", [])
	var tile: Vector2i = event.get("tile", Vector2i.ZERO)
	var spawned: Array[LootDropView] = []

	var base_pos := Vector2.ZERO
	if zone_view != null:
		base_pos = zone_view.tile_to_world(tile)
	else:
		base_pos = ZoneView.tile_to_world_coords(tile)

	var count := items.size()
	for i in range(count):
		var uid: int = int(items[i])
		if loot_markers.has(uid) or inventory == null:
			continue
		if not inventory.owner_of(uid).begins_with("ground:"):
			continue
		var def_id := inventory.def_id_of(uid)

		var item_name := "Item"
		var item_type := ""
		if item_db != null and item_db.has_item(def_id):
			var item_def := item_db.get_item(def_id)
			item_type = str(item_def.get("type", ""))
			var display_name: Variant = item_def.get("name")
			if display_name is String and not display_name.strip_edges().is_empty():
				item_name = display_name.strip_edges()

		var world_pos := base_pos
		if count > 1:
			world_pos.x += (float(i) - float(count - 1) * 0.5) * 16.0

		var marker := LootDropView.new()
		marker.name = "LootMarker_%d" % uid
		marker.setup(uid, tile, def_id, item_name, world_pos, registry, item_type)

		if entities_root != null:
			entities_root.add_child(marker)
		else:
			add_child(marker)

		loot_markers[uid] = marker
		spawned.append(marker)

	_update_loot_labels(tile)
	return spawned


func _update_loot_labels(tile: Vector2i) -> void:
	var markers: Array[LootDropView] = []
	for marker: LootDropView in loot_markers.values():
		if is_instance_valid(marker) and marker.tile == tile:
			markers.append(marker)
	if markers.is_empty():
		return
	for marker: LootDropView in markers:
		marker.clear_stack_labels()
		marker.label.visible = false
	var first := markers[0]
	var text := first.item_name
	if markers.size() > 1:
		text += " +%d" % (markers.size() - 1)
	first.set_label_text(text)
	first.label.visible = true
	for i in range(1, markers.size()):
		first.add_stack_label(markers[i].item_name, markers[i].category_color())


func pickup_loot_item(uid: int, notify: bool = true) -> bool:
	if inventory == null or player == null or player.dead or player.kind != "player" or not loot_markers.has(uid):
		return false

	var def_id := inventory.def_id_of(uid)
	var success := PlayerInput.pickup_loot(inventory, uid, player.id)
	if success:
		if loot_markers.has(uid):
			var marker: LootDropView = loot_markers[uid]
			loot_markers.erase(uid)
			if marker != null and is_instance_valid(marker):
				marker.label.visible = false
				marker.clear_stack_labels()
				_update_loot_labels(marker.tile)
				marker.queue_free()
		refresh_inventory()
		if notify:
			show_items_acquired([def_id])
		return true

	return false


func get_loot_markers() -> Dictionary:
	return loot_markers


func get_loot_marker(uid: int) -> LootDropView:
	return loot_markers.get(uid, null)


func clear_loot_markers() -> void:
	for uid_val: Variant in loot_markers.keys():
		var marker: LootDropView = loot_markers[uid_val]
		if marker != null and is_instance_valid(marker):
			marker.queue_free()
	loot_markers.clear()


func reset_loot_markers() -> void:
	clear_loot_markers()


# --- Inventory Operations ---

func toggle_inventory() -> void:
	if inventory_panel == null:
		return
	if inventory_panel.visible:
		close_inventory()
	else:
		open_inventory()


func open_inventory() -> void:
	if inventory_panel == null:
		return
	inventory_panel.visible = true
	refresh_inventory()


func close_inventory() -> void:
	if inventory_panel == null:
		return
	inventory_panel.visible = false


func is_inventory_open() -> bool:
	return inventory_panel != null and inventory_panel.visible


func refresh_inventory() -> void:
	if inventory_items_vbox == null or inventory == null or player == null:
		return

	var scroll := inventory_items_vbox.get_parent() as ScrollContainer
	var scroll_position := scroll.scroll_vertical
	var focused_uid := 0
	for child: Node in inventory_items_vbox.get_children():
		if child is Button and (child as Button).has_focus():
			focused_uid = int(str(child.name).trim_prefix("ItemBtn_"))
		inventory_items_vbox.remove_child(child)
		child.queue_free()

	var char_owner := "character:%d" % player.id
	var item_uids := inventory.items_of(char_owner)
	_update_inventory_stats()
	_update_inventory_comparison()
	(inventory_feedback.get_parent() as Control).visible = not inventory_feedback.text.is_empty()

	if item_uids.is_empty():
		inventory_empty_label = Label.new()
		inventory_empty_label.name = "EmptyLabel"
		inventory_empty_label.text = "(empty)"
		inventory_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inventory_empty_label.add_theme_font_size_override("font_size", 11)
		inventory_empty_label.add_theme_color_override("font_color", Color(0.6, 0.65, 0.7, 0.8))
		inventory_items_vbox.add_child(inventory_empty_label)
		return

	for uid: int in item_uids:
		var def_id := inventory.def_id_of(uid)
		var item_name := def_id
		var item_type := ""
		if item_db != null and item_db.has_item(def_id):
			var item_def := item_db.get_item(def_id)
			if item_def.has("name"):
				item_name = str(item_def["name"])
			if item_def.has("type"):
				item_type = str(item_def["type"])

		var is_equipped := false
		if item_type in ["weapon", "armor"]:
			is_equipped = inventory.get_equipped(char_owner, item_type) == uid

		if def_id == "reinforced_vest":
			item_name += " (+2 defense, +15 maximum HP)"
		var row_text := format_inventory_row(item_name, is_equipped, item_type)

		var btn := Button.new()
		btn.name = "ItemBtn_%d" % uid
		btn.text = row_text
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.icon = inventory_item_icon(item_db.get_item(def_id) if item_db != null and item_db.has_item(def_id) else {})
		btn.expand_icon = false
		btn.custom_minimum_size = Vector2(0.0, 36.0)
		if is_equipped:
			btn.add_theme_color_override("font_color", Color(1.0, 0.84, 0.48, 1.0))
		if uid == selected_inventory_uid:
			btn.add_theme_stylebox_override("normal", INTERFACE_THEME.get_stylebox("hover", "Button"))
		btn.add_theme_font_size_override("font_size", 11)
		btn.mouse_entered.connect(func() -> void: _select_inventory_item(uid))
		btn.focus_entered.connect(func() -> void: _select_inventory_item(uid))
		btn.pressed.connect(func() -> void: _on_inventory_item_activated(uid))
		inventory_items_vbox.add_child(btn)

	if focused_uid > 0 and inventory_items_vbox.has_node("ItemBtn_%d" % focused_uid):
		(inventory_items_vbox.get_node("ItemBtn_%d" % focused_uid) as Button).call_deferred("grab_focus")
	scroll.set_deferred("scroll_vertical", scroll_position)


static func inventory_item_icon(item: Dictionary) -> Texture2D:
	var path := str(item.get("icon", ""))
	if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
		return load(path) as Texture2D
	return preload("res://assets/ui/items/unknown.png")


func _on_inventory_item_activated(uid: int) -> void:
	if inventory_feedback == null:
		return
	inventory_feedback.text = _inventory_action_error(uid)
	if not inventory_feedback.text.is_empty():
		refresh_inventory()
		return
	_select_inventory_item(uid)
	var item := item_db.get_item(inventory.def_id_of(uid))
	var effective := world.effective_stats(player) if world != null else null
	var max_hp := effective.max_hp if effective != null else 0.0
	var changed := false
	if str(item.get("id", "")) == "field_tonic":
		if field_tonic_use.is_valid():
			var result: String = field_tonic_use.call(uid, max_hp)
			changed = result in ["used", "recovery"]
			if result == "recovery":
				inventory_feedback.text = "Item used. Save recovery is pending."
	else:
		changed = PlayerInput.activate_inventory_item(inventory, item_db, uid, player, max_hp)
	if not changed:
		inventory_feedback.text = "Could not use item. Please try again."
	refresh_inventory()
	update_view()


func _inventory_action_error(uid: int) -> String:
	if inventory == null or player == null:
		return "No valid player. Try again when alive."
	if inventory.is_consumed(uid):
		return "Already consumed. Choose another item."
	var owner := "character:%d" % player.id
	if not inventory.items_of(owner).has(uid):
		return "Item no longer owned. Choose another item."
	var def_id := inventory.def_id_of(uid)
	if item_db == null or not item_db.has_item(def_id):
		return "Item action unavailable. Choose another item."
	var item := item_db.get_item(def_id)
	var item_type := str(item.get("type", ""))
	if item_type not in ["weapon", "armor", "consumable"]:
		return "This item cannot be used here."
	if item_type == "consumable":
		if player.kind != "player" or player.dead or player.hp <= 0.0:
			return "Cannot use on this player. Try again when alive."
		if not ItemDB.validate_item(item).is_empty():
			return "Item action unavailable. Choose another item."
		var stats: Stats = null
		if world != null:
			stats = world.effective_stats(player)
		if (stats == null or stats.max_hp <= 0.0) and player.stats != null:
			stats = inventory.equipped_stats(player.stats, owner)
		if stats == null or stats.max_hp <= 0.0:
			return "No valid player. Try again when alive."
	return ""


func _update_inventory_stats() -> void:
	if inventory_stats == null:
		return
	inventory_stats.text = ""
	if player == null:
		return
	var stats: Stats = null
	var buff_label := "includes temporary buffs"
	if world != null:
		stats = world.effective_stats(player)
	elif inventory != null and player.stats != null:
		stats = inventory.equipped_stats(player.stats, "character:%d" % player.id)
		buff_label = "excludes temporary buffs"
	if stats == null:
		return
	inventory_stats.text = "Effective totals (%s)\nWeapon damage: %s  Attack: %s\nDefense: %s  Max HP: %s" % [buff_label, _comparison_number(stats.weapon_damage), _comparison_number(stats.atk), _comparison_number(stats.defense), _comparison_number(stats.max_hp)]


func _select_inventory_item(uid: int) -> void:
	selected_inventory_uid = uid
	if inventory_items_vbox != null:
		for child: Node in inventory_items_vbox.get_children():
			if child is Button:
				var button := child as Button
				if button.name == "ItemBtn_%d" % uid:
					button.add_theme_stylebox_override("normal", INTERFACE_THEME.get_stylebox("hover", "Button"))
				else:
					button.remove_theme_stylebox_override("normal")
	_update_inventory_comparison()


func _update_inventory_comparison() -> void:
	if inventory_comparison == null:
		return
	inventory_comparison.text = ""
	if inventory == null or item_db == null or player == null or player.stats == null:
		return
	var owner := "character:%d" % player.id
	if not inventory.items_of(owner).has(selected_inventory_uid):
		return
	var selected_id := inventory.def_id_of(selected_inventory_uid)
	if not item_db.has_item(selected_id):
		return
	var item := item_db.get_item(selected_id)
	var slot := str(item.get("type", ""))
	if slot not in ["weapon", "armor"]:
		return
	var equipped_uid := inventory.get_equipped(owner, slot)
	var equipped := {}
	if equipped_uid > 0 and inventory.items_of(owner).has(equipped_uid):
		var equipped_id := inventory.def_id_of(equipped_uid)
		if item_db.has_item(equipped_id):
			equipped = item_db.get_item(equipped_id)
	var selected_stats: Dictionary = item.get("stats", {})
	var equipped_stats: Dictionary = equipped.get("stats", {})
	var comparison := "Equipped: %s" % str(equipped.get("name", "empty slot"))
	if slot == "weapon":
		var base_damage := player.stats.weapon_damage
		comparison += "\nWeapon damage: %s (%s)" % [_comparison_number(float(selected_stats.get("weapon_damage", base_damage))), _comparison_delta(float(selected_stats.get("weapon_damage", base_damage)) - float(equipped_stats.get("weapon_damage", base_damage)))]
		comparison += "\nATK bonus: %s (%s)" % [_comparison_number(float(selected_stats.get("atk", 0.0))), _comparison_delta(float(selected_stats.get("atk", 0.0)) - float(equipped_stats.get("atk", 0.0)))]
	else:
		comparison += "\nDefense bonus: %s (%s)" % [_comparison_number(float(selected_stats.get("defense", 0.0))), _comparison_delta(float(selected_stats.get("defense", 0.0)) - float(equipped_stats.get("defense", 0.0)))]
		comparison += "\nMax HP bonus: %s (%s)" % [_comparison_number(float(selected_stats.get("max_hp", 0.0))), _comparison_delta(float(selected_stats.get("max_hp", 0.0)) - float(equipped_stats.get("max_hp", 0.0)))]
	inventory_comparison.text = comparison


static func _comparison_number(value: float) -> String:
	return str(value)


static func _comparison_delta(value: float) -> String:
	return ("+" if value >= 0.0 else "") + _comparison_number(value)


# --- Getters for Testing ---

func get_hp_bar() -> Control:
	return hp_bar_comp


func get_skill_slots() -> Dictionary:
	return slot_components


func get_skill_slot(slot: String) -> Control:
	return slot_components.get(slot, null)


func get_inventory_panel() -> Control:
	return inventory_panel


func get_boss_bar() -> BossBar:
	return boss_bar


func get_floor_cleared_panel() -> FloorClearedPanel:
	return floor_cleared_panel


func get_merchant_panel() -> MerchantPanel:
	return merchant_panel


# --- Pure Static Helper Functions ---

static func cooldown_fraction(ready_tick: float, now_tick: float, total_ticks: float) -> float:
	if total_ticks <= 0.0:
		return 0.0
	var remaining := ready_tick - now_tick
	if remaining <= 0.0:
		return 0.0
	return clampf(remaining / total_ticks, 0.0, 1.0)


static func cooldown_remaining_seconds(ready_tick: float, now_tick: float, tick_length: float) -> float:
	if tick_length <= 0.0:
		return 0.0
	var rem_ticks := ready_tick - now_tick
	if rem_ticks <= 0.0:
		return 0.0
	return rem_ticks * tick_length


static func fit_label_text(label: Label, preferred_size: int, available_width: float) -> void:
	var font := label.get_theme_font("font")
	var font_size := preferred_size
	if font != null:
		while font_size > 8 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > available_width:
			font_size -= 1
	if font_size < preferred_size:
		label.add_theme_font_size_override("font_size", font_size)
	else:
		label.remove_theme_font_size_override("font_size")


static func cooldown_remaining_text(remaining_s: float) -> String:
	if remaining_s <= 0.0:
		return ""
	return "%.1f" % maxf(remaining_s, 0.1)


static func format_cooldown_text(remaining_s: float) -> String:
	return cooldown_remaining_text(remaining_s)


static func format_hp_text(hp: float, max_hp: float) -> String:
	var max_val := int(round(maxf(1.0, max_hp)))
	var cur_val := int(round(clampf(hp, 0.0, maxf(0.0, max_hp))))
	return "%d/%d" % [cur_val, max_val]


static func hp_fraction(hp: float, max_hp: float) -> float:
	if max_hp <= 0.0:
		return 0.0
	return clampf(hp / max_hp, 0.0, 1.0)


static func format_inventory_row(item_name: String, is_equipped: bool, slot: String = "") -> String:
	if is_equipped:
		if not slot.is_empty():
			return "%s %s %s" % [EQUIPPED_MARKER, slot.capitalize(), item_name]
		return "%s %s" % [item_name, EQUIPPED_MARKER]
	return item_name


static func build_inventory_row(uid: int, item_name: String, is_equipped: bool) -> Dictionary:
	return {
		"uid": uid,
		"name": item_name,
		"equipped": is_equipped,
		"text": format_inventory_row(item_name, is_equipped),
	}


static func build_inventory_row_text(item_name: String, is_equipped: bool) -> String:
	return format_inventory_row(item_name, is_equipped)


static func is_in_pickup_range(player_pos: Vector2, loot_tile: Vector2i, radius: float) -> bool:
	var loot_center := Vector2(float(loot_tile.x) + 0.5, float(loot_tile.y) + 0.5)
	return player_pos.distance_to(loot_center) <= radius


static func can_pickup_loot(player_pos: Vector2, loot_tile: Vector2i, radius: float) -> bool:
	return is_in_pickup_range(player_pos, loot_tile, radius)


## Fail flash strength: 1 at the start, fading linearly to 0 at (and after) `duration`.
static func fail_flash_strength(elapsed: float, duration: float) -> float:
	if duration <= 0.0:
		return 0.0
	return clampf(1.0 - elapsed / duration, 0.0, 1.0)


## Short text for a cast/dash fail `reason` ("" when unknown).
static func fail_label(reason: String, labels: Dictionary) -> String:
	return str(labels.get(reason, ""))


## Normalises view.hud_cast_fail; {} (feedback off) when missing or not a Dictionary.
static func cast_fail_config(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d: Dictionary = raw
	var labels: Variant = d.get("labels", {})
	return {
		"flash_duration_s": maxf(0.0, float(d.get("flash_duration_s", 0.0))),
		"label_duration_s": maxf(0.0, float(d.get("label_duration_s", 0.0))),
		"flash_color": parse_color(d.get("flash_color"), DEFAULT_CAST_FAIL_FLASH_COLOR),
		"label_color": parse_color(d.get("label_color"), DEFAULT_CAST_FAIL_LABEL_COLOR),
		"label_font_size": maxi(1, int(d.get("label_font_size", DEFAULT_CAST_FAIL_LABEL_FONT_SIZE))),
		"label_offset_y": maxf(0.0, float(d.get("label_offset_y", DEFAULT_CAST_FAIL_LABEL_OFFSET_Y))),
		"labels": labels if labels is Dictionary else {},
	}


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
