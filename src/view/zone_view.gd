class_name ZoneView
extends TileMapLayer

const DEFAULT_TILE_PX: int = 32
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
const ROAD_EDGE_SOURCE_ID: int = 6
const ROAD_EDGE_TEXTURE_PATH: String = "res://assets/tiles/road_edges.svg"
const FOLIAGE_SOURCE_ID: int = 7
const FOLIAGE_TEXTURE_PATH: String = "res://assets/tiles/foliage.svg"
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
const RUIN_WAYFINDING_SOURCE_ID: int = 14
const RUIN_WAYFINDING_TEXTURE_PATH: String = "res://assets/tiles/ruin_wayfinding.svg"
const EASTERN_BEACON_SOURCE_ID: int = 15
const EASTERN_BEACON_TEXTURE_PATH: String = "res://assets/tiles/eastern_beacon.svg"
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
var ruin_layers: Array[TileMapLayer] = []
var entrance_layer: TileMapLayer = null
var road_edge_layers: Array[TileMapLayer] = []
var fork_labels: Array[Label] = []

const DECOR_LAYER_NAME: String = "DecorLayer"

# Decor ids already warned about (missing from the tileset), to warn once per id.
var _warned_decor: Dictionary = {}

# True when balance.json view.tile_px set tile_px: it then wins over the tileset tile_px.
var _tile_px_from_balance: bool = false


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


func build(zone: Zone, neighbor_type: Callable = Callable()) -> void:
	current_zone = zone
	if tileset == null:
		load_tileset(tileset_path)
	_ensure_tileset()
	_ensure_decor_layer()
	clear()
	decor_layer.clear()
	shop_cue_layer.clear()
	for label: Label in fork_labels:
		label.free()
	fork_labels.clear()
	for layer: TileMapLayer in road_edge_layers:
		if layer != null:
			layer.free()
	road_edge_layers.clear()
	road_edge_layers.resize(ROAD_EDGE_DIRECTIONS.size())
	for layer: TileMapLayer in ruin_layers:
		layer.clear()
	if entrance_layer != null:
		entrance_layer.clear()
	if zone == null:
		return

	var arena := _arena_bounds(zone)
	for y in range(zone.height):
		for x in range(zone.width):
			var t := Vector2i(x, y)
			var type_name := zone.tile_type(t)
			set_cell(t, ATLAS_SOURCE_ID, tileset.coords_for(type_name, t))
			if type_name == "road" and tileset_path == TilesetData.DEFAULT_PATH:
				_build_road_edges(zone, t, neighbor_type)
			if arena.has_point(t) and zone.is_walkable(t):
				set_cell(t, ARENA_SOURCE_ID, _arena_tile(t, arena))
			var decor_id := zone.decor_at(t)
			if tileset_path == TilesetData.DEFAULT_PATH:
				if decor_id.begins_with("shop_awning_"):
					shop_cue_layer.set_cell(t, SHOP_CUE_SOURCE_ID, Vector2i(1, 0))
				elif decor_id == "shop_parapet_l":
					shop_cue_layer.set_cell(t, SHOP_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "shop_wall_smith":
				shop_cue_layer.set_cell(t, SMITH_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "shop_wall_apothecary":
				shop_cue_layer.set_cell(t, APOTHECARY_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "house_b_wall_watchkeeper":
				shop_cue_layer.set_cell(t, WATCHKEEPER_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id == "house_a_wall_cartographer":
				shop_cue_layer.set_cell(t, CARTOGRAPHER_CUE_SOURCE_ID, Vector2i.ZERO)
			if decor_id in ["ruin_way_north", "ruin_way_south", "eastern_fork"]:
				var direction := ["ruin_way_north", "ruin_way_south", "eastern_fork"].find(decor_id)
				decor_layer.set_cell(t, RUIN_WAYFINDING_SOURCE_ID, Vector2i(direction, 0))
				if decor_id == "eastern_fork":
					_build_fork_label(t)
				continue
			if decor_id == "eastern_beacon":
				decor_layer.set_cell(t, EASTERN_BEACON_SOURCE_ID, Vector2i.ZERO)
				continue
			if decor_id == "watchkeeper_notice":
				decor_layer.set_cell(t, SAFETY_NOTICE_SOURCE_ID, Vector2i.ZERO)
				continue
			if decor_id == "cartographer_route_notes":
				decor_layer.set_cell(t, ROUTE_NOTES_SOURCE_ID, Vector2i.ZERO)
				continue
			if decor_id in ["cartographer_map", "cartographer_scrolls", "cartographer_exit"]:
				var cue := ["cartographer_map", "cartographer_scrolls", "cartographer_exit"].find(decor_id) + 1
				decor_layer.set_cell(t, CARTOGRAPHER_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id in ["watchkeeper_map", "watchkeeper_exit"]:
				var cue := 1 if decor_id == "watchkeeper_map" else 2
				decor_layer.set_cell(t, WATCHKEEPER_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id in ["apothecary_shelf", "apothecary_herbs", "apothecary_exit"]:
				var cue := ["apothecary_exit", "apothecary_shelf", "apothecary_herbs"].find(decor_id) + 1
				decor_layer.set_cell(t, APOTHECARY_CUE_SOURCE_ID, Vector2i(cue, 0))
				continue
			if decor_id in ["workshop_forge", "workshop_anvil"]:
				var cue := Vector2i(2, 0) if decor_id == "workshop_forge" else Vector2i(3, 0)
				decor_layer.set_cell(t, SMITH_CUE_SOURCE_ID, cue)
				continue
			if decor_id == "workshop_exit":
				shop_cue_layer.set_cell(t, SMITH_CUE_SOURCE_ID, Vector2i(1, 0))
				continue
			if decor_id == "guardian_room_wall":
				set_cell(t, GUARDIAN_ROOM_SOURCE_ID, Vector2i(2, 0))
				continue
			if decor_id == "guardian_room_floor":
				var variant := (x + y * 3) % 2
				if x % 6 == 3 and y % 5 == 2:
					variant = 3
				set_cell(t, GUARDIAN_ROOM_SOURCE_ID, Vector2i(variant, 0))
				continue
			if decor_id.is_empty():
				continue
			if decor_id == "guardian_hole":
				_build_ruin(t)
			elif tileset.has_decor(decor_id):
				if tileset_path == TilesetData.DEFAULT_PATH and decor_id in ["tree", "grass_tuft"]:
					var foliage_coord := Vector2i(0, 0) if decor_id == "tree" else Vector2i(1, 0)
					decor_layer.set_cell(t, FOLIAGE_SOURCE_ID, foliage_coord)
				else:
					decor_layer.set_cell(t, ATLAS_SOURCE_ID, tileset.decor_coords(decor_id))
			elif not _warned_decor.has(decor_id):
				# Unknown decor id: draw nothing (ground tile still shows), warn once.
				_warned_decor[decor_id] = true
				push_warning("ZoneView: decor id '%s' not in tileset %s, skipped" % [decor_id, tileset_path])


func _build_fork_label(tile: Vector2i) -> void:
	var label := Label.new()
	label.name = "EasternForkLabel"
	label.text = "< CITY\nRUIN >\nBOSS v"
	label.position = Vector2(tile * tile_px) + Vector2(-10, -48)
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.73))
	label.add_theme_color_override("font_outline_color", Color(0.15, 0.09, 0.05))
	label.add_theme_constant_override("outline_size", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	decor_layer.add_child(label)
	fork_labels.append(label)


func _build_road_edges(zone: Zone, tile: Vector2i, neighbor_type: Callable) -> void:
	for index in range(ROAD_EDGE_DIRECTIONS.size()):
		var neighbor := tile + ROAD_EDGE_DIRECTIONS[index]
		var type_name := zone.tile_type(neighbor)
		if not zone.is_in_bounds(neighbor) and neighbor_type.is_valid():
			type_name = str(neighbor_type.call(neighbor))
		if type_name == "grass":
			if road_edge_layers[index] == null:
				var layer := TileMapLayer.new()
				layer.name = "RoadEdge%d" % index
				layer.tile_set = tile_set
				add_child(layer)
				var insertion_index := 0
				for previous in range(index):
					if road_edge_layers[previous] != null:
						insertion_index += 1
				move_child(layer, insertion_index)
				road_edge_layers[index] = layer
			road_edge_layers[index].set_cell(tile, ROAD_EDGE_SOURCE_ID, Vector2i(index, 0))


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
			var layer := TileMapLayer.new()
			layer.name = "Ruin" + layer_name
			layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			add_child(layer)
			ruin_layers.append(layer)
	for index in range(ruin_layers.size()):
		var layer := ruin_layers[index]
		layer.tile_set = tile_set
		for y in range(3):
			for x in range(3):
				layer.set_cell(entrance + Vector2i(x - 1, y - 2), RUIN_SOURCE_ID, Vector2i(x, index * 3 + y))
	if entrance_layer == null:
		entrance_layer = TileMapLayer.new()
		entrance_layer.name = "RuinEntrance"
		entrance_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(entrance_layer)
	entrance_layer.tile_set = tile_set
	entrance_layer.set_cell(entrance, ENTRANCE_SOURCE_ID, Vector2i.ZERO)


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


func _ensure_tileset() -> void:
	if tile_set != null:
		return

	var coords: Array[Vector2i] = tileset.all_coords()
	var grid := Vector2i(1, 1)
	for c: Vector2i in coords:
		grid = Vector2i(maxi(grid.x, c.x + 1), maxi(grid.y, c.y + 1))

	var ts := TileSet.new()
	ts.tile_size = Vector2i(tile_px, tile_px)

	var tex: Texture2D = null
	if ResourceLoader.exists(tileset.atlas_path):
		tex = load(tileset.atlas_path) as Texture2D

	if tex == null:
		var img := Image.create(grid.x * tile_px, grid.y * tile_px, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.2, 0.2, 0.2))
		tex = ImageTexture.create_from_image(img)

	var source := TileSetAtlasSource.new()
	source.texture = tex
	source.texture_region_size = Vector2i(tile_px, tile_px)
	var tex_size := Vector2i(tex.get_width(), tex.get_height())
	for c: Vector2i in coords:
		if c.x < 0 or c.y < 0 or (c.x + 1) * tile_px > tex_size.x or (c.y + 1) * tile_px > tex_size.y:
			push_warning("ZoneView: atlas coords %s outside atlas %s, skipped" % [str(c), tileset.atlas_path])
			continue
		if not source.has_tile(c):
			source.create_tile(c)

	ts.add_source(source, ATLAS_SOURCE_ID)
	var ruin_source := TileSetAtlasSource.new()
	ruin_source.texture = load(RUIN_TEXTURE_PATH) as Texture2D
	ruin_source.texture_region_size = Vector2i(32, 32)
	for y in range(18):
		for x in range(3):
			ruin_source.create_tile(Vector2i(x, y))
	ts.add_source(ruin_source, RUIN_SOURCE_ID)
	var room_source := TileSetAtlasSource.new()
	room_source.texture = load(GUARDIAN_ROOM_TEXTURE_PATH) as Texture2D
	room_source.texture_region_size = Vector2i(32, 32)
	for x in range(4):
		room_source.create_tile(Vector2i(x, 0))
	ts.add_source(room_source, GUARDIAN_ROOM_SOURCE_ID)
	var entrance_source := TileSetAtlasSource.new()
	entrance_source.texture = load(ENTRANCE_TEXTURE_PATH) as Texture2D
	entrance_source.texture_region_size = Vector2i(32, 32)
	entrance_source.create_tile(Vector2i.ZERO)
	ts.add_source(entrance_source, ENTRANCE_SOURCE_ID)
	var arena_source := TileSetAtlasSource.new()
	arena_source.texture = load(ARENA_TEXTURE_PATH) as Texture2D
	arena_source.texture_region_size = Vector2i(32, 32)
	for x in range(4):
		arena_source.create_tile(Vector2i(x, 0))
	ts.add_source(arena_source, ARENA_SOURCE_ID)
	var shop_cue_source := TileSetAtlasSource.new()
	shop_cue_source.texture = load(SHOP_CUE_TEXTURE_PATH) as Texture2D
	shop_cue_source.texture_region_size = Vector2i(32, 32)
	shop_cue_source.create_tile(Vector2i.ZERO)
	shop_cue_source.create_tile(Vector2i(1, 0))
	ts.add_source(shop_cue_source, SHOP_CUE_SOURCE_ID)
	var road_edge_source := TileSetAtlasSource.new()
	road_edge_source.texture = load(ROAD_EDGE_TEXTURE_PATH) as Texture2D
	road_edge_source.texture_region_size = Vector2i(32, 32)
	for x in range(4):
		road_edge_source.create_tile(Vector2i(x, 0))
	ts.add_source(road_edge_source, ROAD_EDGE_SOURCE_ID)
	var foliage_source := TileSetAtlasSource.new()
	foliage_source.texture = load(FOLIAGE_TEXTURE_PATH) as Texture2D
	foliage_source.texture_region_size = Vector2i(32, 32)
	for x in range(2):
		foliage_source.create_tile(Vector2i(x, 0))
	ts.add_source(foliage_source, FOLIAGE_SOURCE_ID)
	var smith_cue_source := TileSetAtlasSource.new()
	smith_cue_source.texture = load(SMITH_CUE_TEXTURE_PATH) as Texture2D
	smith_cue_source.texture_region_size = Vector2i(32, 32)
	smith_cue_source.create_tile(Vector2i.ZERO)
	smith_cue_source.create_tile(Vector2i(1, 0))
	smith_cue_source.create_tile(Vector2i(2, 0))
	smith_cue_source.create_tile(Vector2i(3, 0))
	ts.add_source(smith_cue_source, SMITH_CUE_SOURCE_ID)
	var apothecary_cue_source := TileSetAtlasSource.new()
	apothecary_cue_source.texture = load(APOTHECARY_CUE_TEXTURE_PATH) as Texture2D
	apothecary_cue_source.texture_region_size = Vector2i(32, 32)
	for x in range(4):
		apothecary_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(apothecary_cue_source, APOTHECARY_CUE_SOURCE_ID)
	var watchkeeper_cue_source := TileSetAtlasSource.new()
	watchkeeper_cue_source.texture = load(WATCHKEEPER_CUE_TEXTURE_PATH) as Texture2D
	watchkeeper_cue_source.texture_region_size = Vector2i(32, 32)
	for x in range(3):
		watchkeeper_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(watchkeeper_cue_source, WATCHKEEPER_CUE_SOURCE_ID)
	var cartographer_cue_source := TileSetAtlasSource.new()
	cartographer_cue_source.texture = load(CARTOGRAPHER_CUE_TEXTURE_PATH) as Texture2D
	cartographer_cue_source.texture_region_size = Vector2i(32, 32)
	for x in range(4):
		cartographer_cue_source.create_tile(Vector2i(x, 0))
	ts.add_source(cartographer_cue_source, CARTOGRAPHER_CUE_SOURCE_ID)
	var route_notes_source := TileSetAtlasSource.new()
	route_notes_source.texture = load(ROUTE_NOTES_TEXTURE_PATH) as Texture2D
	route_notes_source.texture_region_size = Vector2i(32, 32)
	route_notes_source.create_tile(Vector2i.ZERO)
	ts.add_source(route_notes_source, ROUTE_NOTES_SOURCE_ID)
	var safety_notice_source := TileSetAtlasSource.new()
	safety_notice_source.texture = load(SAFETY_NOTICE_TEXTURE_PATH) as Texture2D
	safety_notice_source.texture_region_size = Vector2i(32, 32)
	safety_notice_source.create_tile(Vector2i.ZERO)
	ts.add_source(safety_notice_source, SAFETY_NOTICE_SOURCE_ID)
	var wayfinding_source := TileSetAtlasSource.new()
	wayfinding_source.texture = load(RUIN_WAYFINDING_TEXTURE_PATH) as Texture2D
	wayfinding_source.texture_region_size = Vector2i(32, 32)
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
