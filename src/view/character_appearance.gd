class_name CharacterAppearance
extends RefCounted
## View-side helper that turns an appearance entry from data/appearances.json into one
## stacked Image per layer that LayeredSprite can draw with the rows of data/sprites/layout.json.
##
## An appearance entry is {"layers": {layer_name: "res://path/to/sheet.png"}}: one stacked
## sheet per layer (body, clothes, armor, hair, weapon), all using the same layout rows.
## Alternate sheets (e.g. a phase 2 weapon) are just more layers; the view picks which
## texture a drawn layer uses (see LayeredSprite.set_layer_texture).
## Animations with a "fallback" entry in the layout (e.g. idle -> walk frame 0) get their
## rows filled from the fallback frame when they lie outside a sheet, so sheets without
## idle rows still play idle.
##
## Layers whose sheet is missing are skipped (one push_warning each, no crash). If no
## sheet loads at all, the result has source "none" and the caller keeps its non-sprite
## marker.

const DEFAULT_APPEARANCES_PATH: String = "res://data/appearances.json"

const SOURCE_PLACEHOLDER: String = "placeholder"
const SOURCE_NONE: String = "none"


## Reads a JSON object from path. Returns {} on any error (with push_warning).
static func load_json(path: String, report_errors: bool = true) -> Dictionary:
	if not FileAccess.file_exists(path):
		if report_errors:
			push_warning("CharacterAppearance: file not found " + path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		if report_errors:
			push_warning("CharacterAppearance: cannot open " + path)
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		if report_errors:
			push_warning("CharacterAppearance: invalid JSON object in " + path)
		return {}
	return json.data as Dictionary


## Returns the appearance entry with the given id, or {} if missing.
static func get_appearance(appearances: Dictionary, appearance_id: String) -> Dictionary:
	var entry: Variant = appearances.get(appearance_id, {})
	return entry as Dictionary if entry is Dictionary else {}


## Frame size [w, h] from the layout (frame_size wins over frame_width/height).
static func frame_size(layout: Dictionary) -> Vector2i:
	var w: int = int(layout.get("frame_width", 64))
	var h: int = int(layout.get("frame_height", 64))
	var size_val: Variant = layout.get("frame_size", null)
	if size_val is Array and (size_val as Array).size() >= 2:
		w = int(size_val[0])
		h = int(size_val[1])
	return Vector2i(w, h)


## Number of frame columns/rows needed for a stacked sheet holding every layout animation.
static func stacked_grid(layout: Dictionary) -> Vector2i:
	var cols: int = 1
	var rows: int = 1
	var anims: Dictionary = layout.get("animations", {})
	for anim_name: Variant in anims.keys():
		var info: Dictionary = anims[anim_name]
		cols = maxi(cols, int(info.get("frame_count", 1)))
		var anim_rows: Dictionary = info.get("rows", {})
		for dir_name: Variant in anim_rows.keys():
			rows = maxi(rows, int(anim_rows[dir_name]) + 1)
	return Vector2i(cols, rows)


## True if the file exists either as raw file or as an imported resource.
static func file_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or ResourceLoader.exists(path)


## Loads an Image from a res:// path. Uses the imported texture when available (works in
## exports); falls back to reading the raw PNG (not yet imported art).
static func load_image(path: String) -> Image:
	var img: Image = null
	if ResourceLoader.exists(path):
		var tex := ResourceLoader.load(path) as Texture2D
		if tex != null:
			img = tex.get_image()
	if img == null and FileAccess.file_exists(path):
		img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


static func extend_stacked(sheet: Image, layout: Dictionary) -> Image:
	var fs := frame_size(layout)
	var grid := stacked_grid(layout)
	var w: int = maxi(grid.x * fs.x, sheet.get_width())
	var h: int = maxi(grid.y * fs.y, sheet.get_height())
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	out.blit_rect(sheet, Rect2i(Vector2i.ZERO, sheet.get_size()), Vector2i.ZERO)
	var anims: Dictionary = layout.get("animations", {})
	for anim_name: Variant in anims.keys():
		var info: Dictionary = anims[anim_name]
		var fb: Variant = info.get("fallback", null)
		if not (fb is Dictionary):
			continue
		_fill_from_fallback(out, sheet, info, fb as Dictionary, anims, fs)
	return out


## Resolves an appearance entry into {"source": String, "layers": {layer: Texture2D}}.
## source is SOURCE_PLACEHOLDER when at least one sheet loads, else SOURCE_NONE.
static func build_textures(entry: Dictionary, layout: Dictionary, require_body: bool = false) -> Dictionary:
	var images := build_images(entry, layout)
	var textures: Dictionary = {}
	var layer_images: Dictionary = images.get("layers", {})
	if require_body and layer_images.has("body"):
		var path := str(entry.get("layers", {}).get("body", ""))
		var sheet := load_image(path)
		var failure := invalid_body_frame(sheet, layer_images["body"], layout)
		if not failure.is_empty():
			push_warning("CharacterAppearance: invalid player body sheet %s (%s)" % [path, failure])
			layer_images.erase("body")
	for layer_name: Variant in layer_images.keys():
		textures[layer_name] = ImageTexture.create_from_image(layer_images[layer_name])
	return {"source": images.get("source", SOURCE_NONE), "layers": textures}


static func invalid_body_frame(sheet: Image, extended: Image, layout: Dictionary) -> String:
	var fs := frame_size(layout)
	var bounds := Rect2i(Vector2i.ZERO, sheet.get_size())
	var anims: Dictionary = layout.get("animations", {})
	for anim_name: Variant in anims:
		var info: Dictionary = anims[anim_name]
		var rows: Dictionary = info.get("rows", {})
		var count := int(info.get("frame_count", 1))
		var fallback: Variant = info.get("fallback")
		for direction: Variant in rows:
			var y := int(rows[direction]) * fs.y
			var row := Rect2i(0, y, count * fs.x, fs.y)
			var original_area := row.intersection(bounds)
			var original_has_art := false
			if original_area.has_area():
				original_has_art = not sheet.get_region(original_area).is_invisible()
			for frame in range(count):
				var destination := Rect2i(frame * fs.x, y, fs.x, fs.y)
				var source := destination
				if fallback is Dictionary:
					if not original_has_art or not bounds.encloses(destination):
						var fb_anim: Dictionary = anims.get(str(fallback.get("anim", "")), {})
						var fb_rows: Dictionary = fb_anim.get("rows", {})
						if not fb_rows.has(direction):
							return "%s %s frame %d" % [anim_name, direction, frame]
						var fb_count := maxi(1, int(fb_anim.get("frame_count", 1)))
						var fb_frame := int(fallback.get("frame", frame % fb_count))
						source = Rect2i(fb_frame * fs.x, int(fb_rows[direction]) * fs.y, fs.x, fs.y)
				if not bounds.encloses(source) or extended.get_region(destination).is_invisible():
					return "%s %s frame %d" % [anim_name, direction, frame]
	return ""


## Like build_textures but returns Images (pure; used by tests).
static func build_images(entry: Dictionary, layout: Dictionary) -> Dictionary:
	var sheets: Variant = entry.get("layers", {})
	var out_layers: Dictionary = {}
	if sheets is Dictionary:
		for layer_name: Variant in (sheets as Dictionary).keys():
			var path := str(sheets[layer_name]).strip_edges()
			if path.is_empty() or not file_exists(path):
				push_warning("CharacterAppearance: sheet for layer '%s' missing (%s)" % [layer_name, path])
				continue
			var img := load_image(path)
			if img == null:
				push_warning("CharacterAppearance: cannot load sheet " + path)
				continue
			out_layers[str(layer_name)] = extend_stacked(img, layout)
	if out_layers.is_empty():
		push_warning("CharacterAppearance: no layer sheets could be loaded")
		return {"source": SOURCE_NONE, "layers": {}}
	return {"source": SOURCE_PLACEHOLDER, "layers": out_layers}


static func _fill_from_fallback(out: Image, sheet: Image, info: Dictionary, fb: Dictionary, anims: Dictionary, fs: Vector2i) -> void:
	var fb_anim: Dictionary = anims.get(str(fb.get("anim", "")), {})
	var fb_rows: Dictionary = fb_anim.get("rows", {})
	var fb_frames := maxi(1, int(fb_anim.get("frame_count", 1)))
	var rows: Dictionary = info.get("rows", {})
	var frame_count: int = int(info.get("frame_count", 1))
	var sheet_bounds := Rect2i(Vector2i.ZERO, sheet.get_size())
	for dir_name: Variant in rows.keys():
		if not fb_rows.has(dir_name):
			continue
		var dst_y := int(rows[dir_name]) * fs.y
		var row := Rect2i(0, dst_y, frame_count * fs.x, fs.y)
		var has_art := not out.get_region(row).is_invisible()
		for f in range(frame_count):
			var dst := Rect2i(f * fs.x, dst_y, fs.x, fs.y)
			if has_art and sheet_bounds.encloses(dst):
				continue
			var fb_frame := int(fb.get("frame", f % fb_frames))
			var src := Rect2i(fb_frame * fs.x, int(fb_rows[dir_name]) * fs.y, fs.x, fs.y)
			if sheet_bounds.encloses(src):
				out.blit_rect(sheet, src, dst.position)
