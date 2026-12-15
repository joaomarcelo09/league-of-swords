extends Node2D

const ATLAS_PATH := "res://assets/tiles/jgt1_meadow.png"
const CELL_SIZE := Vector2i(64, 64)
const TILE_PX := 32

var atlas: Texture2D
var cells: Dictionary = {}


func setup(world: ChunkedWorld, chunks: Array[String]) -> bool:
	var image := CharacterAppearance.load_image(ATLAS_PATH)
	if image == null:
		return false
	atlas = ImageTexture.create_from_image(image)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for chunk: String in chunks:
		var zone := world.zone_for(chunk)
		var offset := world.chunk_offset(chunk)
		for y in range(zone.height):
			for x in range(zone.width):
				var local := Vector2i(x, y)
				var tile := offset + local
				var kind := zone.tile_type(local)
				if kind == "path":
					cells[tile] = Rect2i(path_cell(world, tile) * CELL_SIZE, CELL_SIZE)
				elif kind == "grass" and zone.decor_at(local) in ["", "grass_tuft"]:
					cells[tile] = Rect2i(meadow_cell(tile) * CELL_SIZE, CELL_SIZE)
	return true


static func path_cell(world: ChunkedWorld, tile: Vector2i) -> Vector2i:
	var mask := 0
	for index in range(ZoneView.ROAD_EDGE_DIRECTIONS.size()):
		var neighbor := tile + ZoneView.ROAD_EDGE_DIRECTIONS[index]
		var zone := world.zone_at(neighbor)
		if zone != null and zone.tile_type(world.local_tile_at(neighbor)) == "grass":
			mask |= 1 << index
	return Vector2i(mask, 1 + (tile.x + tile.y) % 2)


static func meadow_cell(tile: Vector2i) -> Vector2i:
	var variant := (tile.x * 37 ^ tile.y * 101 ^ tile.x * tile.y * 13) % 23
	return Vector2i(variant if variant < 5 else variant % 3, 0)


func _draw() -> void:
	for tile: Vector2i in cells:
		var target := Rect2(Vector2(tile * TILE_PX), Vector2.ONE * TILE_PX)
		draw_texture_rect_region(atlas, target, Rect2(cells[tile]))
