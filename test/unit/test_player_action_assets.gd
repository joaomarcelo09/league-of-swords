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
