extends "res://src/view/player_design_sprite.gd"

const ROOT := "res://assets/characters/player_design/"
const FRAME_SIZE := 128
const WORLD_SCALE := 0.625
const ANCHOR := Vector2(64, 120)
const FRAME_COUNTS := {"idle": 5, "walk": 8, "attack": 6, "recovery": 3, "hurt": 1, "skill": 1, "death": 1}
const GROUPS := {
	"locomotion": ["idle", "walk"],
	"action": ["attack", "recovery", "hurt", "skill"],
	"death": ["death"],
}
const BODY_LAYERS := ["shadow", "left_leg", "right_leg", "left_arm", "right_arm", "head"]
const CLOTHING_SLOTS := ["pants", "tee"]
const EQUIPMENT_SLOTS := ["sword", "grip"]
const BASE_LAYERS := BODY_LAYERS + CLOTHING_SLOTS + EQUIPMENT_SLOTS
const ARMOR_ROOT := ROOT + "armor/"
const ARMOR_IDS := ["leather_vest", "trail_vest", "reinforced_vest", "iron_plate"]
const OUTFIT_DETAILS := ["wayfarer", "workshop", "surveyor"]
const ARMOR_COLUMNS := {"locomotion": 0, "action": 13, "death": 24}
const ARMOR_SHEET_COLUMNS := 25
const WEAPON_ROOT := ROOT + "weapons/"
const SWORD_IDS := ["iron_sword", "training_sword", "stalker_fang", "wardens_edge", "ruin_sword"]
const BOW_ID := "hunting_bow"
const WEAPON_IDS := SWORD_IDS + [BOW_ID]
const DEFAULT_WEAPON := "default"

var pose_layers: Dictionary = {}
var armor_atlases: Dictionary = {}
var weapon_atlases: Dictionary = {}
var weapon_id := ""
var _requested_weapon_id := ""
var weapon_texture: Texture2D
var armor_id := ""
var armor_outfit := ""
var armor_sprite: Sprite2D
var outfit_detail_sprite: Sprite2D
var setup_failure := ""


func setup_candidate(manifests: Variant = null, outfit: String = "") -> bool:
	setup_failure = ""
	if typeof(manifests) == TYPE_NIL and outfit.is_empty():
		var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
		manifests = CharacterAppearance.get_appearance(appearances, "player_default").get("candidate_128")
	if not (manifests is Dictionary):
		setup_failure = "missing or invalid candidate_128 entry in " + CharacterAppearance.DEFAULT_APPEARANCES_PATH
		return false
	var slots: Variant = manifests.get("slots", {})
	if not _valid_slots(slots) or not _valid_outfit_slots(slots, outfit):
		setup_failure = "incomplete or invalid clothing/equipment slots in " + CharacterAppearance.DEFAULT_APPEARANCES_PATH
		return false
	var loaded := {"slash": {}}
	for group: String in GROUPS:
		var path: Variant = manifests.get(group)
		if not _is_candidate_path(path) or path.get_file() != "frames.json":
			setup_failure = "invalid %s manifest path in %s" % [group, CharacterAppearance.DEFAULT_APPEARANCES_PATH]
			return false
		var metadata := CharacterAppearance.load_json(path, false)
		if not _load_group(loaded, path.get_base_dir(), group, metadata, slots):
			if setup_failure.is_empty():
				setup_failure = "missing or incompatible manifest " + path
			return false
	data = loaded
	ground_anchor = ANCHOR
	scale = Vector2.ONE * WORLD_SCALE
	layout = {"hp_bar_y_offset": -64.0}
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if pose_layers.is_empty():
		for layer: String in BASE_LAYERS + ["accent"]:
			var sprite := _make_sprite(layer)
			sprite.region_enabled = true
			sprite.region_filter_clip_enabled = true
			sprite.position = -ground_anchor
			pose_layers[layer] = sprite
		_draw_pose("idle", facing, 0)
	else:
		_draw_pose(pose_action, current_dir, current_frame)
	return true


func _valid_slots(slots: Variant) -> bool:
	if not (slots is Dictionary):
		return false
	for layer: Variant in slots:
		if not (layer is String) or (layer not in CLOTHING_SLOTS and layer not in EQUIPMENT_SLOTS):
			return false
		var paths: Variant = slots[layer]
		if not (paths is Dictionary) or paths.size() != GROUPS.size():
			return false
		for group: String in GROUPS:
			var path: Variant = paths.get(group)
			if not _is_candidate_path(path) or path.get_extension() != "png":
				return false
	return true


func _valid_outfit_slots(slots: Dictionary, outfit: String) -> bool:
	if outfit.is_empty():
		return true
	if outfit == "default":
		return not slots.has("tee") and not slots.has("pants")
	if outfit not in OUTFIT_DETAILS:
		return false
	for layer: String in CLOTHING_SLOTS:
		if not slots.has(layer):
			return false
		for group: String in GROUPS:
			if slots[layer][group] != ROOT.path_join("%s/candidate/%s/%s.png" % [outfit, group, layer]):
				return false
	return true


func _is_candidate_path(path: Variant) -> bool:
	return path is String and path.begins_with(ROOT) and not path.contains("\\") and path.simplify_path() == path


func _load_group(loaded: Dictionary, root: String, group: String, metadata: Dictionary, slots: Dictionary = {}) -> bool:
	if not _matches_pair(metadata.get("canvas"), Vector2.ONE * FRAME_SIZE):
		return false
	if not _matches_pair(metadata.get("ground_anchor"), ANCHOR):
		return false
	var world_scale: Variant = metadata.get("world_scale")
	var sampling: Variant = metadata.get("sampling")
	var weapon_hand: Variant = metadata.get("weapon_hand")
	if not _is_number(world_scale) or world_scale != WORLD_SCALE:
		return false
	if not (sampling is String) or sampling != "nearest":
		return false
	if not (weapon_hand is String) or weapon_hand != "right":
		return false
	var sheets: Variant = metadata.get("sheets")
	var directions: Variant = metadata.get("directions")
	if not (sheets is Dictionary) or not (directions is Dictionary):
		return false
	var actions: Array = GROUPS[group]
	var group_data := {}
	var columns := 0
	for action: String in actions:
		columns += int(FRAME_COUNTS[action])
		group_data[action] = {}
	var paths := {}
	var layers := BASE_LAYERS + ["accent"] if group == "action" else BASE_LAYERS
	for layer: String in layers:
		var path := _sheet_path(root, sheets.get(layer))
		if slots.has(layer):
			var slot: Variant = slots[layer]
			if not (slot is Dictionary):
				return false
			var slot_path: Variant = slot.get(group)
			if not _is_candidate_path(slot_path) or slot_path.get_extension() != "png":
				return false
			path = slot_path
		var needs_socket := layer in ["sword", "grip", "right_arm"]
		if path.is_empty() or path in paths.values() or not _load_atlas(path, columns, needs_socket):
			setup_failure = "invalid or missing %s layer in %s (%s)" % [layer, group, path if not path.is_empty() else root]
			return false
		paths[layer] = path
	var used_cells := {}
	for direction: String in DIRECTIONS.values():
		var entries: Variant = directions.get(direction)
		if not (entries is Dictionary):
			return false
		for action: String in actions:
			var frames: Variant = entries.get(action)
			if not (frames is Array) or frames.size() != FRAME_COUNTS[action]:
				return false
			var poses: Array[Dictionary] = []
			for entry: Variant in frames:
				if not (entry is Dictionary):
					return false
				var cell := _cell(entry.get("cell"), columns, DIRECTIONS.size())
				var required := layers if action == "skill" else BASE_LAYERS
				if cell.x < 0 or used_cells.has(cell) or not _valid_layer_pose(entry, required, paths, cell, group):
					return false
				used_cells[cell] = true
				var armor_cell := cell + Vector2i(ARMOR_COLUMNS[group], 0)
				poses.append({"region": _region(cell), "armor_region": _region(armor_cell),
					"order": entry["order"], "grip": _cell(entry["grip"], FRAME_SIZE, FRAME_SIZE)})
			group_data[action][direction] = {"paths": paths, "frames": poses}
	if group == "action":
		var slash_data := {}
		if not _load_slashes(slash_data, root, metadata.get("slash"), paths):
			return false
		group_data["slash"] = slash_data
	loaded.merge(group_data, true)
	return true


func _valid_layer_pose(pose: Dictionary, required: Array, paths: Dictionary, cell: Vector2i, group: String) -> bool:
	var order: Variant = pose.get("order")
	if not (order is Array) or order.size() != required.size():
		return false
	var seen := {}
	for layer: Variant in order:
		if not (layer is String) or layer not in required or seen.has(layer):
			return false
		seen[layer] = true
	if order[0] != "shadow":
		return false
	var hand := _cell(pose.get("grip"), FRAME_SIZE, FRAME_SIZE)
	if hand.x < 0 or not _matches_pair(pose.get("shadow_origin"), ANCHOR):
		return false
	if group != "locomotion" and not _matches_pair(pose.get("sword_pivot"), Vector2(hand)):
		return false
	if not _valid_ground(pose, group):
		return false
	for layer: String in required:
		var texture: Texture2D = textures[paths[layer]]
		var occupied: Dictionary = texture.get_meta("occupied_cells")
		if not occupied.has(cell):
			setup_failure = "empty %s cell %s in %s" % [layer, cell, paths[layer]]
			return false
		if layer in ["sword", "grip", "right_arm"]:
			var image: Image = texture.get_meta("socket_image")
			var pixel := cell * FRAME_SIZE + hand
			if image.get_pixelv(pixel).a == 0.0:
				setup_failure = "invalid %s grip at cell %s in %s" % [layer, cell, paths[layer]]
				return false
	return true


func _valid_ground(pose: Dictionary, group: String) -> bool:
	if group == "death":
		var contact := _cell(pose.get("ground_contact"), FRAME_SIZE, FRAME_SIZE)
		return contact.y == int(ANCHOR.y)
	var feet: Variant = pose.get("feet")
	if not (feet is Dictionary):
		return false
	for side: String in ["right", "left"]:
		var foot: Variant = feet.get(side)
		if not (foot is Dictionary) or not (foot.get("planted") is bool):
			return false
		var sole := _cell(foot.get("sole"), FRAME_SIZE, FRAME_SIZE)
		var ground := _cell(foot.get("ground"), FRAME_SIZE, FRAME_SIZE)
		if sole.x < 0 or ground.x != sole.x or ground.y < sole.y:
			return false
		if foot["planted"] != (sole == ground):
			return false
	return true


func _load_slashes(loaded: Dictionary, root: String, entry: Variant, pose_paths: Dictionary) -> bool:
	if not (entry is Dictionary):
		return false
	var directions: Variant = entry.get("directions")
	if not (directions is Dictionary):
		return false
	var path := _sheet_path(root, entry.get("sheet"))
	if path.is_empty() or path in pose_paths.values() or not _load_atlas(path, 1):
		setup_failure = "invalid or missing slash layer in " + root
		return false
	var used_rows: Array[int] = []
	var texture: Texture2D = textures[path]
	var occupied: Dictionary = texture.get_meta("occupied_cells")
	for direction: String in DIRECTIONS.values():
		var row: Variant = directions.get(direction)
		if not _is_index(row, DIRECTIONS.size()):
			return false
		var cell := Vector2i(0, int(row))
		if not occupied.has(cell) or used_rows.has(cell.y):
			return false
		used_rows.append(cell.y)
		loaded[direction] = {"image": path, "region": _region(cell)}
	return true


func _sheet_path(root: String, name: Variant) -> String:
	if not (name is String) or name.get_file() != name or name.contains("\\") or name.get_extension() != "png":
		return ""
	return root.path_join(name)


func _load_atlas(path: String, columns: int, needs_socket: bool = false) -> bool:
	var texture := textures.get(path) as Texture2D
	if texture == null:
		if not ResourceLoader.exists(path, "Texture2D"):
			return false
		texture = ResourceLoader.load(path, "Texture2D") as Texture2D
		if texture == null:
			return false
	var rows := DIRECTIONS.size()
	if texture.get_size() != Vector2(columns * FRAME_SIZE, rows * FRAME_SIZE):
		return false
	var needs_cells := not texture.has_meta("occupied_cells")
	if needs_cells or (needs_socket and not texture.has_meta("socket_image")):
		var image := texture.get_image()
		if image == null or image.is_empty():
			return false
		if needs_cells:
			texture.set_meta("occupied_cells", _occupied_cells(image, columns, rows))
		if needs_socket:
			texture.set_meta("socket_image", image)
	textures[path] = texture
	return true


func _occupied_cells(image: Image, columns: int, rows: int) -> Dictionary:
	var occupied := {}
	for row in range(rows):
		for column in range(columns):
			var cell := Vector2i(column, row)
			if not image.get_region(Rect2i(_region(cell))).is_invisible():
				occupied[cell] = true
	return occupied


func _cell(value: Variant, width: int, height: int) -> Vector2i:
	if value is Array and value.size() == 2:
		var x: Variant = value[0]
		var y: Variant = value[1]
		if _is_index(x, width) and _is_index(y, height):
			return Vector2i(int(x), int(y))
	return Vector2i(-1, -1)


func _is_index(value: Variant, limit: int) -> bool:
	return _is_number(value) and value >= 0 and value < limit and value == floorf(value)


func _is_number(value: Variant) -> bool:
	return value is int or value is float


func _matches_pair(value: Variant, expected: Vector2) -> bool:
	if not (value is Array) or value.size() != 2:
		return false
	var x: Variant = value[0]
	var y: Variant = value[1]
	return _is_number(x) and _is_number(y) and x == expected.x and y == expected.y


func _region(cell: Vector2i) -> Rect2:
	return Rect2(Vector2(cell * FRAME_SIZE), Vector2.ONE * FRAME_SIZE)


static func equipped_armor(inventory: Inventory, owner: String) -> String:
	return _equipped_item(inventory, owner, "armor", ARMOR_IDS)


static func equipped_weapon(inventory: Inventory, owner: String) -> String:
	return _equipped_item(inventory, owner, "weapon", WEAPON_IDS)


static func _equipped_item(inventory: Inventory, owner: String, slot: String, supported: Array) -> String:
	if inventory == null or inventory.item_db == null:
		return ""
	var uid := inventory.get_equipped(owner, slot)
	if uid <= 0 or uid not in inventory.items_of(owner):
		return ""
	var id := inventory.def_id_of(uid)
	if id not in supported or not inventory.item_db.has_item(id):
		return ""
	var item := inventory.item_db.get_item(id)
	return id if item.get("type") == slot else ""


func select_weapon(id: String) -> void:
	if id not in WEAPON_IDS:
		id = DEFAULT_WEAPON
	if pose_layers.is_empty() or id == _requested_weapon_id:
		return
	_requested_weapon_id = id
	var texture := _weapon_atlas(id)
	weapon_id = id
	if texture == null:
		weapon_id = DEFAULT_WEAPON
		texture = _weapon_atlas(DEFAULT_WEAPON)
	weapon_texture = texture
	var blade_sprite: Sprite2D = pose_layers["sword"]
	var entry: Dictionary = data[pose_action][DIRECTIONS.get(current_dir, "south")]
	_draw_sword(blade_sprite, entry["paths"]["sword"], entry["frames"][current_frame])


func _weapon_atlas(id: String) -> Texture2D:
	if weapon_atlases.has(id):
		return weapon_atlases[id]
	var path := WEAPON_ROOT + id + ".png"
	var texture: Texture2D
	if _load_atlas(path, ARMOR_SHEET_COLUMNS, true):
		var atlas: Texture2D = textures[path]
		if _valid_weapon_poses(atlas.get_meta("socket_image"), id == BOW_ID):
			texture = atlas
	weapon_atlases[id] = texture
	if texture == null:
		var fallback := "validated outfit weapon" if id == DEFAULT_WEAPON else "default weapon"
		push_warning("PlayerDesignCandidate: invalid or missing weapon atlas %s; using %s" % [path, fallback])
	return texture


func _valid_weapon_poses(image: Image, check_bounds: bool) -> bool:
	for action: String in FRAME_COUNTS:
		for direction: String in DIRECTIONS.values():
			for pose: Dictionary in data[action][direction]["frames"]:
				var region: Rect2 = pose["armor_region"]
				var grip_point: Vector2i = pose["grip"]
				if image.get_pixelv(Vector2i(region.position) + grip_point).a == 0.0:
					return false
				if check_bounds:
					var bounds := image.get_region(Rect2i(region)).get_used_rect()
					if not Rect2i(3, 3, FRAME_SIZE - 6, FRAME_SIZE - 6).encloses(bounds):
						return false
	return true


func _draw_sword(sprite: Sprite2D, fallback: String, pose: Dictionary) -> void:
	sprite.texture = weapon_texture if weapon_texture != null else textures[fallback]
	sprite.region_rect = pose["armor_region"] if weapon_texture != null else pose["region"]


func select_armor(id: String, outfit: String) -> void:
	if id not in ARMOR_IDS:
		id = ""
	var detail := outfit if not id.is_empty() and outfit in OUTFIT_DETAILS else ""
	if pose_layers.is_empty() or (id == armor_id and detail == armor_outfit):
		return
	armor_id = id
	armor_outfit = detail
	var armor: Texture2D = _armor_atlas(id) if not id.is_empty() else null
	var detail_texture: Texture2D
	if armor != null and not detail.is_empty():
		detail_texture = _armor_atlas(detail)
		if detail_texture == null:
			armor = null
	if armor_sprite == null and armor != null:
		armor_sprite = _make_armor_layer("Armor")
		outfit_detail_sprite = _make_armor_layer("OutfitDetail")
	if armor_sprite != null:
		armor_sprite.texture = armor
		outfit_detail_sprite.texture = detail_texture
		_draw_pose(pose_action, current_dir, current_frame)


func _make_armor_layer(layer: String) -> Sprite2D:
	var sprite := _make_sprite(layer)
	sprite.region_enabled = true
	sprite.region_filter_clip_enabled = true
	sprite.position = -ground_anchor
	return sprite


func _armor_atlas(id: String) -> Texture2D:
	if armor_atlases.has(id):
		return armor_atlases[id]
	var path := ARMOR_ROOT + id + ".png"
	var texture: Texture2D
	if _load_atlas(path, ARMOR_SHEET_COLUMNS):
		var atlas: Texture2D = textures[path]
		var cells: Dictionary = atlas.get_meta("occupied_cells")
		if cells.size() == ARMOR_SHEET_COLUMNS * DIRECTIONS.size():
			texture = atlas
	armor_atlases[id] = texture
	if texture == null:
		push_warning("PlayerDesignCandidate: invalid or missing armor atlas %s; hiding armor overlay" % path)
	return texture


func _draw_armor(pose: Dictionary) -> void:
	if armor_sprite == null:
		return
	armor_sprite.visible = armor_sprite.texture != null
	outfit_detail_sprite.visible = armor_sprite.visible and outfit_detail_sprite.texture != null
	if armor_sprite.visible:
		var index: int = pose_layers["tee"].get_index() + 1
		armor_sprite.region_rect = pose["armor_region"]
		outfit_detail_sprite.region_rect = armor_sprite.region_rect
		move_child(armor_sprite, index)
		if outfit_detail_sprite.visible:
			move_child(outfit_detail_sprite, index + 1)


func _draw_pose(action: String, direction: String, frame: int) -> void:
	var entry: Dictionary = data[action][DIRECTIONS.get(direction, "south")]
	var pose: Dictionary = entry["frames"][frame]
	var order: Array = pose["order"]
	pose_layers["accent"].visible = order.has("accent")
	for index in range(order.size()):
		var layer: String = order[index]
		var sprite: Sprite2D = pose_layers[layer]
		if layer == "sword":
			_draw_sword(sprite, entry["paths"][layer], pose)
		else:
			sprite.texture = textures[entry["paths"][layer]]
			sprite.region_rect = pose["region"]
		move_child(sprite, index)
	_draw_armor(pose)
	pose_action = action
	current_anim = action
	current_dir = direction
	current_frame = frame
