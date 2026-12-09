extends Node2D
const DATA_DIR: String = "res://data"
const APPEARANCES_PATH: String = "res://data/appearances.json"
const ARENA_MAP: String = "res://data/zones/floor1/test_arena.map"
const ARENA_JSON: String = "res://data/zones/floor1/test_arena.json"
const TILE_PX: int = 32
const CAMERA_ZOOM: float = 0.64
const CAMERA_TILE: Vector2 = Vector2(18.0, 16.0)
const FLOOR_SIZE: Vector2i = Vector2i(38, 34)

const ENEMY_IDS: Array[String] = ["ash_stalker", "bog_slime", "cinder_bat", "ruin_guardian", "thornback_warden", "thornback_warden"]
const ROW_WEAPON_LAYERS: Array[String] = ["", "", "", "", "", "weapon_phase2"]
const ROW_LABEL_SUFFIXES: Array[String] = ["", "", "", "", "  (phase 1)", "  (phase 2)"]
const ROW_TILES: Array[float] = [5.0, 10.0, 15.0, 20.0, 25.0, 30.0]
const COLUMN_TILES: Array[float] = [7.0, 12.3, 17.6, 22.9, 28.2, 33.5]
const COLUMN_ANIMS: Array[String] = ["idle", "walk", "slash", "scream", "hurt", "death"]
## Representative frame of each column (death holds its last frame).
const COLUMN_FRAMES: Array[int] = [0, 4, 3, 3, 3, 5]
## The cleaver is longer than the war pick, so strike frame 3 pushes a few tip pixels
## past the 96px cell; frame 2 is the same strike with the whole blade in frame.
const CLEAVER_SLASH_FRAME: int = 2
const PHASE2_WEAPON_LAYER: String = "weapon_phase2"

var _registry: DataRegistry = null
var gameplay_scale: bool = false
var _comparison_sprites: Array[LayeredSprite] = []
var _comparison_scales: Array[float] = []
var _scale_label: Label = null


func _ready() -> void:
	gameplay_scale = "--gameplay-scale" in OS.get_cmdline_user_args()
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_build_floor()
	_build_backdrop()
	_build_enemies()
	_build_camera()
	_add_labels()


func _build_backdrop() -> void:
	# Dim the floor so the sprites read clearly, while keeping the dungeon context.
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0.04, 0.045, 0.07, 0.78)
	backdrop.position = Vector2(-256.0, -256.0)
	backdrop.size = Vector2(2048.0, 1536.0)
	add_child(backdrop)


func _build_floor() -> void:
	var zone := Zone.load_files(ARENA_MAP, ARENA_JSON)
	if zone == null:
		push_error("EnemySpritesScene: cannot load " + ARENA_MAP)
		return
	var zone_view := ZoneView.new()
	zone_view.name = "Arena"
	zone_view.setup(_registry)
	zone_view.build(zone)
	zone_view.decor_layer.clear()
	for y in FLOOR_SIZE.y:
		for x in FLOOR_SIZE.x:
			var tile := Vector2i(x, y)
			zone_view.set_cell(tile, ZoneView.ATLAS_SOURCE_ID, zone_view.tileset.coords_for("floor", tile))
	add_child(zone_view)


func _build_enemies() -> void:
	var appearances := CharacterAppearance.load_json(APPEARANCES_PATH)
	for row_idx in ENEMY_IDS.size():
		_build_row(appearances, row_idx)


func _build_row(appearances: Dictionary, row_idx: int) -> void:
	var enemy_id := ENEMY_IDS[row_idx]
	var enemy := _registry.get_entry("enemies", enemy_id)
	var appearance := CharacterAppearance.get_appearance(appearances, str(enemy.get("appearance", "")))
	var layout_path := EntityView.layout_path_for(str(enemy.get("layout", "")))
	var weapon_layer := ROW_WEAPON_LAYERS[row_idx]
	for col_idx in COLUMN_ANIMS.size():
		var anim := COLUMN_ANIMS[col_idx]
		var sprite := LayeredSprite.new(layout_path)
		if sprite.layout.is_empty():
			sprite.free()
			continue
		if not sprite.has_animation(anim):
			# Only the boss has the phase 2 scream rows; leave the other cells empty.
			sprite.free()
			continue
		var built := CharacterAppearance.build_textures(appearance, sprite.layout)
		var textures: Dictionary = built.get("layers", {})
		if not weapon_layer.is_empty() and textures.has(weapon_layer):
			# Alternate weapon sheet on the same body, like the in-game phase swap.
			textures["weapon"] = textures[weapon_layer]
		sprite.set_layer_textures(textures)
		sprite.position = _tile_centre(Vector2(COLUMN_TILES[col_idx], ROW_TILES[row_idx]))
		sprite.play(anim, AnimState.DIR_DOWN)
		var frame := COLUMN_FRAMES[col_idx]
		if anim == AnimState.ANIM_SLASH and weapon_layer == PHASE2_WEAPON_LAYER:
			frame = CLEAVER_SLASH_FRAME
		sprite.set_frame(frame)
		_comparison_sprites.append(sprite)
		_comparison_scales.append(EntityView.view_scale_from_entry(enemy))
		_apply_scale(sprite, _comparison_scales.back())
		sprite.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(sprite)


func _build_camera() -> void:
	var camera := Camera2D.new()
	camera.name = "Camera"
	camera.position = Vector2(CAMERA_TILE.x, CAMERA_TILE.y) * float(TILE_PX)
	camera.zoom = Vector2(CAMERA_ZOOM, CAMERA_ZOOM)
	add_child(camera)
	camera.make_current()


func _add_labels() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Labels"
	add_child(layer)
	_scale_label = Label.new()
	_scale_label.position = Vector2(220, 8)
	_scale_label.add_theme_font_size_override("font_size", 20)
	layer.add_child(_scale_label)
	_update_scale_label()
	for col_idx in COLUMN_ANIMS.size():
		_add_label(layer, COLUMN_ANIMS[col_idx], Vector2(_column_screen_x(col_idx) - 26, 40), 18)
	for row_idx in ENEMY_IDS.size():
		var display_name := str(_registry.get_entry("enemies", ENEMY_IDS[row_idx]).get("name", ENEMY_IDS[row_idx]))
		_add_label(layer, display_name + ROW_LABEL_SUFFIXES[row_idx], Vector2(20, _row_screen_y(ROW_TILES[row_idx]) - 36), 18)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		set_gameplay_scale(not gameplay_scale)


func set_gameplay_scale(enabled: bool) -> void:
	gameplay_scale = enabled
	for i in _comparison_sprites.size():
		_apply_scale(_comparison_sprites[i], _comparison_scales[i])
	_update_scale_label()


func _apply_scale(sprite: LayeredSprite, configured_scale: float) -> void:
	var value := configured_scale if gameplay_scale else 1.0
	sprite.scale = Vector2(value, value)


func _update_scale_label() -> void:
	if _scale_label == null:
		return
	var mode := "configured gameplay" if gameplay_scale else "equal"
	_scale_label.text = "Floor 1 enemies  -  %s scale  -  G to toggle" % mode


func _add_label(layer: CanvasLayer, text: String, pos: Vector2, font_size: int) -> void:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.94, 0.94, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.07))
	label.add_theme_constant_override("outline_size", 5)
	layer.add_child(label)


func _tile_centre(tile: Vector2) -> Vector2:
	return (tile + Vector2(0.5, 0.5)) * float(TILE_PX)


func _column_screen_x(col_idx: int) -> float:
	var world_x := _tile_centre(Vector2(COLUMN_TILES[col_idx], 0.0)).x
	return 640.0 + (world_x - CAMERA_TILE.x * float(TILE_PX)) * CAMERA_ZOOM


func _row_screen_y(row_tile: float) -> float:
	var world_y := _tile_centre(Vector2(0.0, row_tile)).y
	return 360.0 + (world_y - CAMERA_TILE.y * float(TILE_PX)) * CAMERA_ZOOM

