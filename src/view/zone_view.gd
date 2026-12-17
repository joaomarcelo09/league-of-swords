class_name ZoneView
extends TileMapLayer

const DEFAULT_TILE_PX: int = 32
const TERRAIN_SAMPLING_SHADER := preload("res://src/view/terrain_sampling.gdshader")
const ATLAS_SOURCE_ID: int = 0
const RUIN_SOURCE_ID: int = 1
const RUIN_TEXTURE_PATH: String = "res://assets/tiles/guardian_ruin.svg"
const GUARDIAN_ROOM_SOURCE_ID: int = 2
const GUARDIAN_ROOM_TEXTURE_PATH: String = "res://assets/tiles/guardian_room.svg"
const ENTRANCE_SOURCE_ID: int = 3
const ENTRANCE_TEXTURE_PATH: String = "res://assets/tiles/guardian_entrance.svg"
const ARENA_SOURCE_ID: int = 4
const ARENA_TEXTURE_PATH: String = "res://assets/tiles/gorvak_arena.svg"
const SHOP_CUE_SOURCE_ID: int = 5
const SHOP_CUE_TEXTURE_PATH: String = "res://assets/tiles/shop_cues.svg"
const ARCHITECTURE_TEXTURE_PATH: String = "res://assets/tiles/architecture.png"
const ROAD_EDGE_SOURCE_ID: int = 6
const ROAD_EDGE_TEXTURE_PATH: String = "res://assets/tiles/road_edges.svg"
const ROUTE_TEXTURE_PATH: String = "res://assets/tiles/routes.png"
const FOLIAGE_SOURCE_ID: int = 7
const FOLIAGE_TEXTURE_PATH: String = "res://assets/tiles/foliage.png"
const FOLIAGE_COORDS := {"tree": Vector2i(0, 0), "grass_tuft": Vector2i(1, 0), "rock": Vector2i(2, 0)}
const SMITH_CUE_SOURCE_ID: int = 8
const SMITH_CUE_TEXTURE_PATH: String = "res://assets/tiles/smith_cues.svg"
const APOTHECARY_CUE_SOURCE_ID: int = 9
const APOTHECARY_CUE_TEXTURE_PATH: String = "res://assets/tiles/apothecary_cues.svg"
const WATCHKEEPER_CUE_SOURCE_ID: int = 10
const WATCHKEEPER_CUE_TEXTURE_PATH: String = "res://assets/tiles/watchkeeper_cues.svg"
const CARTOGRAPHER_CUE_SOURCE_ID: int = 11
const CARTOGRAPHER_CUE_TEXTURE_PATH: String = "res://assets/tiles/cartographer_cues.svg"
const SAFETY_NOTICE_SOURCE_ID: int = 13
const SAFETY_NOTICE_TEXTURE_PATH: String = "res://assets/tiles/safety_notice.svg"
const ROUTE_NOTES_SOURCE_ID: int = 12
const ROUTE_NOTES_TEXTURE_PATH: String = "res://assets/tiles/route_notes.svg"
const TAVI_CUE_SOURCE_ID: int = 16
const TAVI_CUE_TEXTURE_PATH: String = "res://assets/tiles/tavi_cues.svg"
const RUIN_WAYFINDING_SOURCE_ID: int = 14
const RUIN_WAYFINDING_TEXTURE_PATH: String = "res://assets/tiles/ruin_wayfinding.svg"
const EASTERN_BEACON_SOURCE_ID: int = 15
const EASTERN_BEACON_TEXTURE_PATH: String = "res://assets/tiles/eastern_beacon.svg"
const PROP_TEXTURE_PATH := "res://assets/tiles/landmark_props.png"
const PROP_ANIMATION_PATH := "res://assets/tiles/prop_animation.png"
const PROP_ANIMATION_SOURCE_ID := 1
const PROP_ANIMATION_INTERVAL_MS := 350
const PROP_COORDS := {
	"fountain": Vector2i(2, 2), "torch": Vector2i(3, 2), "bones": Vector2i(4, 2),
	"crate": Vector2i(5, 2), "barrel": Vector2i(6, 2), "rubble": Vector2i(7, 2),
	"tower": Vector2i(4, 3),
}
const LANDMARK_ORIGINS := {"fountain": Vector2i(6, 4), "tower": Vector2i(0, 4)}
const LANDMARK_INSETS := {"fountain": [0, 0], "tower": [2, 1, 0, 0, 1, 2]}
const ROAD_EDGE_DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const RUIN_LAYER_NAMES := ["Foundation", "Shadow", "Stairs", "Walls", "Pillars", "Decoration"]

## Tileset JSON read on first build unless load_tileset() was called (tests may point
## this at a user:// file). Atlas, tile coords, fallback and variants all come from it.
var tileset_path: String = TilesetData.DEFAULT_PATH
var tileset: TilesetData = null

var tile_px: int = DEFAULT_TILE_PX
var current_zone: Zone = null

## Props layer (JGT-80): a child TileMapLayer sharing this TileSet. As a child it draws
## after (above) the ground; the Entities node is a later sibling of ZoneView in main,
## so props stay below entities. Purely visual: walkability is the zone legend's.
var decor_layer: TileMapLayer = null
var shop_cue_layer: TileMapLayer = null
var profession_decor_layer: TileMapLayer = null
var profession_sign_layer: TileMapLayer = null
var _profession_source_set: TileSet = null
var ruin_layers: Array[TileMapLayer] = []
var entrance_layer: TileMapLayer = null
var guardian_room_layer: TileMapLayer = null
var arena_layer: TileMapLayer = null
var _ruin_source_set: TileSet = null
var _entrance_source_set: TileSet = null
var _guardian_room_source_set: TileSet = null
var _arena_source_set: TileSet = null
var road_edge_layers: Array[TileMapLayer] = []
var path_shoulder_layer: TileMapLayer = null
var fork_labels: Array[Label] = []

const DECOR_LAYER_NAME: String = "DecorLayer"

# Decor ids already warned about (missing from the tileset), to warn once per id.
var _warned_decor: Dictionary = {}

# True when balance.json view.tile_px set tile_px: it then wins over the tileset tile_px.
var _tile_px_from_balance: bool = false
var _atlas_source: TileSetAtlasSource
var _atlas_fallback: Vector2i
var _base_ground: TileMapLayer
var _base_decor: TileMapLayer
var _architecture: TileMapLayer
var _parapet_backing: TileMapLayer
var _generic_shop_cues: TileMapLayer
var _foliage: TileMapLayer
var _props: TileMapLayer
var prop_animation_path: String = PROP_ANIMATION_PATH
var _animated_props: Array[Dictionary] = []
var _animation_tick: int = -1
var _road_edge_set: TileSet
var _path_shoulder_set: TileSet
var _terrain_sets: Dictionary = {}
var _terrain_layers: Dictionary = {}
static var _terrain_sampling_material: ShaderMaterial


func _init(p_registry: DataRegistry = null) -> void:
	if p_registry != null:
		setup(p_registry)


func setup(registry: DataRegistry) -> void:
	if registry == null:
		return
	var px_val: Variant = registry.get_balance("view.tile_px")
	if px_val != null and int(px_val) > 0:
		tile_px = int(px_val)
		_tile_px_from_balance = true


## Loads the tileset JSON at path (missing/invalid file -> built-in default, no crash).
## Drops any already built TileSet so the next build() uses the new data.
func load_tileset(path: String = tileset_path) -> TilesetData:
	tileset_path = path
	tileset = TilesetData.load_file(path)
	if not _tile_px_from_balance:
		tile_px = tileset.tile_px
	tile_set = null
	return tileset


func build(zone: Zone, neighbor_type: Callable = Callable(), tile_offset: Vector2i = Vector2i.ZERO, neighbor_decor: Callable = Callable()) -> void:
	current_zone = zone
	_animated_props.clear()
	_animation_tick = -1
	if tileset == null:
		load_tileset(tileset_path)
	_ensure_tileset()
	clear()
	decor_layer.clear()
	if _props != null:
		_props.clear()
	if _foliage != null:
		_foliage.clear()
	if _architecture != null:
		_architecture.clear()
	if _parapet_backing != null:
		_parapet_backing.clear()
	if _generic_shop_cues != null:
		_generic_shop_cues.clear()
	shop_cue_layer.clear()
	_clear_profession_layers()
	if _base_ground != self:
		_base_ground.clear()
		_base_decor.clear()
	for layer: TileMapLayer in _terrain_layers.values():
		layer.clear()
	for label: Label in fork_labels:
		label.free()
	fork_labels.clear()
	for layer: TileMapLayer in road_edge_layers:
		if layer != null:
			layer.free()
	road_edge_layers.clear()
	road_edge_layers.resize(ROAD_EDGE_DIRECTIONS.size())
	if path_shoulder_layer != null:
		path_shoulder_layer.free()
		path_shoulder_layer = null
	for layer: TileMapLayer in ruin_layers:
		layer.clear()
	if entrance_layer != null:
		entrance_layer.clear()
	if guardian_room_layer != null:
		guardian_room_layer.free()
		guardian_room_layer = null
	if arena_layer != null:
		arena_layer.free()
		arena_layer = null
	if zone == null:
		_remove_unused_terrain_layers()
		return

	var tavi_house := false
	for npc: Dictionary in zone.npcs:
		if npc.get("id", "") == "floor1_city_merchant":
			tavi_house = true
	var guardian_room := false
	for spawn: Dictionary in zone.spawns:
		if spawn.get("id", "") == "floor1_ruin_guardian":
			guardian_room = true
	var arena := _arena_bounds(zone)
	var landmark_cells: Dictionary = {}
	for y in range(zone.height):
		for x in range(zone.width):
			var t := Vector2i(x, y)
			var type_name := zone.tile_type(t)
			var decor_id := zone.decor_at(t)
			if arena.has_point(t) and zone.is_walkable(t):
				_set_arena_cell(t, _arena_tile(t, arena))
			elif decor_id not in ["guardian_room_wall", "guardian_room_floor"]:
				_build_ground(t, type_name, tile_offset, decor_id != "guardian_hole")
				if type_name == "path" and decor_id != "guardian_hole" and _path_shoulder_set != null:
					_build_path_shoulder(zone, t, tile_offset, neighbor_type)
			if type_name == "road" and tileset_path == TilesetData.DEFAULT_PATH:
				_build_road_edges(zone, t, neighbor_type)
			if _generic_shop_cues != null:
				if decor_id.begins_with("shop_awning_"):
					_generic_shop_cues.set_cell(t, SHOP_CUE_SOURCE_ID, Vector2i(1, 0))
				elif decor_id == "shop_parapet_l":
					_generic_shop_cues.set_cell(t, SHOP_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "house_b_wall" and zone.decor_at(t + Vector2i.RIGHT) == "house_b_door" and zone.decor_at(t + Vector2i(1, -1)) == "shop_parapet_m":
				_ensure_profession_layers()
				profession_sign_layer.set_cell(t, TAVI_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "shop_wall_smith":
				_set_profession_cue(shop_cue_layer, t, SMITH_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "shop_wall_apothecary":
				_set_profession_cue(shop_cue_layer, t, APOTHECARY_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "house_b_wall_watchkeeper":
				_set_profession_cue(shop_cue_layer, t, WATCHKEEPER_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "house_a_wall_cartographer":
				_set_profession_cue(shop_cue_layer, t, CARTOGRAPHER_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id in ["ruin_way_north", "ruin_way_south", "eastern_fork"]:
				var direction := ["ruin_way_north", "ruin_way_south", "eastern_fork"].find(decor_id)
				decor_layer.set_cell(t, RUIN_WAYFINDING_SOURCE_ID, Vector2i(direction, 0))
				if _foliage != null:
					_foliage.set_cell(t, RUIN_WAYFINDING_SOURCE_ID, Vector2i(direction, 0))
				else:
					_set_profession_cue(decor_layer, t, RUIN_WAYFINDING_SOURCE_ID, Vector2i(direction, 0))
				if decor_id == "eastern_fork":
					_build_fork_label(t)
				continue
			if decor_id == "eastern_beacon":
				decor_layer.set_cell(t, EASTERN_BEACON_SOURCE_ID, Vector2i.ZERO)
				continue
			if tavi_house and t == Vector2i(5, 6):
				_ensure_profession_layers()
				profession_decor_layer.set_cell(t, TAVI_CUE_SOURCE_ID, Vector2i(1, 0))
			if tavi_house and decor_id in ["crate", "barrel"]:
				_ensure_profession_layers()
				var cue := 2 if decor_id == "crate" else 3
				profession_decor_layer.set_cell(t, TAVI_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id == "watchkeeper_notice":
				_set_profession_cue(decor_layer, t, SAFETY_NOTICE_SOURCE_ID, Vector2i.ZERO)
				continue
			if decor_id == "cartographer_route_notes":
				_set_profession_cue(decor_layer, t, ROUTE_NOTES_SOURCE_ID, Vector2i.ZERO)
				continue
			if decor_id in ["cartographer_map", "cartographer_scrolls", "cartographer_exit"]:
				var cue := ["cartographer_map", "cartographer_scrolls", "cartographer_exit"].find(decor_id) + 1
				_set_profession_cue(decor_layer, t, CARTOGRAPHER_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id in ["watchkeeper_map", "watchkeeper_exit"]:
				var cue := 1 if decor_id == "watchkeeper_map" else 2
				_set_profession_cue(decor_layer, t, WATCHKEEPER_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id in ["apothecary_shelf", "apothecary_herbs", "apothecary_exit"]:
				var cue := ["apothecary_exit", "apothecary_shelf", "apothecary_herbs"].find(decor_id) + 1
				_set_profession_cue(decor_layer, t, APOTHECARY_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id in ["workshop_forge", "workshop_anvil"]:
				var cue := Vector2i(2, 0) if decor_id == "workshop_forge" else Vector2i(3, 0)
				_set_profession_cue(decor_layer, t, SMITH_CUE_SOURCE_ID, cue)
				continue
			if decor_id == "workshop_exit":
				_set_profession_cue(shop_cue_layer, t, SMITH_CUE_SOURCE_ID, Vector2i(1, 0))
				continue
			if decor_id == "guardian_room_wall":
				_set_guardian_room_cell(t, Vector2i(2, 0))
				continue
			if decor_id == "guardian_room_floor":
				var variant := (x + y * 3) % 2
				if x % 6 == 3 and y % 5 == 2:
					variant = 3
				if guardian_room and t == Vector2i(10, 14):
					variant = 4
				_set_guardian_room_cell(t, Vector2i(variant, 0))
				continue
			if decor_id.is_empty():
				continue
			if decor_id == "guardian_hole":
				_build_ruin(t)
			elif tileset.has_decor(decor_id):
				if decor_id == "shop_parapet_m" and zone.decor_at(t + Vector2i.DOWN) == "house_b_door":
					_place_parapet_backing(t)
				if _foliage != null and FOLIAGE_COORDS.has(decor_id):
					_foliage.set_cell(t, FOLIAGE_SOURCE_ID, FOLIAGE_COORDS[decor_id])
				else:
					var coord := tileset.decor_coords(decor_id)
					if _props != null and PROP_COORDS.get(decor_id) == coord:
						var prop_coord := _prop_coord(zone, t, decor_id, neighbor_decor, landmark_cells)
						_props.set_cell(t, ATLAS_SOURCE_ID, prop_coord)
						_register_animated_prop(t, tile_offset, decor_id, prop_coord)
						continue
					if _architecture != null and is_architecture_decor(decor_id):
						var source := _architecture.tile_set.get_source(ATLAS_SOURCE_ID) as TileSetAtlasSource
						if source.has_tile(coord):
							_architecture.set_cell(t, ATLAS_SOURCE_ID, coord)
							continue
					if _atlas_source.has_tile(coord):
						_base_decor.set_cell(t, ATLAS_SOURCE_ID, coord)
			elif not _warned_decor.has(decor_id):
				# Unknown decor id: draw nothing (ground tile still shows), warn once.
				_warned_decor[decor_id] = true
				push_warning("ZoneView: decor id '%s' not in tileset %s, skipped" % [decor_id, tileset_path])
	_remove_unused_terrain_layers()


func _register_animated_prop(tile: Vector2i, offset: Vector2i, decor_id: String, coord: Vector2i) -> void:
	if not _props.tile_set.has_source(PROP_ANIMATION_SOURCE_ID):
		return
	if decor_id not in ["fountain", "torch"]:
		return
	var part := Vector2i.ZERO
	var joined := decor_id == "fountain" and coord != PROP_COORDS["fountain"]
	if joined:
		part = coord - LANDMARK_ORIGINS["fountain"]
	var origin := tile + offset - part
	var phase := posmod(origin.x * 7 + origin.y * 11, 3)
	_animated_props.append({"tile": tile, "id": decor_id, "part": part, "joined": joined, "phase": phase})


func _process(_delta: float) -> void:
	if _animated_props.is_empty():
		return
	var tick := int(Time.get_ticks_msec() / PROP_ANIMATION_INTERVAL_MS)
	if tick == _animation_tick:
		return
	_animation_tick = tick
	_update_prop_animation(tick)


func _update_prop_animation(tick: int) -> void:
	for prop: Dictionary in _animated_props:
		var frame := posmod(tick + int(prop["phase"]), 3)
		var coord := Vector2i(frame, 2)
		if prop["id"] == "fountain":
			coord = Vector2i(frame * 2, 0) + prop["part"] if prop["joined"] else Vector2i(frame + 3, 2)
		_props.set_cell(prop["tile"], PROP_ANIMATION_SOURCE_ID, coord)


func _prop_coord(zone: Zone, tile: Vector2i, decor_id: String, neighbor_decor: Callable, cached: Dictionary) -> Vector2i:
	if LANDMARK_ORIGINS.has(decor_id) and not cached.has(tile):
		_resolve_landmark(zone, tile, decor_id, neighbor_decor, cached)
	return cached.get(tile, PROP_COORDS[decor_id])


func _resolve_landmark(zone: Zone, tile: Vector2i, decor_id: String, neighbor_decor: Callable, cached: Dictionary) -> void:
	var insets: Array = LANDMARK_INSETS[decor_id]
	var side := insets.size()
	var origin := tile
	var cells: Array[Vector2i] = [tile]
	var visited := {tile: true}
	var index := 0
	while index < cells.size():
		var cell := cells[index]
		index += 1
		origin = origin.min(cell)
		for direction: Vector2i in ROAD_EDGE_DIRECTIONS:
			var adjacent := cell + direction
			if visited.has(adjacent):
				continue
			visited[adjacent] = true
			var adjacent_id := zone.decor_at(adjacent)
			if not zone.is_in_bounds(adjacent) and neighbor_decor.is_valid():
				adjacent_id = neighbor_decor.call(adjacent)
			if adjacent_id == decor_id:
				cells.append(adjacent)
		if cells.size() > side * side:
			break

	var expected: Array[Vector2i] = []
	for y in range(side):
		for x in range(insets[y], side - insets[y]):
			expected.append(origin + Vector2i(x, y))
	var matches := cells.size() == expected.size() and expected.all(func(cell: Vector2i) -> bool: return cells.has(cell))
	var atlas_origin: Vector2i = LANDMARK_ORIGINS[decor_id]
	for cell: Vector2i in cells:
		cached[cell] = atlas_origin + cell - origin if matches else PROP_COORDS[decor_id]


func _build_ground(tile: Vector2i, type_name: String, tile_offset: Vector2i, use_terrain_source: bool) -> void:
	var family := type_name
	var mapped := tileset.tiles.has(type_name) or tileset.variants.has(type_name)
	var terrain := tileset.terrain_sources.has(type_name) and not (tileset.is_default and type_name in ["gate", "gate_post"])
	if not mapped and not terrain:
		family = TilesetData.FALLBACK_TERRAIN
	if use_terrain_source and _terrain_sets.has(family):
		var layer: TileMapLayer = _terrain_layers.get(family)
		if layer == null:
			var layer_name := "TerrainFallback" if family == TilesetData.FALLBACK_TERRAIN else "Terrain_" + family
			layer = _source_layer(self, layer_name, _terrain_sets[family])
			move_child(layer, _terrain_layers.size() + int(_base_ground != self))
			_terrain_layers[family] = layer
		var coords: Array[Vector2i] = tileset.terrain_sources[family]["variants"]
		var index := TilesetData.variant_index(tile_offset + tile, coords.size())
		layer.set_cell(tile, ATLAS_SOURCE_ID, coords[index])
		return
	var coord := tileset.coords_for(type_name, tile)
	if not _atlas_source.has_tile(coord):
		coord = _atlas_fallback
	_base_ground.set_cell(tile, ATLAS_SOURCE_ID, coord)


func _remove_unused_terrain_layers() -> void:
	for family: String in _terrain_layers.keys():
		var layer: TileMapLayer = _terrain_layers[family]
		if layer.get_used_cells().is_empty():
			layer.free()
			_terrain_layers.erase(family)


func _build_fork_label(tile: Vector2i) -> void:
	var label := Label.new()
	label.name = "EasternForkLabel"
	label.text = "< CITY\nRUIN >\nBOSS v"
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.73))
	label.add_theme_color_override("font_outline_color", Color(0.15, 0.09, 0.05))
	label.add_theme_constant_override("outline_size", 2)
	label.add_theme_constant_override("line_spacing", -2)
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color(0.12, 0.16, 0.14, 0.9)
	label.add_theme_stylebox_override("normal", backing)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	decor_layer.add_child(label)
	var left := minf(-34.0, 6.0 - label.get_combined_minimum_size().x)
	label.position = Vector2(tile * tile_px) + Vector2(left, 36)
	fork_labels.append(label)


func _build_road_edges(zone: Zone, tile: Vector2i, neighbor_type: Callable) -> void:
	for index in range(ROAD_EDGE_DIRECTIONS.size()):
		var neighbor := tile + ROAD_EDGE_DIRECTIONS[index]
		var type_name := _neighbor_terrain(zone, neighbor, neighbor_type)
		if type_name == "grass" and _road_edge_set != null:
			if road_edge_layers[index] == null:
				var layer := _source_layer(self, "RoadEdge%d" % index, _road_edge_set)
				var insertion_index := _terrain_layers.size() + int(_base_ground != self)
				for previous in range(index):
					if road_edge_layers[previous] != null:
						insertion_index += 1
				move_child(layer, insertion_index)
				road_edge_layers[index] = layer
			road_edge_layers[index].set_cell(tile, ROAD_EDGE_SOURCE_ID, Vector2i(index, 0))


func _neighbor_terrain(zone: Zone, neighbor: Vector2i, neighbor_type: Callable) -> String:
	var type_name := zone.tile_type(neighbor)
	if not zone.is_in_bounds(neighbor) and neighbor_type.is_valid():
		return str(neighbor_type.call(neighbor))
	return type_name


func _build_path_shoulder(zone: Zone, tile: Vector2i, tile_offset: Vector2i, neighbor_type: Callable) -> void:
	var mask := 0
	for index in range(ROAD_EDGE_DIRECTIONS.size()):
		if _neighbor_terrain(zone, tile + ROAD_EDGE_DIRECTIONS[index], neighbor_type) == "grass":
			mask |= 1 << index
	if mask == 0:
		return
	if path_shoulder_layer == null:
		path_shoulder_layer = _source_layer(self, "PathShoulders", _path_shoulder_set)
		move_child(path_shoulder_layer, decor_layer.get_index())
	var count: int = tileset.terrain_sources["path"]["variants"].size()
	var variant := TilesetData.variant_index(tile_offset + tile, count)
	path_shoulder_layer.set_cell(tile, ATLAS_SOURCE_ID, Vector2i(mask - 1, variant + 1))


func _set_arena_cell(tile: Vector2i, coord: Vector2i) -> void:
	set_cell(tile, ARENA_SOURCE_ID, coord)
	if arena_layer == null:
		arena_layer = _source_layer(self, "Arena", _arena_source_set)
		arena_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		move_child(arena_layer, 0)
	arena_layer.set_cell(tile, ARENA_SOURCE_ID, coord)


func _arena_bounds(zone: Zone) -> Rect2i:
	for spawn: Dictionary in zone.boss_spawns():
		var bounds: Variant = spawn.get("arena_visual_bounds", [])
		if bounds is Array and bounds.size() == 4:
			return Rect2i(int(bounds[0]), int(bounds[1]), int(bounds[2]), int(bounds[3]))
	return Rect2i()


func _arena_tile(t: Vector2i, bounds: Rect2i) -> Vector2i:
	var horizontal := t.y == bounds.position.y or t.y == bounds.end.y - 1
	var vertical := t.x == bounds.position.x or t.x == bounds.end.x - 1
	if horizontal and vertical:
		return Vector2i(3, 0)
	if horizontal:
		return Vector2i(1, 0)
	if vertical:
		return Vector2i(2, 0)
	return Vector2i.ZERO


func _build_ruin(entrance: Vector2i) -> void:
	if ruin_layers.is_empty():
		for layer_name: String in RUIN_LAYER_NAMES:
			var layer := _source_layer(self, "Ruin" + layer_name, _ruin_source_set)
			layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			ruin_layers.append(layer)
	for index in range(ruin_layers.size()):
		var layer := ruin_layers[index]
		layer.tile_set = _ruin_source_set
		layer.scale = Vector2.ONE * (float(tile_px) / 64.0)
		for y in range(3):
			for x in range(3):
				layer.set_cell(entrance + Vector2i(x - 1, y - 2), RUIN_SOURCE_ID, Vector2i(x, index * 3 + y))
	if entrance_layer == null:
		entrance_layer = _source_layer(self, "RuinEntrance", _entrance_source_set)
		entrance_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	entrance_layer.tile_set = _entrance_source_set
	entrance_layer.scale = Vector2.ONE * (float(tile_px) / 64.0)
	entrance_layer.set_cell(entrance, ENTRANCE_SOURCE_ID, Vector2i.ZERO)


func _set_guardian_room_cell(tile: Vector2i, coord: Vector2i) -> void:
	set_cell(tile, GUARDIAN_ROOM_SOURCE_ID, coord)
	if guardian_room_layer == null:
		guardian_room_layer = _source_layer(self, "GuardianRoom", _guardian_room_source_set)
		guardian_room_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		move_child(guardian_room_layer, 0)
	guardian_room_layer.set_cell(tile, GUARDIAN_ROOM_SOURCE_ID, coord)


func _ensure_decor_layer() -> void:
	if decor_layer == null:
		decor_layer = TileMapLayer.new()
		decor_layer.name = DECOR_LAYER_NAME
		add_child(decor_layer)
	decor_layer.tile_set = tile_set
	if shop_cue_layer == null:
		shop_cue_layer = TileMapLayer.new()
		shop_cue_layer.name = "ShopCueLayer"
		decor_layer.add_child(shop_cue_layer)
	shop_cue_layer.tile_set = tile_set


func _set_profession_cue(layer: TileMapLayer, tile: Vector2i, source_id: int, coord: Vector2i) -> void:
	layer.set_cell(tile, source_id, coord)
	_ensure_profession_layers()
	var visual := profession_sign_layer if layer == shop_cue_layer else profession_decor_layer
	visual.set_cell(tile, source_id, coord)


func _clear_profession_layers() -> void:
	for layer: TileMapLayer in [profession_decor_layer, profession_sign_layer]:
		if layer != null:
			layer.clear()
			if layer.get_parent() != null:
				layer.get_parent().remove_child(layer)


func _ensure_profession_layers() -> void:
	if profession_decor_layer == null:
		profession_decor_layer = _source_layer(decor_layer, "ProfessionDecor", _profession_source_set)
		profession_sign_layer = _source_layer(shop_cue_layer, "ProfessionSigns", _profession_source_set)
		decor_layer.move_child(profession_decor_layer, 1)
	elif profession_decor_layer.get_parent() == null:
		decor_layer.add_child(profession_decor_layer)
		shop_cue_layer.add_child(profession_sign_layer)
		decor_layer.move_child(profession_decor_layer, 1)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for layer: TileMapLayer in [profession_decor_layer, profession_sign_layer]:
			if layer != null and layer.get_parent() == null:
				layer.free()


func _reset_profession_layers() -> void:
	if profession_decor_layer != null:
		profession_decor_layer.free()
		profession_sign_layer.free()
		profession_decor_layer = null
		profession_sign_layer = null
	var source_set := TileSet.new()
	source_set.tile_size = Vector2i(64, 64)
	for source_id: int in [SMITH_CUE_SOURCE_ID, APOTHECARY_CUE_SOURCE_ID, WATCHKEEPER_CUE_SOURCE_ID, CARTOGRAPHER_CUE_SOURCE_ID, SAFETY_NOTICE_SOURCE_ID, ROUTE_NOTES_SOURCE_ID, TAVI_CUE_SOURCE_ID, RUIN_WAYFINDING_SOURCE_ID]:
		var marker := tile_set.get_source(source_id) as TileSetAtlasSource
		var visual := TileSetAtlasSource.new()
		visual.texture = marker.texture
		visual.texture_region_size = Vector2i(64, 64)
		for index in range(marker.get_tiles_count()):
			var coord := marker.get_tile_id(index)
			visual.create_tile(coord)
			marker.get_tile_data(coord, 0).modulate = Color.TRANSPARENT
		source_set.add_source(visual, source_id)
	_profession_source_set = source_set


func _load_atlas(path: String, source_px: int, coords: Array[Vector2i]) -> TileSetAtlasSource:
	var tex: Texture2D
	if ResourceLoader.exists(path, "Texture2D"):
		tex = load(path) as Texture2D
	if tex == null:
		return null
	return _make_atlas(tex, source_px, coords)


func _make_atlas(tex: Texture2D, source_px: int, coords: Array[Vector2i]) -> TileSetAtlasSource:
	var source := TileSetAtlasSource.new()
	source.texture = tex
	source.texture_region_size = Vector2i(source_px, source_px)
	var grid := source.get_atlas_grid_size()
	for coord: Vector2i in coords:
		if Rect2i(Vector2i.ZERO, grid).has_point(coord) and not source.has_tile(coord):
			source.create_tile(coord)
	return source


func _grey_atlas(source_px: int, coords: Array[Vector2i]) -> TileSetAtlasSource:
	var grid := Vector2i.ONE
	for coord: Vector2i in coords:
		if (coord.x + 1.0) * source_px > 1024 or (coord.y + 1.0) * source_px > 1024:
			grid = Vector2i.ONE
			break
		grid = grid.max(coord + Vector2i.ONE)
	var img := Image.create(grid.x * source_px, grid.y * source_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2))
	var grey_coords := coords.duplicate()
	if not grey_coords.has(Vector2i.ZERO):
		grey_coords.append(Vector2i.ZERO)
	return _make_atlas(ImageTexture.create_from_image(img), source_px, grey_coords)


func _source_tileset(source: TileSetAtlasSource, source_id: int = ATLAS_SOURCE_ID) -> TileSet:
	var source_set := TileSet.new()
	source_set.tile_size = source.texture_region_size
	source_set.add_source(source, source_id)
	return source_set


func _source_layer(parent: TileMapLayer, layer_name: String, source_set: TileSet) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = source_set
	layer.scale = Vector2.ONE * (float(tile_px) / source_set.tile_size.x)
	if tile_px == DEFAULT_TILE_PX and source_set.tile_size == Vector2i(64, 64):
		if _terrain_sampling_material == null:
			_terrain_sampling_material = ShaderMaterial.new()
			_terrain_sampling_material.shader = TERRAIN_SAMPLING_SHADER
		layer.material = _terrain_sampling_material
	parent.add_child(layer)
	return layer


func _reset_terrain_layers(source_px: int) -> void:
	for layer: TileMapLayer in _terrain_layers.values():
		layer.free()
	_terrain_layers.clear()
	_terrain_sets.clear()
	if _base_ground != null and _base_ground != self:
		_base_ground.free()
		_base_decor.free()
	_base_ground = self
	_base_decor = decor_layer
	if source_px != tile_px:
		var source_set := _source_tileset(_atlas_source)
		_base_ground = _source_layer(self, "AtlasGround", source_set)
		_base_decor = _source_layer(decor_layer, "AtlasDecor", source_set)
		_base_decor.show_behind_parent = true
		move_child(_base_ground, 0)
		decor_layer.move_child(_base_decor, 0)
	for family: String in tileset.terrain_sources:
		var data: Dictionary = tileset.terrain_sources[family]
		if data["atlas"] == PROP_TEXTURE_PATH and not tileset.tiles.has(family):
			continue
		var coords: Array[Vector2i] = data["variants"]
		var source := _load_atlas(data["atlas"], data["source_tile_px"], coords)
		if source == null or coords.any(func(coord: Vector2i) -> bool: return not source.has_tile(coord)):
			push_warning("ZoneView: unusable terrain atlas for '%s': %s" % [family, data["atlas"]])
			continue
		_terrain_sets[family] = _source_tileset(source)
	_load_path_shoulders()


func _load_path_shoulders() -> void:
	_path_shoulder_set = null
	var path_set: TileSet = _terrain_sets.get("path")
	if path_set == null or tileset.terrain_sources["path"]["atlas"] != ROUTE_TEXTURE_PATH:
		return
	var path_source := path_set.get_source(ATLAS_SOURCE_ID) as TileSetAtlasSource
	var coords: Array[Vector2i] = []
	var count: int = tileset.terrain_sources["path"]["variants"].size()
	for y in range(1, count + 1):
		for x in range((1 << ROAD_EDGE_DIRECTIONS.size()) - 1):
			coords.append(Vector2i(x, y))
	var shoulder_source := _make_atlas(path_source.texture, path_source.texture_region_size.x, coords)
	if shoulder_source.has_tile(coords.back()):
		_path_shoulder_set = _source_tileset(shoulder_source)


func _ensure_tileset() -> void:
	if tile_set != null:
		return

	var coords: Array[Vector2i] = tileset.all_coords()
	var source_px := tileset.source_tile_px if tileset.source_tile_px > 0 else tile_px
	_atlas_source = _load_atlas(tileset.atlas_path, source_px, coords)
	if _atlas_source == null or not _atlas_source.has_tile(tileset.fallback):
		push_warning("ZoneView: unusable base atlas %s" % tileset.atlas_path)
		_atlas_source = _grey_atlas(source_px, coords)
	_atlas_fallback = tileset.fallback if _atlas_source.has_tile(tileset.fallback) else Vector2i.ZERO
	var ts := TileSet.new()
	ts.tile_size = Vector2i(tile_px, tile_px)
	if source_px == tile_px:
		ts.add_source(_atlas_source, ATLAS_SOURCE_ID)
	var ruin_source := TileSetAtlasSource.new()
	ruin_source.texture = load(RUIN_TEXTURE_PATH) as Texture2D
	ruin_source.texture_region_size = Vector2i(64, 64)
	for y in range(18):
		for x in range(3):
			ruin_source.create_tile(Vector2i(x, y))
	ts.add_source(ruin_source, RUIN_SOURCE_ID)
	_ruin_source_set = _source_tileset(ruin_source.duplicate() as TileSetAtlasSource, RUIN_SOURCE_ID)
	var room_source := TileSetAtlasSource.new()
	room_source.texture = load(GUARDIAN_ROOM_TEXTURE_PATH) as Texture2D
	room_source.texture_region_size = Vector2i(64, 64)
	for x in range(5):
		room_source.create_tile(Vector2i(x, 0))
	_guardian_room_source_set = _source_tileset(room_source.duplicate() as TileSetAtlasSource, GUARDIAN_ROOM_SOURCE_ID)
	for x in range(5):
		room_source.get_tile_data(Vector2i(x, 0), 0).modulate = Color.TRANSPARENT
	ts.add_source(room_source, GUARDIAN_ROOM_SOURCE_ID)
	var entrance_source := TileSetAtlasSource.new()
	entrance_source.texture = load(ENTRANCE_TEXTURE_PATH) as Texture2D
	entrance_source.texture_region_size = Vector2i(64, 64)
	entrance_source.create_tile(Vector2i.ZERO)
	ts.add_source(entrance_source, ENTRANCE_SOURCE_ID)
	_entrance_source_set = _source_tileset(entrance_source.duplicate() as TileSetAtlasSource, ENTRANCE_SOURCE_ID)
	var arena_source := TileSetAtlasSource.new()
	arena_source.texture = load(ARENA_TEXTURE_PATH) as Texture2D
	arena_source.texture_region_size = Vector2i(64, 64)
	for x in range(4):
		arena_source.create_tile(Vector2i(x, 0))
	_arena_source_set = _source_tileset(arena_source.duplicate() as TileSetAtlasSource, ARENA_SOURCE_ID)
	for x in range(4):
		arena_source.get_tile_data(Vector2i(x, 0), 0).modulate = Color.TRANSPARENT
	ts.add_source(arena_source, ARENA_SOURCE_ID)
	var road_coords: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
	var road_edge_source := _load_atlas(ROAD_EDGE_TEXTURE_PATH, 64, road_coords)
	_road_edge_set = null
	if road_edge_source != null and road_edge_source.has_tile(road_coords.back()):
		_road_edge_set = _source_tileset(road_edge_source, ROAD_EDGE_SOURCE_ID)
	var smith_cue_source := TileSetAtlasSource.new()
	smith_cue_source.texture = load(SMITH_CUE_TEXTURE_PATH) as Texture2D
	smith_cue_source.texture_region_size = Vector2i(64, 64)
	smith_cue_source.create_tile(Vector2i.ZERO)
	smith_cue_source.create_tile(Vector2i(1, 0))
	smith_cue_source.create_tile(Vector2i(2, 0))
	smith_cue_source.create_tile(Vector2i(3, 0))
	ts.add_source(smith_cue_source, SMITH_CUE_SOURCE_ID)
	var apothecary_cue_source := TileSetAtlasSource.new()
	apothecary_cue_source.texture = load(APOTHECARY_CUE_TEXTURE_PATH) as Texture2D
	apothecary_cue_source.texture_region_size = Vector2i(64, 64)
	for x in range(4):
		apothecary_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(apothecary_cue_source, APOTHECARY_CUE_SOURCE_ID)
	var watchkeeper_cue_source := TileSetAtlasSource.new()
	watchkeeper_cue_source.texture = load(WATCHKEEPER_CUE_TEXTURE_PATH) as Texture2D
	watchkeeper_cue_source.texture_region_size = Vector2i(64, 64)
	for x in range(3):
		watchkeeper_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(watchkeeper_cue_source, WATCHKEEPER_CUE_SOURCE_ID)
	var cartographer_cue_source := TileSetAtlasSource.new()
	cartographer_cue_source.texture = load(CARTOGRAPHER_CUE_TEXTURE_PATH) as Texture2D
	cartographer_cue_source.texture_region_size = Vector2i(64, 64)
	for x in range(4):
		cartographer_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(cartographer_cue_source, CARTOGRAPHER_CUE_SOURCE_ID)
	var route_notes_source := TileSetAtlasSource.new()
	route_notes_source.texture = load(ROUTE_NOTES_TEXTURE_PATH) as Texture2D
	route_notes_source.texture_region_size = Vector2i(64, 64)
	route_notes_source.create_tile(Vector2i.ZERO)
	ts.add_source(route_notes_source, ROUTE_NOTES_SOURCE_ID)
	var safety_notice_source := TileSetAtlasSource.new()
	safety_notice_source.texture = load(SAFETY_NOTICE_TEXTURE_PATH) as Texture2D
	safety_notice_source.texture_region_size = Vector2i(64, 64)
	safety_notice_source.create_tile(Vector2i.ZERO)
	ts.add_source(safety_notice_source, SAFETY_NOTICE_SOURCE_ID)
	var tavi_cue_source := TileSetAtlasSource.new()
	tavi_cue_source.texture = load(TAVI_CUE_TEXTURE_PATH) as Texture2D
	tavi_cue_source.texture_region_size = Vector2i(64, 64)
	for x in range(4):
		tavi_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(tavi_cue_source, TAVI_CUE_SOURCE_ID)
	var wayfinding_source := TileSetAtlasSource.new()
	wayfinding_source.texture = load(RUIN_WAYFINDING_TEXTURE_PATH) as Texture2D
	wayfinding_source.texture_region_size = Vector2i(64, 64)
	for x in range(3):
		wayfinding_source.create_tile(Vector2i(x, 0))
	ts.add_source(wayfinding_source, RUIN_WAYFINDING_SOURCE_ID)
	var beacon_source := TileSetAtlasSource.new()
	beacon_source.texture = load(EASTERN_BEACON_TEXTURE_PATH) as Texture2D
	beacon_source.texture_region_size = Vector2i(64, 96)
	beacon_source.create_tile(Vector2i.ZERO)
	beacon_source.get_tile_data(Vector2i.ZERO, 0).texture_origin = Vector2i(0, 32)
	ts.add_source(beacon_source, EASTERN_BEACON_SOURCE_ID)
	tile_set = ts
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ensure_decor_layer()
	_reset_profession_layers()
	_reset_terrain_layers(source_px)
	_reset_architecture_layers()
	_reset_prop_layer()
	if _foliage != null:
		_foliage.free()
		_foliage = null
	if tileset_path == TilesetData.DEFAULT_PATH:
		var foliage_coords: Array[Vector2i] = []
		foliage_coords.assign(FOLIAGE_COORDS.values())
		var source := _load_atlas(FOLIAGE_TEXTURE_PATH, 64, foliage_coords)
		if source != null and source.get_tiles_count() == foliage_coords.size():
			_foliage = _source_layer(decor_layer, "Foliage", _source_tileset(source, FOLIAGE_SOURCE_ID))
			_foliage.show_behind_parent = true
			_foliage.tile_set.add_source(_profession_source_set.get_source(RUIN_WAYFINDING_SOURCE_ID).duplicate(), RUIN_WAYFINDING_SOURCE_ID)


func _reset_prop_layer() -> void:
	if _props != null:
		_props.free()
		_props = null
	if tileset_path != TilesetData.DEFAULT_PATH:
		return
	if _atlas_source.texture.resource_path not in [TilesetData.DEFAULT_ATLAS, "res://assets/tiles/floor1_tiles.png"]:
		return
	var coords: Array[Vector2i] = []
	coords.assign(PROP_COORDS.values())
	for id: String in LANDMARK_ORIGINS:
		var origin: Vector2i = LANDMARK_ORIGINS[id]
		var insets: Array = LANDMARK_INSETS[id]
		for y in range(insets.size()):
			for x in range(insets[y], insets.size() - insets[y]):
				coords.append(origin + Vector2i(x, y))
	var source := _load_atlas(PROP_TEXTURE_PATH, 64, coords)
	if source != null and source.get_tiles_count() == coords.size():
		var prop_set := _source_tileset(source)
		var animation_coords: Array[Vector2i] = []
		for y in range(3):
			for x in range(6):
				animation_coords.append(Vector2i(x, y))
		var animation := _load_atlas(prop_animation_path, 64, animation_coords)
		if _valid_prop_animation(animation, animation_coords.size()):
			prop_set.add_source(animation, PROP_ANIMATION_SOURCE_ID)
		_props = _source_layer(decor_layer, "LandmarkProps", prop_set)
		_props.show_behind_parent = true


func _valid_prop_animation(source: TileSetAtlasSource, count: int) -> bool:
	if source == null or source.texture.get_size() != Vector2(384, 192) or source.get_tiles_count() != count:
		return false
	var image := source.texture.get_image()
	if image == null or image.is_empty():
		return false
	for frame in range(3):
		for rect: Rect2i in [Rect2i(frame * 128, 0, 128, 128), Rect2i(frame * 64, 128, 64, 64), Rect2i((frame + 3) * 64, 128, 64, 64)]:
			if image.get_region(rect).get_used_rect().size == Vector2i.ZERO:
				return false
	return true


static func is_architecture_decor(decor_id: String) -> bool:
	return decor_id == "house" or decor_id.begins_with("house_") or decor_id.begins_with("shop_")


func _place_parapet_backing(tile: Vector2i) -> void:
	if tileset_path != TilesetData.DEFAULT_PATH or not tileset.has_decor("house_b_wall"):
		return
	var owner := _architecture if _architecture != null else _base_decor
	var source := owner.tile_set.get_source(ATLAS_SOURCE_ID) as TileSetAtlasSource
	var coord := tileset.decor_coords("house_b_wall")
	if not source.has_tile(coord):
		return
	if _parapet_backing == null:
		_parapet_backing = _source_layer(decor_layer, "ParapetBacking", owner.tile_set)
		_parapet_backing.show_behind_parent = true
		var index := 0 if owner == decor_layer else owner.get_index()
		decor_layer.move_child(_parapet_backing, index)
	_parapet_backing.set_cell(tile, ATLAS_SOURCE_ID, coord)


func _reset_architecture_layers() -> void:
	if _parapet_backing != null:
		_parapet_backing.free()
		_parapet_backing = null
	if _architecture != null:
		_architecture.free()
		_architecture = null
	if _generic_shop_cues != null:
		_generic_shop_cues.free()
		_generic_shop_cues = null
	if tileset_path != TilesetData.DEFAULT_PATH:
		return

	var cues: Array[Vector2i] = [Vector2i.ZERO, Vector2i(1, 0)]
	var cue_source := _load_atlas(SHOP_CUE_TEXTURE_PATH, 64, cues)
	if cue_source != null and cue_source.get_tiles_count() == cues.size():
		_generic_shop_cues = _source_layer(decor_layer, "GenericShopCues", _source_tileset(cue_source, SHOP_CUE_SOURCE_ID))

	if tileset.atlas_path not in [TilesetData.DEFAULT_ATLAS, "res://assets/tiles/floor1_tiles.png"]:
		return
	var coords: Array[Vector2i] = []
	for decor_id: String in tileset.decor:
		if is_architecture_decor(decor_id):
			var coord := tileset.decor_coords(decor_id)
			if not coords.has(coord):
				coords.append(coord)
	if coords.is_empty():
		return
	var source := _load_atlas(ARCHITECTURE_TEXTURE_PATH, 64, coords)
	if source != null and source.get_tiles_count() == coords.size():
		_architecture = _source_layer(decor_layer, "Architecture", _source_tileset(source))
		_architecture.show_behind_parent = true


static func tile_to_world_coords(t: Vector2i, p_tile_px: int = DEFAULT_TILE_PX) -> Vector2:
	return Vector2((float(t.x) + 0.5) * float(p_tile_px), (float(t.y) + 0.5) * float(p_tile_px))


static func world_to_tile_coords(world_pos: Vector2, p_tile_px: int = DEFAULT_TILE_PX) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / float(p_tile_px))), int(floor(world_pos.y / float(p_tile_px))))


func tile_to_world(t: Vector2i) -> Vector2:
	return tile_to_world_coords(t, tile_px)


func world_to_tile(world_pos: Vector2) -> Vector2i:
	return world_to_tile_coords(world_pos, tile_px)


func entity_to_world(entity_pos: Vector2) -> Vector2:
	return entity_pos * float(tile_px)


func world_to_entity(world_pos: Vector2) -> Vector2:
	return world_pos / float(tile_px)
