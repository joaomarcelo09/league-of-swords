extends GutTest

const METADATA_PATH := "res://assets/characters/player_design/action/frames.json"


func test_action_sheets_and_timing() -> void:
	var metadata := CharacterAppearance.load_json(METADATA_PATH)
	assert_eq(metadata.get("canvas"), [64.0, 64.0])
	assert_eq(metadata.get("ground_anchor"), [32.0, 60.0])
	assert_eq(int(metadata.get("attack_duration_ms", 0)), 450)
	assert_eq(int(metadata.get("recovery_duration_ms", 0)), 200)
	assert_eq(int(metadata.get("contact_frame", 0)), 3)
	for direction in ["north", "south", "east", "west"]:
		var actions: Dictionary = metadata["directions"][direction]
		for action in ["attack", "recovery"]:
			var data: Dictionary = actions[action]
			var count := 6 if action == "attack" else 3
			var duration := 450 if action == "attack" else 200
			assert_eq(int(data["frame_count"]), count)
			assert_eq(int(data["duration_ms"]), duration)
			assert_eq(data["frames"].size(), count)
			var image := Image.load_from_file("res://" + str(data["sheet"]))
			assert_not_null(image)
			if image == null:
				continue
			assert_eq(image.get_size(), Vector2i(count * 64, 64))
			for index in range(count):
				var pose: Dictionary = data["frames"][index]
				assert_eq(pose["grip"].size(), 2)
				assert_true(int(pose["grip"][0]) > 0 and int(pose["grip"][0]) < 64)
				assert_true(int(pose["grip"][1]) > 0 and int(pose["grip"][1]) < 60)
				assert_false(image.get_region(Rect2i(index * 64, 0, 64, 60)).is_invisible())
				assert_true(image.get_region(Rect2i(index * 64, 60, 64, 4)).is_invisible())
		var slash: Dictionary = actions["slash"]
		assert_eq(int(slash["start_ms"]), 150)
		assert_eq(int(slash["duration_ms"]), 75)
		var effect := Image.load_from_file("res://" + str(slash["image"]))
		assert_not_null(effect)
		if effect != null:
			assert_eq(effect.get_size(), Vector2i(64, 64))
			assert_false(effect.is_invisible())


func test_recovery_ends_in_standing_pose() -> void:
	var metadata := CharacterAppearance.load_json(METADATA_PATH)
	for direction in ["north", "south", "east", "west"]:
		var data: Dictionary = metadata["directions"][direction]["recovery"]
		var sheet := Image.load_from_file("res://" + str(data["sheet"]))
		var standing := Image.load_from_file("res://assets/characters/player_design/standing/" + direction + ".png")
		if sheet == null or standing == null:
			fail_test("Recovery and standing images must load")
			continue
		assert_eq(sheet.get_region(Rect2i(128, 0, 64, 64)).get_data(), standing.get_data())


func test_weapon_stays_inside_each_pose_canvas() -> void:
	var metadata := CharacterAppearance.load_json(METADATA_PATH)
	var sword := Image.load_from_file("res://" + str(metadata["weapon"]))
	assert_not_null(sword)
	if sword == null:
		return
	var pivot := Vector2(32, 35)
	for direction in ["north", "south", "east", "west"]:
		for action in ["attack", "recovery", "death"]:
			var poses: Array = metadata["directions"][direction][action]["frames"]
			for pose in poses:
				var grip := Vector2(pose["grip"][0], pose["grip"][1])
				var angle := deg_to_rad(float(pose["rotation_degrees"]))
				var inside := true
				for y in range(64):
					for x in range(64):
						if sword.get_pixel(x, y).a == 0.0:
							continue
						var point := (Vector2(x, y) - pivot).rotated(angle) + grip
						inside = inside and point.x >= 0.0 and point.x < 64.0 and point.y >= 0.0 and point.y < 64.0
				assert_true(inside, direction + " " + action + " sword must fit its canvas")
				if direction == "west":
					var order := ["sword", "body"] if action == "death" else ["sword", "body", "grip"]
					assert_eq(pose["order"], order)
				else:
					assert_eq(pose["order"], ["body", "sword", "grip"])


func test_reaction_reuse_and_death_art() -> void:
	var metadata := CharacterAppearance.load_json(METADATA_PATH)
	for direction in ["north", "south", "east", "west"]:
		var actions: Dictionary = metadata["directions"][direction]
		for reaction in ["hurt", "skill_cue"]:
			var reuse: Dictionary = actions[reaction]
			var source: Dictionary = actions[reuse["reuse_action"]]
			assert_true(int(reuse["frame"]) >= 0 and int(reuse["frame"]) < source["frames"].size())
		var death: Dictionary = actions["death"]
		assert_eq(death["frames"].size(), 1)
		var image := Image.load_from_file("res://" + str(death["sheet"]))
		assert_not_null(image)
		if image != null:
			assert_eq(image.get_size(), Vector2i(64, 64))
			assert_false(image.is_invisible())
			assert_true(image.get_region(Rect2i(0, 60, 64, 4)).is_invisible())


func test_each_action_grip_has_a_hand_in_the_body_art() -> void:
	var metadata := CharacterAppearance.load_json(METADATA_PATH)
	for direction in ["north", "south", "east", "west"]:
		for action in ["attack", "recovery"]:
			var data: Dictionary = metadata["directions"][direction][action]
			var image := Image.load_from_file("res://" + str(data["sheet"]))
			if image == null:
				fail_test("Action image must load")
				continue
			for index in range(data["frames"].size()):
				var grip: Array = data["frames"][index]["grip"]
				var has_hand := false
				for y in range(int(grip[1]) - 2, int(grip[1]) + 3):
					for x in range(int(grip[0]) - 2, int(grip[0]) + 3):
						var pixel := image.get_pixel(index * 64 + x, y)
						if pixel.a > 0.0 and pixel.r > 0.47 and pixel.r > pixel.g * 1.25 and pixel.g > pixel.b * 1.12:
							has_hand = true
				assert_true(has_hand, direction + " " + action + " frame " + str(index) + " needs a hand at its grip")


func test_staged_action_set_matches_standing_and_idle() -> void:
	for direction in ["north", "south", "east", "west"]:
		var standing := Image.load_from_file("res://docs/img/jgt-167/standing/" + direction + ".png")
		var idle := Image.load_from_file("res://docs/img/jgt-168/idle/" + direction + ".png")
		var recovery := Image.load_from_file("res://docs/img/jgt-169/recovery/" + direction + ".png")
		if standing == null or idle == null or recovery == null:
			fail_test("Staged standing, idle and recovery images must load")
			continue
		assert_eq(recovery.get_region(Rect2i(128, 0, 64, 64)).get_data(), standing.get_data())
		assert_eq(idle.get_region(Rect2i(0, 0, 64, 64)).get_data(), standing.get_data())
		for action in ["attack", "recovery", "death"]:
			var count := 1
			if action == "attack":
				count = 6
			elif action == "recovery":
				count = 3
			var sheet := Image.load_from_file("res://docs/img/jgt-169/" + action + "/" + direction + ".png")
			if sheet == null:
				fail_test("Staged action image must load")
				continue
			assert_eq(sheet.get_size(), Vector2i(64 * count, 64))
			for index in range(count):
				assert_false(sheet.get_region(Rect2i(index * 64, 0, 64, 60)).is_invisible())
				assert_true(sheet.get_region(Rect2i(index * 64, 60, 64, 4)).is_invisible())
				var hard_edges := true
				for y in range(64):
					for x in range(64):
						var alpha := sheet.get_pixel(index * 64 + x, y).a
						hard_edges = hard_edges and (alpha == 0.0 or alpha == 1.0)
				assert_true(hard_edges, direction + " " + action + " has hard alpha edges")


func test_staged_death_layers_and_sockets() -> void:
	var root := "res://assets/characters/player_design/staged_death/"
	var metadata := CharacterAppearance.load_json(root + "frames.json")
	assert_eq(metadata.get("canvas"), [128.0, 128.0])
	assert_eq(metadata.get("ground_anchor"), [64.0, 120.0])
	assert_eq(float(metadata.get("world_scale", 0)), 0.5)
	assert_eq(metadata.get("sampling"), "nearest")
	assert_eq(metadata.get("weapon_hand"), "right")
	for direction in ["south", "north", "east", "west"]:
		var pose: Dictionary = metadata["directions"][direction]
		var composite := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		var hand: Image
		var sword: Image
		for layer in pose["order"]:
			var image := Image.load_from_file(root + str(pose["layers"][layer]))
			assert_not_null(image)
			if image == null:
				continue
			assert_eq(image.get_size(), Vector2i(128, 128))
			assert_true(image.get_region(Rect2i(0, 120, 128, 8)).is_invisible())
			assert_true(image.get_region(Rect2i(0, 0, 1, 128)).is_invisible())
			assert_true(image.get_region(Rect2i(127, 0, 1, 128)).is_invisible())
			composite.blend_rect(image, Rect2i(0, 0, 128, 128), Vector2i.ZERO)
			if layer == "hand":
				hand = image
			if layer == "sword":
				sword = image
		var expected := Image.load_from_file(root + str(pose["composite"]))
		assert_not_null(expected)
		if expected != null:
			assert_eq(composite.get_data(), expected.get_data())
		assert_eq(pose["grip"], pose["sword_pivot"])
		if hand != null and sword != null:
			var socket: Array = pose["grip"]
			var area := Rect2i(int(socket[0]) - 3, int(socket[1]) - 3, 7, 7)
			assert_false(hand.get_region(area).is_invisible(), direction + " hand at socket")
			assert_false(sword.get_region(area).is_invisible(), direction + " sword at socket")


func test_ready_attack_and_recovery_attachments_transition() -> void:
	var actions := CharacterAppearance.load_json(METADATA_PATH)
	var locomotion := CharacterAppearance.load_json("res://assets/characters/player_design/locomotion/frames.json")
	for direction in ["north", "south", "east", "west"]:
		var idle: Dictionary = locomotion["directions"][direction]["idle"]["frames"][0]
		var walk: Dictionary = locomotion["directions"][direction]["walk"]["frames"][0]
		var attack: Array = actions["directions"][direction]["attack"]["frames"]
		var recovery: Array = actions["directions"][direction]["recovery"]["frames"]
		assert_eq(idle["grip"], walk["grip"])
		assert_eq(idle["rotation_degrees"], walk["rotation_degrees"])
		assert_eq(idle["grip"], recovery[2]["grip"])
		assert_eq(idle["rotation_degrees"], recovery[2]["rotation_degrees"])
		assert_lt(absf(float(idle["rotation_degrees"]) - float(attack[0]["rotation_degrees"])), 40.0)
		assert_lt(absf(float(attack[5]["rotation_degrees"]) - float(recovery[0]["rotation_degrees"])), 20.0)
		assert_lt(absf(float(recovery[0]["rotation_degrees"]) - float(idle["rotation_degrees"])), 15.0)


func test_reaction_review_uses_current_runtime_metadata() -> void:
	var file := FileAccess.open("res://docs/img/jgt-175/runtime-data.js", FileAccess.READ)
	assert_not_null(file)
	if file == null:
		return
	var text := file.get_as_text().trim_prefix("const runtimeData = ").strip_edges().trim_suffix(";")
	var review: Variant = JSON.parse_string(text)
	assert_true(review is Dictionary)
	if not (review is Dictionary):
		return
	assert_eq(review["action"], CharacterAppearance.load_json(METADATA_PATH))
	assert_eq(review["locomotion"], CharacterAppearance.load_json("res://assets/characters/player_design/locomotion/frames.json"))


func test_jgt5_directional_action_grips_and_padding() -> void:
	var root := "res://assets/characters/player_design/staged_action/jgt5/"
	var metadata := CharacterAppearance.load_json(root + "frames.json")
	assert_eq(metadata.get("canvas"), [128.0, 128.0])
	assert_eq(metadata.get("ground_anchor"), [64.0, 120.0])
	assert_eq(metadata.get("world_scale"), 0.625)
	assert_eq(metadata.get("weapon_hand"), "right")
	assert_eq(metadata.get("sampling"), "nearest")
	assert_eq(int(metadata.get("contact_frame", -1)), 2)
	var sheets := _jgt5_sheets(root, metadata, 11)
	var counts := {"attack": 6, "recovery": 3, "hurt": 1, "skill": 1}
	for direction: String in ["south", "north", "east", "west"]:
		var actions: Dictionary = metadata["directions"][direction]
		for action: String in counts:
			var frames: Array = actions[action]
			assert_eq(frames.size(), int(counts[action]), direction + "/" + action)
			for pose: Dictionary in frames:
				_assert_jgt5_pose(pose, sheets, direction)
				if action == "attack" and sheets.size() == metadata["sheets"].size():
					var label := "%s/attack/%d" % [direction, int(pose["cell"][0])]
					assert_gte(_jgt5_visible_blade_pixels(pose, sheets), 100, label + "/blade")
					assert_gte(_jgt5_visible_pixels(pose, sheets, "grip").size(), 16, label + "/grip")
				var order: Array = pose["order"]
				assert_eq(order.has("accent"), action == "skill")
				if action == "skill" and sheets.has("accent"):
					var accent: Image = sheets["accent"]
					assert_false(accent.get_region(_jgt5_region(pose)).is_invisible(), direction)
	var slash := CharacterAppearance.load_image(root + str(metadata["slash"]["sheet"]))
	assert_not_null(slash)
	if slash != null:
		assert_eq(slash.get_size(), Vector2i(128, 512))
		for row in range(4):
			var bounds := slash.get_region(Rect2i(0, row * 128, 128, 128)).get_used_rect()
			assert_true(bounds.has_area())
			_assert_jgt5_padding(bounds, 125, "slash row %d" % row)


func test_jgt5_last_recovery_matches_every_idle_layer() -> void:
	var action_root := "res://assets/characters/player_design/staged_action/jgt5/"
	var idle_root := "res://assets/characters/player_design/staged_locomotion/jgt2/"
	var action := CharacterAppearance.load_json(action_root + "frames.json")
	var idle := CharacterAppearance.load_json(idle_root + "frames.json")
	var recovery_sheets := _jgt5_sheets(action_root, action, 11)
	var idle_sheets := _jgt5_sheets(idle_root, idle, 13)
	for direction: String in ["south", "north", "east", "west"]:
		var source: Dictionary = idle["directions"][direction]["idle"][0]
		var end: Dictionary = action["directions"][direction]["recovery"][2]
		for key in ["grip", "hip", "feet", "shadow_origin", "order"]:
			assert_eq_deep(end[key], source[key])
		for layer: String in source["order"]:
			if not recovery_sheets.has(layer) or not idle_sheets.has(layer):
				continue
			var recovery_image: Image = recovery_sheets[layer]
			var idle_image: Image = idle_sheets[layer]
			assert_eq(recovery_image.get_region(_jgt5_region(end)).get_data(),
				idle_image.get_region(_jgt5_region(source)).get_data(), direction + "/" + layer)


func test_jgt5_held_death_has_grounded_boot_and_attached_sword() -> void:
	var root := "res://assets/characters/player_design/staged_death/jgt5/"
	var metadata := CharacterAppearance.load_json(root + "frames.json")
	assert_eq(metadata.get("ground_anchor"), [64.0, 120.0])
	assert_eq(metadata.get("world_scale"), 0.625)
	assert_eq(metadata.get("weapon_hand"), "right")
	assert_false(metadata.has("slash"))
	var sheets := _jgt5_sheets(root, metadata, 1)
	for direction: String in ["south", "north", "east", "west"]:
		var actions: Dictionary = metadata["directions"][direction]
		var held: Array = actions["death"]
		assert_eq(held.size(), 1)
		var pose: Dictionary = held[0]
		_assert_jgt5_pose(pose, sheets, direction)
		assert_false(pose["order"].has("accent"))
		if sheets.size() == metadata["sheets"].size():
			var anatomy := Image.create(128, 128, false, Image.FORMAT_RGBA8)
			var region := _jgt5_region(pose)
			for layer: String in ["head", "tee", "pants", "left_arm", "right_arm", "left_leg", "right_leg"]:
				var sheet: Image = sheets[layer]
				anatomy.blend_rect(sheet, region, Vector2i.ZERO)
			_assert_jgt5_anatomy_connected(anatomy, 1.0, direction)
			_assert_jgt5_anatomy_connected(anatomy, float(metadata["world_scale"]), direction)
		if sheets.has("right_leg"):
			var boot: Image = sheets["right_leg"]
			var contact := _jgt5_point(pose["ground_contact"])
			assert_eq(contact.y, 120, direction)
			assert_eq(boot.get_pixelv(_jgt5_region(pose).position + contact).a, 1.0, direction)


func _assert_jgt5_anatomy_connected(anatomy: Image, world_scale: float, direction: String) -> void:
	var remaining := {}
	var size := Vector2i(Vector2(anatomy.get_size()) * world_scale)
	for y in range(size.y):
		for x in range(size.x):
			var source := Vector2i(Vector2(x + 0.5, y + 0.5) / world_scale)
			if anatomy.get_pixelv(source).a > 0.0:
				remaining[Vector2i(x, y)] = true
	var label := "%s/death anatomy at %s" % [direction, world_scale]
	assert_false(remaining.is_empty(), label)
	if remaining.is_empty():
		return
	var frontier: Array[Vector2i] = [remaining.keys()[0]]
	remaining.erase(frontier[0])
	while not frontier.is_empty():
		var pixel: Vector2i = frontier.pop_back()
		for offset: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var neighbor := pixel + offset
			if remaining.erase(neighbor):
				frontier.append(neighbor)
	assert_eq(remaining.size(), 0, label + "/disconnected pixels")


func test_jgt5_held_death_keeps_blade_visible_after_occlusion() -> void:
	var root := "res://assets/characters/player_design/staged_death/jgt5/"
	var metadata := CharacterAppearance.load_json(root + "frames.json")
	var sheets := _jgt5_sheets(root, metadata, 1)
	if sheets.size() != metadata["sheets"].size():
		return
	for direction: String in ["south", "north", "east", "west"]:
		var pose: Dictionary = metadata["directions"][direction]["death"][0]
		var order: Array = pose["order"]
		if direction in ["north", "west"]:
			assert_lt(order.find("sword"), order.find("grip"), direction)
			assert_lt(order.find("grip"), order.find("tee"), direction)
		var blade_pixels := _jgt5_visible_blade_pixels(pose, sheets)
		var grip_pixels := _jgt5_visible_pixels(pose, sheets, "grip").size()
		gut.p("%s held death: %d visible blade pixels, %d visible grip pixels" % [direction, blade_pixels, grip_pixels])
		assert_gte(blade_pixels, 150, direction + "/blade")
		assert_gte(grip_pixels, 16, direction + "/grip")


func _jgt5_visible_blade_pixels(pose: Dictionary, sheets: Dictionary) -> int:
	var grip := Vector2(_jgt5_point(pose["grip"]))
	var tip := Vector2(_jgt5_point(pose["sword_tip"]))
	var blade_direction := grip.direction_to(tip)
	var blade_start := 8.0
	var blade_pixels := 0
	for pixel: Vector2 in _jgt5_visible_pixels(pose, sheets, "sword"):
		if (pixel - grip).dot(blade_direction) >= blade_start:
			blade_pixels += 1
	return blade_pixels


func _jgt5_visible_pixels(pose: Dictionary, sheets: Dictionary, layer: String) -> PackedVector2Array:
	var visible := PackedVector2Array()
	var order: Array = pose["order"]
	var index := order.find(layer)
	if index == -1:
		return visible
	var region := _jgt5_region(pose)
	var sheet: Image = sheets[layer]
	var source := sheet.get_region(region)
	var occluders: Array[Image] = []
	for foreground: String in order.slice(index + 1):
		var foreground_sheet: Image = sheets[foreground]
		occluders.append(foreground_sheet.get_region(region))
	var bounds := source.get_used_rect()
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			if source.get_pixel(x, y).a == 0.0:
				continue
			var covered := false
			for occluder in occluders:
				if occluder.get_pixel(x, y).a > 0.0:
					covered = true
					break
			if not covered:
				visible.append(Vector2(x, y))
	return visible


func _jgt5_sheets(root: String, metadata: Dictionary, columns: int) -> Dictionary:
	var sheets := {}
	for layer: String in metadata["sheets"]:
		var image := CharacterAppearance.load_image(root + str(metadata["sheets"][layer]))
		assert_not_null(image, layer)
		if image != null:
			assert_eq(image.get_size(), Vector2i(columns * 128, 512), layer)
			sheets[layer] = image
	return sheets


func _jgt5_point(point: Array) -> Vector2i:
	return Vector2i(int(point[0]), int(point[1]))


func _jgt5_region(pose: Dictionary) -> Rect2i:
	return Rect2i(_jgt5_point(pose["cell"]) * 128, Vector2i(128, 128))


func _assert_jgt5_padding(bounds: Rect2i, end_y: int, label: String) -> void:
	assert_gte(bounds.position.x, 1, label)
	assert_gte(bounds.position.y, 1, label)
	assert_lte(bounds.end.x, 127, label)
	assert_lte(bounds.end.y, end_y, label)


func _assert_jgt5_pose(pose: Dictionary, sheets: Dictionary, direction: String) -> void:
	assert_eq(pose["sword_pivot"], pose["grip"], direction)
	assert_eq(pose["shadow_origin"], [64.0, 120.0], direction)
	var order: Array = pose["order"]
	assert_eq(order.front(), "shadow", direction)
	assert_gt(order.find("grip"), order.find("sword"), direction)
	assert_gt(order.find("grip"), order.find("right_arm"), direction)
	if direction in ["north", "west"]:
		for foreground: String in ["tee", "left_arm", "head"]:
			assert_lt(order.find("right_arm"), order.find(foreground), direction + "/" + foreground)
		assert_lt(order.find("grip"), order.find("tee"), direction)
	elif direction in ["south", "east"]:
		assert_gt(order.find("right_arm"), order.find("tee"), direction)
		assert_gt(order.find("sword"), order.find("tee"), direction)
	var region := _jgt5_region(pose)
	var grip := region.position + _jgt5_point(pose["grip"])
	for layer: String in sheets:
		var image: Image = sheets[layer]
		var bounds := image.get_region(region).get_used_rect()
		assert_eq(bounds.has_area(), order.has(layer), direction + "/" + layer)
		if bounds.has_area():
			_assert_jgt5_padding(bounds, 125 if layer == "shadow" else 121, direction + "/" + layer)
		if layer in ["right_arm", "grip", "sword"]:
			assert_eq(image.get_pixelv(grip).a, 1.0, direction + "/" + layer)


func test_candidate_weapon_sources_follow_all_authored_grips_and_directions() -> void:
	var candidate = preload("res://src/view/player_design_candidate.gd")
	var appearances := CharacterAppearance.load_json(CharacterAppearance.DEFAULT_APPEARANCES_PATH)
	var manifests: Dictionary = appearances["player_default"]["candidate_128"]
	var ready := CharacterAppearance.load_json(manifests["action"])
	var silhouettes := {}
	for id: String in [candidate.DEFAULT_WEAPON] + candidate.WEAPON_IDS:
		var sheet := Image.new()
		var path: String = candidate.WEAPON_ROOT + id + ".png"
		assert_eq(sheet.load(ProjectSettings.globalize_path(path)), OK, id)
		if sheet.is_empty():
			return
		assert_eq(sheet.get_size(), Vector2i(3200, 512), id)
		var poses := 0
		for group: String in candidate.GROUPS:
			var manifest := CharacterAppearance.load_json(manifests[group])
			for direction: String in manifest["directions"]:
				var rest: Dictionary = ready["directions"][direction]["recovery"][2]
				for action: String in manifest["directions"][direction]:
					var frames: Array = manifest["directions"][direction][action]
					for index in range(frames.size()):
						var pose: Dictionary = frames[index]
						var col: int = int(pose["cell"][0]) + candidate.ARMOR_COLUMNS[group]
						var cell := Vector2i(col, int(pose["cell"][1]))
						var art := sheet.get_region(Rect2i(cell * 128, Vector2i(128, 128)))
						var label := "%s %s %s %d" % [id, direction, action, index]
						var axis := _jgt5_point(pose["sword_tip"]) - _jgt5_point(pose["grip"]) if pose.has("sword_tip") else _jgt5_point(rest["sword_tip"]) - _jgt5_point(rest["grip"])
						_assert_candidate_blade(art, _jgt5_point(pose["grip"]), Vector2(axis).normalized(), label)
						if (action == "idle" and direction == "south" and index == 0) or (action == "attack" and direction == "east" and index == 2):
							var key := action
							var mask := _candidate_blade_mask(art)
							var previous: Array = silhouettes.get(key, [])
							assert_false(previous.has(mask), label + " distinct silhouette")
							previous.append(mask)
							silhouettes[key] = previous
						poses += 1
		assert_eq(poses, 100, id)
	assert_eq(silhouettes["idle"].size(), 6)
	assert_eq(silhouettes["attack"].size(), 6)


func _assert_candidate_blade(art: Image, grip: Vector2i, axis: Vector2, label: String) -> void:
	var bounds := art.get_used_rect()
	assert_true(Rect2i(3, 3, 122, 122).encloses(bounds), label)
	assert_gt(art.get_pixelv(grip).a, 0.0, label + " socket")
	assert_true(art.get_region(Rect2i(40, 14, 49, 14)).is_invisible(), label + " gameplay HP clearance")
	var forward := 0.0
	var cross := 0.0
	var hard_alpha := true
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var alpha := art.get_pixel(x, y).a
			hard_alpha = hard_alpha and (alpha == 0.0 or alpha == 1.0)
			if alpha == 0.0:
				continue
			var offset := Vector2(Vector2i(x, y) - grip)
			var along := offset.dot(axis)
			if along > forward:
				forward = along
				cross = absf(offset.cross(axis))
	assert_true(hard_alpha, label + " hard alpha")
	assert_gte(forward, 17.0, label + " authored reach")
	assert_lte(cross, 14.0, label + " authored direction")


func _candidate_blade_mask(art: Image) -> PackedByteArray:
	var bounds := art.get_used_rect()
	var mask := PackedByteArray()
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			mask.append(255 if art.get_pixel(x, y).a > 0.0 else 0)
	return mask
