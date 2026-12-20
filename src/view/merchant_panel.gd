class_name MerchantPanel
extends PanelContainer
## Centred merchant panel: lists the NPC's stock ("merchant:<id>" items) with a Take
## button per row. No currency yet: Take moves the item to the active character via
## Inventory.transfer. Close button or Esc hides it.

signal item_taken(uid: int)
signal quest_changed
signal items_acquired(def_ids: Array[String])
signal closed

const INTERFACE_THEME: Theme = preload("res://assets/ui/interface_theme.tres")

const PANEL_WIDTH: float = 420.0
const PANEL_HEIGHT: float = 430.0
const LIST_HEIGHT: float = 320.0
const TITLE_FONT_SIZE: int = 18
const BODY_FONT_SIZE: int = 12
const TITLE_COLOR := Color(1.0, 0.88, 0.55, 1.0)
const BODY_COLOR := Color(0.88, 0.92, 1.0, 1.0)
const EMPTY_COLOR := Color(0.6, 0.65, 0.7, 0.85)
const EMPTY_TEXT: String = "(nothing in stock)"

var skill_state: Callable
var skill_commit: Callable
var skill_box: VBoxContainer = null
var skill_label: Label = null
var skill_unlock: Button = null
var guarding_unlock: Button = null
var skill_choice: OptionButton = null
var skill_error: String = ""

var inventory: Inventory = null
var item_db: ItemDB = null
var npc: Dictionary = {}
var merchant_id: String = ""
var character_owner: String = ""
var quest_flags: Dictionary = {}
var slime_commit: Callable
var slime_error: String = ""
var slime_label: Label = null
var slime_button: Button = null
var bat_commit: Callable
var bat_error: String = ""
var bat_label: Label = null
var bat_button: Button = null
var quest_commit: Callable
var quest_error: String = ""
var marker_commit: Callable
var marker_error: String = ""
var marker_label: Label = null
var marker_button: Button = null
var herb_commit: Callable
var herb_error: String = ""
var herb_label: Label = null
var herb_button: Button = null
var tool_commit: Callable
var tool_error: String = ""
var tool_label: Label = null
var tool_button: Button = null
var field_tonic_commit: Callable
var field_tonic_error: String = ""
var field_tonic_label: Label = null
var field_tonic_button: Button = null
var reinforced_vest_commit: Callable
var reinforced_vest_error: String = ""
var reinforced_vest_label: Label = null
var reinforced_vest_button: Button = null
var wardens_edge_commit: Callable
var wardens_edge_error: String = ""
var wardens_edge_label: Label = null
var wardens_edge_button: Button = null
var bosses_defeated: Array[String] = []
var training_sword_commit: Callable
var training_sword_error: String = ""
var training_sword_label: Label = null
var training_sword_button: Button = null
var supply_commit: Callable
var supply_error: String = ""
var supply_label: Label = null
var supply_button: Button = null
var note_commit: Callable
var note_error: String = ""
var note_label: Label = null
var note_button: Button = null
var ledger_commit: Callable
var ledger_error: String = ""
var ledger_label: Label = null
var ledger_button: Button = null
var outfit_commit: Callable
var outfit_character: CharacterState = null
var outfit_error: String = ""
var outfit_box: VBoxContainer = null

var quest_label: Label = null
var quest_button: Button = null
var title_label: Label = null
var rows_vbox: VBoxContainer = null
var close_button: Button = null


func _init() -> void:
	name = "MerchantPanel"
	add_to_group("world_input_blocker")
	custom_minimum_size = Vector2(PANEL_WIDTH, PANEL_HEIGHT)
	size = custom_minimum_size

	theme = INTERFACE_THEME
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	var vbox := VBoxContainer.new()
	vbox.name = "VBox"
	vbox.add_theme_constant_override("separation", 10)
	add_child(vbox)

	title_label = Label.new()
	title_label.name = "TitleLabel"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	title_label.add_theme_color_override("font_color", TITLE_COLOR)
	title_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	title_label.add_theme_constant_override("shadow_offset_x", 1)
	title_label.add_theme_constant_override("shadow_offset_y", 1)
	vbox.add_child(title_label)

	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size = Vector2(0.0, LIST_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	content.add_theme_constant_override("separation", 6)
	outfit_box = VBoxContainer.new()
	content.add_child(outfit_box)

	field_tonic_label = Label.new()
	field_tonic_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	field_tonic_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	field_tonic_button = Button.new()
	field_tonic_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	field_tonic_button.pressed.connect(_on_field_tonic_pressed)
	_add_quest_section(content, field_tonic_label, field_tonic_button)

	reinforced_vest_label = Label.new()
	reinforced_vest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reinforced_vest_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	reinforced_vest_button = Button.new()
	reinforced_vest_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	reinforced_vest_button.pressed.connect(_on_reinforced_vest_pressed)
	_add_quest_section(content, reinforced_vest_label, reinforced_vest_button)

	wardens_edge_label = Label.new()
	wardens_edge_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wardens_edge_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	wardens_edge_button = Button.new()
	wardens_edge_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	wardens_edge_button.pressed.connect(_on_wardens_edge_pressed)
	_add_quest_section(content, wardens_edge_label, wardens_edge_button)

	training_sword_label = Label.new()
	training_sword_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	training_sword_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	training_sword_button = Button.new()
	training_sword_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	training_sword_button.pressed.connect(_on_training_sword_pressed)
	_add_quest_section(content, training_sword_label, training_sword_button)

	quest_label = Label.new()
	quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	quest_button = Button.new()
	quest_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	quest_button.pressed.connect(_on_quest_pressed)
	_add_quest_section(content, quest_label, quest_button)

	slime_label = Label.new()
	slime_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	slime_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	slime_button = Button.new()
	slime_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	slime_button.pressed.connect(_on_slime_pressed)
	_add_quest_section(content, slime_label, slime_button)

	bat_label = Label.new()
	bat_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bat_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	bat_button = Button.new()
	bat_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	bat_button.pressed.connect(_on_bat_pressed)
	_add_quest_section(content, bat_label, bat_button)

	supply_label = Label.new()
	supply_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	supply_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	supply_button = Button.new()
	supply_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	supply_button.pressed.connect(_on_supply_pressed)
	_add_quest_section(content, supply_label, supply_button)

	note_label = Label.new()
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	note_button = Button.new()
	note_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	note_button.pressed.connect(_on_note_pressed)
	_add_quest_section(content, note_label, note_button)

	ledger_label = Label.new()
	ledger_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ledger_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	ledger_button = Button.new()
	ledger_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	ledger_button.pressed.connect(_on_ledger_pressed)
	_add_quest_section(content, ledger_label, ledger_button)

	tool_label = Label.new()
	tool_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tool_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	tool_button = Button.new()
	tool_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	tool_button.pressed.connect(_on_tool_pressed)
	_add_quest_section(content, tool_label, tool_button)

	herb_label = Label.new()
	herb_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	herb_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	herb_button = Button.new()
	herb_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	herb_button.pressed.connect(_on_herb_pressed)
	_add_quest_section(content, herb_label, herb_button)

	marker_label = Label.new()
	marker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	marker_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)

	marker_button = Button.new()
	marker_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	marker_button.pressed.connect(_on_marker_pressed)
	_add_quest_section(content, marker_label, marker_button)

	skill_box = VBoxContainer.new()
	content.add_child(skill_box)
	skill_label = Label.new()
	skill_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skill_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	skill_box.add_child(skill_label)
	skill_unlock = Button.new()
	skill_unlock.pressed.connect(_on_skill_unlock)
	skill_box.add_child(skill_unlock)
	guarding_unlock = Button.new()
	guarding_unlock.pressed.connect(_on_guarding_unlock)
	skill_box.add_child(guarding_unlock)
	skill_choice = OptionButton.new()
	skill_box.add_child(skill_choice)
	var skill_slots := HBoxContainer.new()
	skill_box.add_child(skill_slots)
	for slot: String in ["Q", "W", "R"]:
		var button := Button.new()
		button.text = "Assign " + slot
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_skill_assign.bind(slot))
		skill_slots.add_child(button)

	var stock_title := Label.new()
	stock_title.text = "Stock"
	stock_title.add_theme_color_override("font_color", TITLE_COLOR)
	content.add_child(stock_title)

	rows_vbox = VBoxContainer.new()
	rows_vbox.name = "Rows"
	rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_vbox.add_theme_constant_override("separation", 4)
	content.add_child(rows_vbox)

	var btn_center := CenterContainer.new()
	btn_center.name = "ButtonCenter"
	vbox.add_child(btn_center)

	close_button = Button.new()
	close_button.name = "CloseButton"
	close_button.text = "Close"
	close_button.custom_minimum_size = Vector2(110.0, 28.0)
	close_button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	close_button.pressed.connect(close)
	btn_center.add_child(close_button)

	_style_buttons(vbox)
	visible = false


func _add_quest_section(content: VBoxContainer, label: Label, button: Button) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"QuestOffer"
	content.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	label.theme_type_variation = &"QuestBody"
	box.add_child(label)
	box.add_child(button)


func _style_quest_section(label: Label, button: Button, state: String, error: String) -> void:
	var panel := label.get_parent().get_parent() as PanelContainer
	panel.visible = label.visible
	var style := &"QuestOffer"
	if not error.is_empty():
		style = &"QuestFailed"
	elif state == "completed":
		style = &"QuestComplete"
	elif state == "active" or state == "seeking":
		style = &"QuestActive"
		if button.visible and not button.disabled:
			style = &"QuestReady"
	elif state == "unavailable":
		style = &"QuestUnavailable"
	panel.theme_type_variation = style


func _style_quest_sections() -> void:
	_style_quest_section(quest_label, quest_button, str(quest_flags.get("diamond_quest", "not_started")), quest_error)
	_style_quest_section(slime_label, slime_button, str(quest_flags.get("q12_slime.state", "not_started")), slime_error)
	_style_quest_section(bat_label, bat_button, str(quest_flags.get("q13_bat.state", "not_started")), bat_error)
	_style_quest_section(supply_label, supply_button, str(quest_flags.get("q03_supply_request.state", "not_started")), supply_error)
	_style_quest_section(note_label, note_button, str(quest_flags.get("q03_tavi_note.state", "not_started")), note_error)
	_style_quest_section(ledger_label, ledger_button, str(quest_flags.get("q03_ledger.state", "not_started")), ledger_error)
	_style_quest_section(tool_label, tool_button, str(quest_flags.get("q03_tool.state", "not_started")), tool_error)
	_style_quest_section(herb_label, herb_button, str(quest_flags.get("q03_herb.state", "not_started")), herb_error)
	_style_quest_section(marker_label, marker_button, str(quest_flags.get("q03_marker.state", "not_started")), marker_error)
	_style_quest_section(field_tonic_label, field_tonic_button, "completed" if quest_flags.get("i14_field_tonic.claimed", false) else "not_started", field_tonic_error)
	_style_quest_section(reinforced_vest_label, reinforced_vest_button, "completed" if quest_flags.get("i12_reinforced_vest.claimed", false) else "not_started", reinforced_vest_error)
	_style_quest_section(training_sword_label, training_sword_button, "completed" if quest_flags.get("i09_training_sword.claimed", false) else "not_started", training_sword_error)
	var edge_state := "unavailable"
	if quest_flags.get("i11_wardens_edge.claimed", false):
		edge_state = "completed"
	elif bosses_defeated.has("floor1_warden"):
		edge_state = "not_started"
	_style_quest_section(wardens_edge_label, wardens_edge_button, edge_state, wardens_edge_error)


func _style_buttons(node: Node) -> void:
	if node is Button and not node is OptionButton:
		var button := node as Button
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	for child: Node in node.get_children():
		_style_buttons(child)


## Centres the panel in a viewport of the given size.
func place_center(viewport_size: Vector2) -> void:
	position = (viewport_size - size) / 2.0


## Opens the panel for a zone NPC entry; taken items go to `p_character_owner`
## ("character:<id>").
func open_for(p_npc: Dictionary, p_inventory: Inventory, p_item_db: ItemDB, p_character_owner: String, p_quest_flags: Dictionary = {}, p_bosses_defeated: Array[String] = []) -> void:
	wardens_edge_error = ""
	field_tonic_error = ""
	reinforced_vest_error = ""
	training_sword_error = ""
	skill_error = ""
	quest_error = ""
	slime_error = ""
	bat_error = ""
	ledger_error = ""
	note_error = ""
	supply_error = ""
	tool_error = ""
	herb_error = ""
	marker_error = ""
	outfit_error = ""
	npc = p_npc
	merchant_id = str(p_npc.get("id", ""))
	inventory = p_inventory
	item_db = p_item_db
	character_owner = p_character_owner
	quest_flags = p_quest_flags
	bosses_defeated = p_bosses_defeated
	title_label.text = title_for(p_npc)
	refresh()
	visible = true


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func is_shown() -> bool:
	return visible


func get_title() -> String:
	return title_label.text


## Rebuilds one row (name + Take button) per stock item.
func refresh() -> void:
	_refresh_field_tonic()
	_refresh_reinforced_vest()
	_refresh_training_sword()
	_refresh_wardens_edge()
	_refresh_skills()
	_refresh_quest()
	_refresh_slime()
	_refresh_bat()
	_refresh_note()
	_refresh_supply()
	_refresh_ledger()
	_refresh_tool()
	_refresh_herb()
	_refresh_marker()
	_style_quest_sections()
	for child: Node in rows_vbox.get_children():
		rows_vbox.remove_child(child)
		child.queue_free()
	_add_outfit_controls()

	var rows := stock_rows(inventory, item_db, merchant_id)
	if rows.is_empty():
		var empty := Label.new()
		empty.name = "EmptyLabel"
		empty.text = EMPTY_TEXT
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
		empty.add_theme_color_override("font_color", EMPTY_COLOR)
		rows_vbox.add_child(empty)
		return

	for row: Dictionary in rows:
		var uid: int = int(row["uid"])
		var hbox := HBoxContainer.new()
		hbox.name = "Row_%d" % uid
		hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var name_label := Label.new()
		name_label.name = "NameLabel"
		name_label.text = str(row["name"])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
		name_label.add_theme_color_override("font_color", BODY_COLOR)
		hbox.add_child(name_label)

		var take_btn := Button.new()
		take_btn.name = "TakeButton"
		take_btn.text = "Take"
		take_btn.custom_minimum_size = Vector2(64.0, 24.0)
		take_btn.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
		take_btn.pressed.connect(func() -> void: take(uid))
		hbox.add_child(take_btn)

		rows_vbox.add_child(hbox)


func _add_outfit_controls() -> void:
	for child: Node in outfit_box.get_children():
		outfit_box.remove_child(child)
		child.queue_free()
	if outfit_character == null:
		return
	if merchant_id in ["floor1_smith", "floor1_cartographer"]:
		var surveyor := merchant_id == "floor1_cartographer"
		var outfit := "surveyor" if surveyor else "workshop"
		var claim_label := Label.new()
		claim_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		claim_label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
		var claimed := outfit_character.unlocked_outfits.has(outfit)
		if not outfit_error.is_empty():
			claim_label.text = outfit_error
		elif claimed:
			claim_label.text = "Completed: %s outfit claimed." % outfit.capitalize()
		elif surveyor:
			claim_label.text = "Neris offers the Surveyor outfit."
		else:
			claim_label.text = "Orrin offers the Workshop outfit."
		outfit_box.add_child(claim_label)
		if not claimed:
			var claim := Button.new()
			claim.text = "Claim %s outfit" % outfit.capitalize()
			_style_buttons(claim)
			claim.pressed.connect(_on_outfit_pressed.bind("claim_surveyor" if surveyor else "claim_workshop"))
			outfit_box.add_child(claim)
		return
	if merchant_id != "floor1_city_merchant":
		return
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	label.text = outfit_error if not outfit_error.is_empty() else "Outfit: " + outfit_character.selected_outfit.capitalize()
	outfit_box.add_child(label)
	var buttons := HFlowContainer.new()
	outfit_box.add_child(buttons)
	if not outfit_character.unlocked_outfits.has("wayfarer"):
		var claim := Button.new()
		claim.text = "Claim Wayfarer outfit"
		claim.custom_minimum_size.x = 140.0
		_style_buttons(claim)
		claim.pressed.connect(_on_outfit_pressed.bind("claim"))
		buttons.add_child(claim)
	if not outfit_character.unlocked_outfits.is_empty():
		for outfit: String in ["default", "wayfarer", "workshop", "surveyor"]:
			if outfit != "default" and not outfit_character.unlocked_outfits.has(outfit):
				continue
			var button := Button.new()
			button.text = "Wear " + outfit.capitalize()
			button.custom_minimum_size.x = 100.0
			_style_buttons(button)
			button.disabled = outfit_character.selected_outfit == outfit
			button.pressed.connect(_on_outfit_pressed.bind(outfit))
			buttons.add_child(button)


func _on_outfit_pressed(action: String) -> void:
	if not outfit_commit.is_valid() or not bool(outfit_commit.call(action, character_owner)):
		outfit_error = "Outfit could not be saved. Please try again."
	else:
		outfit_error = ""
	refresh()


func _refresh_skills() -> void:
	var available := merchant_id in ["floor1_watchkeeper", "floor1_smith", "floor1_cartographer", "floor1_city_merchant"] and skill_state.is_valid() and skill_commit.is_valid()
	skill_box.visible = available
	if not available:
		return
	var state: Dictionary = skill_state.call()
	var unlocked: Array = state.get("unlocked", [])
	var loadout: Dictionary = state.get("loadout", {})
	var offered := _offered_skill()
	var description := "Piercing Point: line, range 3.5 tiles, width 0.6, 135% damage, cooldown 5s."
	var offered_name := "Piercing Point"
	if offered == "measured_thrust":
		description = "Measured Thrust: line, range 4.5 tiles, width 0.5, 170% damage, cast 0.55s, cooldown 8s."
		offered_name = "Measured Thrust"
	elif offered == "close_arc":
		description = "Close Arc: short 1.7 tile reach, broad 140 degree cone, 80% damage, cooldown 4s."
		offered_name = "Close Arc"
	elif offered == "turning_blade":
		description = "Turning Blade: circle centered on you, 1.5 tile radius, 90% damage, cast 0.35s, cooldown 7s."
		offered_name = "Turning Blade"
	if merchant_id == "floor1_watchkeeper":
		description += "\nGuarding Cut: 2 tile cone, 70°, 80% damage; +30% defense for 3s, cooldown 8s."
	skill_label.text = description + ("\nQ: %s  W: %s  R: %s" % [str(loadout.get("Q", "")), str(loadout.get("W", "")), str(loadout.get("R", ""))])
	if not skill_error.is_empty():
		skill_label.text += "\n" + skill_error
	skill_unlock.text = offered_name + " unlocked" if unlocked.has(offered) else "Unlock " + offered_name
	skill_unlock.disabled = unlocked.has(offered)
	guarding_unlock.visible = merchant_id == "floor1_watchkeeper"
	var has_guard := unlocked.has("guarding_cut")
	var claim_owner := str(state.get("guarding_claim", ""))
	var claimed_elsewhere := not claim_owner.is_empty() and claim_owner != str(state.get("character_id", ""))
	guarding_unlock.text = "Guarding Cut unlocked" if has_guard else "Unlock Guarding Cut"
	if claimed_elsewhere:
		guarding_unlock.text = "Guarding Cut claimed by another character"
	guarding_unlock.disabled = has_guard or claimed_elsewhere
	var selected := skill_choice.get_selected_id()
	skill_choice.clear()
	var names := {"ember_lance": "Ember Lance", "crescent_sweep": "Crescent Sweep", "mending_gale": "Mending Gale", "piercing_point": "Piercing Point", "measured_thrust": "Measured Thrust", "close_arc": "Close Arc", "guarding_cut": "Guarding Cut", "turning_blade": "Turning Blade"}
	for skill: String in unlocked:
		if names.has(skill):
			skill_choice.add_item(names[skill])
			skill_choice.set_item_metadata(skill_choice.item_count - 1, skill)
	if selected >= 0 and selected < skill_choice.item_count:
		skill_choice.select(selected)


func _offered_skill() -> String:
	if merchant_id == "floor1_city_merchant":
		return "turning_blade"
	if merchant_id == "floor1_cartographer":
		return "measured_thrust"
	if merchant_id == "floor1_smith":
		return "close_arc"
	return "piercing_point"


func _on_skill_unlock() -> void:
	skill_error = str(skill_commit.call("unlock", "", _offered_skill()))
	_refresh_skills()


func _on_guarding_unlock() -> void:
	skill_error = str(skill_commit.call("unlock", "", "guarding_cut"))
	_refresh_skills()


func _on_skill_assign(slot: String) -> void:
	if skill_choice.selected < 0:
		return
	var skill_id := str(skill_choice.get_item_metadata(skill_choice.selected))
	skill_error = str(skill_commit.call("select", slot, skill_id))
	_refresh_skills()


func _refresh_quest() -> void:
	var is_quest_merchant := merchant_id == "floor1_city_merchant"
	quest_label.visible = is_quest_merchant
	quest_button.visible = is_quest_merchant
	if not is_quest_merchant:
		return
	var state := str(quest_flags.get("diamond_quest", "not_started"))
	match state:
		"not_started":
			quest_label.text = "Please bring me the diamond from the ruin outside the city."
			quest_button.text = "Accept quest"
			quest_button.disabled = false
		"seeking":
			quest_label.text = "The diamond is guarded in the ruin outside the city. Bring it back to me."
			quest_button.text = "Hand over diamond"
			quest_button.disabled = _diamond_uid() == 0
			if not quest_button.disabled:
				quest_label.text = "You found the diamond. Hand it over to receive the Ruin Sword."
		"completed":
			quest_label.text = "Thank you for bringing back the diamond. I received it and awarded you the Ruin Sword."
			quest_button.visible = false
	if not quest_error.is_empty():
		quest_label.text = quest_error


func _refresh_slime() -> void:
	var is_watchkeeper := merchant_id == "floor1_watchkeeper"
	slime_label.visible = is_watchkeeper
	slime_button.visible = is_watchkeeper
	if not is_watchkeeper:
		return
	var state := str(quest_flags.get("q12_slime.state", "not_started"))
	var count := int(quest_flags.get("q12_slime.count", 0))
	match state:
		"not_started":
			slime_label.text = "Defeat 3 bog slimes after accepting. Return for one Healing Draught. Progress: 0/3."
			slime_button.text = "Accept slime quest"
			slime_button.disabled = false
		"active":
			slime_label.text = "Active: Defeat bog slimes and return for one Healing Draught. Progress: %d/3." % count
			slime_button.text = "Claim Healing Draught"
			slime_button.disabled = count < 3
		"completed":
			slime_label.text = "Completed: 3/3 bog slimes. Your reward was one Healing Draught."
			slime_button.visible = false
	if not slime_error.is_empty():
		slime_label.text += " " + slime_error


func _on_slime_pressed() -> void:
	if merchant_id != "floor1_watchkeeper" or inventory == null:
		return
	var state := str(quest_flags.get("q12_slime.state", "not_started"))
	if state not in ["not_started", "active"]:
		return
	var action := "accept" if state == "not_started" else "hand_in"
	if not slime_commit.is_valid() or not _commit_reward(slime_commit, [action, character_owner], action == "hand_in"):
		slime_error = "That did not work. Please try again."
	else:
		slime_error = ""
		quest_changed.emit()
	refresh()


func _refresh_bat() -> void:
	var is_watchkeeper := merchant_id == "floor1_watchkeeper"
	bat_label.visible = is_watchkeeper
	bat_button.visible = is_watchkeeper
	if not is_watchkeeper:
		return
	var state := str(quest_flags.get("q13_bat.state", "not_started"))
	var count := int(quest_flags.get("q13_bat.count", 0))
	match state:
		"not_started":
			bat_label.text = "Defeat 3 cinder bats after accepting. Return for one Healing Draught. Progress: 0/3."
			bat_button.text = "Accept bat quest"
			bat_button.disabled = false
		"active":
			bat_label.text = "Active: Defeat cinder bats and return for one Healing Draught. Progress: %d/3." % count
			bat_button.text = "Claim Healing Draught"
			bat_button.disabled = count < 3
		"completed":
			bat_label.text = "Completed: 3/3 cinder bats. Your reward was one Healing Draught."
			bat_button.visible = false
	if not bat_error.is_empty():
		bat_label.text += " " + bat_error


func _on_bat_pressed() -> void:
	if merchant_id != "floor1_watchkeeper" or inventory == null:
		return
	var state := str(quest_flags.get("q13_bat.state", "not_started"))
	if state not in ["not_started", "active"]:
		return
	var action := "accept" if state == "not_started" else "hand_in"
	if not bat_commit.is_valid() or not _commit_reward(bat_commit, [action, character_owner], action == "hand_in"):
		bat_error = "That did not work. Please try again."
	else:
		bat_error = ""
		quest_changed.emit()
	refresh()


func _refresh_supply() -> void:
	var is_tavi := merchant_id == "floor1_city_merchant"
	var is_elowen := merchant_id == "floor1_apothecary"
	supply_label.visible = is_tavi or is_elowen
	supply_button.visible = false
	if not supply_label.visible:
		return
	var state := str(quest_flags.get("q03_supply_request.state", "not_started"))
	match state:
		"not_started":
			if is_elowen:
				supply_label.text = "Delivery: Take my supply request to Tavi at her house for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
				supply_button.text = "Accept supply delivery"
				supply_button.visible = true
				supply_button.disabled = false
			else:
				supply_label.visible = false
		"active":
			supply_label.text = "Active: Deliver Elowen's supply request to Tavi at her house for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			if is_tavi:
				supply_button.text = "Deliver supply request"
				supply_button.visible = true
				supply_button.disabled = _supply_uid() == 0
		"completed":
			supply_label.text = "Completed: Elowen's supply request reached Tavi at her house. The reward was one Healing Draught."
	if not supply_error.is_empty():
		supply_label.text = supply_error


func _supply_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "q03_supply_request":
			return uid
	return 0


func _on_supply_pressed() -> void:
	if inventory == null:
		return
	var state := str(quest_flags.get("q03_supply_request.state", "not_started"))
	var action := ""
	if merchant_id == "floor1_apothecary" and state == "not_started":
		action = "accept"
	elif merchant_id == "floor1_city_merchant" and state == "active":
		action = "hand_in"
	else:
		return
	if not supply_commit.is_valid() or not _commit_reward(supply_commit, [action, character_owner], action == "hand_in"):
		supply_error = "That did not work. Please try again."
	else:
		supply_error = ""
		quest_changed.emit()
	refresh()


func _refresh_note() -> void:
	var is_tavi := merchant_id == "floor1_city_merchant"
	var is_orrin := merchant_id == "floor1_smith"
	note_label.visible = is_tavi or is_orrin
	note_button.visible = false
	if not note_label.visible:
		return
	var state := str(quest_flags.get("q03_tavi_note.state", "not_started"))
	match state:
		"not_started":
			if is_tavi:
				note_label.text = "Delivery: Take my note to Orrin at his workshop for one Healing Draught. If you fall, retrieve it free from my Take list."
				note_button.text = "Accept note delivery"
				note_button.visible = true
				note_button.disabled = false
			else:
				note_label.visible = false
		"active":
			note_label.text = "Active: Deliver Tavi's note to Orrin at his workshop for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			if is_orrin:
				note_button.text = "Deliver note"
				note_button.visible = true
				note_button.disabled = _note_uid() == 0
		"completed":
			note_label.text = "Completed: Tavi's note reached Orrin at his workshop. The reward was one Healing Draught."
	if not note_error.is_empty():
		note_label.text = note_error


func _note_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "q03_tavi_note":
			return uid
	return 0


func _on_note_pressed() -> void:
	if inventory == null:
		return
	var state := str(quest_flags.get("q03_tavi_note.state", "not_started"))
	var action := ""
	if merchant_id == "floor1_city_merchant" and state == "not_started":
		action = "accept"
	elif merchant_id == "floor1_smith" and state == "active":
		action = "hand_in"
	else:
		return
	if not note_commit.is_valid() or not _commit_reward(note_commit, [action, character_owner], action == "hand_in"):
		note_error = "That did not work. Please try again."
	else:
		note_error = ""
		quest_changed.emit()
	refresh()


func _refresh_ledger() -> void:
	var is_tavi := merchant_id == "floor1_city_merchant"
	ledger_label.visible = is_tavi
	ledger_button.visible = is_tavi
	if not is_tavi:
		return
	var state := str(quest_flags.get("q03_ledger.state", "not_started"))
	match state:
		"not_started":
			ledger_label.text = "Lost ledger: Find my ledger on the southern town road west of my house. Return it for one Healing Draught. If you fall, retrieve it from me."
			ledger_button.text = "Accept ledger quest"
			ledger_button.disabled = false
		"active":
			ledger_label.text = "Active: Find my ledger on the southern town road west of my house and return it for one Healing Draught. If you fall, retrieve it from me."
			ledger_button.text = "Return ledger"
			ledger_button.disabled = _ledger_uid() == 0
		"completed":
			ledger_label.text = "Completed: Thank you for returning my ledger. Your reward was one Healing Draught."
			ledger_button.visible = false
	if not ledger_error.is_empty():
		ledger_label.text = ledger_error


func _ledger_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "q03_ledger":
			return uid
	return 0


func _on_ledger_pressed() -> void:
	if merchant_id != "floor1_city_merchant" or inventory == null:
		return
	var state := str(quest_flags.get("q03_ledger.state", "not_started"))
	var action := "accept" if state == "not_started" else "hand_in"
	if state not in ["not_started", "active"]:
		return
	if not ledger_commit.is_valid() or not _commit_reward(ledger_commit, [action, character_owner], action == "hand_in"):
		ledger_error = "That did not work. Please try again."
	else:
		ledger_error = ""
		quest_changed.emit()
	refresh()


func _refresh_field_tonic() -> void:
	var is_elowen := merchant_id == "floor1_apothecary"
	field_tonic_label.visible = is_elowen
	field_tonic_button.visible = is_elowen and quest_flags.get("i14_field_tonic.claimed", false) != true
	if not is_elowen:
		return
	if quest_flags.get("i14_field_tonic.claimed", false) == true:
		field_tonic_label.text = "Completed: You claimed Elowen's Field Tonic bundle (2)."
	else:
		field_tonic_label.text = "Elowen offers a Field Tonic bundle: 2 tonics."
		field_tonic_button.text = "Claim Field Tonic bundle (2)"
	if not field_tonic_error.is_empty():
		field_tonic_label.text = field_tonic_error


func _on_field_tonic_pressed() -> void:
	if merchant_id != "floor1_apothecary" or quest_flags.get("i14_field_tonic.claimed", false) != false:
		return
	if not field_tonic_commit.is_valid() or not _commit_reward(field_tonic_commit, [character_owner], true):
		field_tonic_error = "Could not save the Field Tonic bundle. Please try again."
	else:
		field_tonic_error = ""
		quest_changed.emit()
	refresh()


func _refresh_reinforced_vest() -> void:
	var is_tavi := merchant_id == "floor1_city_merchant"
	reinforced_vest_label.visible = is_tavi
	reinforced_vest_button.visible = is_tavi and quest_flags.get("i12_reinforced_vest.claimed", false) != true
	if not is_tavi:
		return
	if quest_flags.get("i12_reinforced_vest.claimed", false) == true:
		reinforced_vest_label.text = "Completed: You claimed Tavi's Reinforced Vest (+2 defense, +15 maximum HP)."
	else:
		reinforced_vest_label.text = "Tavi offers a Reinforced Vest: +2 defense, +15 maximum HP."
		reinforced_vest_button.text = "Claim Reinforced Vest"
	if not reinforced_vest_error.is_empty():
		reinforced_vest_label.text = reinforced_vest_error


func _on_reinforced_vest_pressed() -> void:
	if merchant_id != "floor1_city_merchant" or quest_flags.get("i12_reinforced_vest.claimed", false) != false:
		return
	if not reinforced_vest_commit.is_valid() or not _commit_reward(reinforced_vest_commit, [character_owner], true):
		reinforced_vest_error = "Could not save the Reinforced Vest reward. Please try again."
	else:
		reinforced_vest_error = ""
		quest_changed.emit()
	refresh()


func _refresh_wardens_edge() -> void:
	var is_mara := merchant_id == "floor1_watchkeeper"
	var defeated := bosses_defeated.has("floor1_warden")
	var claimed: bool = quest_flags.get("i11_wardens_edge.claimed", false) == true
	wardens_edge_label.visible = is_mara
	wardens_edge_button.visible = is_mara and defeated and not claimed
	if not is_mara:
		return
	if claimed:
		wardens_edge_label.text = "Completed: You claimed Warden's Edge."
	elif defeated:
		wardens_edge_label.text = "Mara offers Warden's Edge: a sword with 9 weapon damage."
		wardens_edge_button.text = "Claim Warden's Edge"
	else:
		wardens_edge_label.text = "Defeat the Thornback Warden to claim Warden's Edge."
	if not wardens_edge_error.is_empty():
		wardens_edge_label.text = wardens_edge_error


func _on_wardens_edge_pressed() -> void:
	if merchant_id != "floor1_watchkeeper" or not bosses_defeated.has("floor1_warden") or quest_flags.get("i11_wardens_edge.claimed", false) != false:
		return
	if not wardens_edge_commit.is_valid() or not _commit_reward(wardens_edge_commit, [character_owner], true):
		wardens_edge_error = "Could not save Warden's Edge. Please try again."
	else:
		wardens_edge_error = ""
		quest_changed.emit()
	refresh()


func _refresh_training_sword() -> void:
	var is_orrin := merchant_id == "floor1_smith"
	training_sword_label.visible = is_orrin
	training_sword_button.visible = is_orrin and quest_flags.get("i09_training_sword.claimed", false) != true
	if not is_orrin:
		return
	if quest_flags.get("i09_training_sword.claimed", false) == true:
		training_sword_label.text = "Completed: You claimed Orrin's Training Sword."
	else:
		training_sword_label.text = "Orrin offers you a Training Sword."
		training_sword_button.text = "Claim Training Sword"
	if not training_sword_error.is_empty():
		training_sword_label.text = training_sword_error


func _on_training_sword_pressed() -> void:
	if merchant_id != "floor1_smith" or quest_flags.get("i09_training_sword.claimed", false) != false:
		return
	if not training_sword_commit.is_valid() or not _commit_reward(training_sword_commit, [character_owner], true):
		training_sword_error = "Could not save the Training Sword reward. Please try again."
	else:
		training_sword_error = ""
		quest_changed.emit()
	refresh()


func _refresh_tool() -> void:
	var is_orrin := merchant_id == "floor1_smith"
	tool_label.visible = is_orrin
	tool_button.visible = is_orrin
	if not is_orrin:
		return
	var state := str(quest_flags.get("q03_tool.state", "not_started"))
	match state:
		"not_started":
			tool_label.text = "Lost tool: Find my tool on the paving south and west of my workshop, near the southern edge of town. Return it for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			tool_button.text = "Accept tool quest"
			tool_button.disabled = false
		"active":
			tool_label.text = "Active: Find my tool on the paving south and west of my workshop, near the southern edge of town and return it for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			tool_button.text = "Return tool"
			tool_button.disabled = _tool_uid() == 0
		"completed":
			tool_label.text = "Completed: Thank you for returning my tool. Your reward was one Healing Draught."
			tool_button.visible = false
	if not tool_error.is_empty():
		tool_label.text = tool_error


func _tool_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "q03_tool":
			return uid
	return 0


func _on_tool_pressed() -> void:
	if merchant_id != "floor1_smith" or inventory == null:
		return
	var state := str(quest_flags.get("q03_tool.state", "not_started"))
	var action := "accept" if state == "not_started" else "hand_in"
	if state not in ["not_started", "active"]:
		return
	if not tool_commit.is_valid() or not _commit_reward(tool_commit, [action, character_owner], action == "hand_in"):
		tool_error = "That did not work. Please try again."
	else:
		tool_error = ""
		quest_changed.emit()
	refresh()


func _refresh_herb() -> void:
	var is_elowen := merchant_id == "floor1_apothecary"
	herb_label.visible = is_elowen
	herb_button.visible = is_elowen
	if not is_elowen:
		return
	var state := str(quest_flags.get("q03_herb.state", "not_started"))
	match state:
		"not_started":
			herb_label.text = "Herb request: Gather an herb southwest of the ruin. Return it for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			herb_button.text = "Accept herb quest"
			herb_button.disabled = false
		"active":
			herb_label.text = "Active: Gather the herb southwest of the ruin and return it for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			herb_button.text = "Return herb"
			herb_button.disabled = _herb_uid() == 0
		"completed":
			herb_label.text = "Completed: Thank you for bringing my herb. Your reward was one Healing Draught."
			herb_button.visible = false
	if not herb_error.is_empty():
		herb_label.text = herb_error


func _herb_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "q03_herb":
			return uid
	return 0


func _on_herb_pressed() -> void:
	if merchant_id != "floor1_apothecary" or inventory == null:
		return
	var state := str(quest_flags.get("q03_herb.state", "not_started"))
	var action := "accept" if state == "not_started" else "hand_in"
	if state not in ["not_started", "active"]:
		return
	if not herb_commit.is_valid() or not _commit_reward(herb_commit, [action, character_owner], action == "hand_in"):
		herb_error = "That did not work. Please try again."
	else:
		herb_error = ""
		quest_changed.emit()
	refresh()


func _refresh_marker() -> void:
	var is_neris := merchant_id == "floor1_cartographer"
	marker_label.visible = is_neris
	marker_button.visible = is_neris
	if not is_neris:
		return
	var state := str(quest_flags.get("q03_marker.state", "not_started"))
	match state:
		"not_started":
			marker_label.text = "Marker request: Find my survey marker southeast of the ruin. Return it for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			marker_button.text = "Accept marker quest"
			marker_button.disabled = false
		"active":
			marker_label.text = "Active: Find my survey marker southeast of the ruin and return it for one Healing Draught. If you fall, retrieve it free from Tavi's Take list."
			marker_button.text = "Return marker"
			marker_button.disabled = _marker_uid() == 0
		"completed":
			marker_label.text = "Completed: Thank you for returning my survey marker. Your reward was one Healing Draught."
			marker_button.visible = false
	if not marker_error.is_empty():
		marker_label.text = marker_error


func _marker_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "q03_marker":
			return uid
	return 0


func _on_marker_pressed() -> void:
	if merchant_id != "floor1_cartographer" or inventory == null:
		return
	var state := str(quest_flags.get("q03_marker.state", "not_started"))
	var action := "accept" if state == "not_started" else "hand_in"
	if state not in ["not_started", "active"]:
		return
	if not marker_commit.is_valid() or not _commit_reward(marker_commit, [action, character_owner], action == "hand_in"):
		marker_error = "That did not work. Please try again."
	else:
		marker_error = ""
		quest_changed.emit()
	refresh()


func _diamond_uid() -> int:
	if inventory == null:
		return 0
	for uid: int in inventory.items_of(character_owner):
		if inventory.def_id_of(uid) == "quest_diamond":
			return uid
	return 0


func _on_quest_pressed() -> void:
	if merchant_id != "floor1_city_merchant" or inventory == null:
		return
	var state := str(quest_flags.get("diamond_quest", "not_started"))
	var snapshot := inventory.to_dict()
	var had_state := quest_flags.has("diamond_quest")
	if state == "not_started":
		quest_flags["diamond_quest"] = "seeking"
	elif state == "seeking":
		var diamond := _diamond_uid()
		if diamond == 0:
			return
		if item_db == null or not item_db.has_item("ruin_sword"):
			_quest_failed(snapshot, state, had_state)
			return
		var reward := item_db.get_item("ruin_sword")
		if str(reward.get("type", "")) != "weapon" or not ItemDB.validate_item(reward).is_empty():
			_quest_failed(snapshot, state, had_state)
			return
		var sword := inventory.create("ruin_sword", character_owner)
		if sword < 0:
			_quest_failed(snapshot, state, had_state)
			return
		if not inventory.transfer(diamond, "consumed"):
			_quest_failed(snapshot, state, had_state)
			return
		quest_flags["diamond_quest"] = "completed"
	else:
		return
	if quest_commit.is_valid() and not bool(quest_commit.call(character_owner)):
		_quest_failed(snapshot, state, had_state)
		return
	quest_error = ""
	if state == "seeking":
		_emit_acquired(snapshot["items"])
	refresh()
	quest_changed.emit()


func _commit_reward(commit: Callable, args: Array, notify: bool) -> bool:
	var before: Dictionary = inventory.to_dict()["items"] if notify and inventory != null else {}
	if not bool(commit.callv(args)):
		return false
	if notify and inventory != null:
		_emit_acquired(before)
	return true


func _emit_acquired(before: Dictionary) -> void:
	var acquired: Array[String] = []
	for uid: int in inventory.items_of(character_owner):
		if not before.has(uid) and not before.has(str(uid)):
			acquired.append(inventory.def_id_of(uid))
	if not acquired.is_empty():
		items_acquired.emit(acquired)


func _quest_failed(snapshot: Dictionary, state: String, had_state: bool) -> void:
	inventory.restore(snapshot)
	if not had_state:
		quest_flags.erase("diamond_quest")
	else:
		quest_flags["diamond_quest"] = state
	quest_error = "That did not work. Please try again."
	refresh()


## Number of stock rows currently listed (0 when only the empty label shows).
func row_count() -> int:
	var count := 0
	for child: Node in rows_vbox.get_children():
		if child is HBoxContainer:
			count += 1
	return count


## Take button action: moves `uid` to the character and refreshes the list.
func take(uid: int) -> bool:
	var ok := take_item(inventory, merchant_id, uid, character_owner)
	if ok:
		refresh()
		item_taken.emit(uid)
	return ok


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE)):
		close()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


## Pure: the merchant's inventory owner string ("merchant:<id>").
static func merchant_owner(p_merchant_id: String) -> String:
	if p_merchant_id.begins_with("merchant:"):
		return p_merchant_id
	return "merchant:" + p_merchant_id


## Pure: panel title from the NPC entry, e.g. "Smith Orrin - Merchant".
static func title_for(p_npc: Dictionary) -> String:
	var who := NpcView.display_name_for(p_npc)
	var kind := str(p_npc.get("kind", "")).strip_edges()
	if kind.is_empty():
		return who
	return "%s - %s" % [who, kind.capitalize()]


## Pure: [{uid, name}] for each item owned by the merchant, sorted by uid. The name comes
## from the item data, falling back to the def id.
static func stock_rows(p_inventory: Inventory, p_item_db: ItemDB, p_merchant_id: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if p_inventory == null or p_merchant_id.is_empty():
		return rows
	for uid: int in p_inventory.items_of(merchant_owner(p_merchant_id)):
		var def_id := p_inventory.def_id_of(uid)
		var item_name := def_id
		if p_item_db != null and p_item_db.has_item(def_id):
			item_name = str(p_item_db.get_item(def_id).get("name", def_id))
		rows.append({"uid": uid, "name": item_name})
	return rows


## Take logic: moves `uid` from the merchant's stock to `p_character_owner`. False when
## the item is not in that merchant's stock or the recipient is not a character.
static func take_item(p_inventory: Inventory, p_merchant_id: String, uid: int, p_character_owner: String) -> bool:
	if p_inventory == null or p_merchant_id.is_empty():
		return false
	if not p_character_owner.begins_with("character:") or not Inventory.is_valid_owner(p_character_owner):
		return false
	if not p_inventory.items_of(merchant_owner(p_merchant_id)).has(uid):
		return false
	return p_inventory.transfer(uid, p_character_owner)
