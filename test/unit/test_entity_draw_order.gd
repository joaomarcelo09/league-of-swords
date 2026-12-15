extends GutTest
## JGT-129: player, enemies, boss and NPCs must share one y-sorted parent so their
## feet Y decides the draw order (a sprite further down the screen is drawn in front).

const MAP_PATH := "res://data/zones/floor1/test_arena.map"
const JSON_PATH := "res://data/zones/floor1/test_arena.json"
const DATA_DIR := "res://data"

var _registry: DataRegistry = null
var _zone: Zone = null
var _zone_view: ZoneView = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	_zone = Zone.load_files(MAP_PATH, JSON_PATH)
	_zone_view = ZoneView.new()
	_zone_view.setup(_registry)
	_zone_view.build(_zone)
	autofree(_zone_view)


## Mirrors the "Entities" node of scenes/main.tscn.
func _make_entities_root() -> Node2D:
	var root := Node2D.new()
	root.name = "Entities"
	root.y_sort_enabled = true
	add_child_autofree(root)
	return root


func test_enemy_view_is_direct_child_of_y_sorted_entities_root() -> void:
	var session := GameSession.new(_zone, _registry)
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	var root := _make_entities_root()
	var layer := EntityLayer.new()
	root.add_child(layer)
	layer.view_parent = root

	layer.setup(session, _zone_view, _registry)

	var view := layer.get_entity_view(enemy.id)
	assert_not_null(view)
	assert_true(root.y_sort_enabled, "Entities root must enable y_sort_enabled")
	assert_eq(view.get_parent(), root, "Enemy view must sort in the Entities root, never nested in EntityLayer")
	assert_eq(view.position, _zone_view.entity_to_world(enemy.pos), "View origin is the entity's feet position")


func test_player_enemy_and_npc_share_the_same_sort_space() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player(Vector2i(4, 9))
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	var root := _make_entities_root()

	# Same nodes MainView builds: PlayerMarker, NPC views and the enemy EntityLayer.
	var marker := Node2D.new()
	marker.name = "PlayerMarker"
	marker.position = _zone_view.entity_to_world(player.pos)
	root.add_child(marker)
	var npc := NpcView.new({"id": "smith", "kind": "merchant", "tile": [6, 6]})
	npc.place(_zone_view)
	root.add_child(npc)

	var layer := EntityLayer.new()
	root.add_child(layer)
	layer.view_parent = root
	layer.setup(session, _zone_view, _registry)

	var enemy_view := layer.get_entity_view(enemy.id)
	assert_not_null(enemy_view)
	assert_eq(marker.get_parent(), root)
	assert_eq(npc.get_parent(), root)
	assert_eq(enemy_view.get_parent(), root)


func test_sprite_with_larger_feet_y_is_drawn_in_front() -> void:
	var session := GameSession.new(_zone, _registry)
	var player := session.spawn_player(Vector2i(4, 9))
	var enemy := session.world.spawn_enemy("ash_stalker", Vector2i(4, 10))
	var root := _make_entities_root()
	var layer := EntityLayer.new()
	root.add_child(layer)
	layer.view_parent = root
	layer.setup(session, _zone_view, _registry)

	var marker := Node2D.new()
	root.add_child(marker)
	marker.position = _zone_view.entity_to_world(player.pos)
	var enemy_view := layer.get_entity_view(enemy.id)

	# Player stands north of (above) the enemy, so the enemy must be drawn in front.
	assert_true(marker.position.y < enemy_view.position.y, "player feet are north of the enemy feet")
	assert_true(EntityLayer.is_in_front(enemy_view.position.y, marker.position.y), "larger Y draws in front")
	assert_false(EntityLayer.is_in_front(marker.position.y, enemy_view.position.y), "smaller Y draws behind")


func test_view_layer_still_holds_effect_containers() -> void:
	var root := _make_entities_root()
	var layer := EntityLayer.new()
	root.add_child(layer)
	layer.view_parent = root
	var session := GameSession.new(_zone, _registry)
	layer.setup(session, _zone_view, _registry)

	assert_eq(layer.telegraphs_root.get_parent(), layer)
	assert_eq(layer.floating_texts_root.get_parent(), layer)
	assert_eq(layer.telegraphs_root.z_index, 0, "telegraphs stay under sprites")
	assert_eq(layer.floating_texts_root.z_index, 10, "floating texts stay above sprites")


func test_player_design_children_share_actor_sort_depth() -> void:
	var root := _make_entities_root()
	var marker := Node2D.new()
	root.add_child(marker)
	var design = load("res://src/view/player_design_sprite.gd").new()
	marker.add_child(design)
	assert_true(design.setup())
	for direction in ["up", "down", "left", "right"]:
		for action in ["idle", "walk", "attack", "recovery", "death"]:
			design._draw_pose(action, direction, 0)
			for child in [design.body, design.sword, design.grip]:
				assert_eq(child.z_index, 0)
				assert_eq(child.get_parent(), design)
	assert_eq(marker.get_parent(), root)


func test_foliage_keeps_placement_walkability_and_actor_draw_order() -> void:
	var data: Dictionary = {
		"legend": {
			"t": {"type": "grass", "walkable": false, "decor": "tree"},
			",": {"type": "grass", "walkable": true, "decor": "grass_tuft"},
			".": {"type": "grass", "walkable": true},
			"r": {"type": "grass", "walkable": false, "decor": "rock"},
		},
		"entry": [1, 0],
	}
	var zone := Zone.load_from_strings("t,.r", data)
	assert_true(zone.is_valid())
	var scene := Node2D.new()
	add_child_autofree(scene)
	var view := ZoneView.new()
	scene.add_child(view)
	view.build(zone)
	var actors := Node2D.new()
	actors.y_sort_enabled = true
	scene.add_child(actors)
	assert_eq(view.decor_layer.get_parent(), view)
	var foliage := view.get_node("DecorLayer/Foliage") as TileMapLayer
	assert_eq(foliage.get_parent(), view.decor_layer)
	assert_lt(view.get_index(), actors.get_index())
	assert_eq(foliage.get_cell_source_id(Vector2i(0, 0)), ZoneView.FOLIAGE_SOURCE_ID)
	assert_eq(foliage.get_cell_atlas_coords(Vector2i(0, 0)), Vector2i(0, 0))
	assert_eq(foliage.get_cell_source_id(Vector2i(1, 0)), ZoneView.FOLIAGE_SOURCE_ID)
	assert_eq(foliage.get_cell_atlas_coords(Vector2i(1, 0)), Vector2i(1, 0))
	assert_eq(foliage.get_cell_source_id(Vector2i(2, 0)), -1)
	assert_false(zone.is_walkable(Vector2i(0, 0)))
	assert_true(zone.is_walkable(Vector2i(1, 0)))
	assert_true(zone.is_walkable(Vector2i(2, 0)))
	assert_eq(foliage.get_cell_source_id(Vector2i(3, 0)), ZoneView.FOLIAGE_SOURCE_ID)
	assert_eq(foliage.get_cell_atlas_coords(Vector2i(3, 0)), Vector2i(2, 0))
	assert_false(zone.is_walkable(Vector2i(3, 0)))
	var legacy := ZoneView.new()
	scene.add_child(legacy)
	legacy.tileset_path = "user://legacy_foliage_tileset.json"
	legacy.tileset = TilesetData.make_default()
	legacy.tileset.decor = view.tileset.decor.duplicate()
	legacy.build(zone)
	var atlas := legacy.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_eq(atlas.texture.resource_path, TilesetData.DEFAULT_ATLAS)
	for cell: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(3, 0)]:
		assert_eq(legacy.decor_layer.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID)
		assert_eq(legacy.decor_layer.get_cell_atlas_coords(cell), view.tileset.decor_coords(zone.decor_at(cell)))


class NpcRoomView extends MainView:
	func _ready() -> void:
		pass


func test_npc_room_rebuild_preserves_feet_sort_and_label_attachment() -> void:
	var view := NpcRoomView.new()
	add_child_autofree(view)
	view.set_process(false)
	var root := _make_entities_root()
	view.entities_root = root
	view.zone_view = _zone_view
	view.zone = view._load_travel_zone("tavi_house")
	view._create_npc_views()
	assert_eq(view.npc_views.size(), 1)
	var tavi: NpcView = view.npc_views[0]
	assert_eq(tavi.get_parent(), root)
	assert_eq(tavi.label.get_parent(), tavi)
	assert_eq(tavi.label.text, "Merchant Tavi")
	assert_eq(tavi.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(NpcView.FIGURE_RECT.position + NpcView.FOOT_ANCHOR * NpcView.WORLD_SCALE, Vector2.ZERO)
	assert_eq(tavi.position, _zone_view.tile_to_world(tavi.tile))
	assert_eq(tavi.z_index, 0)
	assert_gt(tavi.label.z_index, 0)
	var player := Node2D.new()
	root.add_child(player)
	for feet_offset: int in [-8, 0, 8]:
		player.position = tavi.position + Vector2(0, feet_offset)
		assert_eq(tavi.z_index, player.z_index)
		assert_eq(EntityLayer.is_in_front(tavi.position.y, player.position.y), feet_offset < 0)
		assert_eq(tavi.label.global_position, tavi.global_position + tavi.label.position)
	view.zone = view._load_travel_zone("cartographer_house")
	view._create_npc_views(true)
	assert_eq(view.npc_views.size(), 1)
	var neris: NpcView = view.npc_views[0]
	assert_eq(neris.label.text, "Cartographer Neris")
	assert_eq(neris.label.get_parent(), neris)
	assert_null(tavi.get_parent())
	assert_false(tavi.label.is_inside_tree())
	assert_true(tavi.is_queued_for_deletion())


class FallbackPlayerView extends MainView:
	func _ready() -> void:
		pass

	func _build_player_sprite() -> LayeredSprite:
		return null


func test_emergency_player_and_enemy_keep_feet_order_and_distinct_markers() -> void:
	var root := _make_entities_root()
	var view := FallbackPlayerView.new()
	add_child_autofree(view)
	view.entities_root = root
	view.registry = _registry
	view.zone_view = _zone_view
	view.session = GameSession.new(_zone, _registry)
	view.world = view.session.world
	view.player = view.session.spawn_player()
	var tile := Vector2i(4, 10)
	view.player.pos = WorldSim.tile_center(tile)
	_registry.get_entry("enemies", "bog_slime").erase("appearance")
	var enemy := view.world.spawn_enemy("bog_slime", tile, 50.0)
	enemy.pos = view.player.pos + Vector2(0.0, 0.125)
	view._create_player_marker()
	view._create_entity_layer()
	view._update_views()
	var marker := view.player_marker
	var diamond := marker.get_node("Diamond") as Node2D
	var badge := diamond.get_child(0) as Sprite2D
	var shadow := marker.get_node("Shadow") as Polygon2D
	var enemy_view := view.entity_layer.get_entity_view(enemy.id)
	assert_eq(marker.get_parent(), root)
	assert_eq(enemy_view.get_parent(), root)
	assert_eq(marker.position, _zone_view.entity_to_world(view.player.pos))
	assert_eq(diamond.position, Vector2.ZERO)
	assert_eq(shadow.position, Vector2.ZERO)
	assert_lt(shadow.get_index(), diamond.get_index())
	assert_eq(badge.position + Vector2(0, badge.texture.get_height()), Vector2(-9, 0))
	assert_ne(badge.texture.get_size(), enemy_view._marker_texture.get_size())
	assert_lt(marker.position.y, enemy_view.position.y)
	enemy.pos.y -= 0.25
	view._update_views()
	assert_gt(marker.position.y, enemy_view.position.y)
	assert_gt(view.entity_layer.player_hp_bar.ratio, 0.0)
	var bar := view.entity_layer.player_hp_bar
	assert_lte(bar.y_offset + bar.height + 1.0, badge.position.y)
	view.world.apply_damage(enemy.id, view.player, 1.0)
	view._update_views()
	assert_true(view.player_flash.active)
	assert_eq(view.player_flash.target, marker)
	view.player_flash.advance(view.player_flash.duration_s)
	assert_eq(marker.modulate, Color.WHITE)
