extends GutTest

const METADATA_PATH := "res://assets/characters/player_design/locomotion/frames.json"


func _metadata() -> Dictionary:
	return CharacterAppearance.load_json(METADATA_PATH)


func test_locomotion_sheets_and_attachment_contract() -> void:
	var metadata := _metadata()
	assert_eq(metadata.get("canvas"), [64.0, 64.0])
	assert_eq(metadata.get("ground_anchor"), [32.0, 60.0])
	assert_eq(metadata.get("weapon_pivot"), [32.0, 35.0])
	for path_key in ["weapon", "grip_mask"]:
		var image := Image.load_from_file("res://" + str(metadata[path_key]))
		assert_not_null(image, path_key + " must load")
		if image != null:
			assert_eq(image.get_size(), Vector2i(64, 64))
			assert_gt(image.get_pixel(32, 35).a, 0.0, path_key + " covers its pivot")
	for direction in ["north", "south", "east", "west"]:
		for action in ["idle", "walk"]:
			var cycle: Dictionary = metadata["directions"][direction][action]
			var count := 5 if action == "idle" else 8
			var duration := 240 if action == "idle" else 100
			assert_eq(int(cycle["frame_count"]), count)
			assert_eq(int(cycle["frame_duration_ms"]), duration)
			var frames: Array = cycle["frames"]
			assert_eq(frames.size(), count)
			var image := Image.load_from_file("res://" + str(cycle["sheet"]))
			assert_not_null(image, direction + " " + action + " sheet must load")
			if image == null:
				continue
			assert_eq(image.get_size(), Vector2i(64 * count, 64))
			for index in range(count):
				var pose: Dictionary = frames[index]
				var grip: Array = pose["grip"]
				assert_eq(grip.size(), 2)
				assert_gt(int(grip[0]), 0)
				assert_lt(int(grip[0]), 64)
				assert_gt(int(grip[1]), 0)
				assert_lt(int(grip[1]), 64)
				var ready_angle := -135 if direction in ["south", "west"] else 135
				assert_eq(int(pose["rotation_degrees"]), ready_angle)
				if direction == "west":
					assert_eq(int(grip[0]), 22)
					assert_eq(pose["order"], ["sword", "body", "grip"])
				else:
					assert_eq(pose["order"], ["body", "sword", "grip"])
				assert_eq(pose["visibility"], "foreground_grip")
				var opaque := false
				var transparent := false
				var hard_edges := true
				for y in range(64):
					for x in range(64):
						var alpha := image.get_pixel(index * 64 + x, y).a
						hard_edges = hard_edges and (alpha == 0.0 or alpha == 1.0)
						opaque = opaque or alpha == 1.0
						transparent = transparent or alpha == 0.0
				assert_true(opaque and transparent, "each frame has artwork and transparency")
				assert_true(hard_edges, "pixels retain hard edges")


func test_idle_feet_and_head_stay_planted() -> void:
	var metadata := _metadata()
	for direction in ["north", "south", "east", "west"]:
		var cycle: Dictionary = metadata["directions"][direction]["idle"]
		var image := Image.load_from_file("res://" + str(cycle["sheet"]))
		if image == null:
			fail_test("Idle sheet must load")
			continue
		for index in range(1, 5):
			for area in [Rect2i(0, 50, 64, 14), Rect2i(0, 0, 64, 29)]:
				var baseline := image.get_region(area)
				var frame_area: Rect2i = area
				frame_area.position.x += index * 64
				var frame := image.get_region(frame_area)
				assert_eq(frame.get_data(), baseline.get_data(), "idle head and feet stay fixed")


func test_walk_heads_and_ground_padding_stay_fixed() -> void:
	var metadata := _metadata()
	for direction in ["north", "south", "east", "west"]:
		var cycle: Dictionary = metadata["directions"][direction]["walk"]
		var image := Image.load_from_file("res://" + str(cycle["sheet"]))
		if image == null:
			fail_test("Walk sheet must load")
			continue
		var baseline := image.get_region(Rect2i(0, 0, 64, 29))
		for index in range(8):
			var head := image.get_region(Rect2i(index * 64, 0, 64, 29))
			assert_eq(head.get_data(), baseline.get_data(), "walk head stays fixed")
			var ground := image.get_region(Rect2i(index * 64, 60, 64, 4))
			assert_true(ground.is_invisible(), "pixels stay above the ground anchor")
