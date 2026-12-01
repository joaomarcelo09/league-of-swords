extends GutTest
## Milestone 3 item 7: HUD level readout, XP bar and visible level-up.

const MAP_PATH := "res://data/zones/floor1/test_arena.map"
const JSON_PATH := "res://data/zones/floor1/test_arena.json"
const DATA_DIR := "res://data"

var _registry: DataRegistry = null
var _session: GameSession = null
var _player: Entity = null


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir(DATA_DIR)
	var zone := Zone.load_files(MAP_PATH, JSON_PATH)
	var item_db := ItemDB.new(_registry)
	var inventory := Inventory.new(item_db)
	_session = GameSession.new(zone, _registry, inventory, item_db)
	_player = _session.spawn_player()


func _new_hud() -> HUD:
	var hud := HUD.new()
	autofree(hud)
	hud.setup(_session, _session.world, _player, _session.inventory, _session.item_db, _registry, null, null)
	return hud


func test_xp_fraction_helper() -> void:
	assert_almost_eq(HUD.xp_fraction(0, 0, 30), 0.0, 1e-5)
	assert_almost_eq(HUD.xp_fraction(15, 0, 30), 0.5, 1e-5)
	assert_almost_eq(HUD.xp_fraction(55, 30, 80), 0.5, 1e-5, "progress is within the level")
	assert_almost_eq(HUD.xp_fraction(500, 30, 80), 1.0, 1e-5, "clamped")
	assert_almost_eq(HUD.xp_fraction(10, 80, -1), 1.0, 1e-5, "missing threshold is full, not a division")


func test_level_label_reads_logic_state() -> void:
	var hud := _new_hud()
	assert_eq(hud.get_level_label().text, "Lv 1")
	_session.world.experience.award_xp(30)
	hud.update_view()
	assert_eq(_session.world.experience.level, 2)
	assert_eq(hud.get_level_label().text, "Lv 2", "HUD follows the sim's level")


func test_xp_bar_fills_proportionally_to_next_threshold() -> void:
	var hud := _new_hud()
	var exp_state := _session.world.experience
	var span := exp_state.xp_required(2) - exp_state.xp_required(1)
	exp_state.award_xp(span / 2)
	hud.update_view()
	assert_almost_eq(hud.get_xp_bar().ratio, 0.5, 0.05)
	assert_false(hud.get_xp_bar().maxed)

	# Level 2: the bar restarts relative to the level 2 -> 3 span.
	exp_state.award_xp(exp_state.xp_required(2) - exp_state.xp)
	hud.update_view()
	assert_eq(exp_state.level, 2)
	assert_almost_eq(hud.get_xp_bar().ratio, 0.0, 1e-5)
	var span2 := exp_state.xp_required(3) - exp_state.xp_required(2)
	exp_state.award_xp(span2 / 2)
	hud.update_view()
	assert_almost_eq(hud.get_xp_bar().ratio, 0.5, 0.05)


func test_level_cap_renders_maxed_bar() -> void:
	var hud := _new_hud()
	var exp_state := _session.world.experience
	exp_state.award_xp(exp_state.xp_required(exp_state.max_level()) + 1000)
	hud.update_view()
	assert_eq(exp_state.level, exp_state.max_level())
	assert_eq(hud.get_level_label().text, "Lv %d" % exp_state.max_level())
	assert_almost_eq(hud.get_xp_bar().ratio, 1.0, 1e-5)
	assert_true(hud.get_xp_bar().maxed)
	assert_eq(hud.get_xp_bar().label.text, "MAX")


func test_level_up_event_shows_banner_then_hides() -> void:
	var hud := _new_hud()
	assert_false(hud.get_level_up_label().visible, "hidden before any level-up")
	hud.handle_event({"type": "level_up", "entity": _player.id, "level": 2, "xp": 30, "gains": {}})
	assert_true(hud.get_level_up_label().visible)
	assert_string_contains(hud.get_level_up_label().text, "2")
	hud._advance_level_up(HUD.DEFAULT_LEVEL_UP_DURATION_S + 0.1)
	assert_false(hud.get_level_up_label().visible, "banner expires")


func test_level_up_of_other_entity_is_ignored() -> void:
	var hud := _new_hud()
	hud.handle_event({"type": "level_up", "entity": _player.id + 999, "level": 2, "xp": 30, "gains": {}})
	assert_false(hud.get_level_up_label().visible)
