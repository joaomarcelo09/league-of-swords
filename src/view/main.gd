class_name MainView
extends Node2D

const ZONE_MAP_PATH: String = "res://data/zones/floor1/floor1.map"
const ZONE_JSON_PATH: String = "res://data/zones/floor1/floor1.json"
## Chunked Floor 1: the running game streams these chunks (the classic single
## zone above stays as the fallback when the chunked world cannot load).
const WORLD_PATH: String = "res://data/zones/floor1/world.json"
const ZONES_DIR: String = "res://data/zones/floor1"
const START_CHUNK: String = "floor1_x2_y1"
const DATA_DIR: String = "res://data"
const DEFAULT_SAVE_ROOT: String = "user://saves"
const DEFAULT_SAVE_SLOT: String = "slot_1"
const DEFAULT_PLAYER_NAME: String = "Hero"
const APPEARANCES_PATH: String = "res://data/appearances.json"
const PLAYER_APPEARANCE_ID: String = "player_default"
const SupplyCacheCue = preload("res://src/view/supply_cache_cue.gd")
const RuinCacheCue = preload("res://src/view/ruin_cache_cue.gd")
const LedgerCue = preload("res://src/view/ledger_cue.gd")
const ToolCue = preload("res://src/view/tool_cue.gd")
const HerbCue = preload("res://src/view/herb_cue.gd")
const MarkerCue = preload("res://src/view/marker_cue.gd")
const PlayerDesignSprite = preload("res://src/view/player_design_sprite.gd")
const PlayerDesignCandidate = preload("res://src/view/player_design_candidate.gd")

@export var zone_map_path: String = ZONE_MAP_PATH
@export var zone_json_path: String = ZONE_JSON_PATH
@export var save_root: String = ""
@export var save_slot: String = ""

@onready var zone_view: ZoneView = $ZoneView if has_node("ZoneView") else null
@onready var entities_root: Node2D = $Entities if has_node("Entities") else null
@onready var camera: GameCamera = $Camera if has_node("Camera") else null
@onready var player_input: PlayerInput = $PlayerInput if has_node("PlayerInput") else null

signal event_emitted(event: Dictionary)

var registry: DataRegistry = null
var zone: Zone = null
var item_db: ItemDB = null
var inventory: Inventory = null:
	set(value):
		if inventory != value:
			_bind_player_equipment_inventory(null)
			inventory = value
var session: GameSession = null
var world: WorldSim = null
var player: Entity = null
var player_marker: Node2D = null
## LayeredSprite drawing the player inside player_marker (null when only the diamond
## fallback marker could be built).
var player_sprite: LayeredSprite = null
## "placeholder" or "none" (diamond marker) - which art the player uses.
var player_sprite_source: String = CharacterAppearance.SOURCE_NONE
var character_128_candidate: bool = false
var force_previous_player_renderer: bool = false
var _player_appearance_warnings: Dictionary = {}
var player_design_textures: Dictionary = {}
var player_armor_atlases: Dictionary = {}
var player_weapon_atlases: Dictionary = {}
var _player_equipment_inventory: Inventory
var _player_equipment_owner := ""
var _player_armor_uid := 0
var _player_armor_id := ""
var _player_weapon_uid := 0
var _player_weapon_id := ""
var player_rendered_outfit := ""
var player_animator: CharacterAnimator = CharacterAnimator.new()
var entity_layer: EntityLayer = null
var hud: HUD = null
var vfx_layer: VfxLayer = null
## White hit flash on the player sprite (or the diamond marker), JGT-87.
var player_flash: HitFlash = null
var pending_player_hit_feedback: int = 0
var pending_player_hit_shakes: int = 0
var max_frame_dt_s: float = 0.0

var world_state: WorldState = null
## Chunk streaming for the chunked floor (null when running the classic single zone).
var chunked_world: ChunkedWorld = null
## One tilemap per loaded chunk, keyed by chunk id.
var chunk_views: Dictionary = {}
var chunks_root: Node2D = null
var character_state: CharacterState = null
var save_store: SaveStore = null
var death_screen: DeathScreen = null
var merchant_id: String = ""
var npc_views: Array[NpcView] = []
var _pending_death_event: Dictionary = {}
var _pending_death_entry: Dictionary = {}
var _pending_death_error: String = ""
var _death_persisted: bool = false
var load_error: String = ""

var last_events: Array[Dictionary]:
	get:
		return entity_layer.last_events if entity_layer != null else []


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_now()


func _ready() -> void:
	_init_game()


func _init_game() -> void:
	# 1. Load data registry
	registry = DataRegistry.new()
	registry.load_dir(DATA_DIR)
	var max_dt_val: Variant = registry.get_balance("sim.max_frame_dt_s")
	if max_dt_val != null:
		max_frame_dt_s = float(max_dt_val)
	else:
		push_error("MainView: Missing sim.max_frame_dt_s in balance data")

	# 2. Load the chunked floor, starting in the town chunk. The classic single
	#    zone remains the fallback when the chunked world cannot load.
	chunked_world = ChunkedWorld.load_file(WORLD_PATH, ZONES_DIR, START_CHUNK)
	if chunked_world.is_valid():
		zone = ChunkedZone.new(chunked_world)
	else:
		push_error("MainView: Failed to load chunked floor: %s" % str(chunked_world.errors))
		chunked_world = null
		var map_path := zone_map_path if not zone_map_path.is_empty() else ZONE_MAP_PATH
		var json_path := zone_json_path if not zone_json_path.is_empty() else ZONE_JSON_PATH
		zone = Zone.load_files(map_path, json_path)
		if not zone.is_valid():
			push_error("MainView: Failed to load zone: %s" % str(zone.errors))
			return

	# 3. Setup the ZoneView used for tile<->world conversions. On a chunked floor
	#    each loaded chunk gets its own ZoneView, positioned at its chunk offset.
	if zone_view == null:
		zone_view = ZoneView.new()
		zone_view.name = "ZoneView"
		add_child(zone_view)
	zone_view.setup(registry)
	if chunked_world != null:
		_ensure_chunks_root()
		_sync_chunk_views()
	else:
		zone_view.build(zone)

	# 4. Setup Entities Y-Sort root
	if entities_root == null:
		entities_root = Node2D.new()
		entities_root.name = "Entities"
		add_child(entities_root)
	entities_root.y_sort_enabled = true

	# 5. Create ItemDB and SaveStore / WorldState
	item_db = ItemDB.new(registry)

	var root_path := save_root
	if root_path.is_empty() and registry != null:
		var root_val: Variant = registry.get_balance("save.default_root")
		if root_val != null and not str(root_val).is_empty():
			root_path = str(root_val)
	if root_path.is_empty():
		root_path = DEFAULT_SAVE_ROOT
	save_root = root_path

	var slot_name := save_slot
	if slot_name.is_empty() and registry != null:
		var slot_val: Variant = registry.get_balance("save.default_slot")
		if slot_val != null and not str(slot_val).is_empty():
			slot_name = str(slot_val)
	if slot_name.is_empty():
		slot_name = DEFAULT_SAVE_SLOT
	save_slot = slot_name

	save_store = SaveStore.new(save_root, item_db)

	if world_state == null:
		var world_path := save_store.get_world_file_path(save_slot)
		var world_file_exists := FileAccess.file_exists(world_path)
		if world_file_exists:
			var w_res := save_store.load_world(save_slot)
			if w_res.get("ok", false) and w_res.get("value") is WorldState:
				world_state = w_res["value"]
			else:
				load_error = "Failed to load existing world '%s': %s" % [world_path, str(w_res.get("error", "unknown error"))]
				_show_load_error()
				return
		else:
			if LaunchRequest.mode == "continue":
				load_error = "Cannot continue: world file not found: %s" % world_path
				_show_load_error()
				return
			world_state = WorldState.new()
			var seed_val: Variant = registry.get_balance("sim.seed")
			if seed_val != null:
				world_state.seed = int(seed_val)
			world_state.floors_unlocked = 1
			world_state.inventory = Inventory.new(item_db)

	if world_state != null:
		if world_state.inventory == null:
			world_state.inventory = Inventory.new(item_db)
		inventory = world_state.inventory
	else:
		inventory = Inventory.new(item_db)

	var stock_result := save_store.initialize_smith_stock(save_slot, world_state)
	if not stock_result.get("ok", false):
		load_error = "Could not initialize smith stock. Please retry: %s" % str(stock_result.get("error", "unknown error"))
		_show_load_error()
		return
	stock_result = save_store.initialize_tavi_stock(save_slot, world_state)
	if not stock_result.get("ok", false):
		load_error = "Could not initialize Tavi stock. Please retry: %s" % str(stock_result.get("error", "unknown error"))
		_show_load_error()
		return
	stock_result = save_store.initialize_apothecary_stock(save_slot, world_state)
	if not stock_result.get("ok", false):
		load_error = "Could not initialize apothecary stock. Please retry: %s" % str(stock_result.get("error", "unknown error"))
		_show_load_error()
		return

	var new_character_created := false
	if character_state == null and world_state != null:
		var target_char_id := ""
		if LaunchRequest.mode == "continue" and not LaunchRequest.character_id.is_empty():
			target_char_id = LaunchRequest.character_id

		if not target_char_id.is_empty():
			var load_res := Lifecycle.load_playable(save_store, save_slot, target_char_id, item_db)
			if load_res.get("ok", false) and load_res.get("value") is CharacterState:
				character_state = load_res["value"]
			else:
				load_error = "Cannot continue character '%s': %s" % [target_char_id, str(load_res.get("error", "unknown error"))]
				_show_load_error()
				return

		if character_state == null and LaunchRequest.mode != "new":
			var list_res := save_store.list_characters(save_slot)
			if not list_res.get("ok", false):
				load_error = str(list_res.get("error", "Failed to list characters"))
				_show_load_error()
				return
			if list_res.get("value") is Array:
				for cid in list_res["value"]:
					var load_res := save_store.load_character(save_slot, str(cid), item_db)
					if not load_res.get("ok", false):
						load_error = str(load_res.get("error", "Failed to load character"))
						_show_load_error()
						return
					var loaded: CharacterState = load_res.get("value")
					if loaded != null and loaded.status == "alive":
						character_state = loaded
						break

		if character_state == null:
			var init_name: String = DEFAULT_PLAYER_NAME
			if registry != null:
				var name_val: Variant = registry.get_balance("permadeath.default_player_name")
				if name_val != null and not str(name_val).is_empty():
					init_name = str(name_val)
			# A new character starts in the chunked floor's start chunk (the
			# town); the classic fallback keeps its zone entry.
			var new_chunk := ""
			var new_entry: Variant = zone.entry if zone != null else null
			if chunked_world != null:
				var start := ChunkResume.start_position(chunked_world)
				if bool(start.get("ok", false)):
					new_chunk = str(start.get("chunk", ""))
					new_entry = start.get("local_tile")
			var create_res := Lifecycle.new_character(
				world_state,
				init_name,
				{},
				new_entry,
				save_store,
				save_slot,
				null,
				"floor1",
				registry,
				new_chunk
			)
			if create_res.get("ok", false):
				character_state = create_res.get("value")
				new_character_created = true

	LaunchRequest.reset()

	# 5b. Resume the character's chunk before the session is built: stream the
	#     floor around the saved chunk and spawn there. A classic save (empty
	#     chunk) keeps the start area and its saved_spawn_pos path; a chunk that
	#     cannot be resumed falls back to the start chunk entry.
	var resume_spawn: Variant = null
	if chunked_world != null and character_state != null and not character_state.chunk.is_empty():
		var resumed := ChunkResume.resume(chunked_world.map, chunked_world.loader, character_state)
		if bool(resumed.get("ok", false)) and bool(resumed.get("chunked", false)):
			var resumed_tile: Vector2i = resumed.get("world_tile", Vector2i(-1, -1))
			var saved_tile: Vector2i = resumed.get("saved_world_tile", resumed_tile)
			chunked_world.update(saved_tile)
			var saved_zone := chunked_world.zone_at(saved_tile)
			var resumed_zone := chunked_world.zone_at(resumed_tile)
			var saved_walkable := saved_zone != null and saved_zone.is_walkable(chunked_world.local_tile_at(saved_tile))
			var resumed_walkable := resumed_zone != null and resumed_zone.is_walkable(chunked_world.local_tile_at(resumed_tile))
			if saved_walkable and resumed_walkable:
				resume_spawn = resumed.get("world_pos", resumed_tile)
		if resume_spawn == null:
			var start := ChunkResume.start_position(chunked_world)
			if bool(start.get("ok", false)):
				var start_tile: Vector2i = start.get("world_tile", Vector2i(-1, -1))
				var start_pos: Variant = start.get("world_pos")
				chunked_world.update(start_tile)
				# Drop the unreadable chunk/position so a later save (or death
				# record) does not carry it forward.
				ChunkResume.capture_position(chunked_world.map, character_state, start_pos)
				resume_spawn = start_pos
		zone = ChunkedZone.new(chunked_world)
		_clear_chunk_views()
		_sync_chunk_views()

	# 6. Create GameSession, spawn player and zone enemies
	session = GameSession.new(zone, registry, inventory, item_db)
	session.zone_loader = Callable(self, "_load_travel_zone")
	world = session.world
	world.ruin_diamond_commit = _commit_merchant_quest
	world.slime_defeat_commit = _commit_slime_quest
	world.bat_defeat_commit = _commit_bat_quest
	var player_speed: float = float(registry.get_balance("player.move_speed_tiles_per_s", 4.0))
	var spawn_pos: Variant = zone.entry
	var saved_pos: Variant = null
	if character_state != null and not character_state.chunk.is_empty():
		# Chunked save: resume already streamed the floor around its chunk.
		if resume_spawn != null:
			spawn_pos = resume_spawn
	elif character_state != null:
		saved_pos = saved_spawn_pos(zone, character_state.position)
		if saved_pos != null:
			spawn_pos = saved_pos
	player = session.spawn_player(spawn_pos, player_speed)
	if saved_pos != null:
		player.pos = saved_pos
	elif character_state != null and not new_character_created and resume_spawn is Vector2:
		# Resume keeps the saved sub-tile position (spawn snapped it to the tile
		# center for the walkability check). A character created just now keeps
		# the tile-center spawn, as before.
		player.pos = resume_spawn
	if character_state != null and character_state.stats != null:
		player.stats = character_state.stats.duplicate()
		player.hp = character_state.hp if character_state.hp >= 0.0 else player.stats.max_hp
	if character_state != null:
		player.level = character_state.level
		player.xp = character_state.xp
		player.skills = character_state.skill_loadout.duplicate()
	if world_state != null:
		world.set_bosses_defeated(world_state.bosses_defeated)
		world.spawn_timers = world_state.spawn_timers
		world.quest_flags = world_state.flags
	session.spawn_enemies()
	_sync_items_to_entity()
	var effective := world.effective_stats(player)
	if effective != null:
		player.hp = minf(player.hp, effective.max_hp)

	# 7. Create Player Marker
	_create_player_marker()

	# 7b. Create EntityLayer
	_create_entity_layer()

	# 7b2. Skill VFX layer (world space, fed every sim event)
	if entities_root != null and vfx_layer == null:
		vfx_layer = VfxLayer.create(entities_root, world, zone_view, registry)
	if entity_layer != null and vfx_layer != null and not entity_layer.visual_event_emitted.is_connected(vfx_layer.handle_event):
		entity_layer.visual_event_emitted.connect(vfx_layer.handle_event)
	if player_sprite is PlayerDesignSprite and vfx_layer != null:
		player_sprite.set_external_strike_feedback(true)

	# 7c. Draw zone NPCs
	_create_npc_views()

	# 8. Setup Camera
	if camera == null:
		camera = GameCamera.new()
		camera.name = "Camera"
		add_child(camera)
	camera.enabled = true
	camera.setup(registry)
	if entity_layer != null:
		entity_layer.camera = camera
	_update_camera_bounds()

	# 9. Setup PlayerInput
	if player_input == null:
		player_input = PlayerInput.new()
		player_input.name = "PlayerInput"
		add_child(player_input)
	if not player_input.attack_mode_changed.is_connected(_on_attack_mode_changed):
		player_input.attack_mode_changed.connect(_on_attack_mode_changed)
	if not player_input.ground_move_requested.is_connected(_on_ground_move_requested):
		player_input.ground_move_requested.connect(_on_ground_move_requested)
	player_input.setup(player.id, world, zone_view, registry)

	# 10. Setup HUD
	_create_hud()

	if not player_input.safety_notice_interact.is_connected(_on_safety_notice_interact):
		player_input.safety_notice_interact.connect(_on_safety_notice_interact)
	if not player_input.route_notes_interact.is_connected(_on_route_notes_interact):
		player_input.route_notes_interact.connect(_on_route_notes_interact)
	if not player_input.marker_interact.is_connected(_on_marker_interact):
		player_input.marker_interact.connect(_on_marker_interact)
	if not player_input.herb_interact.is_connected(_on_herb_interact):
		player_input.herb_interact.connect(_on_herb_interact)
	if not player_input.tool_interact.is_connected(_on_tool_interact):
		player_input.tool_interact.connect(_on_tool_interact)
	if not player_input.supply_cache_interact.is_connected(_on_supply_cache_interact):
		player_input.supply_cache_interact.connect(_on_supply_cache_interact)
	if not player_input.ruin_cache_interact.is_connected(_on_ruin_cache_interact):
		player_input.ruin_cache_interact.connect(_on_ruin_cache_interact)
	if not player_input.ledger_interact.is_connected(_on_ledger_interact):
		player_input.ledger_interact.connect(_on_ledger_interact)
	if not player_input.npc_interact.is_connected(_on_npc_interact):
		player_input.npc_interact.connect(_on_npc_interact)
	var m_panel := hud.get_merchant_panel() if hud != null else null
	if hud != null:
		hud.field_tonic_use = _use_field_tonic
	if m_panel != null:
		m_panel.outfit_commit = _commit_outfit
		m_panel.outfit_character = character_state
		m_panel.skill_state = _skill_state
		m_panel.skill_commit = _commit_skill
		m_panel.quest_commit = _commit_merchant_quest
		m_panel.note_commit = _commit_tavi_note
		m_panel.supply_commit = _commit_supply_request
		m_panel.ledger_commit = _commit_ledger
		m_panel.tool_commit = _commit_tool
		m_panel.wardens_edge_commit = _claim_wardens_edge
		m_panel.training_sword_commit = _claim_training_sword
		m_panel.field_tonic_commit = _claim_field_tonic
		m_panel.reinforced_vest_commit = _claim_reinforced_vest
		m_panel.herb_commit = _commit_herb
		m_panel.marker_commit = _commit_marker
		m_panel.slime_commit = _commit_slime_quest
		m_panel.bat_commit = _commit_bat_quest
	if m_panel != null and not m_panel.item_taken.is_connected(_on_merchant_item_taken):
		m_panel.item_taken.connect(_on_merchant_item_taken)
	if m_panel != null and not m_panel.quest_changed.is_connected(_on_quest_changed):
		m_panel.quest_changed.connect(_on_quest_changed)

	# 11. Setup DeathScreen
	_create_death_screen()

	if not event_emitted.is_connected(_on_event_emitted):
		event_emitted.connect(_on_event_emitted)

	TelegraphWindupPreview.setup_if_requested(self)
	LayeredSpritePreview.setup_if_requested(self)
	HudPreview.setup_if_requested(self)
	DeathScreenPreview.setup_if_requested(self)
	VfxPreview.setup_if_requested(self)
	HitSequencePreview.setup_if_requested(self)

	# Initial view update
	_update_views()


func _show_load_error() -> void:
	push_error(load_error)
	var layer := CanvasLayer.new()
	layer.name = "LoadError"
	add_child(layer)
	var background := ColorRect.new()
	background.color = Color(0.05, 0.07, 0.1, 1.0)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(background)
	var panel := PanelContainer.new()
	panel.name = "ErrorPanel"
	panel.theme = preload("res://assets/ui/interface_theme.tres")
	panel.theme_type_variation = &"ErrorPanel"
	panel.custom_minimum_size = Vector2(560, 0)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	panel.add_child(content)
	var heading := Label.new()
	heading.text = "Unable to start the journey"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 22)
	content.add_child(heading)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 80)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var label := Label.new()
	label.name = "ErrorMessage"
	label.text = load_error
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(label)
	var button := Button.new()
	button.name = "ReturnToTitle"
	button.text = "Return to Title"
	button.custom_minimum_size = Vector2(0, 40)
	button.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/title.tscn"))
	content.add_child(button)
	button.grab_focus()


func _create_hud() -> void:
	if has_node("HUD"):
		hud = get_node("HUD") as HUD
	else:
		var hud_scene := load("res://scenes/hud.tscn") as PackedScene
		if hud_scene != null:
			hud = hud_scene.instantiate() as HUD
		else:
			hud = HUD.new()
		hud.name = "HUD"
		add_child(hud)

	hud.setup(session, world, player, inventory, item_db, registry, entities_root, zone_view)
	event_emitted.connect(func(ev: Dictionary) -> void:
		if hud != null:
			hud.handle_event(ev)
	)


## Draws one tilemap per loaded chunk, each positioned at its chunk offset.
func _ensure_chunks_root() -> void:
	if chunks_root != null:
		return
	chunks_root = Node2D.new()
	chunks_root.name = "Chunks"
	add_child(chunks_root)
	# Chunks draw above the origin ZoneView but below the Entities node.
	move_child(chunks_root, 1)


func _sync_chunk_views() -> void:
	if chunked_world == null or chunks_root == null:
		return

	var loaded: Dictionary = {}
	for chunk_id: String in chunked_world.loaded_ids():
		loaded[chunk_id] = true
		if chunk_views.has(chunk_id):
			continue
		var chunk_zone := chunked_world.zone_for(chunk_id)
		if chunk_zone == null:
			continue
		var view := ZoneView.new()
		view.name = "Chunk_%s" % chunk_id
		view.setup(registry)
		var offset := chunked_world.chunk_offset(chunk_id)
		var neighbors: Dictionary = {}
		var neighbor_zone := func(local_tile: Vector2i) -> Zone:
			var neighbor_id := chunked_world.map.chunk_id_at_tile(offset + local_tile)
			if neighbor_id.is_empty():
				return null
			if not neighbors.has(neighbor_id):
				var neighbor := chunked_world.zone_for(neighbor_id)
				if neighbor == null and chunked_world.loader._zone_loader.is_valid():
					neighbor = chunked_world.loader._zone_loader.call(neighbor_id)
				neighbors[neighbor_id] = neighbor
			return neighbors[neighbor_id]
		var neighbor_type := func(local_tile: Vector2i) -> String:
			var neighbor: Zone = neighbor_zone.call(local_tile)
			return neighbor.tile_type(chunked_world.local_tile_at(offset + local_tile)) if neighbor != null else ""
		var neighbor_decor := func(local_tile: Vector2i) -> String:
			var neighbor: Zone = neighbor_zone.call(local_tile)
			return neighbor.decor_at(chunked_world.local_tile_at(offset + local_tile)) if neighbor != null else ""
		view.build(chunk_zone, neighbor_type, offset, neighbor_decor)
		if chunk_id == "floor1_x1_y1":
			var cue := LedgerCue.new()
			cue.position = ZoneView.tile_to_world_coords(Vector2i(12, 28), zone_view.tile_px)
			view.add_child(cue)
			var cache := SupplyCacheCue.new()
			cache.name = "SupplyCache"
			cache.position = ZoneView.tile_to_world_coords(Vector2i(12, 26), zone_view.tile_px)
			view.add_child(cache)
		if chunk_id == "floor1_x2_y1":
			var cue := ToolCue.new()
			cue.position = ZoneView.tile_to_world_coords(Vector2i(8, 26), zone_view.tile_px)
			view.add_child(cue)
		if chunk_id == "floor1_x7_y2":
			var cache := RuinCacheCue.new()
			cache.name = "RuinCache"
			cache.position = ZoneView.tile_to_world_coords(Vector2i(20, 16), zone_view.tile_px)
			view.add_child(cache)
			var cue := HerbCue.new()
			cue.position = ZoneView.tile_to_world_coords(Vector2i(12, 18), zone_view.tile_px)
			view.add_child(cue)
			var marker := MarkerCue.new()
			marker.position = ZoneView.tile_to_world_coords(Vector2i(19, 18), zone_view.tile_px)
			view.add_child(marker)
		view.position = Vector2(offset) * float(zone_view.tile_px)
		chunks_root.add_child(view)
		chunk_views[chunk_id] = view

	var stale: Array[String] = []
	for chunk_key: Variant in chunk_views.keys():
		if not loaded.has(str(chunk_key)):
			stale.append(str(chunk_key))
	for chunk_id: String in stale:
		var view: ZoneView = chunk_views[chunk_id]
		chunk_views.erase(chunk_id)
		if is_instance_valid(view):
			if view.get_parent() != null:
				view.get_parent().remove_child(view)
			view.queue_free()


## Streams chunks around the player; rebuilds chunk tilemaps and NPCs when the
## loaded set changed.
func _update_chunks() -> void:
	if session == null or player == null or chunked_world == null:
		return
	var tile := Vector2i(floori(player.pos.x), floori(player.pos.y))
	var changes := session.update_chunks(tile)
	if not bool(changes.get("changed", false)):
		return
	_sync_chunk_views()
	_create_npc_views(true)


## Reacts to a gate/door travel resolved by the session. A gate only changes the
## loaded chunks; a door switches the whole zone, so every view is rebound.
func _handle_travel(travel: Dictionary) -> void:
	if bool(travel.get("ok", false)) or bool(travel.get("zone_changed", false)):
		pending_player_hit_feedback = 0
		pending_player_hit_shakes = 0
		if entity_layer != null:
			entity_layer.clear_floating_texts()
		if vfx_layer != null:
			vfx_layer.clear()
		if player_flash != null:
			player_flash.stop()
		if camera != null:
			camera.stop_shake()
	if player_sprite is PlayerDesignSprite:
		player_sprite.reset_design()
	if bool(travel.get("zone_changed", false)):
		_rebuild_after_zone_change(true)
		return
	if bool(travel.get("ok", false)) and (str(travel.get("kind", "")) == "gate" or str(travel.get("kind", "")) == "door"):
		if player_input != null:
			player_input.setup(player.id, world, zone_view, registry)
		_sync_chunk_views()
		_create_npc_views(true)


## Rebinds the simulation world and every view after a door switched zones.
func _rebuild_after_zone_change(suppress_visual_events: bool = false) -> void:
	if session == null or session.player == null:
		return
	zone = session.zone
	world = session.world
	player = session.player

	if in_chunked_mode():
		zone_view.build(null)
		_sync_chunk_views()
	else:
		_clear_chunk_views()
		zone_view.build(zone)
	_update_camera_bounds()
	_create_npc_views(true)

	player_animator.reset(player.pos, true)
	if player_sprite is PlayerDesignSprite:
		player_sprite.reset_design()
	if player_input != null:
		player_input.process_mode = Node.PROCESS_MODE_INHERIT
		player_input.setup(player.id, world, zone_view, registry)
	if entity_layer != null:
		entity_layer.reset()
		entity_layer.setup(session, zone_view, registry, player_marker, suppress_visual_events)
	if vfx_layer != null:
		vfx_layer.setup(world, zone_view, registry)
	if hud != null:
		hud.clear_loot_markers()
		hud.setup(session, world, player, inventory, item_db, registry, entities_root, zone_view)
		var m_panel := hud.get_merchant_panel()
		if m_panel != null:
			m_panel.outfit_character = character_state
	_sync_items_to_entity()
	_apply_player_outfit()
	_apply_player_armor()


## True when the session currently runs on the chunked floor.
func in_chunked_mode() -> bool:
	return session != null and session.in_chunked_world()


## Pixels the camera may show: the loaded floor/chunked map in tiles times tile size.
func _update_camera_bounds() -> void:
	if camera == null:
		return
	var tiles := Vector2.ZERO
	var use_chunks := chunked_world != null and chunked_world.is_valid() and (session == null or in_chunked_mode())
	if use_chunks:
		tiles = Vector2(float(chunked_world.world_width()), float(chunked_world.world_height()))
	elif zone != null:
		tiles = Vector2(float(zone.width), float(zone.height))
	var tile_px := float(zone_view.tile_px) if zone_view != null else float(ZoneView.DEFAULT_TILE_PX)
	camera.set_map_bounds(GameCamera.bounds_for(tiles, tile_px))


## Frees every chunk tilemap (entering a classic door zone, or rebuilding the floor).
func _clear_chunk_views() -> void:
	var ids: Array[String] = []
	for chunk_key: Variant in chunk_views.keys():
		ids.append(str(chunk_key))
	for chunk_id: String in ids:
		var view: ZoneView = chunk_views[chunk_id]
		chunk_views.erase(chunk_id)
		if is_instance_valid(view):
			if view.get_parent() != null:
				view.get_parent().remove_child(view)
			view.queue_free()


## Zone loader the session uses for door transitions.
func _load_travel_zone(stem: String) -> Zone:
	return Zone.load_files(
		ZONES_DIR.path_join(stem + ".map"),
		ZONES_DIR.path_join(stem + ".json")
	)


func _create_npc_views(force: bool = false) -> void:
	if entities_root == null:
		return
	if not force and not npc_views.is_empty():
		return
	for view: NpcView in npc_views:
		if is_instance_valid(view):
			if view.get_parent() != null:
				view.get_parent().remove_child(view)
			view.queue_free()
	npc_views.clear()
	npc_views = NpcView.build_all(zone, entities_root, zone_view)


func _skill_state() -> Dictionary:
	if character_state == null:
		return {}
	return {"unlocked": character_state.unlocked_skills.duplicate(), "loadout": character_state.skill_loadout.duplicate(), "guarding_claim": str(world_state.flags.get("i02_guarding_cut.owner", "")) if world_state != null else "", "character_id": character_state.id}


func _commit_skill(action: String, slot: String, skill_id: String) -> String:
	if save_store == null or character_state == null or player == null or player.dead or world == null:
		return "Skill selection unavailable."
	if action == "unlock":
		var teacher := ""
		if skill_id in ["piercing_point", "guarding_cut"]:
			teacher = "floor1_watchkeeper"
		elif skill_id == "close_arc":
			teacher = "floor1_smith"
		elif skill_id == "measured_thrust":
			teacher = "floor1_cartographer"
		elif skill_id == "turning_blade":
			teacher = "floor1_city_merchant"
		if teacher.is_empty() or not world.npc_in_range(player.id, teacher):
			return "Move closer to the skill teacher."
	elif not world.npc_in_range(player.id, "floor1_watchkeeper") and not world.npc_in_range(player.id, "floor1_smith") and not world.npc_in_range(player.id, "floor1_cartographer") and not world.npc_in_range(player.id, "floor1_city_merchant"):
		return "Move closer to a skill teacher."
	var candidate := CharacterState.from_dict(character_state.to_dict())
	if candidate == null:
		return "Could not prepare character save."
	_capture_character_position(candidate)
	_sync_progression_to_character(candidate)
	if candidate.zone.is_empty():
		candidate.zone = "floor1"
	if action == "unlock":
		if skill_id not in ["piercing_point", "guarding_cut", "close_arc", "measured_thrust", "turning_blade"]:
			return "Invalid skill unlock."
		if candidate.unlocked_skills.has(skill_id):
			return "Skill already unlocked."
		if skill_id == "guarding_cut":
			if world_state == null:
				return "Skill unlock unavailable."
			var owner := str(world_state.flags.get("i02_guarding_cut.owner", ""))
			if not owner.is_empty() and owner != candidate.id:
				return "Guarding Cut was already claimed in this world."
			if owner.is_empty():
				if inventory == null or world_state.inventory != inventory:
					return "Could not prepare world save."
				var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
				if snapshot == null:
					return "Could not prepare world save."
				var entity_owner := "character:%d" % player.id
				var persistent_owner := candidate.id if candidate.id.begins_with("character:") else "character:" + candidate.id
				if entity_owner != persistent_owner:
					var equipped := snapshot.inventory.get_all_equipped(entity_owner)
					for uid: int in snapshot.inventory.items_of(entity_owner):
						if not snapshot.inventory.transfer(uid, persistent_owner):
							return "Could not prepare world save."
					for equipment_slot: Variant in equipped.keys():
						if not snapshot.inventory.equip(persistent_owner, int(equipped[equipment_slot])):
							return "Could not prepare world save."
				snapshot.flags["i02_guarding_cut.owner"] = candidate.id
				var world_result := save_store.save_world(save_slot, snapshot)
				if not world_result.get("ok", false):
					return "Could not save skill claim: " + str(world_result.get("error", "unknown error"))
				world_state.flags["i02_guarding_cut.owner"] = candidate.id
		candidate.unlocked_skills.append(skill_id)
	elif action == "select":
		if not CharacterState.DEFAULT_SKILLS.has(slot) or not candidate.unlocked_skills.has(skill_id) or registry.get_entry("skills", skill_id).is_empty():
			return "Invalid or locked skill."
		if player.command is Commands.CastSkill:
			return "Wait until casting finishes."
		if float(player.skill_ready_ticks.get(slot, 0.0)) > float(world.tick_count):
			return "Wait until the slot is ready."
		for other_slot: String in candidate.skill_loadout:
			if other_slot != slot and candidate.skill_loadout[other_slot] == skill_id:
				return "That skill is already assigned to another slot."
		candidate.skill_loadout[slot] = skill_id
	else:
		return "Invalid skill action."
	var result := save_store.save_character(save_slot, candidate)
	if not result.get("ok", false):
		return "Could not save skill choice: " + str(result.get("error", "unknown error"))
	character_state.unlocked_skills = candidate.unlocked_skills
	character_state.skill_loadout = candidate.skill_loadout
	player.skills = candidate.skill_loadout.duplicate()
	if hud != null:
		hud.refresh_skill_icons()
	return ""


func _on_npc_interact(npc_id: String) -> void:
	if hud != null:
		hud.open_merchant(npc_id)


func _use_field_tonic(uid: int, max_hp: float) -> String:
	if save_store == null or world_state == null or character_state == null or player == null or inventory == null or not load_error.is_empty():
		return "failed"
	var previous_inventory := inventory.to_dict()
	var previous_hp := player.hp
	if not PlayerInput.activate_inventory_item(inventory, item_db, uid, player, max_hp):
		return "failed"
	_capture_character_position()
	_sync_progression_to_character()
	if character_state.zone.is_empty():
		character_state.zone = "floor1"
	_sync_items_to_character()
	var result := save_store.save_item_use(save_slot, character_state, world_state)
	_sync_items_to_entity()
	if not result.get("ok", false):
		if not result.get("committed", false):
			inventory.restore(previous_inventory)
			player.hp = previous_hp
			character_state.hp = previous_hp
		if hud != null:
			if result.get("committed", false):
				hud.show_travel_message("Item use is awaiting save recovery.")
			else:
				hud.show_travel_message("Could not save item use. Please try again.")
		if result.get("committed", false):
			return "recovery"
		return "failed"
	return "used"


## Taking from a merchant changes the world, so it is written to the save at once.
func _on_merchant_item_taken(_uid: int) -> void:
	save_now()


func _on_quest_changed() -> void:
	if hud != null:
		hud.refresh_inventory()


func _commit_outfit(action: String, owner: String) -> bool:
	if save_store == null or character_state == null or player == null or player.dead:
		return false
	if owner != "character:%d" % player.id:
		return false
	_capture_character_position()
	_sync_progression_to_character()
	var snapshot := CharacterState.from_dict(character_state.to_dict())
	if snapshot == null:
		return false
	match action:
		"claim":
			if snapshot.unlocked_outfits.has("wayfarer"):
				return false
			snapshot.unlocked_outfits.append("wayfarer")
		"claim_workshop":
			if snapshot.unlocked_outfits.has("workshop"):
				return false
			snapshot.unlocked_outfits.append("workshop")
		"claim_surveyor":
			if snapshot.unlocked_outfits.has("surveyor"):
				return false
			snapshot.unlocked_outfits.append("surveyor")
		"default":
			snapshot.selected_outfit = "default"
		"wayfarer", "workshop", "surveyor":
			if not snapshot.unlocked_outfits.has(action):
				return false
			snapshot.selected_outfit = action
		_:
			return false
	if not save_store.save_character(save_slot, snapshot).get("ok", false):
		return false
	character_state.unlocked_outfits = snapshot.unlocked_outfits.duplicate()
	character_state.selected_outfit = snapshot.selected_outfit
	_apply_player_outfit()
	return true


func _apply_player_outfit() -> void:
	if player_marker == null or character_state == null:
		return
	var outfit := character_state.selected_outfit
	if outfit == player_rendered_outfit:
		return
	var design := player_sprite as PlayerDesignSprite
	var replacement := _build_player_sprite()
	var next_design := replacement as PlayerDesignSprite
	if design != null and next_design != null:
		next_design.inherit_pose(design)
	elif next_design != null:
		var events: Array[Dictionary] = []
		next_design.sync_player(player, world, events, 0.0)
	elif player_sprite != null and replacement != null:
		if design != null:
			if player != null:
				player_animator.update(replacement, player.pos, player.dead)
			else:
				replacement.play("idle", design.current_dir)
		else:
			replacement.play(player_sprite.current_anim, player_sprite.current_dir)
			replacement.set_frame(player_sprite.current_frame)
			replacement.frame_timer = player_sprite.frame_timer
			replacement.speed_scale = player_sprite.speed_scale
			replacement.is_playing = player_sprite.is_playing
	_install_player_sprite(replacement)


func _commit_merchant_quest(owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	return bool(save_store.save_world(save_slot, snapshot).get("ok", false))


func _commit_slime_quest(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q12_slime.state", "not_started"))
	var count: Variant = snapshot.flags.get("q12_slime.count", 0)
	if not (count is int or (count is float and is_finite(count) and floor(count) == count)) or int(count) < 0 or int(count) > 3:
		return false
	match action:
		"accept":
			if state != "not_started" or int(count) != 0:
				return false
			snapshot.flags["q12_slime.state"] = "active"
			snapshot.flags["q12_slime.count"] = 0
		"defeat":
			if state != "active" or int(count) >= 3:
				return false
			snapshot.flags["q12_slime.count"] = int(count) + 1
		"hand_in":
			if state != "active" or int(count) != 3 or item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q12_slime.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _commit_bat_quest(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q13_bat.state", "not_started"))
	var count: Variant = snapshot.flags.get("q13_bat.count", 0)
	if not (count is int or (count is float and is_finite(count) and floor(count) == count)) or int(count) < 0 or int(count) > 3:
		return false
	match action:
		"accept":
			if state != "not_started" or int(count) != 0:
				return false
			snapshot.flags["q13_bat.state"] = "active"
			snapshot.flags["q13_bat.count"] = 0
		"defeat":
			if state != "active" or int(count) >= 3:
				return false
			snapshot.flags["q13_bat.count"] = int(count) + 1
		"hand_in":
			if state != "active" or int(count) != 3 or item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q13_bat.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _on_supply_cache_interact() -> void:
	if world_state != null and world_state.flags.get("q17_supply_cache.claimed", false) == true:
		if hud != null:
			hud.show_travel_message("The supply cache is empty.")
	elif player == null or not _claim_supply_cache("character:%d" % player.id):
		if hud != null:
			hud.show_travel_message("Could not open the supply cache. Please try again.")
	elif hud != null:
		hud.show_travel_message("Supply cache: Healing Draught acquired")
		hud.refresh_inventory()


func _on_ruin_cache_interact() -> void:
	if world_state != null and world_state.flags.get("q18_ruin_cache.claimed", false) == true:
		if hud != null:
			hud.show_travel_message("The ruin supply cache is empty.")
	elif player == null or not _claim_supply_cache("character:%d" % player.id, "q18_ruin_cache.claimed"):
		if hud != null:
			hud.show_travel_message("Could not open the ruin supply cache. Please try again.")
	elif hud != null:
		hud.show_travel_message("Ruin supply cache: Healing Draught acquired")
		hud.refresh_inventory()


func _claim_field_tonic(owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or inventory == null or world_state.inventory != inventory:
		return false
	if item_db == null or not item_db.has_item("field_tonic"):
		return false
	var reward := item_db.get_item("field_tonic")
	if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null or snapshot.flags.get("i14_field_tonic.claimed", false) != false:
		return false
	for i in range(2):
		if snapshot.inventory.create("field_tonic", owner) < 0:
			return false
	snapshot.flags["i14_field_tonic.claimed"] = true
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _claim_wardens_edge(owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or inventory == null or world_state.inventory != inventory:
		return false
	if item_db == null or not item_db.has_item("wardens_edge"):
		return false
	var reward := item_db.get_item("wardens_edge")
	if str(reward.get("type", "")) != "weapon" or not ItemDB.validate_item(reward).is_empty():
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null or not snapshot.bosses_defeated.has("floor1_warden") or snapshot.flags.get("i11_wardens_edge.claimed", false) != false:
		return false
	if snapshot.inventory.create("wardens_edge", owner) < 0:
		return false
	snapshot.flags["i11_wardens_edge.claimed"] = true
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _claim_training_sword(owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or inventory == null or world_state.inventory != inventory:
		return false
	if item_db == null or not item_db.has_item("training_sword"):
		return false
	var reward := item_db.get_item("training_sword")
	if str(reward.get("type", "")) != "weapon" or not ItemDB.validate_item(reward).is_empty():
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null or snapshot.flags.get("i09_training_sword.claimed", false) != false:
		return false
	if snapshot.inventory.create("training_sword", owner) < 0:
		return false
	snapshot.flags["i09_training_sword.claimed"] = true
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _claim_reinforced_vest(owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or inventory == null or world_state.inventory != inventory:
		return false
	if item_db == null or not item_db.has_item("reinforced_vest"):
		return false
	var reward := item_db.get_item("reinforced_vest")
	if str(reward.get("type", "")) != "armor" or not ItemDB.validate_item(reward).is_empty():
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null or snapshot.flags.get("i12_reinforced_vest.claimed", false) != false:
		return false
	if snapshot.inventory.create("reinforced_vest", owner) < 0:
		return false
	snapshot.flags["i12_reinforced_vest.claimed"] = true
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _claim_supply_cache(owner: String, claim_flag: String = "q17_supply_cache.claimed") -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory or inventory == null:
		return false
	if item_db == null or not item_db.has_item("healing_draught"):
		return false
	var reward := item_db.get_item("healing_draught")
	if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null or snapshot.flags.get(claim_flag, false) != false:
		return false
	if snapshot.inventory.create("healing_draught", owner) < 0:
		return false
	snapshot.flags[claim_flag] = true
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _on_ledger_interact() -> void:
	if player == null or not _commit_ledger("collect", "character:%d" % player.id):
		if hud != null:
			hud.show_travel_message("Could not collect the ledger. Please try again.")
	elif hud != null:
		hud.show_travel_message("Ledger acquired")
		hud.refresh_inventory()


func _commit_tavi_note(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q03_tavi_note.state", "not_started"))
	var note := 0
	for item: Variant in snapshot.inventory.to_dict()["items"].values():
		if str(item.get("def_id", "")) == "q03_tavi_note":
			note = int(item["uid"])
			break
	if item_db == null or not item_db.has_item("q03_tavi_note"):
		return false
	var note_def := item_db.get_item("q03_tavi_note")
	if str(note_def.get("type", "")) != "quest" or int(note_def.get("floor_tier", 0)) != 1 or not ItemDB.validate_item(note_def).is_empty():
		return false
	match action:
		"accept":
			if state != "not_started" or note != 0:
				return false
			if snapshot.inventory.create("q03_tavi_note", owner) < 0:
				return false
			snapshot.flags["q03_tavi_note.state"] = "active"
		"hand_in":
			if state != "active" or note == 0 or snapshot.inventory.owner_of(note) != owner:
				return false
			if item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if not snapshot.inventory.transfer(note, "consumed"):
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q03_tavi_note.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _commit_supply_request(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q03_supply_request.state", "not_started"))
	var request := 0
	for item: Variant in snapshot.inventory.to_dict()["items"].values():
		if str(item.get("def_id", "")) == "q03_supply_request":
			request = int(item["uid"])
			break
	if item_db == null or not item_db.has_item("q03_supply_request"):
		return false
	var request_def := item_db.get_item("q03_supply_request")
	if str(request_def.get("type", "")) != "quest" or int(request_def.get("floor_tier", 0)) != 1 or not ItemDB.validate_item(request_def).is_empty():
		return false
	match action:
		"accept":
			if state != "not_started" or request != 0:
				return false
			if snapshot.inventory.create("q03_supply_request", owner) < 0:
				return false
			snapshot.flags["q03_supply_request.state"] = "active"
		"hand_in":
			if state != "active" or request == 0 or snapshot.inventory.owner_of(request) != owner:
				return false
			if item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if not snapshot.inventory.transfer(request, "consumed"):
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q03_supply_request.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _commit_ledger(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q03_ledger.state", "not_started"))
	var ledger := 0
	for item: Variant in snapshot.inventory.to_dict()["items"].values():
		if str(item.get("def_id", "")) == "q03_ledger":
			ledger = int(item["uid"])
			break
	match action:
		"accept":
			if state != "not_started":
				return false
			snapshot.flags["q03_ledger.state"] = "active"
		"collect":
			if state != "active" or ledger != 0 or item_db == null or not item_db.has_item("q03_ledger"):
				return false
			if snapshot.inventory.create("q03_ledger", owner) < 0:
				return false
		"hand_in":
			if state != "active" or ledger == 0 or snapshot.inventory.owner_of(ledger) != owner:
				return false
			if item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if not snapshot.inventory.transfer(ledger, "consumed"):
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q03_ledger.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _on_tool_interact() -> void:
	var message := player_input.tool_message()
	if not message.is_empty():
		if hud != null:
			hud.show_travel_message(message)
		return
	if player == null or not _commit_tool("collect", "character:%d" % player.id):
		if hud != null:
			hud.show_travel_message("Could not collect the tool. Please try again.")
	elif hud != null:
		hud.show_travel_message("Tool acquired")
		hud.refresh_inventory()


func _commit_tool(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q03_tool.state", "not_started"))
	var tool := 0
	for item: Variant in snapshot.inventory.to_dict()["items"].values():
		if str(item.get("def_id", "")) == "q03_tool":
			tool = int(item["uid"])
			break
	match action:
		"accept":
			if state != "not_started":
				return false
			snapshot.flags["q03_tool.state"] = "active"
		"collect":
			if state != "active" or tool != 0 or item_db == null or not item_db.has_item("q03_tool"):
				return false
			if snapshot.inventory.create("q03_tool", owner) < 0:
				return false
		"hand_in":
			if state != "active" or tool == 0 or snapshot.inventory.owner_of(tool) != owner:
				return false
			if item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if not snapshot.inventory.transfer(tool, "consumed"):
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q03_tool.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _on_herb_interact() -> void:
	var message := player_input.herb_message()
	if not message.is_empty():
		if hud != null:
			hud.show_travel_message(message)
		return
	if player == null or not _commit_herb("collect", "character:%d" % player.id):
		if hud != null:
			hud.show_travel_message("Could not collect the herb. Please try again.")
	elif hud != null:
		hud.show_travel_message("Herb acquired")
		hud.refresh_inventory()


func _commit_herb(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q03_herb.state", "not_started"))
	var herb := 0
	for item: Variant in snapshot.inventory.to_dict()["items"].values():
		if str(item.get("def_id", "")) == "q03_herb":
			herb = int(item["uid"])
			break
	match action:
		"accept":
			if state != "not_started":
				return false
			snapshot.flags["q03_herb.state"] = "active"
		"collect":
			if state != "active" or herb != 0 or item_db == null or not item_db.has_item("q03_herb"):
				return false
			if snapshot.inventory.create("q03_herb", owner) < 0:
				return false
		"hand_in":
			if state != "active" or herb == 0 or snapshot.inventory.owner_of(herb) != owner:
				return false
			if item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if not snapshot.inventory.transfer(herb, "consumed"):
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q03_herb.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _on_safety_notice_interact() -> void:
	if hud != null:
		hud.safety_notice_panel.open()


func _on_route_notes_interact() -> void:
	if hud != null:
		hud.route_notes_panel.open()


func _on_marker_interact() -> void:
	var message := player_input.marker_message()
	if not message.is_empty():
		if hud != null:
			hud.show_travel_message(message)
		return
	if player == null or not _commit_marker("collect", "character:%d" % player.id):
		if hud != null:
			hud.show_travel_message("Could not collect the marker. Please try again.")
	elif hud != null:
		hud.show_travel_message("Marker acquired")
		hud.refresh_inventory()


func _commit_marker(action: String, owner: String) -> bool:
	if save_store == null or world_state == null or player == null or player.dead or character_state == null:
		return false
	if owner != "character:%d" % player.id or world_state.inventory != inventory:
		return false
	var snapshot := WorldState.from_dict(world_state.to_dict(), item_db)
	if snapshot == null:
		return false
	var state := str(snapshot.flags.get("q03_marker.state", "not_started"))
	var marker := 0
	for item: Variant in snapshot.inventory.to_dict()["items"].values():
		if str(item.get("def_id", "")) == "q03_marker":
			marker = int(item["uid"])
			break
	match action:
		"accept":
			if state != "not_started":
				return false
			snapshot.flags["q03_marker.state"] = "active"
		"collect":
			if state != "active" or marker != 0 or item_db == null or not item_db.has_item("q03_marker"):
				return false
			if snapshot.inventory.create("q03_marker", owner) < 0:
				return false
		"hand_in":
			if state != "active" or marker == 0 or snapshot.inventory.owner_of(marker) != owner:
				return false
			if item_db == null or not item_db.has_item("healing_draught"):
				return false
			var reward := item_db.get_item("healing_draught")
			if str(reward.get("type", "")) != "consumable" or not ItemDB.validate_item(reward).is_empty():
				return false
			if not snapshot.inventory.transfer(marker, "consumed"):
				return false
			if snapshot.inventory.create("healing_draught", owner) < 0:
				return false
			snapshot.flags["q03_marker.state"] = "completed"
		_:
			return false
	var live_inventory := snapshot.inventory.to_dict()
	var persistent_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if owner != persistent_owner:
		var equipped := snapshot.inventory.get_all_equipped(owner)
		for uid: int in snapshot.inventory.items_of(owner):
			if not snapshot.inventory.transfer(uid, persistent_owner):
				return false
		for slot: Variant in equipped.keys():
			if not snapshot.inventory.equip(persistent_owner, int(equipped[slot])):
				return false
	if not bool(save_store.save_world(save_slot, snapshot).get("ok", false)):
		return false
	inventory.restore(live_inventory)
	world_state.flags.clear()
	world_state.flags.merge(snapshot.flags, true)
	return true


func _create_death_screen() -> void:
	if death_screen == null:
		if has_node("DeathScreen"):
			death_screen = get_node("DeathScreen") as DeathScreen
		else:
			death_screen = DeathScreen.new()
			death_screen.name = "DeathScreen"
			add_child(death_screen)

	if not death_screen.new_character_requested.is_connected(_on_new_character_requested):
		death_screen.new_character_requested.connect(_on_new_character_requested)


func _on_event_emitted(ev: Dictionary) -> void:
	if ev.get("type") == "bat_quest_save_failed" and hud != null:
		hud.show_travel_message("Could not save bat progress. Please try again.")
	if ev.get("type") == "slime_quest_save_failed" and hud != null:
		hud.show_travel_message("Could not save slime progress. Please try again.")
	if ev.get("type") == "death":
		var target_id := int(ev.get("target", -1))
		if player != null and target_id == player.id:
			_handle_player_death(ev)
		elif world_state != null:
			world_state.killed_enemies += 1


func _persist_player_death(death_event: Dictionary) -> Dictionary:
	_sync_progression_to_character()
	# Record the chunk the player died in before the character is written, so
	# the cemetery entry keeps it.
	_capture_character_position()
	_sync_items_to_character()

	var date_str := SaveDate.get_date_string()
	var merch := merchant_id
	if merch.is_empty() and registry != null:
		var m_val: Variant = registry.get_balance("permadeath.merchant_id")
		if m_val != null:
			merch = str(m_val)

	return Lifecycle.on_player_death_event(
		death_event,
		world_state,
		character_state,
		date_str,
		save_store,
		save_slot,
		world,
		player.id if player != null else -1,
		merch,
		registry
	)


func _handle_player_death(death_event: Dictionary) -> void:
	if not _pending_death_event.is_empty():
		return

	if player_input != null:
		player_input.cancel_attack_mode()
		player_input.process_mode = Node.PROCESS_MODE_DISABLED
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

	_apply_player_armor()
	_pending_death_event = death_event.duplicate(true)

	var res := _persist_player_death(_pending_death_event)
	_death_persisted = bool(res.get("ok", false))

	var cem_entry: Dictionary = {}
	if world_state != null:
		for entry: Dictionary in world_state.cemetery:
			if character_state != null and entry.get("character_id") == character_state.id:
				cem_entry = entry
				break

	if cem_entry.is_empty() and character_state != null:
		cem_entry = {
			"character_id": character_state.id,
			"name": character_state.name,
			"level": character_state.level,
			"zone": character_state.zone,
			"cause": Lifecycle.cause_from_death_event(death_event, world),
			"date": SaveDate.get_date_string(),
		}

	_pending_death_entry = cem_entry.duplicate(true)
	_pending_death_error = "" if _death_persisted else str(res.get("error", "Failed to save player death"))


func _show_pending_death_screen() -> void:
	if death_screen == null or death_screen.is_open() or _pending_death_event.is_empty():
		return
	var hit_feedback_pending := pending_player_hit_feedback > 0 or pending_player_hit_shakes > 0
	var flash_active := player_flash != null and player_flash.active
	var camera_shaking := camera != null and camera.shaking
	if hit_feedback_pending or flash_active or camera_shaking:
		return
	death_screen.show_death(_pending_death_entry)
	if not _death_persisted:
		death_screen.show_error(_pending_death_error)


func _on_new_character_requested(new_name: String) -> void:
	if not _death_persisted:
		var retry_res := _persist_player_death(_pending_death_event)
		if not retry_res.get("ok", false):
			if death_screen != null:
				death_screen.show_error(str(retry_res.get("error", "Failed to save player death")))
			return
		_death_persisted = true

	var validation := CharacterNaming.validate_name(new_name)
	if not validation.get("valid", false):
		if death_screen != null:
			death_screen.show_error(str(validation.get("error", "Invalid character name")))
		return

	var valid_name: String = str(validation.get("value", new_name))
	# The new character starts in the town: stream the floor back to the start
	# chunk first, so zone.entry (used below and to spawn) is the town entry.
	_stream_chunks_to_start()
	# The new character starts in the town chunk, like a fresh character.
	var new_chunk := ""
	var new_entry: Variant = zone.entry if zone != null else null
	if chunked_world != null:
		var start := ChunkResume.start_position(chunked_world)
		if bool(start.get("ok", false)):
			new_chunk = str(start.get("chunk", ""))
			new_entry = start.get("local_tile")
	var create_res := Lifecycle.new_character(
		world_state,
		valid_name,
		{},
		new_entry,
		save_store,
		save_slot,
		null,
		"floor1",
		registry,
		new_chunk
	)

	if not create_res.get("ok", false):
		if death_screen != null:
			death_screen.show_error(str(create_res.get("error", "Failed to create character")))
		return

	character_state = create_res.get("value") as CharacterState
	_respawn_new_character()


## Streams the chunked floor back to the start chunk (the town), so a new
## character always respawns in a loaded town, whatever chunk (or door zone)
## the previous character died in. No-op on the classic single-zone fallback.
func _stream_chunks_to_start() -> void:
	if chunked_world == null:
		return
	var start_tile := chunked_world.chunk_offset(chunked_world.start_chunk)
	chunked_world.update(start_tile)
	zone = ChunkedZone.new(chunked_world)
	_clear_chunk_views()
	if zone_view != null:
		zone_view.build(null)
	_sync_chunk_views()
	_create_npc_views(true)


func _respawn_new_character() -> void:
	_stream_chunks_to_start()
	pending_player_hit_feedback = 0
	pending_player_hit_shakes = 0
	if player_flash != null:
		player_flash.stop()
	if camera != null:
		camera.stop_shake()
	session = GameSession.new(zone, registry, inventory, item_db)
	session.zone_loader = Callable(self, "_load_travel_zone")
	world = session.world
	world.ruin_diamond_commit = _commit_merchant_quest
	world.slime_defeat_commit = _commit_slime_quest
	world.bat_defeat_commit = _commit_bat_quest

	var player_speed: float = float(registry.get_balance("player.move_speed_tiles_per_s", 4.0))
	player = session.spawn_player(zone.entry, player_speed)
	if world_state != null:
		world.set_bosses_defeated(world_state.bosses_defeated)
		world.spawn_timers = world_state.spawn_timers
		world.quest_flags = world_state.flags
	session.spawn_enemies()
	_sync_items_to_entity()
	player_animator.reset(player.pos)
	if player_sprite is PlayerDesignSprite:
		player_sprite.reset_design()
	_apply_player_outfit()
	_apply_player_armor()

	if player_input != null:
		player_input.process_mode = Node.PROCESS_MODE_INHERIT
		player_input.setup(player.id, world, zone_view, registry)

	if entity_layer != null:
		entity_layer.reset()
		entity_layer.setup(session, zone_view, registry, player_marker)

	if vfx_layer != null:
		vfx_layer.setup(world, zone_view, registry)

	if hud != null:
		hud.clear_loot_markers()
		hud.setup(session, world, player, inventory, item_db, registry, entities_root, zone_view)
		var m_panel := hud.get_merchant_panel()
		if m_panel != null:
			m_panel.outfit_character = character_state

	if death_screen != null:
		death_screen.close()

	_pending_death_event.clear()
	_pending_death_entry.clear()
	_pending_death_error = ""
	_death_persisted = false

	_update_views()


func _create_entity_layer() -> void:
	if entities_root == null:
		return
	if entities_root.has_node("EntityLayer"):
		entity_layer = entities_root.get_node("EntityLayer") as EntityLayer
		entity_layer.view_parent = entities_root
		return

	var layer := EntityLayer.new()
	layer.name = "EntityLayer"
	entities_root.add_child(layer)
	layer.view_parent = entities_root
	entity_layer = layer
	entity_layer.setup(session, zone_view, registry, player_marker)
	entity_layer.event_emitted.connect(func(ev: Dictionary) -> void: event_emitted.emit(ev))


func _create_player_marker() -> void:
	if entities_root.has_node("PlayerMarker"):
		player_marker = entities_root.get_node("PlayerMarker") as Node2D
		player_sprite = player_marker.get_node_or_null("PlayerSprite") as LayeredSprite
		return

	var marker := Node2D.new()
	marker.name = "PlayerMarker"
	marker.add_child(EntityView.ground_shadow())

	player_marker = marker
	_install_player_sprite(_build_player_sprite())
	entities_root.add_child(marker)
	if player != null:
		player_animator.reset(player.pos)


func _install_player_sprite(sprite: LayeredSprite) -> void:
	if sprite is PlayerDesignCandidate and player_sprite is PlayerDesignCandidate:
		if player != null and player.dead and not _pending_death_event.is_empty():
			sprite.select_weapon(player_sprite.weapon_id)
			sprite.select_armor(player_sprite.armor_id, player_sprite.armor_outfit)
	if player_sprite != null:
		player_marker.remove_child(player_sprite)
		player_sprite.queue_free()
	var diamond := player_marker.get_node_or_null("Diamond")
	if diamond != null:
		player_marker.remove_child(diamond)
		diamond.queue_free()
	player_sprite = sprite
	if sprite is PlayerDesignSprite:
		sprite.set_external_strike_feedback(vfx_layer != null)
	var shadow := player_marker.get_node("Shadow") as Polygon2D
	shadow.visible = not (sprite is PlayerDesignCandidate)
	var hp_offset := -29.0
	if sprite != null:
		player_marker.add_child(sprite)
		player_marker.move_child(sprite, shadow.get_index() + 1)
		hp_offset = float(sprite.layout.get("hp_bar_y_offset", EntityView.DEFAULT_HP_BAR_Y_OFFSET))
	else:
		var marker := Node2D.new()
		marker.name = "Diamond"
		player_marker.add_child(marker)
		_add_diamond_marker(marker)
	player_marker.set_meta("hp_bar_y_offset", hp_offset)
	if entity_layer != null and entity_layer.player_hp_bar != null:
		entity_layer.player_hp_bar.y_offset = hp_offset
		entity_layer.player_hp_bar.queue_redraw()
	if player_flash != null:
		player_flash.retarget(sprite if sprite != null else player_marker)
	_apply_player_armor()


func _apply_player_armor() -> void:
	var candidate := player_sprite as PlayerDesignCandidate
	if candidate == null or player == null:
		_bind_player_equipment_inventory(null)
		return
	if player.dead and not _pending_death_event.is_empty():
		return
	var owner := "character:%d" % player.id
	var outfit := character_state.selected_outfit if character_state != null else "default"
	_resolve_player_equipment(owner)
	candidate.select_armor(_player_armor_id, outfit)
	candidate.select_weapon(_player_weapon_id)


func _resolve_player_equipment(owner: String) -> void:
	_bind_player_equipment_inventory(inventory)
	var armor_uid := inventory.get_equipped(owner, "armor") if inventory != null else 0
	var weapon_uid := inventory.get_equipped(owner, "weapon") if inventory != null else 0
	var owner_changed := owner != _player_equipment_owner
	if owner_changed or armor_uid != _player_armor_uid:
		_player_armor_id = PlayerDesignCandidate.equipped_armor(inventory, owner)
		_player_armor_uid = armor_uid
	if owner_changed or weapon_uid != _player_weapon_uid:
		_player_weapon_id = PlayerDesignCandidate.equipped_weapon(inventory, owner)
		_player_weapon_uid = weapon_uid
	_player_equipment_owner = owner


func _bind_player_equipment_inventory(source: Inventory) -> void:
	if source == _player_equipment_inventory:
		if source != null and not source.changed.is_connected(_invalidate_player_equipment):
			source.changed.connect(_invalidate_player_equipment)
			_invalidate_player_equipment()
		return
	if _player_equipment_inventory != null and _player_equipment_inventory.changed.is_connected(_invalidate_player_equipment):
		_player_equipment_inventory.changed.disconnect(_invalidate_player_equipment)
	_player_equipment_inventory = source
	if source != null and not source.changed.is_connected(_invalidate_player_equipment):
		source.changed.connect(_invalidate_player_equipment)
	_invalidate_player_equipment()


func _invalidate_player_equipment() -> void:
	_player_equipment_owner = ""


func _use_player_candidate() -> bool:
	return LaunchRequest.use_layered_player(character_128_candidate, force_previous_player_renderer)


func _player_outfit_entry(outfit: String) -> Dictionary:
	var appearances := CharacterAppearance.load_json(APPEARANCES_PATH, false)
	return CharacterAppearance.get_appearance(appearances, "player_" + outfit)


func _warn_player_appearance(message: String) -> void:
	if not _player_appearance_warnings.has(message):
		_player_appearance_warnings[message] = true
		push_warning(message)


## Returns a LayeredSprite for the player appearance, or null if no art could be loaded.
func _build_player_sprite() -> LayeredSprite:
	var outfit := character_state.selected_outfit if character_state != null else "default"
	var outfit_entry := _player_outfit_entry(outfit)
	player_rendered_outfit = outfit
	player_sprite_source = CharacterAppearance.SOURCE_NONE
	var manifests: Variant = outfit_entry.get("candidate_128")
	if _use_player_candidate():
		var candidate := PlayerDesignCandidate.new()
		candidate.textures = player_design_textures
		candidate.armor_atlases = player_armor_atlases
		candidate.weapon_atlases = player_weapon_atlases
		var configured := manifests is Dictionary
		if candidate.setup_candidate(manifests if configured else false, outfit):
			candidate.name = "PlayerSprite"
			player_sprite_source = "player_design_128"
			return candidate
		_warn_player_appearance("MainView: 128px outfit '%s' unavailable (%s); trying previous player appearance" % [outfit, candidate.setup_failure])
		candidate.free()
	var redesigned := PlayerDesignSprite.new()
	redesigned.textures = player_design_textures
	if redesigned.setup():
		if not redesigned.select_outfit(outfit, str(outfit_entry.get("sheet_root", ""))):
			if outfit in PlayerDesignCandidate.OUTFIT_DETAILS:
				_warn_player_appearance("MainView: previous outfit '%s' incomplete (%s); using its default outfit" % [outfit, outfit_entry.get("sheet_root", APPEARANCES_PATH)])
		redesigned.name = "PlayerSprite"
		player_sprite_source = "player_design"
		return redesigned
	redesigned.free()
	_warn_player_appearance("MainView: previous player appearance incomplete (%s, %s); trying stacked player sheets" % [
		PlayerDesignSprite.LOCOMOTION_PATH, PlayerDesignSprite.ACTION_PATH])
	var entry := outfit_entry if outfit_entry.has("layers") else _player_outfit_entry("default")
	if entry.is_empty():
		_warn_player_appearance("MainView: appearance '%s' missing in %s; using marker" % [PLAYER_APPEARANCE_ID, APPEARANCES_PATH])
		return null
	var sprite := _build_legacy_player_sprite(entry)
	if sprite == null:
		_warn_player_appearance("MainView: stacked player body unavailable in %s; using marker" % APPEARANCES_PATH)
	return sprite


func _build_legacy_player_sprite(entry: Dictionary) -> LayeredSprite:
	var sprite := LayeredSprite.new()
	if sprite.layout.is_empty():
		sprite.free()
		return null
	var built := CharacterAppearance.build_textures(entry, sprite.layout, true)
	var textures: Dictionary = built.get("layers", {})
	if not textures.has("body"):
		player_sprite_source = CharacterAppearance.SOURCE_NONE
		sprite.free()
		return null
	player_sprite_source = str(built.get("source", CharacterAppearance.SOURCE_NONE))
	sprite.name = "PlayerSprite"
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.set_layer_textures(textures)
	sprite.play(CharacterAnimator.ANIM_IDLE, "down")
	return sprite


## Fallback player marker (no sprite art available at all).
func _add_diamond_marker(marker: Node2D) -> void:
	var badge := Sprite2D.new()
	badge.centered = false
	badge.position = Vector2(-9, -23)
	badge.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	badge.texture = EntityView.marker_texture(PackedStringArray([
		".....########.....",
		"..###HHHHHHHH###..",
		".#HHHMMMMMMMMHHH#.",
		"#HHMMMMMGGMMMMMHH#",
		"#HMMMMMGWWGMMMMMH#",
		"#HMMMMGWWWWGMMMMH#",
		"#HMMMGWWWGWWGMMMH#",
		"#HMMGWWWGDDWWGMMH#",
		"#HMMMWWGDDDWWMMML#",
		"#HMMMWGDDDGGWMMML#",
		".#MMMGDDDGGGMMML#.",
		".#MMMDGDDGLLMMML#.",
		".#MMMMDGGLLMMMML#.",
		"..#MMMMLLMMMMML#..",
		"..#LMMMMMMMMMLL#..",
		"...#LLMMMMMMLL#...",
		"....#LLMMMMLL#....",
		".....#LLLLLL#.....",
		"......#LLLL#......",
		".......#LL#.......",
		"........##........",
		"........##........",
		"........##........",
	]), {
		"#": Color("#152432"), "H": Color("#9ee1ce"), "M": Color("#367d8c"),
		"L": Color("#235168"), "G": Color("#ebbc72"), "W": Color("#fff0c2"),
		"D": Color("#bc854d"),
	})
	marker.add_child(badge)


## Reads this frame's sim events and returns a Vector2 toward the player's attack target
## if the player attacked (damage dealt or skill cast), else null. View-only read.
func _player_attack_dir(events: Array[Dictionary]) -> Variant:
	if player == null:
		return null
	for ev: Dictionary in events:
		var ev_type := str(ev.get("type", ""))
		if int(ev.get("source", -1)) != player.id:
			continue
		if ev_type == "damage":
			var target: Entity = world.entities.get(int(ev.get("target", -1)), null) if world != null else null
			return (target.pos - player.pos) if target != null else Vector2.ZERO
		if ev_type == "skill_cast":
			return Vector2.ZERO
	return null


## The player's current basic attack interval in seconds (effective stats, else the
## balance value), 0 if unknown. View-only read; times the slash animation.
func _player_attack_interval_s() -> float:
	if player == null:
		return 0.0
	var stats: Stats = world.effective_stats(player) if world != null else player.stats
	if stats != null and stats.attack_interval > 0.0:
		return stats.attack_interval
	if registry != null and not player.kind.is_empty():
		var val: Variant = registry.get_balance(player.kind + ".attack_interval")
		if val is float or val is int:
			return maxf(float(val), 0.0)
	return 0.0


## True if this frame's sim events contain damage dealt to the player. View-only read.
func _player_was_damaged(events: Array[Dictionary]) -> bool:
	if player == null:
		return false
	for ev: Dictionary in events:
		if str(ev.get("type", "")) == "damage" and int(ev.get("target", -1)) == player.id:
			return true
	return false


func _exit_tree() -> void:
	_bind_player_equipment_inventory(null)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _on_attack_mode_changed(active: bool) -> void:
	if active:
		_set_attack_cursor(_attack_cursor_texture())
	else:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _set_attack_cursor(texture: Texture2D) -> void:
	Input.set_custom_mouse_cursor(texture, Input.CURSOR_CROSS, Vector2(10, 10) if texture != null else Vector2.ZERO)
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)


func _attack_cursor_texture() -> Texture2D:
	return EntityView.marker_texture(PackedStringArray([
		".........###.........",
		"........#RRR#........",
		"........#RWR#........",
		"........#RWR#........",
		".........#R#.........",
		".........#R#.........",
		"...##....#R#....##...",
		"..#RR#...#R#...#RR#..",
		".#RWRR#..#R#..#RRWR#.",
		"#RRWWRR##...##RRWWRR#",
		"#RWWWWRR.....RRWWWWR#",
		"#RRWWRR##...##RRWWRR#",
		".#RWRR#..#R#..#RRWR#.",
		"..#RR#...#R#...#RR#..",
		"...##....#R#....##...",
		".........#R#.........",
		".........#R#.........",
		"........#RWR#........",
		"........#RWR#........",
		"........#RRR#........",
		".........###.........",
	]), {"#": Color("#291d29"), "R": Color("#c24e43"), "W": Color("#ffe4a2")})


func _ground_move_texture() -> Texture2D:
	return EntityView.marker_texture(PackedStringArray([
		".........###.........",
		"........#WWW#........",
		".......#WGGGW#.......",
		".....##WGGGGGW##.....",
		"....#WGGG###GGGW#....",
		"...#WGG##...##GGW#...",
		"..#WGG#.......#GGW#..",
		"..#WG#....#....#GW#..",
		".#WG#....#W#....#GW#.",
		"#WG#....#WWW#....#GW#",
		"#WG#...#WWWWW#...#GW#",
		"#WG#....#WWW#....#GW#",
		".#WG#....#W#....#GW#.",
		"..#WG#....#....#GW#..",
		"..#WGG#.......#GGW#..",
		"...#WGG##...##GGW#...",
		"....#WGGG###GGGW#....",
		".....##WGGGGGW##.....",
		".......#WGGGW#.......",
		"........#WWW#........",
		".........###.........",
	]), {"#": Color("#26313a"), "G": Color("#d19a4f"), "W": Color("#fff0bd")})


func _on_ground_move_requested(pos: Vector2) -> void:
	if vfx_layer == null or zone_view == null:
		return
	var fx := VfxLayer.VfxEffect.new()
	fx.texture = _ground_move_texture()
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fx.duration_s = 0.3
	fx.position = zone_view.entity_to_world(pos)
	vfx_layer.add_child(fx)


func _process(delta: float) -> void:
	_advance_player_hit_feedback()
	if not _pending_death_event.is_empty():
		_show_pending_death_screen()
		return
	if TelegraphWindupPreview.is_active or LayeredSpritePreview.is_active or HudPreview.is_active or DeathScreenPreview.is_active or VfxPreview.is_active or HitSequencePreview.is_active:
		_update_views()
		return

	if death_screen != null and death_screen.is_open():
		return

	if session != null:
		var clamped_dt := clamp_frame_dt(delta, max_frame_dt_s)
		session.step(clamped_dt)
	elif world != null:
		var clamped_dt := clamp_frame_dt(delta, max_frame_dt_s)
		world.step(clamped_dt)
	_update_views()


## Saved character position as a Vector2, or null when it is missing or its tile is not
## walkable in this zone (e.g. a save made on an older map), so the caller uses zone.entry.
static func saved_spawn_pos(p_zone: Zone, position: Array) -> Variant:
	if p_zone == null or position.size() < 2:
		return null
	var pos := Vector2(float(position[0]), float(position[1]))
	if not pos.is_finite():
		return null
	if not p_zone.is_walkable(Vector2i(floori(pos.x), floori(pos.y))):
		return null
	return pos


static func clamp_frame_dt(delta: float, max_dt: float) -> float:
	if is_nan(delta) or delta <= 0.0:
		return 0.0
	if is_nan(max_dt) or max_dt <= 0.0:
		return 0.0
	if delta > max_dt:
		return max_dt
	return delta


func _update_views() -> void:
	if player == null or zone_view == null:
		return

	var suppress_travel_visuals := false
	if session != null:
		var travel := session.take_travel()
		if not travel.is_empty():
			suppress_travel_visuals = bool(travel.get("ok", false)) or bool(travel.get("zone_changed", false))
			_handle_travel(travel)

	_update_chunks()

	var world_pos := zone_view.entity_to_world(player.pos)
	if player_marker != null:
		player_marker.position = world_pos

	if entity_layer != null:
		entity_layer.sync(suppress_travel_visuals)

	var events: Array[Dictionary] = []
	if entity_layer != null and not suppress_travel_visuals:
		events = entity_layer.last_events
	var player_hit := _player_was_damaged(events)
	for event: Dictionary in events:
		if str(event.get("type", "")) == "damage" and int(event.get("target", -1)) == player.id:
			pending_player_hit_feedback += 1
			pending_player_hit_shakes += 1
	_advance_player_hit_feedback()
	if player.dead:
		pending_player_hit_feedback = 0
		if player_flash != null:
			player_flash.stop()
	_apply_player_armor()
	if player_sprite is PlayerDesignSprite:
		player_sprite.sync_player(player, world, events, get_process_delta_time())
	elif player_sprite != null:
		var now_tick: int = world.tick_count if world != null else 0
		if player_hit and not player.dead:
			player_animator.trigger_hurt(player_sprite, now_tick, world.tick_length if world != null else 0.0)
		var attack_dir: Variant = _player_attack_dir(events)
		var slash_s := 0.0
		if attack_dir != null:
			slash_s = CharacterAnimator.slash_seconds_within(player_sprite.layout, _player_attack_interval_s())
		player_animator.update(player_sprite, player.pos, player.dead, attack_dir, now_tick, slash_s)

	if camera != null:
		camera.follow(world_pos)

	if hud != null:
		hud.update_view()
	_show_pending_death_screen()


## View-only: the player was hit this frame -> flash the player and shake the camera.
func _advance_player_hit_feedback() -> void:
	var player_is_dead := player == null or player.dead
	if player_is_dead and player_flash != null:
		player_flash.stop()
	var flash_active := player_flash != null and player_flash.active
	var camera_was_shaking := camera != null and camera.shaking
	if camera == null:
		pending_player_hit_shakes = 0
	elif pending_player_hit_shakes > 0 and not camera_was_shaking and (player_is_dead or not flash_active):
		pending_player_hit_shakes -= 1
		camera.shake()

	if player_is_dead:
		pending_player_hit_feedback = 0
		return
	if pending_player_hit_feedback <= 0:
		return
	if flash_active:
		return
	if camera_was_shaking:
		return
	pending_player_hit_feedback -= 1
	if player_flash == null and player_marker != null:
		player_flash = HitFlash.attach(player_marker, player_sprite if player_sprite != null else player_marker, registry)
	if player_flash != null:
		player_flash.trigger()


## Records where the player stands in the save: chunk + chunk-local position on
## the chunked floor; inside a door's zone (the dungeon) the door's return chunk
## and tile, so a load resumes on the chunked floor; the raw world position on
## the classic single-zone path. Leaves the character untouched when the
## position cannot be recorded safely.
func _capture_character_position(target: CharacterState = null) -> void:
	if target == null:
		target = character_state
	if target == null or player == null:
		return
	if in_chunked_mode() and chunked_world != null:
		ChunkResume.capture_position(chunked_world.map, target, player.pos)
		return
	if chunked_world != null:
		# Inside a door's zone: keep the chunk the door returns to (never write
		# zone coordinates as a chunk-local position).
		if session != null and not session.active_door.is_empty():
			ChunkResume.capture_door_return(chunked_world.map, target, session.active_door)
		return
	# Classic single-zone path: keep the old raw world position.
	if target.chunk.is_empty():
		target.position = [player.pos.x, player.pos.y]


func _sync_progression_to_character(target: CharacterState = null) -> void:
	if target == null:
		target = character_state
	if target == null or player == null:
		return
	target.level = player.level
	target.xp = player.xp
	target.hp = player.hp
	if player.stats != null:
		target.stats = player.stats.duplicate()


func save_now() -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "error": load_error, "value": null}
	if save_store == null or world_state == null:
		return {"ok": false, "error": "MainView is not initialized", "value": null}

	if character_state != null and character_state.status != "dead" and player != null:
		_capture_character_position()
		_sync_progression_to_character()
		if character_state.zone.is_empty():
			character_state.zone = "floor1"

	_sync_items_to_character()

	var save_c: Dictionary = {"ok": true}
	if character_state != null:
		save_c = save_store.save_character(save_slot, character_state)
		if not save_c.get("ok", false):
			_sync_items_to_entity()
			return save_c

	var save_w := save_store.save_world(save_slot, world_state)
	if not save_w.get("ok", false):
		_sync_items_to_entity()
		return save_w

	if player != null and not player.dead:
		_sync_items_to_entity()

	return {"ok": true, "error": "", "value": null}


func _sync_items_to_entity() -> void:
	if world_state == null or world_state.inventory == null or player == null or character_state == null:
		return
	var ent_owner := "character:%d" % player.id
	var char_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if ent_owner == char_owner:
		return

	var char_equipped := world_state.inventory.get_all_equipped(char_owner)
	var char_items := world_state.inventory.items_of(char_owner)
	for uid: int in char_items:
		world_state.inventory.transfer(uid, ent_owner)
	for s in char_equipped.keys():
		world_state.inventory.equip(ent_owner, int(char_equipped[s]))


func _sync_items_to_character() -> void:
	if world_state == null or world_state.inventory == null or player == null or character_state == null:
		return
	var ent_owner := "character:%d" % player.id
	var char_owner := character_state.id if character_state.id.begins_with("character:") else "character:" + character_state.id
	if ent_owner == char_owner:
		return

	var ent_equipped := world_state.inventory.get_all_equipped(ent_owner)
	var ent_items := world_state.inventory.items_of(ent_owner)
	for uid: int in ent_items:
		world_state.inventory.transfer(uid, char_owner)
	for s in ent_equipped.keys():
		world_state.inventory.equip(char_owner, int(ent_equipped[s]))
