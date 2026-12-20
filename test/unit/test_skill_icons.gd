extends GutTest

const SLOTS: Array[String] = ["Q", "W", "R", "E"]
const EXPECTED_FILES: Dictionary = {
	"Q": "icon_ember_lance",
	"W": "icon_crescent_sweep",
	"R": "icon_mending_gale",
	"E": "icon_shadow_step",
}

var _registry: DataRegistry


func before_each() -> void:
	_registry = DataRegistry.new()
	_registry.load_dir("res://data")


func _registry_with_icon(icon_entry: Dictionary) -> DataRegistry:
	var reg := DataRegistry.new()
	reg._tables["skills"] = {"test_skill": {"name": "Test Strike", "slot": "Q", "icon": "icon_test"}}
	reg._tables["icons"] = {"icon_test": icon_entry}
	return reg


func test_icons_table_loads_and_validates() -> void:
	assert_eq(_registry.validate().size(), 0, "res://data should validate: %s" % str(_registry.validate()))
	assert_gt(_registry.ids("icons").size(), 0, "icons.json should load as the 'icons' table")


func test_every_skill_icon_has_an_icons_entry() -> void:
	for s_id: String in _registry.ids("skills"):
		var icon_id := SkillIcons.icon_id_for_skill(_registry, s_id)
		assert_false(icon_id.is_empty(), "skill '%s' needs an icon id" % s_id)
		assert_true(_registry.has_entry("icons", icon_id), "icon '%s' (skill '%s') needs an icons.json entry" % [icon_id, s_id])
		var path := SkillIcons.icon_path(_registry, icon_id)
		assert_false(path.is_empty(), "icon '%s' (skill '%s') needs an art file path" % [icon_id, s_id])
		assert_true(ResourceLoader.exists(path), "icon '%s' file must exist, got '%s'" % [icon_id, path])


func test_icon_entries_are_well_formed() -> void:
	for icon_id: String in _registry.ids("icons"):
		var entry := _registry.get_entry("icons", icon_id)
		assert_true(entry.get("path") is String, "icon '%s' needs a string path" % icon_id)
		if entry.has("color"):
			var color: Variant = entry["color"]
			assert_true(color is Array and (color as Array).size() == 4, "icon '%s' color must be [r,g,b,a]" % icon_id)


func test_each_slot_maps_to_the_chosen_icon_id() -> void:
	for slot_key: String in SLOTS:
		var skill_id := SkillIcons.skill_id_for_slot(_registry, slot_key)
		assert_false(skill_id.is_empty(), "slot %s should resolve to a skill" % slot_key)
		assert_eq(SkillIcons.icon_id_for_skill(_registry, skill_id), EXPECTED_FILES[slot_key], "slot %s icon id" % slot_key)


func test_skill_id_for_slot_prefers_equipped_skill() -> void:
	assert_eq(SkillIcons.skill_id_for_slot(_registry, "Q", {"Q": "crescent_sweep"}), "crescent_sweep")
	assert_eq(SkillIcons.icon_id_for_skill(_registry, SkillIcons.skill_id_for_slot(_registry, "Q", {"Q": "close_arc"})), "icon_close_arc")
	assert_eq(SkillIcons.skill_id_for_slot(_registry, "Q"), "ember_lance")
	assert_eq(SkillIcons.skill_id_for_slot(_registry, "E", {"Q": "ember_lance"}), "shadow_step")
	assert_eq(SkillIcons.skill_id_for_slot(null, "Q"), "")


func test_icon_color_from_data_or_fallback() -> void:
	var reg := _registry_with_icon({"path": "res://nowhere.svg", "color": [0.1, 0.2, 0.3, 1.0]})
	assert_eq(SkillIcons.icon_color(reg, "icon_test", Color.WHITE), Color(0.1, 0.2, 0.3, 1.0))
	var reg_no_color := _registry_with_icon({"path": "res://nowhere.svg"})
	assert_eq(SkillIcons.icon_color(reg_no_color, "icon_test", Color.WHITE), Color.WHITE)
	assert_eq(SkillIcons.icon_color(reg, "icon_unknown", Color.RED), Color.RED)


func test_missing_icon_file_falls_back_to_letter() -> void:
	var reg := _registry_with_icon({"path": "res://assets/ui/skills/does_not_exist.svg", "color": [1.0, 0.0, 0.0, 1.0]})
	var info := SkillIcons.resolve_slot(reg, "Q", {}, Color.WHITE)
	assert_eq(info["skill_id"], "test_skill")
	assert_eq(info["icon_id"], "icon_test")
	assert_null(info["texture"], "missing art must give no texture")
	assert_eq(info["letter"], "T", "fallback letter is the skill name initial")
	assert_eq(info["color"], Color(1.0, 0.0, 0.0, 1.0))


func test_unknown_icon_id_and_empty_path_are_tolerated() -> void:
	assert_eq(SkillIcons.icon_path(_registry, "icon_unknown"), "")
	assert_null(SkillIcons.load_texture(""))
	var info := SkillIcons.resolve_slot(null, "W", {}, Color.WHITE)
	assert_null(info["texture"])
	assert_eq(info["letter"], "W", "no registry: fall back to the slot key")


func test_hud_slots_get_icon_or_fallback() -> void:
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.registry = _registry
	hud.refresh_skill_icons()
	for slot_key: String in SLOTS:
		var comp: HUD.SkillSlotComponent = hud.get_skill_slot(slot_key)
		assert_not_null(comp)
		var path := SkillIcons.icon_path(_registry, SkillIcons.icon_id_for_skill(_registry, SkillIcons.skill_id_for_slot(_registry, slot_key)))
		if ResourceLoader.exists(path):
			assert_true(comp.has_icon_texture(), "slot %s should show its fetched icon" % slot_key)
		else:
			assert_false(comp.has_icon_texture(), "slot %s without art uses the letter fallback" % slot_key)
		assert_false(comp.fallback_letter.is_empty(), "slot %s always has a fallback letter" % slot_key)
		assert_eq(comp.key_label.text, slot_key, "slot %s keeps its key letter" % slot_key)
		var texture := comp.icon_texture
		var letter := comp.fallback_letter
		comp.set_cooldown(0.5, 1.0)
		assert_eq(comp.icon_texture, texture, "cooldown preserves %s icon" % slot_key)
		assert_eq(comp.fallback_letter, letter)
		assert_eq(comp.key_label.text, slot_key)
		comp.set_cooldown(0.0, 0.0)
		assert_eq(comp.icon_texture, texture, "ready preserves %s icon" % slot_key)
		assert_eq(comp.fallback_letter, letter)


func test_all_registered_icon_art_has_transparent_margins() -> void:
	var skill_ids: Array[String] = ["crescent_sweep", "ember_lance", "mending_gale", "shadow_step", "piercing_point", "guarding_cut", "measured_thrust", "close_arc", "turning_blade"]
	assert_eq(_registry.ids("skills").size(), skill_ids.size())
	var images: Array[PackedByteArray] = []
	for skill_id: String in skill_ids:
		var icon_id := "icon_" + skill_id
		var path := "res://assets/ui/icons/" + icon_id + ".png"
		assert_eq(SkillIcons.icon_id_for_skill(_registry, skill_id), icon_id)
		assert_eq(SkillIcons.icon_path(_registry, icon_id), path)
		var texture := SkillIcons.load_texture(path)
		assert_not_null(texture, "%s must load" % path)
		if texture == null:
			continue
		var image := texture.get_image()
		assert_eq(image.get_size(), Vector2i(32, 32), path)
		var bounds := image.get_used_rect()
		assert_gte(bounds.position.x, 1, path)
		assert_gte(bounds.position.y, 1, path)
		assert_lte(bounds.end.x, 31, path)
		assert_lte(bounds.end.y, 31, path)
		assert_gte(bounds.size.x, 16, path)
		assert_gte(bounds.size.y, 16, path)
		assert_false(images.has(image.get_data()), "%s must have distinct art" % path)
		images.append(image.get_data())


func test_hud_missing_resource_and_unknown_skill_use_fallbacks() -> void:
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.registry = _registry_with_icon({"path": "res://assets/ui/icons/missing.png"})
	hud.refresh_skill_icons()
	var slot: HUD.SkillSlotComponent = hud.get_skill_slot("Q")
	assert_false(slot.has_icon_texture())
	assert_eq(slot.fallback_letter, "T")
	slot.set_cooldown(0.5, 1.0)
	slot.configure_fail({"flash_duration_s": 0.35, "label_duration_s": 0.9})
	slot.show_fail("no skill")
	assert_eq(slot.fallback_letter, "T")
	assert_true(slot.fail_active)
	assert_gt(slot.fail_flash, 0.0)
	assert_true(slot.is_fail_label_visible())
	assert_eq(slot.cd_fraction, 0.5)
	assert_true(slot.cd_label.visible)
	assert_eq(slot.cd_label.text, "1.0")
	var fallback_font := ThemeDB.fallback_font
	var fallback_size := slot.fallback_draw_font_size()
	var baseline := slot.fallback_baseline()
	var fallback_top := baseline.y - fallback_font.get_ascent(fallback_size) - 2.0
	var fallback_bottom := baseline.y + fallback_font.get_descent(fallback_size) + 2.0
	var cd_font := slot.cd_label.get_theme_font("font")
	var cd_size := slot.cd_label.get_theme_font_size("font_size")
	var cd_outline := float(slot.cd_label.get_theme_constant("outline_size"))
	var cd_height := cd_font.get_height(cd_size)
	var cd_top := slot.cd_label.position.y + (slot.cd_label.size.y - cd_height) * 0.5 - cd_outline
	var cd_bottom := cd_top + cd_height + cd_outline * 2.0
	assert_gte(fallback_top, 0.0)
	assert_lte(fallback_bottom, cd_top)
	assert_lte(cd_bottom, slot.slot_size)
	hud.registry._tables["skills"].clear()
	hud.refresh_skill_icons()
	assert_false(slot.has_icon_texture())
	assert_eq(slot.fallback_letter, "Q")
