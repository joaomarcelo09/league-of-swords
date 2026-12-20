class_name EntityView
extends Node2D

const DEFAULT_ENEMY_SIZE: float = 12.0
const DEFAULT_ENEMY_COLOR := Color(0.85, 0.25, 0.2, 1.0)
const DEFAULT_ENEMY_OUTLINE_COLOR := Color(0.1, 0.05, 0.05, 1.0)
const DEFAULT_HP_BAR_WIDTH: float = 24.0
const DEFAULT_HP_BAR_HEIGHT: float = 4.0
const DEFAULT_HP_BAR_Y_OFFSET: float = -18.0
const DEFAULT_HP_BAR_BG_COLOR := Color(0.1, 0.1, 0.1, 0.8)
const DEFAULT_HP_BAR_FILL_COLOR := Color(0.2, 0.8, 0.2, 1.0)
const DEFAULT_HP_BAR_BORDER_COLOR := Color(0.0, 0.0, 0.0, 0.9)
const ENEMIES_TABLE: String = "enemies"
const APPEARANCES_TABLE: String = "appearances"
const LAYOUT_DIR: String = "res://data/sprites/"
## Enemy "layout" value that selects LayeredSprite.DEFAULT_LAYOUT_PATH.
const DEFAULT_LAYOUT_ID: String = "default"
const DEFAULT_VIEW_SCALE: float = 1.0
const REGULAR_ENEMY_TYPES: Array[String] = ["ash_stalker", "bog_slime", "cinder_bat"]
## Layer name an enemy's held weapon is drawn on; the phase 2 block swaps its texture.
const DEFAULT_WEAPON_LAYER: String = "weapon"
## Enemy "phase2" view block keys (data/enemies.json).
const PHASE2_HP_KEY: String = "hp_ratio_below"
const PHASE2_LAYER_KEY: String = "weapon_layer"

var entity_id: int = 0
var entity: Entity = null
var registry: DataRegistry = null
var zone_view: ZoneView = null

var hp: float = 100.0
var max_hp: float = 100.0
var hp_ratio: float = 1.0

var enemy_size: float = DEFAULT_ENEMY_SIZE
var enemy_color: Color = DEFAULT_ENEMY_COLOR
var enemy_outline_color: Color = DEFAULT_ENEMY_OUTLINE_COLOR
var _marker_texture: Texture2D = null
var _fallback_shadow: Polygon2D = null
var _sprite_texture_filter := CanvasItem.TEXTURE_FILTER_PARENT_NODE
var hp_bar_width: float = DEFAULT_HP_BAR_WIDTH
var hp_bar_height: float = DEFAULT_HP_BAR_HEIGHT
var hp_bar_y_offset: float = DEFAULT_HP_BAR_Y_OFFSET
var hp_bar_bg_color: Color = DEFAULT_HP_BAR_BG_COLOR
var hp_bar_fill_color: Color = DEFAULT_HP_BAR_FILL_COLOR
var hp_bar_border_color: Color = DEFAULT_HP_BAR_BORDER_COLOR

## Layered sprite built from the enemy type's "appearance" (null = hexagon fallback).
var sprite: LayeredSprite = null
var sprite_source: String = CharacterAppearance.SOURCE_NONE
## Visual-only sprite scale from the enemy type's "view_scale" (logic hitbox unchanged).
var view_scale: float = DEFAULT_VIEW_SCALE
## Enemy "phase2" view block ({} = no phase swap), e.g.
## {"hp_ratio_below": 0.35, "weapon_layer": "weapon_phase2"}.
var phase2: Dictionary = {}
## Weapon layer whose texture is currently drawn ("weapon" until the phase 2 threshold).
var weapon_layer: String = DEFAULT_WEAPON_LAYER
var _weapon_layer_textures: Dictionary = {}
var animator: CharacterAnimator = CharacterAnimator.new()
## Sim clock, set by EntityLayer before each sync (drives the hurt reaction).
var now_tick: int = 0
var tick_length: float = 0.0
## Attack direction from this frame's telegraph_start event (consumed by the next sync).
var _pending_attack_dir: Variant = null
## Seconds the pending slash should last (the attack windup; 0 = layout fps).
var _pending_attack_seconds: float = 0.0
var _guardian_windup_ticks: int = 0
## White hit flash on the sprite (or this node for the hexagon fallback), JGT-87.
var flash: HitFlash = null


static func parse_color(val: Variant, default_val: Color) -> Color:
	if val is Array:
		var arr: Array = val
		if arr.size() >= 3:
			var a: float = float(arr[3]) if arr.size() >= 4 else 1.0
			return Color(float(arr[0]), float(arr[1]), float(arr[2]), a)
	elif val is String:
		return Color.from_string(str(val), default_val)
	elif val is Color:
		return val
	return default_val


func setup(p_entity: Entity, p_zone_view: ZoneView, p_registry: DataRegistry) -> void:
	if flash != null:
		flash.stop()
	entity = p_entity
	if entity != null:
		entity_id = entity.id
	zone_view = p_zone_view
	registry = p_registry

	hp_bar_y_offset = DEFAULT_HP_BAR_Y_OFFSET
	_load_balance_config()
	_build_sprite()
	_update_fallback_marker()
	var flash_target: CanvasItem = sprite if sprite != null else self
	if flash == null:
		flash = HitFlash.attach(self, flash_target, registry)
		flash.duration_s = maxf(HitFlash.balance_number(registry, "enemy_flash_duration_s"), 0.0)
		flash.tint = HitFlash.balance_color(registry, "enemy_flash_tint", Color.WHITE)
	else:
		flash.retarget(flash_target)
	queue_redraw()
	sync(1.0)


func _update_fallback_marker() -> void:
	if sprite == null:
		_marker_texture = _build_enemy_marker()
		if _fallback_shadow == null:
			_sprite_texture_filter = texture_filter
			texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			_fallback_shadow = ground_shadow()
			_fallback_shadow.show_behind_parent = true
			add_child(_fallback_shadow)
		return
	_marker_texture = null
	if _fallback_shadow != null:
		remove_child(_fallback_shadow)
		_fallback_shadow.queue_free()
		_fallback_shadow = null
		texture_filter = _sprite_texture_filter


func _load_balance_config() -> void:
	if registry == null:
		return

	var size_val: Variant = registry.get_balance("view.enemy_size")
	if size_val != null and float(size_val) > 0.0:
		enemy_size = float(size_val)
	else:
		push_warning("EntityView: missing balance key 'view.enemy_size'")

	var color_val: Variant = registry.get_balance("view.enemy_color")
	if color_val != null:
		enemy_color = parse_color(color_val, DEFAULT_ENEMY_COLOR)
	else:
		push_warning("EntityView: missing balance key 'view.enemy_color'")

	var outline_val: Variant = registry.get_balance("view.enemy_outline_color")
	if outline_val != null:
		enemy_outline_color = parse_color(outline_val, DEFAULT_ENEMY_OUTLINE_COLOR)
	else:
		push_warning("EntityView: missing balance key 'view.enemy_outline_color'")

	var width_val: Variant = registry.get_balance("view.hp_bar_width")
	if width_val != null and float(width_val) > 0.0:
		hp_bar_width = float(width_val)
	else:
		push_warning("EntityView: missing balance key 'view.hp_bar_width'")

	var height_val: Variant = registry.get_balance("view.hp_bar_height")
	if height_val != null and float(height_val) > 0.0:
		hp_bar_height = float(height_val)
	else:
		push_warning("EntityView: missing balance key 'view.hp_bar_height'")

	var offset_val: Variant = registry.get_balance("view.hp_bar_y_offset")
	if offset_val != null:
		hp_bar_y_offset = float(offset_val)
	else:
		push_warning("EntityView: missing balance key 'view.hp_bar_y_offset'")

	var bg_val: Variant = registry.get_balance("view.hp_bar_bg_color")
	if bg_val != null:
		hp_bar_bg_color = parse_color(bg_val, DEFAULT_HP_BAR_BG_COLOR)
	else:
		push_warning("EntityView: missing balance key 'view.hp_bar_bg_color'")

	var fill_val: Variant = registry.get_balance("view.hp_bar_fill_color")
	if fill_val != null:
		hp_bar_fill_color = parse_color(fill_val, DEFAULT_HP_BAR_FILL_COLOR)
	else:
		push_warning("EntityView: missing balance key 'view.hp_bar_fill_color'")

	var border_val: Variant = registry.get_balance("view.hp_bar_border_color")
	if border_val != null:
		hp_bar_border_color = parse_color(border_val, DEFAULT_HP_BAR_BORDER_COLOR)
	else:
		push_warning("EntityView: missing balance key 'view.hp_bar_border_color'")


func sync(lerp_weight: float = 1.0) -> void:
	if entity == null:
		return
	if entity.dead and flash != null:
		flash.stop()

	if zone_view != null:
		var target_pos: Vector2 = zone_view.entity_to_world(entity.pos)
		if lerp_weight >= 1.0:
			position = target_pos
		else:
			position = position.lerp(target_pos, lerp_weight)

	hp = entity.hp
	max_hp = _resolve_max_hp()
	hp_ratio = clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
	_update_weapon_phase()

	if sprite != null:
		var attack_dir: Variant = _pending_attack_dir
		var attack_s := _pending_attack_seconds
		if entity.enemy_type_id == "ruin_guardian" and entity.state == "windup" and not entity.dead:
			animator.update_guardian_windup(sprite, entity.pos, entity.locked_dir, now_tick, entity.state_end_tick, _guardian_windup_ticks)
		else:
			if entity.enemy_type_id == "ruin_guardian":
				if entity.state == "active" and not entity.dead:
					attack_s = float(entity.state_end_tick - now_tick) * tick_length
				else:
					attack_dir = null
			_pending_attack_dir = null
			_pending_attack_seconds = 0.0
			var prioritize_attack := entity.enemy_type_id == "ruin_guardian" and entity.state == "active"
			animator.update(sprite, entity.pos, entity.dead, attack_dir, now_tick, attack_s, entity.state == "scream", prioritize_attack)
		_update_defeat_fade()

	queue_redraw()


func _update_defeat_fade() -> void:
	if not entity.dead or entity.enemy_type_id not in REGULAR_ENEMY_TYPES:
		return
	if sprite.current_anim != CharacterAnimator.ANIM_DEATH:
		return
	var death: Dictionary = sprite.layout.get("animations", {}).get("death", {})
	var frames := int(death.get("frame_count", 0))
	var fps := float(death.get("fps", 0.0))
	if frames <= 0 or fps <= 0.0:
		return
	var progress := (float(sprite.current_frame) + sprite.frame_timer * fps) / float(frames)
	if not sprite.is_playing:
		progress = 1.0
	sprite.modulate.a = 1.0 - clampf((progress - 0.5) * 2.0, 0.0, 1.0)


## Pure: resolves an enemy "layout" value to a res:// path. "" or "default" -> the
## default layout, a res:// path is used as is, a bare id "<name>" ->
## data/sprites/layout_<name>.json.
static func layout_path_for(layout_val: String) -> String:
	var v := layout_val.strip_edges()
	if v.is_empty() or v == DEFAULT_LAYOUT_ID:
		return LayeredSprite.DEFAULT_LAYOUT_PATH
	if v.begins_with("res://"):
		return v
	return LAYOUT_DIR + "layout_%s.json" % v


## Pure: seconds the death animation of p_layout lasts (frame_count / fps), 0 if none.
static func death_seconds_from_layout(p_layout: Dictionary) -> float:
	var anims: Dictionary = p_layout.get("animations", {})
	var death: Variant = anims.get(AnimState.ANIM_DEATH, null)
	if not (death is Dictionary):
		return 0.0
	var fps: float = float((death as Dictionary).get("fps", 0.0))
	var frames: int = int((death as Dictionary).get("frame_count", 0))
	if fps <= 0.0 or frames <= 0:
		return 0.0
	return float(frames) / fps


## Pure: an enemy entry's "view_scale" (default 1.0; non-numbers or <= 0 fall back).
static func view_scale_from_entry(enemy_entry: Dictionary) -> float:
	var val: Variant = enemy_entry.get("view_scale", null)
	if (val is float or val is int) and float(val) > 0.0:
		return float(val)
	return DEFAULT_VIEW_SCALE


## Pure: the weapon layer an enemy should draw at p_hp_ratio. A missing or invalid
## "phase2" block (no layer name, threshold outside 0..1) keeps p_base_layer, so art
## without a phase 2 sheet never breaks. View only: it reads state, never changes it.
static func weapon_layer_for(p_hp_ratio: float, p_phase2: Dictionary, p_base_layer: String = DEFAULT_WEAPON_LAYER) -> String:
	var layer := str(p_phase2.get(PHASE2_LAYER_KEY, "")).strip_edges()
	var threshold: Variant = p_phase2.get(PHASE2_HP_KEY, null)
	if layer.is_empty() or not (threshold is float or threshold is int):
		return p_base_layer
	var hp_below := float(threshold)
	if hp_below <= 0.0 or hp_below >= 1.0:
		return p_base_layer
	return layer if p_hp_ratio < hp_below else p_base_layer


## True if this view draws a layered sprite (false = hexagon fallback).
func has_sprite() -> bool:
	return sprite != null


## Seconds a dead view should stay on screen to play its death animation (0 = free at once).
func death_seconds() -> float:
	if sprite == null:
		return 0.0
	return death_seconds_from_layout(sprite.layout)


## The HP bar hides once the entity is dead (a lingering sprite plays its death).
func is_hp_bar_visible() -> bool:
	return entity == null or not entity.dead


## View-only: the entity started an attack (telegraph_start) toward dir; the slash
## lasts p_seconds (its windup, so the swing lands with the hit; 0 = layout fps).
func notify_attack(dir: Vector2, p_seconds: float = 0.0) -> void:
	_pending_attack_dir = dir
	_pending_attack_seconds = maxf(p_seconds, 0.0)


## View-only: the entity took damage at sim tick p_tick.
func notify_hurt(p_tick: int, p_tick_length: float) -> void:
	if entity == null or entity.dead:
		return
	if flash != null:
		flash.trigger()
	if sprite != null:
		animator.trigger_hurt(sprite, p_tick, p_tick_length)


## Builds the LayeredSprite from the enemy type's "appearance" (data/enemies.json ->
## data/appearances.json). Leaves sprite null (hexagon fallback) when the type has no
## appearance or no art can be loaded.
func _build_sprite() -> void:
	if sprite != null:
		remove_child(sprite)
		sprite.queue_free()
		sprite = null
	sprite_source = CharacterAppearance.SOURCE_NONE
	view_scale = DEFAULT_VIEW_SCALE
	phase2 = {}
	weapon_layer = DEFAULT_WEAPON_LAYER
	_weapon_layer_textures = {}
	_guardian_windup_ticks = 0
	if entity == null or registry == null:
		return
	var type_id := entity.enemy_type_id if not entity.enemy_type_id.is_empty() else entity.kind
	var enemy_entry := registry.get_entry(ENEMIES_TABLE, type_id)
	if type_id == "ruin_guardian" and tick_length > 0.0:
		_guardian_windup_ticks = maxi(1, int(round(float(enemy_entry.get("windup_s", 0.0)) / tick_length)))
	view_scale = view_scale_from_entry(enemy_entry)
	var appearance_id := str(enemy_entry.get("appearance", "")).strip_edges()
	if appearance_id.is_empty():
		return
	var appearance := registry.get_entry(APPEARANCES_TABLE, appearance_id)
	if appearance.is_empty():
		push_warning("EntityView: appearance '%s' of '%s' missing; using hexagon" % [appearance_id, type_id])
		return
	var layout_path := layout_path_for(str(enemy_entry.get("layout", "")))
	var new_sprite := LayeredSprite.new(layout_path)
	if new_sprite.layout.is_empty():
		new_sprite.free()
		return
	var built := CharacterAppearance.build_textures(appearance, new_sprite.layout)
	var textures: Dictionary = built.get("layers", {})
	if not textures.has("body"):
		new_sprite.free()
		return
	var phase2_block: Variant = enemy_entry.get("phase2", {})
	phase2 = phase2_block as Dictionary if phase2_block is Dictionary else {}
	_weapon_layer_textures = textures
	sprite_source = str(built.get("source", CharacterAppearance.SOURCE_NONE))
	new_sprite.name = "EnemySprite"
	# Drawn behind this node's own _draw so the HP bar stays on top of the sprite.
	new_sprite.show_behind_parent = true
	new_sprite.set_layer_textures(textures)
	if type_id in REGULAR_ENEMY_TYPES or type_id == "thornback_warden":
		new_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if type_id == "ruin_guardian":
		new_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var material := ShaderMaterial.new()
		material.shader = load("res://assets/characters/ruin_guardian/windup.gdshader")
		material.set_shader_parameter("rune_mask", load("res://assets/characters/ruin_guardian/rune_mask.png"))
		new_sprite.get_layer_sprite("body").material = material
	new_sprite.play(CharacterAnimator.ANIM_IDLE, AnimState.DIR_DOWN)
	new_sprite.scale = Vector2(view_scale, view_scale)
	add_child(new_sprite)
	sprite = new_sprite
	animator.reset(entity.pos)
	var hp_off: Variant = sprite.layout.get("hp_bar_y_offset", null)
	if hp_off is float or hp_off is int:
		hp_bar_y_offset = float(hp_off)
	# Keep the HP bar above a scaled-up sprite's head.
	hp_bar_y_offset *= view_scale


func get_hp_ratio() -> float:
	return hp_ratio


## View-only: swaps the weapon layer texture when HP crosses the phase 2 threshold and
## back again when healed or respawned. The decision itself is the pure weapon_layer_for.
func _update_weapon_phase() -> void:
	if sprite == null:
		return
	var wanted := weapon_layer_for(hp_ratio, phase2)
	if wanted == weapon_layer:
		return
	var texture: Variant = _weapon_layer_textures.get(wanted, null)
	if not (texture is Texture2D):
		return
	if sprite.set_layer_texture(DEFAULT_WEAPON_LAYER, texture as Texture2D):
		weapon_layer = wanted


func _resolve_max_hp() -> float:
	if entity != null:
		if entity.stats != null and entity.stats.max_hp > 0.0:
			return entity.stats.max_hp
		if registry != null and not entity.kind.is_empty():
			var val: Variant = registry.get_balance(entity.kind + ".max_hp")
			if val != null and float(val) > 0.0:
				return float(val)
	return 100.0


func _draw() -> void:
	if sprite == null and _marker_texture != null:
		var marker_size := (_marker_texture.get_size() * (enemy_size / DEFAULT_ENEMY_SIZE)).round()
		draw_texture_rect(_marker_texture, Rect2(Vector2(-floorf(marker_size.x * 0.5), -marker_size.y), marker_size), false)
	if is_hp_bar_visible():
		_draw_hp_bar()


func _build_enemy_marker() -> Texture2D:
	return marker_texture(PackedStringArray([
		"...##..............##...",
		"..#HH##..........##HH#..",
		".#HHRRR##########RRRHH#.",
		".#HRRRRRRRRRRRRRRRRRRH#.",
		"#HRRRRRRRRRRRRRRRRRRRRH#",
		"#HRR###RRRRRRRRRR###RRH#",
		"#RRR#GG###RRRR###GG#RRR#",
		"#RRRD##GG######GG##DRRR#",
		".#RRDD##########DDRRRR#.",
		"..#RDDDDRRDDRRDDDDDRR#..",
		"...##DDDDDRRRRDDDDD##...",
		".....###DDDDDDDD###.....",
		".........######.........",
	]), {
		"#": enemy_outline_color, "R": enemy_color, "D": enemy_color.darkened(0.35),
		"H": enemy_color.lightened(0.3), "G": Color("#ffd890"),
	})


static func marker_texture(rows: PackedStringArray, palette: Dictionary) -> Texture2D:
	var image := Image.create_empty(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	for y in range(rows.size()):
		var row := rows[y]
		for x in range(row.length()):
			if palette.has(row[x]):
				image.set_pixel(x, y, palette[row[x]])
	return ImageTexture.create_from_image(image)


static func ground_shadow() -> Polygon2D:
	var shadow := Polygon2D.new()
	shadow.name = "Shadow"
	shadow.color = Color("#15232b40")
	shadow.polygon = PackedVector2Array([
		Vector2(-7, -3), Vector2(7, -3), Vector2(7, -2), Vector2(11, -2),
		Vector2(11, -1), Vector2(13, -1), Vector2(13, 2), Vector2(10, 2),
		Vector2(10, 3), Vector2(6, 3), Vector2(6, 4), Vector2(-7, 4),
		Vector2(-7, 3), Vector2(-11, 3), Vector2(-11, 2), Vector2(-13, 2),
		Vector2(-13, -1), Vector2(-10, -1), Vector2(-10, -2), Vector2(-7, -2),
	])
	var contact := Polygon2D.new()
	contact.color = Color("#141a224d")
	contact.polygon = PackedVector2Array([
		Vector2(-7, -1), Vector2(7, -1), Vector2(7, 0), Vector2(10, 0),
		Vector2(10, 2), Vector2(6, 2), Vector2(6, 3), Vector2(-6, 3),
		Vector2(-6, 2), Vector2(-10, 2), Vector2(-10, 0), Vector2(-7, 0),
	])
	shadow.add_child(contact)
	return shadow


static func draw_health_bar(canvas: CanvasItem, bar_width: float, bar_height: float, offset: float, fraction: float, background: Color, fill: Color, border: Color) -> void:
	var left := -bar_width / 2.0
	canvas.draw_rect(Rect2(left - 1.0, offset - 1.0, bar_width + 2.0, bar_height + 2.0), border)
	canvas.draw_rect(Rect2(left, offset, bar_width, bar_height), background)
	var fill_width := bar_width * clampf(fraction, 0.0, 1.0)
	if fill_width > 0.0:
		canvas.draw_rect(Rect2(left, offset, fill_width, bar_height), fill)
		canvas.draw_rect(Rect2(left, offset, fill_width, minf(1.0, bar_height)), fill.lightened(0.3))
	canvas.draw_rect(Rect2(left - 1.0, offset, 1.0, bar_height), border.lightened(0.35))
	canvas.draw_rect(Rect2(left + bar_width, offset, 1.0, bar_height), border.lightened(0.35))


func _draw_hp_bar() -> void:
	draw_health_bar(self, hp_bar_width, hp_bar_height, hp_bar_y_offset, hp_ratio, hp_bar_bg_color, hp_bar_fill_color, hp_bar_border_color)
