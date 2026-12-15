class_name NpcView
extends Node2D

const FIGURE_SIZE := Vector2(128, 128)
const FOOT_ANCHOR := Vector2(64, 120)
const WORLD_SCALE := 0.625
const FIGURE_RECT := Rect2(-FOOT_ANCHOR * WORLD_SCALE, FIGURE_SIZE * WORLD_SCALE)
const MERCHANT_FIGURE := preload("res://assets/characters/npc/merchant.png")
const RESIDENT_FIGURE := preload("res://assets/characters/npc/resident.png")
const FIGURES := {
	"floor1_city_merchant": preload("res://assets/characters/npc/tavi.png"),
	"floor1_smith": preload("res://assets/characters/npc/orrin.png"),
	"floor1_apothecary": preload("res://assets/characters/npc/elowen.png"),
	"floor1_watchkeeper": preload("res://assets/characters/npc/mara.png"),
	"floor1_cartographer": preload("res://assets/characters/npc/neris.png"),
}
const LABEL_COLOR := Color(1.0, 0.92, 0.6, 1.0)
const LABEL_FONT_SIZE: int = 11
const LABEL_Y: float = -82.0

var npc_id: String = ""
var kind: String = ""
var display_name: String = ""
var tile: Vector2i = Vector2i.ZERO
var label: Label = null
var town_visual: bool = false
var figure: Texture2D


func _init(npc: Dictionary = {}) -> void:
	npc_id = str(npc.get("id", ""))
	kind = str(npc.get("kind", ""))
	town_visual = str(npc.get("visual", "")) == "town"
	display_name = display_name_for(npc)
	var t: Variant = WorldSim.parse_tile_coord(npc.get("tile"))
	if t != null:
		tile = t
	name = "Npc_%s" % npc_id
	figure = figure_for(npc_id, kind)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	label = Label.new()
	label.name = "NameLabel"
	label.text = display_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.z_index = 1
	label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
	label.add_theme_color_override("font_color", LABEL_COLOR)
	label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.08))
	label.add_theme_constant_override("outline_size", 3)
	add_child(label)
	label.size = label.get_combined_minimum_size()
	label.position = Vector2(-roundf(label.size.x / 2.0), LABEL_Y)


## Places the view on its tile centre using the zone view's pixel size.
func place(p_zone_view: ZoneView) -> void:
	if p_zone_view != null:
		position = p_zone_view.tile_to_world(tile)
	else:
		position = ZoneView.tile_to_world_coords(tile)


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([
		Vector2(-13, 0), Vector2(-9, -3), Vector2(9, -3),
		Vector2(13, 0), Vector2(9, 3), Vector2(-9, 3),
	]), Color(0.0, 0.0, 0.0, 0.3))
	draw_texture_rect(figure, FIGURE_RECT, false)


static func figure_for(id: String, npc_kind: String) -> Texture2D:
	var fallback := MERCHANT_FIGURE if npc_kind == "merchant" else RESIDENT_FIGURE
	return FIGURES.get(id, fallback) as Texture2D


## Pure: the label text for an NPC entry: its "name", else its id.
static func display_name_for(npc: Dictionary) -> String:
	var n := str(npc.get("name", "")).strip_edges()
	if not n.is_empty():
		return n
	return str(npc.get("id", ""))


## Builds and places one NpcView per NPC of the zone under `parent`.
static func build_all(p_zone: Zone, parent: Node, p_zone_view: ZoneView = null) -> Array[NpcView]:
	var result: Array[NpcView] = []
	if p_zone == null or parent == null:
		return result
	for npc: Dictionary in p_zone.npcs:
		var view := NpcView.new(npc)
		view.place(p_zone_view)
		parent.add_child(view)
		result.append(view)
	return result
