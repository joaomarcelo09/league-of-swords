extends GutTest

const StagedArt = preload("res://src/view/debug/jgt2_art.gd")
const PrototypeArt = preload("res://src/view/debug/jgt1_art.gd")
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


func test_staged_locomotion_sheet_cells_and_attachments() -> void:
	var metadata := CharacterAppearance.load_json(StagedArt.ROOT + "frames.json")
	assert_false(metadata.is_empty(), "staged metadata must load")
	if metadata.is_empty():
		return
	assert_eq(metadata["canvas"], [128.0, 128.0])
	assert_eq(metadata["ground_anchor"], [64.0, 120.0])
	assert_eq(float(metadata["world_scale"]), 0.625)
	assert_eq(metadata["sampling"], "nearest")
	assert_eq(metadata["weapon_hand"], "right")
	var sheets := {}
	for layer: String in metadata["sheets"]:
		var image := CharacterAppearance.load_image(StagedArt.ROOT + str(metadata["sheets"][layer]))
		assert_not_null(image, layer)
		if image == null:
			return
		assert_eq(image.get_size(), Vector2i(1664, 512), layer)
		sheets[layer] = image
	assert_eq(sheets.size(), 10)
	var prototype := CharacterAppearance.load_image(PrototypeArt.BODY_PATH)
	assert_not_null(prototype)
	if prototype == null:
		return
	var used_cells := {}
	var walk_tops := [32, 32, 31, 31, 32, 32, 31, 31]
	for facing: String in PrototypeArt.FACINGS:
		for action: String in StagedArt.FRAME_COUNTS:
			var frames: Array = metadata["directions"][facing][action]
			assert_eq(frames.size(), int(StagedArt.FRAME_COUNTS[action]))
			for index in range(frames.size()):
				var pose: Dictionary = frames[index]
				var cell := Vector2i(StagedArt.point(pose["cell"]))
				assert_false(used_cells.has(cell), "every pose owns its sheet cell")
				used_cells[cell] = true
				var body := _staged_body(sheets, pose, facing)
				var bounds := body.get_used_rect()
				var expected_top: int = 32 if action == "idle" else walk_tops[index]
				assert_eq(bounds.position.y, expected_top, "%s %s frame %d head top" % [facing, action, index])
				assert_true(Rect2i(32, 31, 64, 97).encloses(bounds), "body stays inside its cell")
				if action == "idle":
					assert_eq(bounds.size.y, 88)
					assert_eq(bounds.end.y, 120)
					assert_eq(PrototypeArt.sampled_height(body, Vector2(64, 120), 0.625), 55)
					if index == 0:
						var approved := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
						approved.blend_rect(prototype, PrototypeArt.frame_region(facing, action, index), Vector2i.ZERO)
						assert_true(body.get_data() == approved.get_data(), "%s idle rest matches approved anatomy" % facing)
	assert_eq(used_cells.size(), 52)


func _staged_body(sheets: Dictionary, pose: Dictionary, facing: String) -> Image:
	var cell := Vector2i(StagedArt.point(pose["cell"]))
	var region := Rect2i(cell * 128, Vector2i(128, 128))
	var body := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var parts := {}
	var order: Array = pose["order"]
	assert_eq(order.size(), sheets.size())
	assert_eq(order[0], "shadow")
	assert_eq(pose["shadow_origin"], [64.0, 120.0])
	for layer: String in order:
		assert_false(parts.has(layer), "layer appears once")
		var sheet: Image = sheets[layer]
		var part := sheet.get_region(region)
		assert_false(part.is_invisible(), layer)
		parts[layer] = part
		if layer not in ["shadow", "sword", "grip"]:
			body.blend_rect(part, Rect2i(Vector2i.ZERO, Vector2i(128, 128)), Vector2i.ZERO)

	var grip := Vector2i(StagedArt.point(pose["grip"]))
	assert_true(Rect2i(39, 76, 51, 21).has_point(grip))
	assert_gt(parts["grip"].get_pixelv(grip).a, 0.0)
	assert_gt(parts["sword"].get_pixelv(grip).a, 0.0)
	assert_gt(parts["right_arm"].get_pixelv(grip).a, 0.0)
	if facing in ["north", "west"]:
		assert_lt(order.find("grip"), order.find("tee"), "torso can occlude the far hand")
		assert_lt(order.find("sword"), order.find("head"))
	else:
		assert_gt(order.find("grip"), order.find("sword"))
	if facing == "south":
		assert_lt(grip.x, 64)
	if facing == "north":
		assert_gt(grip.x, 64)
	for foot: String in pose["feet"]:
		var contact: Dictionary = pose["feet"][foot]
		var sole := Vector2i(StagedArt.point(contact["sole"]))
		var ground := Vector2i(StagedArt.point(contact["ground"]))
		var leg: Image = parts[foot + "_leg"]
		assert_eq(sole.y, leg.get_used_rect().end.y)
		assert_gt(leg.get_pixelv(sole - Vector2i(0, 1)).a, 0.0)
		assert_eq(sole == ground, bool(contact["planted"]))
		if contact["planted"]:
			assert_gt(parts["shadow"].get_pixelv(ground).a, 0.0)
	return body


func test_staged_foot_contact_and_loop_continuity() -> void:
	var metadata := CharacterAppearance.load_json(StagedArt.ROOT + "frames.json")
	var step := float(metadata["walk_step_source_px"])
	var vectors := {"south": Vector2.DOWN, "north": Vector2.UP, "east": Vector2.RIGHT, "west": Vector2.LEFT}
	for facing: String in vectors:
		var idle: Array = metadata["directions"][facing]["idle"]
		for pose: Dictionary in idle:
			assert_eq(pose["feet"], idle[0]["feet"], "idle breathing leaves both soles fixed")
		var walk: Array = metadata["directions"][facing]["walk"]
		var direction: Vector2 = vectors[facing]
		for index in range(walk.size()):
			var pose: Dictionary = walk[index]
			var next_pose: Dictionary = walk[(index + 1) % walk.size()]
			var order: Array = pose["order"]
			if facing == "east":
				assert_lt(order.find("left_leg"), order.find("right_leg"))
			if facing == "west":
				assert_lt(order.find("right_leg"), order.find("left_leg"))
			var hip_delta := StagedArt.point(next_pose["hip"]) - StagedArt.point(pose["hip"])
			assert_lte(hip_delta.length(), 1.5, "hips advance continuously through the seam")
			var hand_delta := StagedArt.point(next_pose["grip"]) - StagedArt.point(pose["grip"])
			assert_lte(hand_delta.length(), 5.0, "grip follows the arm through the seam")
			var held_contact := false
			for foot: String in ["left", "right"]:
				var contact: Dictionary = pose["feet"][foot]
				var next_contact: Dictionary = next_pose["feet"][foot]
				if contact["planted"] and next_contact["planted"]:
					var delta := StagedArt.point(next_contact["sole"]) - StagedArt.point(contact["sole"])
					assert_lte((delta + direction * step).length(), 1.0, "stance cancels world travel to one source pixel")
					held_contact = true
			assert_true(held_contact, "at least one continuing contact per transition")
