class_name TilesetData
extends RefCounted
## View-side tileset description loaded from data/tilesets/*.json (JGT-75).
##
## JSON shape:
##   "atlas":    res:// path of the atlas texture
##   "tile_px":  tile size in pixels
##   "tiles":    type -> [atlas_x, atlas_y]
##   "fallback": [atlas_x, atlas_y] used for unknown tile types
##   "variants": optional, type -> [[x, y], ...]; when present (non-empty) for a type,
##               one entry is picked deterministically from the cell coords.
##   "decor":    optional, decor id -> [atlas_x, atlas_y] (JGT-80); ids come from the
##               zone legend "decor" field and are drawn on ZoneView's decor layer.
##
## A missing or invalid file yields the built-in default (identical to the original
## hardcoded ZoneView behaviour) with a push_warning, so the game never crashes.

const DEFAULT_PATH: String = "res://data/tilesets/floor1.json"

# Built-in minimal default: used only when the tileset JSON is missing/invalid.
const DEFAULT_ATLAS: String = "res://assets/tiles/world_tiles.png"
const DEFAULT_TERRAIN_SOURCES: String = "res://data/tilesets/terrain_sources.json"
const DEFAULT_TILE_PX: int = 32
const MAX_SOURCE_TILE_PX: int = 1024
const FALLBACK_TERRAIN: String = ""
const DEFAULT_TILES: Dictionary = {
	"wall": Vector2i(0, 0),
	"floor": Vector2i(1, 0),
	"grass": Vector2i(2, 0),
	"town_floor": Vector2i(2, 1),
	"hub_floor": Vector2i(2, 3),
	"court_floor": Vector2i(3, 3),
	"road": Vector2i(3, 3),
	"path": Vector2i(5, 1),
}
const DEFAULT_FALLBACK: Vector2i = Vector2i(3, 0)

var atlas_path: String = DEFAULT_ATLAS
var tile_px: int = DEFAULT_TILE_PX
var source_tile_px: int = 0
var tiles: Dictionary = {}          # String -> Vector2i
var fallback: Vector2i = DEFAULT_FALLBACK
var variants: Dictionary = {}       # String -> Array[Vector2i]
var decor: Dictionary = {}          # String -> Vector2i
var is_default: bool = false
var terrain_sources: Dictionary = {}


static func make_default() -> TilesetData:
	var ts := TilesetData.new()
	ts.tiles = DEFAULT_TILES.duplicate()
	ts.source_tile_px = DEFAULT_TILE_PX
	ts.terrain_sources = _parse_terrain_sources(DEFAULT_TERRAIN_SOURCES)
	ts.is_default = true
	return ts


## Loads a tileset JSON. Returns the built-in default (with push_warning) on any error.
static func load_file(path: String) -> TilesetData:
	if not FileAccess.file_exists(path):
		push_warning("TilesetData: file not found " + path + ", using default tileset")
		return make_default()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("TilesetData: cannot open " + path + ", using default tileset")
		return make_default()
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		push_warning("TilesetData: invalid JSON object in " + path + ", using default tileset")
		return make_default()
	var parsed := from_dict(json.data as Dictionary)
	if parsed == null:
		push_warning("TilesetData: invalid tileset in " + path + ", using default tileset")
		return make_default()
	return parsed


## Builds a tileset from a parsed dictionary. Returns null if required fields are invalid.
static func from_dict(d: Dictionary) -> TilesetData:
	var atlas_val: Variant = d.get("atlas", null)
	if not (atlas_val is String) or (atlas_val as String).is_empty():
		return null
	var px_val: Variant = d.get("tile_px", null)
	if not _valid_integer(px_val, 1, MAX_SOURCE_TILE_PX):
		return null
	var source_px: Variant = d.get("source_tile_px", 0)
	if d.has("source_tile_px") and not _valid_integer(source_px, 1, MAX_SOURCE_TILE_PX):
		return null
	var tiles_val: Variant = d.get("tiles", null)
	if not (tiles_val is Dictionary):
		return null
	var fb: Variant = _parse_coord(d.get("fallback", null))
	if fb == null:
		return null

	var ts := TilesetData.new()
	ts.atlas_path = atlas_val as String
	ts.tile_px = int(px_val)
	ts.source_tile_px = int(source_px)
	ts.terrain_sources = _parse_terrain_sources(d.get("terrain_sources", {}))
	ts.fallback = fb as Vector2i
	for type_name: Variant in (tiles_val as Dictionary).keys():
		var c: Variant = _parse_coord((tiles_val as Dictionary)[type_name])
		if c == null:
			return null
		ts.tiles[str(type_name)] = c as Vector2i

	var variants_val: Variant = d.get("variants", {})
	if variants_val is Dictionary:
		for type_name: Variant in (variants_val as Dictionary).keys():
			var list_val: Variant = (variants_val as Dictionary)[type_name]
			if not (list_val is Array):
				return null
			var coords: Array[Vector2i] = []
			for entry: Variant in list_val as Array:
				var c: Variant = _parse_coord(entry)
				if c == null:
					return null
				coords.append(c as Vector2i)
			if not coords.is_empty():
				ts.variants[str(type_name)] = coords
	elif variants_val != null:
		return null

	var decor_val: Variant = d.get("decor", {})
	if decor_val is Dictionary:
		for decor_id: Variant in (decor_val as Dictionary).keys():
			var c: Variant = _parse_coord((decor_val as Dictionary)[decor_id])
			if c == null:
				return null
			ts.decor[str(decor_id)] = c as Vector2i
	elif decor_val != null:
		return null
	return ts


static func _parse_terrain_sources(value: Variant) -> Dictionary:
	if value is String:
		var file := FileAccess.open(value, FileAccess.READ)
		if file == null:
			return {}
		var json := JSON.new()
		if json.parse(file.get_as_text()) != OK:
			return {}
		value = json.data
	if not (value is Dictionary):
		return {}
	var sources := {}
	for family: Variant in value:
		var entry: Variant = value[family]
		if not (entry is Dictionary):
			continue
		var atlas: Variant = entry.get("atlas")
		var size_px: Variant = entry.get("source_tile_px")
		var variants_val: Variant = entry.get("variants")
		if not (atlas is String) or atlas.is_empty() or not _valid_integer(size_px, 1, MAX_SOURCE_TILE_PX):
			continue
		if not (variants_val is Array) or variants_val.is_empty():
			continue
		var coords: Array[Vector2i] = []
		for raw: Variant in variants_val:
			var coord: Variant = _parse_coord(raw)
			if coord == null:
				coords.clear()
				break
			coords.append(coord)
		if not coords.is_empty():
			sources[str(family)] = {"atlas": atlas, "source_tile_px": int(size_px), "variants": coords}
	return sources


## Atlas coords for a tile type at a cell. Variants (if any) win over the single coord;
## unknown types get the fallback coords.
func coords_for(type_name: String, cell: Vector2i) -> Vector2i:
	if variants.has(type_name):
		var list: Array = variants[type_name]
		return list[variant_index(cell, list.size())]
	return tiles.get(type_name, fallback)


## True when the tileset has atlas coords for this decor id.
func has_decor(decor_id: String) -> bool:
	return decor.has(decor_id)


## Atlas coords for a decor id. Callers check has_decor() first; unknown ids return
## the fallback coords.
func decor_coords(decor_id: String) -> Vector2i:
	return decor.get(decor_id, fallback)


## Every atlas coord referenced by this tileset (tiles, fallback, variants, decor), no duplicates.
func all_coords() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c: Vector2i in tiles.values():
		if not out.has(c):
			out.append(c)
	if not out.has(fallback):
		out.append(fallback)
	for list: Array in variants.values():
		for c: Vector2i in list:
			if not out.has(c):
				out.append(c)
	for c: Vector2i in decor.values():
		if not out.has(c):
			out.append(c)
	return out


## Deterministic index in [0, count) from cell coords (stable across runs and platforms).
static func variant_index(cell: Vector2i, count: int) -> int:
	if count <= 1:
		return 0
	var h: int = (cell.x * 73856093) ^ (cell.y * 19349663)
	# Mix the bits: the raw xor keeps x+y parity in bit 0, which would checkerboard
	# variants on even counts.
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	h ^= h >> 16
	return posmod(h, count)


static func _parse_coord(v: Variant) -> Variant:
	if not (v is Array) or (v as Array).size() < 2:
		return null
	var a: Array = v as Array
	if not _valid_integer(a[0], 0, 2147483647) or not _valid_integer(a[1], 0, 2147483647):
		return null
	return Vector2i(int(a[0]), int(a[1]))


static func _valid_integer(value: Variant, minimum: int, maximum: int) -> bool:
	if not (value is float or value is int):
		return false
	return value >= minimum and value <= maximum and value == floor(value)
